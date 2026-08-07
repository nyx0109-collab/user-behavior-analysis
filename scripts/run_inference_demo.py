#!/usr/bin/env python3
"""Run a self-contained end-to-end inference demonstration."""

from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

import pandas as pd


PROJECT_ROOT = Path(__file__).resolve().parents[1]


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="用仓库内示例数据运行特征转换和正式模型预测"
    )
    parser.add_argument(
        "--input",
        type=Path,
        default=PROJECT_ROOT / "examples" / "sample_raw_features.csv",
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=PROJECT_ROOT / "outputs" / "inference_demo",
    )
    return parser.parse_args()


def run(command: list[str]) -> None:
    print("运行：" + " ".join(command))
    subprocess.run(command, cwd=PROJECT_ROOT, check=True)


def main() -> None:
    args = parse_args()
    input_path = args.input.resolve()
    output_dir = args.output_dir.resolve()
    if not input_path.exists():
        raise FileNotFoundError(f"找不到演示输入：{input_path}")

    output_dir.mkdir(parents=True, exist_ok=True)
    model_ready = output_dir / "model_ready_features.csv"
    predictions = output_dir / "purchase_predictions.csv"

    run(
        [
            sys.executable,
            "scripts/build_inference_features.py",
            "--input",
            str(input_path),
            "--input-kind",
            "raw_features",
            "--output",
            str(model_ready),
        ]
    )
    run(
        [
            sys.executable,
            "scripts/predict_purchase.py",
            "--input",
            str(model_ready),
            "--output",
            str(predictions),
        ]
    )

    result = pd.read_csv(predictions)
    print("\n演示成功，预测结果：")
    print(result.to_string(index=False))
    print(f"\n结果文件：{predictions}")


if __name__ == "__main__":
    main()
