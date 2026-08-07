#!/usr/bin/env python3
"""One-time final evaluation of frozen Step 8 predictions against test labels."""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
import pandas as pd
from sklearn.metrics import (
    average_precision_score,
    confusion_matrix,
    f1_score,
    precision_recall_curve,
    precision_score,
    recall_score,
    roc_auc_score,
    roc_curve,
)


KEYS = ["user_id", "item_id"]


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--predictions", type=Path, required=True)
    parser.add_argument("--labels", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)
    return parser.parse_args()


def threshold_metrics(y: np.ndarray, p: np.ndarray, threshold: float) -> dict:
    prediction = (p >= threshold).astype(np.uint8)
    tn, fp, fn, tp = confusion_matrix(y, prediction, labels=[0, 1]).ravel()
    return {
        "threshold": threshold,
        "precision": precision_score(y, prediction, zero_division=0),
        "recall": recall_score(y, prediction, zero_division=0),
        "f1": f1_score(y, prediction, zero_division=0),
        "predicted_positive_rows": int(prediction.sum()),
        "true_negative": int(tn),
        "false_positive": int(fp),
        "false_negative": int(fn),
        "true_positive": int(tp),
    }


def downsample_curve(frame: pd.DataFrame, maximum_rows: int = 2000) -> pd.DataFrame:
    if len(frame) <= maximum_rows:
        return frame
    index = np.linspace(0, len(frame) - 1, maximum_rows).round().astype(int)
    return frame.iloc[np.unique(index)].reset_index(drop=True)


def main() -> None:
    args = parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    predictions = pd.read_parquet(args.predictions)
    labels = pd.read_parquet(args.labels, columns=KEYS + ["purchase_label"])

    if predictions.duplicated(KEYS).any():
        raise ValueError("预测文件存在重复用户—商品主键")
    if labels.duplicated(KEYS).any():
        raise ValueError("标签文件存在重复用户—商品主键")
    required_prediction_columns = {
        *KEYS,
        "purchase_probability",
        "predicted_purchase",
        "decision_threshold",
        "model_version",
    }
    missing = sorted(required_prediction_columns - set(predictions.columns))
    if missing:
        raise ValueError(f"预测文件缺少字段：{missing}")

    evaluation = predictions.merge(labels, on=KEYS, how="left", validate="one_to_one")
    unmatched = int(evaluation["purchase_label"].isna().sum())
    if unmatched:
        raise ValueError(f"有{unmatched}行测试预测未匹配到标签")
    evaluation["purchase_label"] = evaluation["purchase_label"].astype(np.uint8)

    y = evaluation["purchase_label"].to_numpy()
    p = evaluation["purchase_probability"].to_numpy(dtype=np.float64)
    if set(np.unique(y)) != {0, 1}:
        raise ValueError("测试标签必须同时包含0和1")
    thresholds = evaluation["decision_threshold"].drop_duplicates().tolist()
    if len(thresholds) != 1:
        raise ValueError("预测文件中的固定阈值不唯一")
    frozen_threshold = float(thresholds[0])

    prevalence = float(y.mean())
    pr_auc = float(average_precision_score(y, p))
    roc_auc = float(roc_auc_score(y, p))
    frozen = threshold_metrics(y, p, frozen_threshold)
    at_half = threshold_metrics(y, p, 0.5)

    summary = pd.DataFrame(
        [
            {
                "model_version": str(evaluation["model_version"].iloc[0]),
                "test_rows": int(len(evaluation)),
                "test_positive_rows": int(y.sum()),
                "test_negative_rows": int(len(y) - y.sum()),
                "test_positive_rate": prevalence,
                "pr_auc": pr_auc,
                "roc_auc": roc_auc,
                "random_pr_auc_baseline": prevalence,
                "pr_auc_lift_over_random": pr_auc / prevalence,
                "frozen_threshold": frozen_threshold,
                "precision_at_frozen_threshold": frozen["precision"],
                "recall_at_frozen_threshold": frozen["recall"],
                "f1_at_frozen_threshold": frozen["f1"],
                "predicted_positive_at_frozen_threshold": frozen[
                    "predicted_positive_rows"
                ],
                "precision_at_0_5": at_half["precision"],
                "recall_at_0_5": at_half["recall"],
                "f1_at_0_5": at_half["f1"],
                "test_set_evaluated_once": True,
                "threshold_reoptimized_on_test": False,
            }
        ]
    )
    summary.to_csv(args.output_dir / "step9_final_test_metrics.csv", index=False)

    threshold_frame = pd.DataFrame(
        [
            {"threshold_name": "fixed_validation_threshold", **frozen},
            {"threshold_name": "reference_0_5", **at_half},
        ]
    )
    threshold_frame.to_csv(
        args.output_dir / "step9_threshold_metrics.csv", index=False
    )

    confusion = pd.DataFrame(
        [
            {"actual": "未购买", "predicted": "未购买", "count": frozen["true_negative"]},
            {"actual": "未购买", "predicted": "购买", "count": frozen["false_positive"]},
            {"actual": "购买", "predicted": "未购买", "count": frozen["false_negative"]},
            {"actual": "购买", "predicted": "购买", "count": frozen["true_positive"]},
        ]
    )
    confusion.to_csv(args.output_dir / "step9_confusion_matrix.csv", index=False)

    precision_values, recall_values, pr_thresholds = precision_recall_curve(y, p)
    pr_curve = pd.DataFrame(
        {
            "recall": recall_values,
            "precision": precision_values,
            "threshold": np.append(pr_thresholds, np.nan),
        }
    )
    downsample_curve(pr_curve).to_csv(
        args.output_dir / "step9_pr_curve.csv", index=False
    )

    false_positive_rate, true_positive_rate, roc_thresholds = roc_curve(y, p)
    roc_curve_frame = pd.DataFrame(
        {
            "false_positive_rate": false_positive_rate,
            "true_positive_rate": true_positive_rate,
            "threshold": roc_thresholds,
        }
    )
    downsample_curve(roc_curve_frame).to_csv(
        args.output_dir / "step9_roc_curve.csv", index=False
    )

    ranked = evaluation.sort_values("purchase_probability", ascending=False).copy()
    ranked["rank"] = np.arange(1, len(ranked) + 1)
    ranking_rows = []
    total_positive = int(y.sum())
    for k in [100, 500, 1000, 5000, 10000]:
        actual_k = min(k, len(ranked))
        positives_at_k = int(ranked.head(actual_k)["purchase_label"].sum())
        ranking_rows.append(
            {
                "k": actual_k,
                "positive_rows_at_k": positives_at_k,
                "precision_at_k": positives_at_k / actual_k,
                "recall_at_k": positives_at_k / total_positive,
            }
        )
    pd.DataFrame(ranking_rows).to_csv(
        args.output_dir / "step9_ranking_metrics.csv", index=False
    )

    fixed_prediction = (p >= frozen_threshold).astype(np.uint8)
    evaluation["error_type"] = np.select(
        [
            (y == 1) & (fixed_prediction == 1),
            (y == 0) & (fixed_prediction == 1),
            (y == 1) & (fixed_prediction == 0),
        ],
        ["TP", "FP", "FN"],
        default="TN",
    )
    evaluation.to_parquet(
        args.output_dir / "step9_labeled_predictions.parquet", index=False
    )

    bins = np.linspace(0, 1, 21)
    evaluation["probability_bin"] = pd.cut(
        evaluation["purchase_probability"], bins=bins, include_lowest=True
    ).astype(str)
    probability_distribution = (
        evaluation.groupby("probability_bin", observed=False)
        .agg(
            rows=("purchase_label", "size"),
            positive_rows=("purchase_label", "sum"),
            mean_probability=("purchase_probability", "mean"),
            actual_positive_rate=("purchase_label", "mean"),
        )
        .reset_index()
    )
    probability_distribution.to_csv(
        args.output_dir / "step9_probability_distribution.csv", index=False
    )

    quality = {
        "prediction_rows": int(len(predictions)),
        "matched_label_rows": int(len(evaluation)),
        "unmatched_prediction_rows": unmatched,
        "duplicate_prediction_keys": int(predictions.duplicated(KEYS).sum()),
        "duplicate_label_keys": int(labels.duplicated(KEYS).sum()),
        "probabilities_in_zero_one_range": bool(((p >= 0) & (p <= 1)).all()),
        "test_set_evaluated_once": True,
        "threshold_reoptimized_on_test": False,
        "passed": True,
    }
    (args.output_dir / "step9_evaluation_quality.json").write_text(
        json.dumps(quality, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    print("===== 步骤9最终测试集指标 =====")
    print(summary.to_string(index=False))
    print("\n===== 固定阈值混淆矩阵 =====")
    print(confusion.to_string(index=False))
    print(f"\n结果目录：{args.output_dir}")


if __name__ == "__main__":
    main()
