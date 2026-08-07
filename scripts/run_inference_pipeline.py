#!/usr/bin/env python3
"""Unified end-to-end inference pipeline for Step 8 purchase prediction.

Reads input data, builds/validates features, runs the frozen XGBoost model,
and writes predictions — all in a single command.

Usage:
    python3 scripts/run_inference_pipeline.py \\
        --input 输入文件.parquet \\
        --input-stage raw_features \\
        --output outputs/predictions.parquet
"""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

import numpy as np
import pandas as pd

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT))

from src.inference_common import (  # noqa: E402
    KEY_COLUMNS,
    apply_preprocessing,
    assert_model_config_consistent,
    assert_valid,
    check_model_config_consistency,
    iter_table_batches,
    load_json,
    load_model_bundle,
    read_table,
    validate_frame,
    write_table,
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="统一推理入口：读取输入 → 构建特征 → 校验 → 预测 → 保存结果",
    )
    parser.add_argument(
        "--input",
        type=Path,
        required=True,
        help="输入文件路径（.csv 或 .parquet）",
    )
    parser.add_argument(
        "--output",
        type=Path,
        required=True,
        help="输出预测文件路径（.csv 或 .parquet）",
    )
    parser.add_argument(
        "--input-stage",
        choices=["raw_features", "model_ready"],
        default="raw_features",
        help="输入数据阶段：raw_features=原始特征（需预处理），model_ready=已处理好的120个特征",
    )
    parser.add_argument(
        "--batch-size",
        type=int,
        default=0,
        help="批量处理行数（0=一次性全部读入，适合小文件；大文件建议设为100000）",
    )
    parser.add_argument(
        "--event-time-column",
        default=None,
        help="可选：事件时间列名，用于检查是否晚于特征截止时间",
    )
    parser.add_argument(
        "--config-dir",
        type=Path,
        default=PROJECT_ROOT / "config",
        help="配置文件目录",
    )
    parser.add_argument(
        "--model",
        type=Path,
        default=None,
        help="模型文件路径（默认使用配置中的模型）",
    )
    parser.add_argument(
        "--skip-consistency-check",
        action="store_true",
        help="跳过模型与配置一致性检查（不推荐）",
    )
    return parser.parse_args()


def run_pipeline_full(
    input_path: Path,
    output_path: Path,
    input_stage: str,
    config_dir: Path,
    model_path: Path,
    event_time_column: str | None,
    consistency_check: bool,
) -> dict[str, Any]:
    """Run the full inference pipeline on the entire dataset at once."""
    start_time = time.perf_counter()

    # 1. Load configs and model
    config = load_json(config_dir / "inference_config.json")
    feature_columns = load_json(config_dir / "feature_columns.json")
    preprocessing = load_json(config_dir / "feature_preprocessing.json")
    bundle, model = load_model_bundle(model_path)

    # 2. Consistency check
    if consistency_check:
        report = check_model_config_consistency(
            config, feature_columns, preprocessing, bundle, model, model_path
        )
        assert_model_config_consistent(report)

    threshold = float(config["recommended_threshold"])
    feature_cutoff_time = config["feature_cutoff_time"]

    # 3. Read input
    load_start = time.perf_counter()
    frame = read_table(input_path)
    load_time = time.perf_counter() - load_start

    # 4. Validate raw input
    validate_start = time.perf_counter()
    validation_report = validate_frame(
        frame,
        feature_columns,
        event_time_column=event_time_column,
        feature_cutoff_time=feature_cutoff_time,
    )
    assert_valid(validation_report)
    validate_time = time.perf_counter() - validate_start

    # 5. Build / align features
    build_start = time.perf_counter()
    features = apply_preprocessing(frame, feature_columns, preprocessing, input_stage)
    # Final validation after preprocessing
    final_report = validate_frame(features, feature_columns)
    assert_valid(final_report)
    if features.columns.tolist() != KEY_COLUMNS + feature_columns:
        raise ValueError("推理特征名称或顺序与训练阶段不一致")
    build_time = time.perf_counter() - build_start

    # 6. Predict
    predict_start = time.perf_counter()
    matrix = features[feature_columns].to_numpy(dtype=np.float32, copy=True)
    probabilities = model.predict_proba(matrix)[:, 1]
    if not np.isfinite(probabilities).all():
        raise ValueError("模型产生了缺失或无穷预测概率")
    if ((probabilities < 0) | (probabilities > 1)).any():
        raise ValueError("预测概率超出0至1范围")
    predict_time = time.perf_counter() - predict_start

    # 7. Build output
    output = frame[KEY_COLUMNS].copy()
    output["purchase_probability"] = probabilities.astype(np.float32)
    output["predicted_purchase"] = (probabilities >= threshold).astype(np.uint8)
    output["decision_threshold"] = threshold
    output["model_version"] = config["model_version"]
    output["prediction_horizon_days"] = int(config["prediction_horizon_days"])
    output["feature_cutoff_time"] = feature_cutoff_time

    if len(output) != len(frame) or output.duplicated(KEY_COLUMNS).any():
        raise ValueError("预测输出行数或主键检查失败")

    # 8. Write output
    write_start = time.perf_counter()
    write_table(output, output_path)
    write_time = time.perf_counter() - write_start

    # 9. Build summary
    total_time = time.perf_counter() - start_time
    summary = {
        "input_rows": int(len(frame)),
        "output_rows": int(len(output)),
        "predicted_positive_rows": int(output["predicted_purchase"].sum()),
        "mean_purchase_probability": float(output["purchase_probability"].mean()),
        "minimum_purchase_probability": float(output["purchase_probability"].min()),
        "maximum_purchase_probability": float(output["purchase_probability"].max()),
        "model_version": config["model_version"],
        "decision_threshold": threshold,
        "prediction_horizon_days": int(config["prediction_horizon_days"]),
        "feature_cutoff_time": feature_cutoff_time,
        "input_stage": input_stage,
        "input_format": input_path.suffix.lower().lstrip("."),
        "output_format": output_path.suffix.lower().lstrip("."),
        "batch_mode": False,
        "timing": {
            "total_seconds": round(total_time, 3),
            "load_seconds": round(load_time, 3),
            "validate_seconds": round(validate_time, 3),
            "feature_build_seconds": round(build_time, 3),
            "predict_seconds": round(predict_time, 3),
            "write_seconds": round(write_time, 3),
            "rows_per_second": round(len(output) / total_time, 1) if total_time > 0 else 0,
        },
        "test_set_used": False,
    }

    summary_path = output_path.with_suffix(output_path.suffix + ".summary.json")
    summary_path.write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    return summary


def run_pipeline_batched(
    input_path: Path,
    output_path: Path,
    input_stage: str,
    config_dir: Path,
    model_path: Path,
    event_time_column: str | None,
    batch_size: int,
    consistency_check: bool,
) -> dict[str, Any]:
    """Run the inference pipeline in batches for large files."""
    start_time = time.perf_counter()

    # 1. Load configs and model
    config = load_json(config_dir / "inference_config.json")
    feature_columns = load_json(config_dir / "feature_columns.json")
    preprocessing = load_json(config_dir / "feature_preprocessing.json")
    bundle, model = load_model_bundle(model_path)

    # 2. Consistency check
    if consistency_check:
        report = check_model_config_consistency(
            config, feature_columns, preprocessing, bundle, model, model_path
        )
        assert_model_config_consistent(report)

    threshold = float(config["recommended_threshold"])
    feature_cutoff_time = config["feature_cutoff_time"]

    # 3. Process batches
    output_path.parent.mkdir(parents=True, exist_ok=True)
    total_rows = 0
    total_positive = 0
    prob_sum = 0.0
    prob_min = float("inf")
    prob_max = float("-inf")
    batch_times: list[float] = []
    first_batch = True

    print(f"开始批量推理，批次大小={batch_size:,}，输入文件={input_path}")

    for batch_idx, batch in enumerate(iter_table_batches(input_path, batch_size)):
        batch_start = time.perf_counter()
        batch_rows = len(batch)

        # Validate
        validation_report = validate_frame(
            batch,
            feature_columns,
            event_time_column=event_time_column,
            feature_cutoff_time=feature_cutoff_time,
        )
        assert_valid(validation_report)

        # Build features
        features = apply_preprocessing(batch, feature_columns, preprocessing, input_stage)
        final_report = validate_frame(features, feature_columns)
        assert_valid(final_report)

        # Predict
        matrix = features[feature_columns].to_numpy(dtype=np.float32, copy=True)
        probabilities = model.predict_proba(matrix)[:, 1]
        if not np.isfinite(probabilities).all():
            raise ValueError("模型产生了缺失或无穷预测概率")
        if ((probabilities < 0) | (probabilities > 1)).any():
            raise ValueError("预测概率超出0至1范围")

        # Build output batch
        output_batch = batch[KEY_COLUMNS].copy()
        output_batch["purchase_probability"] = probabilities.astype(np.float32)
        output_batch["predicted_purchase"] = (probabilities >= threshold).astype(np.uint8)
        output_batch["decision_threshold"] = threshold
        output_batch["model_version"] = config["model_version"]
        output_batch["prediction_horizon_days"] = int(config["prediction_horizon_days"])
        output_batch["feature_cutoff_time"] = feature_cutoff_time

        # Write (append mode for CSV, first batch writes header)
        suffix = output_path.suffix.lower()
        if suffix == ".csv":
            output_batch.to_csv(
                output_path,
                mode="w" if first_batch else "a",
                header=first_batch,
                index=False,
            )
        elif suffix == ".parquet":
            # For parquet, we collect all batches and write at the end
            # (streaming parquet write is complex; for very large files
            #  users should use CSV batch mode or pyarrow dataset)
            if first_batch:
                all_output = [output_batch]
            else:
                all_output.append(output_batch)

        # Accumulate stats
        total_rows += batch_rows
        total_positive += int((probabilities >= threshold).sum())
        prob_sum += float(probabilities.sum())
        prob_min = min(prob_min, float(probabilities.min()))
        prob_max = max(prob_max, float(probabilities.max()))

        batch_elapsed = time.perf_counter() - batch_start
        batch_times.append(batch_elapsed)
        elapsed = time.perf_counter() - start_time
        rate = total_rows / elapsed if elapsed > 0 else 0

        print(
            f"  批次 {batch_idx + 1}: {batch_rows:,} 行, "
            f"累计 {total_rows:,} 行, "
            f"本批耗时 {batch_elapsed:.2f}s, "
            f"总耗时 {elapsed:.2f}s, "
            f"速度 {rate:,.0f} 行/秒",
            flush=True,
        )
        first_batch = False

    # For parquet, write all at once
    if output_path.suffix.lower() == ".parquet":
        final_output = pd.concat(all_output, ignore_index=True)
        write_table(final_output, output_path)

    total_time = time.perf_counter() - start_time

    summary = {
        "input_rows": total_rows,
        "output_rows": total_rows,
        "predicted_positive_rows": total_positive,
        "mean_purchase_probability": round(prob_sum / total_rows, 6) if total_rows > 0 else 0,
        "minimum_purchase_probability": round(prob_min, 6) if total_rows > 0 else 0,
        "maximum_purchase_probability": round(prob_max, 6) if total_rows > 0 else 0,
        "model_version": config["model_version"],
        "decision_threshold": threshold,
        "prediction_horizon_days": int(config["prediction_horizon_days"]),
        "feature_cutoff_time": feature_cutoff_time,
        "input_stage": input_stage,
        "input_format": input_path.suffix.lower().lstrip("."),
        "output_format": output_path.suffix.lower().lstrip("."),
        "batch_mode": True,
        "batch_size": batch_size,
        "batch_count": len(batch_times),
        "timing": {
            "total_seconds": round(total_time, 3),
            "avg_batch_seconds": round(sum(batch_times) / len(batch_times), 3) if batch_times else 0,
            "rows_per_second": round(total_rows / total_time, 1) if total_time > 0 else 0,
        },
        "test_set_used": False,
    }

    summary_path = output_path.with_suffix(output_path.suffix + ".summary.json")
    summary_path.write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    return summary


def main() -> None:
    args = parse_args()

    if not args.input.exists():
        raise FileNotFoundError(f"找不到输入文件：{args.input}")

    config = load_json(args.config_dir / "inference_config.json")
    model_path = args.model or PROJECT_ROOT / config["model_file"]

    print(f"推理管道启动")
    print(f"  输入文件: {args.input}")
    print(f"  输出文件: {args.output}")
    print(f"  输入阶段: {args.input_stage}")
    print(f"  模型: {model_path}")
    print(f"  批量大小: {args.batch_size if args.batch_size > 0 else '一次性加载'}")
    print()

    if args.batch_size > 0:
        summary = run_pipeline_batched(
            input_path=args.input,
            output_path=args.output,
            input_stage=args.input_stage,
            config_dir=args.config_dir,
            model_path=model_path,
            event_time_column=args.event_time_column,
            batch_size=args.batch_size,
            consistency_check=not args.skip_consistency_check,
        )
    else:
        summary = run_pipeline_full(
            input_path=args.input,
            output_path=args.output,
            input_stage=args.input_stage,
            config_dir=args.config_dir,
            model_path=model_path,
            event_time_column=args.event_time_column,
            consistency_check=not args.skip_consistency_check,
        )

    print()
    print("推理完成！")
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
