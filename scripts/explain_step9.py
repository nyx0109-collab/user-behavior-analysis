#!/usr/bin/env python3
"""Create SHAP and segment/error artifacts for the frozen Step 9 result."""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import joblib
import numpy as np
import pandas as pd
import xgboost as xgb
from sklearn.metrics import average_precision_score, f1_score, precision_score, recall_score, roc_auc_score


KEYS = ["user_id", "item_id"]
RANDOM_SEED = 20260728


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--features", type=Path, required=True)
    parser.add_argument("--labeled-predictions", type=Path, required=True)
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--config-dir", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)
    parser.add_argument("--shap-sample-size", type=int, default=20000)
    return parser.parse_args()


def safe_segment_metrics(group: pd.DataFrame) -> dict:
    y = group["purchase_label"].to_numpy(dtype=np.uint8)
    p = group["purchase_probability"].to_numpy(dtype=float)
    pred = group["predicted_purchase"].to_numpy(dtype=np.uint8)
    return {
        "rows": int(len(group)),
        "positive_rows": int(y.sum()),
        "positive_rate": float(y.mean()),
        "mean_probability": float(p.mean()),
        "pr_auc": float(average_precision_score(y, p)) if y.sum() else np.nan,
        "roc_auc": float(roc_auc_score(y, p)) if len(np.unique(y)) == 2 else np.nan,
        "precision": float(precision_score(y, pred, zero_division=0)),
        "recall": float(recall_score(y, pred, zero_division=0)),
        "f1": float(f1_score(y, pred, zero_division=0)),
    }


def make_quantile_segment(values: pd.Series) -> pd.Series:
    ranked = values.rank(method="first")
    return pd.qcut(ranked, 4, labels=["低", "中低", "中高", "高"])


def main() -> None:
    args = parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    features = pd.read_parquet(args.features)
    labeled = pd.read_parquet(args.labeled_predictions)
    feature_columns = json.loads(
        (args.config_dir / "feature_columns.json").read_text(encoding="utf-8")
    )
    preprocessing = json.loads(
        (args.config_dir / "feature_preprocessing.json").read_text(encoding="utf-8")
    )
    config = json.loads(
        (args.config_dir / "inference_config.json").read_text(encoding="utf-8")
    )
    bundle = joblib.load(args.model)
    model = bundle["model"]
    if list(bundle["feature_columns"]) != feature_columns:
        raise ValueError("模型特征顺序与冻结配置不一致")

    merged = labeled.merge(features, on=KEYS, how="inner", validate="one_to_one")
    if len(merged) != len(labeled):
        raise ValueError("带标签预测与测试特征没有完全匹配")

    sample_size = min(args.shap_sample_size, len(merged))
    shap_sample = merged.sample(sample_size, random_state=RANDOM_SEED)
    matrix = shap_sample[feature_columns].to_numpy(dtype=np.float32, copy=True)
    dmatrix = xgb.DMatrix(matrix, feature_names=feature_columns)
    contributions = model.get_booster().predict(
        dmatrix,
        pred_contribs=True,
        iteration_range=(0, int(config["best_tree_count"])),
    )
    shap_values = contributions[:, :-1]
    if shap_values.shape != (sample_size, len(feature_columns)):
        raise ValueError("SHAP输出维度异常")

    importance = pd.DataFrame(
        {
            "feature_name": feature_columns,
            "mean_absolute_shap": np.abs(shap_values).mean(axis=0),
            "mean_signed_shap": shap_values.mean(axis=0),
            "positive_shap_share": (shap_values > 0).mean(axis=0),
        }
    ).sort_values("mean_absolute_shap", ascending=False)
    importance.insert(0, "shap_rank", np.arange(1, len(importance) + 1))
    importance.to_csv(args.output_dir / "step9_shap_feature_importance.csv", index=False)

    top_features = importance.head(20)["feature_name"].tolist()
    feature_index = {name: index for index, name in enumerate(feature_columns)}
    beeswarm_rows = []
    plot_sample = shap_sample.iloc[: min(2000, sample_size)]
    for feature in top_features:
        index = feature_index[feature]
        for row_position, (_, row) in enumerate(plot_sample.iterrows()):
            beeswarm_rows.append(
                {
                    "sample_id": row_position + 1,
                    "feature_name": feature,
                    "feature_value": float(row[feature]),
                    "shap_value": float(shap_values[row_position, index]),
                    "purchase_label": int(row["purchase_label"]),
                    "error_type": row["error_type"],
                }
            )
    pd.DataFrame(beeswarm_rows).to_csv(
        args.output_dir / "step9_shap_beeswarm_data.csv", index=False
    )

    parameter_map = {item["column_name"]: item for item in preprocessing}
    segment_features = [
        "pair_total_actions_7d",
        "pair_total_actions_30d",
        "item_weighted_heat_30d",
        "user_total_actions_1d",
    ]
    segment_rows = []
    for feature in segment_features:
        if feature not in merged:
            continue
        item = parameter_map[feature]
        if item["transformation_method"] == "保持0/1":
            raw_values = merged[feature].astype(float)
        else:
            raw_values = (
                merged[feature].astype(float) * item["training_standard_deviation"]
                + item["training_mean"]
            )
        segment_column = make_quantile_segment(raw_values)
        for segment_name, index in segment_column.groupby(segment_column, observed=False).groups.items():
            group = merged.loc[index]
            segment_rows.append(
                {
                    "segment_dimension": feature,
                    "segment_name": str(segment_name),
                    "raw_minimum": float(raw_values.loc[index].min()),
                    "raw_maximum": float(raw_values.loc[index].max()),
                    **safe_segment_metrics(group),
                }
            )
    pd.DataFrame(segment_rows).to_csv(
        args.output_dir / "step9_segment_performance.csv", index=False
    )

    error_summary = (
        merged.groupby("error_type", observed=False)
        .agg(
            rows=("purchase_label", "size"),
            mean_probability=("purchase_probability", "mean"),
            minimum_probability=("purchase_probability", "min"),
            maximum_probability=("purchase_probability", "max"),
        )
        .reset_index()
    )
    error_summary.to_csv(args.output_dir / "step9_error_sample_summary.csv", index=False)

    selected_examples = []
    for error_type in ["TP", "FP", "FN"]:
        subset = shap_sample[shap_sample["error_type"] == error_type]
        if subset.empty:
            continue
        if error_type in {"TP", "FP"}:
            selected = subset.nlargest(3, "purchase_probability")
        else:
            selected = subset.nlargest(3, "purchase_probability")
        for sample_index in selected.index:
            position = shap_sample.index.get_loc(sample_index)
            top_indices = np.argsort(np.abs(shap_values[position]))[-8:][::-1]
            for rank, feature_position in enumerate(top_indices, start=1):
                selected_examples.append(
                    {
                        "error_type": error_type,
                        "user_id": int(shap_sample.loc[sample_index, "user_id"]),
                        "item_id": int(shap_sample.loc[sample_index, "item_id"]),
                        "purchase_probability": float(
                            shap_sample.loc[sample_index, "purchase_probability"]
                        ),
                        "contribution_rank": rank,
                        "feature_name": feature_columns[feature_position],
                        "feature_value": float(matrix[position, feature_position]),
                        "shap_value": float(shap_values[position, feature_position]),
                    }
                )
    pd.DataFrame(selected_examples).to_csv(
        args.output_dir / "step9_example_explanations.csv", index=False
    )

    quality = {
        "test_rows": int(len(merged)),
        "shap_sample_rows": int(sample_size),
        "shap_feature_count": int(shap_values.shape[1]),
        "shap_values_finite": bool(np.isfinite(shap_values).all()),
        "segment_dimensions": len(segment_features),
        "test_threshold_reoptimized": False,
        "passed": True,
    }
    (args.output_dir / "step9_explanation_quality.json").write_text(
        json.dumps(quality, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print("===== SHAP前20个特征 =====")
    print(importance.head(20).to_string(index=False))
    print("\n===== 错误类型摘要 =====")
    print(error_summary.to_string(index=False))
    print(f"\n结果目录：{args.output_dir}")


if __name__ == "__main__":
    main()
