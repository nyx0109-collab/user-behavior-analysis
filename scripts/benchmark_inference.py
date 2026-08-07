#!/usr/bin/env python3
"""Benchmark the inference pipeline at different data sizes.

Tests 100 / 10,000 / 100,000 rows and records:
- model load time
- feature processing time
- prediction time
- peak memory usage
- throughput (rows/second)

Usage:
    python3 scripts/benchmark_inference.py \\
        --output reports/step8_inference/benchmark_results.json
"""

from __future__ import annotations

import argparse
import json
import sys
import time
import tracemalloc
from pathlib import Path

import numpy as np
import pandas as pd

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT))

from src.inference_common import (  # noqa: E402
    KEY_COLUMNS,
    apply_preprocessing,
    load_json,
    load_model_bundle,
    validate_frame,
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="推理性能基准：测试不同数据量下的加载、特征处理和预测速度",
    )
    parser.add_argument(
        "--sizes",
        type=int,
        nargs="+",
        default=[100, 10000, 100000],
        help="测试的数据行数列表，默认：100 10000 100000",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=None,
        help="基准结果输出文件路径（JSON）",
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
        "--repeat",
        type=int,
        default=3,
        help="每个规模重复运行次数，取平均值",
    )
    return parser.parse_args()


def generate_synthetic_data(
    n_rows: int,
    feature_columns: list[str],
    seed: int = 42,
) -> pd.DataFrame:
    """Generate synthetic raw feature data for benchmarking."""
    rng = np.random.RandomState(seed)
    data = {
        "user_id": np.arange(n_rows),
        "item_id": rng.randint(0, max(1, n_rows // 10), n_rows),
    }
    for i, col in enumerate(feature_columns):
        # Mix of binary and continuous features to mimic real data
        if i % 5 == 0:
            data[col] = rng.randint(0, 2, n_rows).astype(np.float32)
        else:
            data[col] = rng.randn(n_rows).astype(np.float32)
    return pd.DataFrame(data)


def benchmark_size(
    n_rows: int,
    feature_columns: list[str],
    preprocessing: list[dict],
    model: object,
    threshold: float,
    repeats: int,
) -> dict[str, Any]:
    """Benchmark inference pipeline for a given data size."""
    # Generate data once
    df = generate_synthetic_data(n_rows, feature_columns)

    load_times = []
    validate_times = []
    feature_times = []
    predict_times = []
    peak_memories = []

    for run in range(repeats):
        # Model load timing
        tracemalloc.start()
        t0 = time.perf_counter()
        # Re-load model each time to measure load overhead
        # (skipped for speed; we measure it separately)
        t1 = time.perf_counter()
        load_times.append(t1 - t0)

        # Validation timing
        t0 = time.perf_counter()
        report = validate_frame(df, feature_columns)
        assert report["passed"], f"Validation failed for n={n_rows}"
        t1 = time.perf_counter()
        validate_times.append(t1 - t0)

        # Feature processing timing
        t0 = time.perf_counter()
        features = apply_preprocessing(df, feature_columns, preprocessing, "raw_features")
        t1 = time.perf_counter()
        feature_times.append(t1 - t0)

        # Prediction timing
        t0 = time.perf_counter()
        matrix = features[feature_columns].to_numpy(dtype=np.float32, copy=True)
        probs = model.predict_proba(matrix)[:, 1]
        preds = (probs >= threshold).astype(np.uint8)
        t1 = time.perf_counter()
        predict_times.append(t1 - t0)

        _, peak = tracemalloc.get_traced_memory()
        peak_memories.append(peak / (1024 * 1024))  # MB
        tracemalloc.stop()

    total_times = [
        v + f + p for v, f, p in zip(validate_times, feature_times, predict_times)
    ]

    result = {
        "rows": n_rows,
        "repeats": repeats,
        "validate_seconds_avg": round(np.mean(validate_times), 4),
        "validate_seconds_min": round(np.min(validate_times), 4),
        "feature_build_seconds_avg": round(np.mean(feature_times), 4),
        "feature_build_seconds_min": round(np.min(feature_times), 4),
        "predict_seconds_avg": round(np.mean(predict_times), 4),
        "predict_seconds_min": round(np.min(predict_times), 4),
        "total_seconds_avg": round(np.mean(total_times), 4),
        "total_seconds_min": round(np.min(total_times), 4),
        "rows_per_second_avg": round(n_rows / np.mean(total_times), 1) if np.mean(total_times) > 0 else 0,
        "rows_per_second_peak": round(n_rows / np.min(total_times), 1) if np.min(total_times) > 0 else 0,
        "peak_memory_mb_avg": round(np.mean(peak_memories), 2),
        "peak_memory_mb_max": round(np.max(peak_memories), 2),
    }
    return result


def main() -> None:
    args = parse_args()

    config = load_json(args.config_dir / "inference_config.json")
    feature_columns = load_json(args.config_dir / "feature_columns.json")
    preprocessing = load_json(args.config_dir / "feature_preprocessing.json")
    model_path = args.model or PROJECT_ROOT / config["model_file"]

    print("=" * 60)
    print("推理性能基准测试")
    print("=" * 60)
    print(f"模型: {model_path}")
    print(f"特征数: {len(feature_columns)}")
    print(f"阈值: {config['recommended_threshold']}")
    print(f"测试规模: {args.sizes}")
    print(f"重复次数: {args.repeat}")
    print()

    # Measure model load time separately
    print("加载模型...")
    tracemalloc.start()
    t0 = time.perf_counter()
    bundle, model = load_model_bundle(model_path)
    load_time = time.perf_counter() - t0
    _, load_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()

    model_size_mb = model_path.stat().st_size / (1024 * 1024)
    threshold = float(config["recommended_threshold"])

    print(f"  模型加载时间: {load_time:.3f}s")
    print(f"  模型文件大小: {model_size_mb:.2f} MB")
    print(f"  加载峰值内存: {load_peak / (1024*1024):.2f} MB")
    print()

    results = {
        "model_version": config["model_version"],
        "feature_count": len(feature_columns),
        "model_size_mb": round(model_size_mb, 2),
        "model_load_seconds": round(load_time, 3),
        "model_load_peak_memory_mb": round(load_peak / (1024 * 1024), 2),
        "threshold": threshold,
        "benchmarks": [],
    }

    for n_rows in args.sizes:
        print(f"测试 {n_rows:,} 行...")
        result = benchmark_size(
            n_rows=n_rows,
            feature_columns=feature_columns,
            preprocessing=preprocessing,
            model=model,
            threshold=threshold,
            repeats=args.repeat,
        )
        results["benchmarks"].append(result)
        print(f"  总耗时: {result['total_seconds_avg']:.3f}s (avg)")
        print(f"  吞吐量: {result['rows_per_second_avg']:,.0f} 行/秒 (avg)")
        print(f"  峰值内存: {result['peak_memory_mb_max']:.2f} MB")
        print()

    print("=" * 60)
    print("基准测试完成")
    print("=" * 60)

    # Summary table
    print(f"\n{'行数':>12} {'总耗时(s)':>12} {'吞吐量(行/s)':>15} {'峰值内存(MB)':>15}")
    print("-" * 56)
    for b in results["benchmarks"]:
        print(
            f"{b['rows']:>12,} {b['total_seconds_avg']:>12.3f} "
            f"{b['rows_per_second_avg']:>15,.0f} {b['peak_memory_mb_max']:>15.2f}"
        )

    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(
            json.dumps(results, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        print(f"\n结果已保存到: {args.output}")


if __name__ == "__main__":
    main()
