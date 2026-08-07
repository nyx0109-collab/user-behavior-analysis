#!/usr/bin/env python3
"""Freeze the model, feature order, preprocessing parameters and checksum."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import pandas as pd

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT))

from src.inference_common import load_model_bundle, sha256_file  # noqa: E402


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--feature-report", type=Path, required=True)
    parser.add_argument("--config-dir", type=Path, default=PROJECT_ROOT / "config")
    return parser.parse_args()


def write_json(path: Path, value: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        json.dumps(value, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


def main() -> None:
    args = parse_args()
    bundle, model = load_model_bundle(args.model)
    feature_report = pd.read_csv(args.feature_report, encoding="utf-8-sig")
    feature_report = feature_report.sort_values("selected_feature_order")
    report_columns = feature_report["column_name"].astype(str).tolist()
    model_columns = list(bundle["feature_columns"])
    if report_columns != model_columns:
        raise ValueError("模型内特征顺序与步骤5特征清单不一致")
    if len(model_columns) != 120 or len(set(model_columns)) != 120:
        raise ValueError("冻结失败：最终特征必须是120个且不能重复")
    if int(model.n_features_in_) != 120:
        raise ValueError("冻结失败：模型输入维数不是120")

    preprocessing = []
    for row in feature_report.to_dict("records"):
        preprocessing.append(
            {
                "column_name": row["column_name"],
                "selected_feature_order": int(row["selected_feature_order"]),
                "transformation_method": row["transformation_method"],
                "training_mean": float(row["training_mean"]),
                "training_standard_deviation": float(
                    row["training_standard_deviation"]
                ),
                "training_minimum": float(row["training_minimum"]),
                "training_maximum": float(row["training_maximum"]),
            }
        )

    threshold = float(bundle["best_f1_threshold"])
    config = {
        "model_name": "Step 6 XGBoost Baseline",
        "model_version": "xgboost_undersampling_7d_v1",
        "model_file": "models/xgboost_undersampling_7d_v1.joblib",
        "model_sha256": sha256_file(args.model),
        "feature_count": 120,
        "recommended_threshold": threshold,
        "prediction_horizon_days": int(bundle["prediction_horizon_days"]),
        "feature_cutoff_time": bundle["feature_cutoff_time"],
        "best_iteration_zero_based": int(bundle["best_iteration"]),
        "best_tree_count": int(bundle["best_tree_count"]),
        "training_strategy": bundle["training_strategy"],
        "random_seed": int(bundle["random_seed"]),
        "test_set_used_to_freeze_config": False,
        "input_contract": {
            "required_keys": ["user_id", "item_id"],
            "supported_formats": ["parquet", "csv"],
            "supported_input_kinds": ["raw_features", "model_ready"],
        },
    }
    write_json(args.config_dir / "feature_columns.json", model_columns)
    write_json(args.config_dir / "feature_preprocessing.json", preprocessing)
    write_json(args.config_dir / "inference_config.json", config)
    print(json.dumps(config, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
