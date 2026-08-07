#!/usr/bin/env python3
"""Run the frozen XGBoost purchase model on model-ready features."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np
import pandas as pd

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT))

from src.inference_common import (  # noqa: E402
    KEY_COLUMNS,
    assert_valid,
    load_json,
    load_model_bundle,
    read_table,
    sha256_file,
    validate_frame,
    write_table,
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--model", type=Path)
    parser.add_argument("--config-dir", type=Path, default=PROJECT_ROOT / "config")
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    config = load_json(args.config_dir / "inference_config.json")
    feature_columns = load_json(args.config_dir / "feature_columns.json")
    model_path = args.model or PROJECT_ROOT / config["model_file"]
    if sha256_file(model_path) != config["model_sha256"]:
        raise ValueError("模型文件校验和不一致，拒绝预测")

    bundle, model = load_model_bundle(model_path)
    if list(bundle["feature_columns"]) != feature_columns:
        raise ValueError("模型内特征顺序与冻结配置不一致")
    if float(bundle["best_f1_threshold"]) != float(
        config["recommended_threshold"]
    ):
        raise ValueError("模型内阈值与冻结配置不一致")

    frame = read_table(args.input)
    report = validate_frame(frame, feature_columns)
    assert_valid(report)
    expected_columns = KEY_COLUMNS + feature_columns
    if frame.columns.tolist() != expected_columns:
        raise ValueError("推理文件字段名称或顺序与训练阶段不一致")

    matrix = frame[feature_columns].to_numpy(dtype=np.float32, copy=True)
    probabilities = model.predict_proba(matrix)[:, 1]
    if not np.isfinite(probabilities).all():
        raise ValueError("模型产生了缺失或无穷预测概率")
    if ((probabilities < 0) | (probabilities > 1)).any():
        raise ValueError("预测概率超出0至1范围")

    threshold = float(config["recommended_threshold"])
    output = frame[KEY_COLUMNS].copy()
    output["purchase_probability"] = probabilities.astype(np.float32)
    output["predicted_purchase"] = (probabilities >= threshold).astype(np.uint8)
    output["model_version"] = config["model_version"]
    output["feature_cutoff_time"] = config["feature_cutoff_time"]
    output["prediction_horizon_days"] = int(config["prediction_horizon_days"])
    output["decision_threshold"] = threshold
    if len(output) != len(frame) or output.duplicated(KEY_COLUMNS).any():
        raise ValueError("预测输出行数或主键检查失败")
    write_table(output, args.output)

    summary = {
        "input_rows": int(len(frame)),
        "output_rows": int(len(output)),
        "predicted_positive_rows": int(output["predicted_purchase"].sum()),
        "mean_purchase_probability": float(output["purchase_probability"].mean()),
        "minimum_purchase_probability": float(output["purchase_probability"].min()),
        "maximum_purchase_probability": float(output["purchase_probability"].max()),
        "model_version": config["model_version"],
        "decision_threshold": threshold,
        "test_set_used": False,
    }
    summary_path = args.output.with_suffix(args.output.suffix + ".summary.json")
    summary_path.write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
