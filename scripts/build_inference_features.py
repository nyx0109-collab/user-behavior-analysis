#!/usr/bin/env python3
"""Align and transform an existing user-item feature table for inference."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT))

from src.inference_common import (  # noqa: E402
    KEY_COLUMNS,
    assert_valid,
    load_json,
    read_table,
    validate_frame,
    write_table,
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument(
        "--input-kind",
        choices=["raw_features", "model_ready"],
        required=True,
    )
    parser.add_argument("--event-time-column")
    parser.add_argument("--config-dir", type=Path, default=PROJECT_ROOT / "config")
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    feature_columns = load_json(args.config_dir / "feature_columns.json")
    config = load_json(args.config_dir / "inference_config.json")
    parameters = load_json(args.config_dir / "feature_preprocessing.json")
    frame = read_table(args.input)
    report = validate_frame(
        frame,
        feature_columns,
        event_time_column=args.event_time_column,
        feature_cutoff_time=config["feature_cutoff_time"],
    )
    assert_valid(report)

    result = frame[KEY_COLUMNS + feature_columns].copy()
    if args.input_kind == "raw_features":
        for item in parameters:
            column = item["column_name"]
            method = item["transformation_method"]
            if method == "保持0/1":
                invalid = ~result[column].isin([0, 1])
                if invalid.any():
                    raise ValueError(f"二元特征 {column} 包含0/1以外的值")
                result[column] = result[column].astype(np.float32)
            else:
                standard_deviation = item["training_standard_deviation"]
                if not np.isfinite(standard_deviation) or standard_deviation <= 0:
                    raise ValueError(f"特征 {column} 的训练标准差无效")
                result[column] = (
                    (result[column].astype(np.float64) - item["training_mean"])
                    / standard_deviation
                ).astype(np.float32)
    else:
        result[feature_columns] = result[feature_columns].astype(np.float32)

    final_report = validate_frame(result, feature_columns)
    assert_valid(final_report)
    if result.columns.tolist() != KEY_COLUMNS + feature_columns:
        raise ValueError("推理特征名称或顺序与训练阶段不一致")
    write_table(result, args.output)
    print(f"推理特征构建完成：{len(result):,} 行，120个特征")
    print(f"输出文件：{args.output}")


if __name__ == "__main__":
    main()
