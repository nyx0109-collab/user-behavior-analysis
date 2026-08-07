#!/usr/bin/env python3
"""Tree count pruning evaluation.

Evaluates the effect of using fewer trees for prediction by leveraging
XGBoost's iteration_range parameter. No retraining required.

Tests: 25%, 50%, 75%, 90%, 100% of trees.

Records for each candidate:
- trees used
- validation PR-AUC
- validation ROC-AUC
- best F1
- fixed-threshold F1
- inference time
- relative speedup

Usage:
    python3 scripts/pruning/evaluate_tree_pruning.py \
        --validation-features data/processed/step5_7d/splits/validation_model_ready.parquet \
        --validation-labels data/processed/step5_7d/splits/validation_labels.parquet \
        --output reports/pruning/tree_pruning_results.csv
"""

from __future__ import annotations

import argparse
import sys
import time
from pathlib import Path

import numpy as np
import pandas as pd
from sklearn.metrics import average_precision_score, roc_auc_score, f1_score

PROJECT_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT_ROOT))

from src.inference_common import load_json, load_model_bundle  # noqa: E402


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="树数量剪枝评估：测试不同树数量对验证集性能的影响",
    )
    parser.add_argument(
        "--validation-features",
        type=Path,
        required=True,
        help="验证集特征文件路径（model_ready格式）",
    )
    parser.add_argument(
        "--validation-labels",
        type=Path,
        required=True,
        help="验证集标签文件路径",
    )
    parser.add_argument(
        "--label-column",
        default="purchase_next_7d_label",
        help="标签列名",
    )
    parser.add_argument(
        "--model",
        type=Path,
        default=None,
        help="模型文件路径（默认使用配置中的模型）",
    )
    parser.add_argument(
        "--config-dir",
        type=Path,
        default=PROJECT_ROOT / "config",
        help="配置文件目录",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=PROJECT_ROOT / "reports" / "pruning" / "tree_pruning_results.csv",
        help="输出结果CSV路径",
    )
    parser.add_argument(
        "--tree-ratios",
        type=float,
        nargs="+",
        default=[0.25, 0.50, 0.75, 0.90, 1.00],
        help="测试的树数量比例，默认：0.25 0.5 0.75 0.9 1.0",
    )
    parser.add_argument(
        "--repeat",
        type=int,
        default=3,
        help="推理时间测量重复次数",
    )
    return parser.parse_args()


def evaluate_trees(
    model: object,
    X: np.ndarray,
    y: np.ndarray,
    tree_count: int,
    threshold: float,
    repeats: int,
) -> dict[str, float]:
    """Evaluate model performance with a specific number of trees."""
    # Measure inference time
    times = []
    for _ in range(repeats):
        t0 = time.perf_counter()
        probs = model.predict_proba(X, iteration_range=(0, tree_count))[:, 1]
        t1 = time.perf_counter()
        times.append(t1 - t0)
    avg_time = np.mean(times)

    # Calculate metrics
    pr_auc = average_precision_score(y, probs)
    roc_auc = roc_auc_score(y, probs)

    # Best F1 (searching thresholds)
    thresholds = np.linspace(0, 1, 101)
    best_f1 = 0.0
    best_thresh = 0.0
    for thresh in thresholds:
        preds = (probs >= thresh).astype(int)
        f1 = f1_score(y, preds, zero_division=0)
        if f1 > best_f1:
            best_f1 = f1
            best_thresh = thresh

    # Fixed threshold F1
    fixed_preds = (probs >= threshold).astype(int)
    fixed_f1 = f1_score(y, fixed_preds, zero_division=0)

    return {
        "tree_count": tree_count,
        "tree_ratio": tree_count / model.n_estimators if hasattr(model, "n_estimators") else None,
        "validation_pr_auc": pr_auc,
        "validation_roc_auc": roc_auc,
        "best_f1": best_f1,
        "best_threshold": best_thresh,
        "fixed_threshold_f1": fixed_f1,
        "inference_time_seconds": avg_time,
    }


def main() -> None:
    args = parse_args()

    # Load config and model
    config = load_json(args.config_dir / "inference_config.json")
    feature_columns = load_json(args.config_dir / "feature_columns.json")
    model_path = args.model or PROJECT_ROOT / config["model_file"]

    print("=" * 60)
    print("树数量剪枝评估")
    print("=" * 60)
    print(f"模型: {model_path}")
    print(f"验证集特征: {args.validation_features}")
    print(f"验证集标签: {args.validation_labels}")
    print(f"测试比例: {args.tree_ratios}")
    print()

    # Load model
    print("加载模型...")
    bundle, model = load_model_bundle(model_path)
    threshold = float(bundle["best_f1_threshold"])

    # Get total tree count
    if hasattr(model, "n_estimators"):
        total_trees = model.n_estimators
    elif hasattr(model, "best_iteration"):
        total_trees = model.best_iteration + 1
    else:
        total_trees = bundle.get("best_tree_count", 0)

    print(f"总树数量: {total_trees}")
    print(f"基线阈值: {threshold}")
    print()

    # Load validation data
    print("加载验证集...")
    val_features = pd.read_parquet(args.validation_features)
    val_labels = pd.read_parquet(args.validation_labels)

    # Merge features and labels
    val_df = val_features.merge(
        val_labels[["user_id", "item_id", args.label_column]],
        on=["user_id", "item_id"],
        how="inner",
    )
    print(f"验证集大小: {len(val_df):,} 行")
    print(f"正例数量: {val_df[args.label_column].sum():,}")
    print()

    X_val = val_df[feature_columns].to_numpy(dtype=np.float32)
    y_val = val_df[args.label_column].to_numpy()

    # Evaluate each tree count
    results = []
    baseline_time = None

    for ratio in args.tree_ratios:
        tree_count = max(1, int(total_trees * ratio))
        print(f"评估 {tree_count} 棵树 ({ratio*100:.0f}%)...")

        result = evaluate_trees(
            model=model,
            X=X_val,
            y=y_val,
            tree_count=tree_count,
            threshold=threshold,
            repeats=args.repeat,
        )

        if ratio == 1.0:
            baseline_time = result["inference_time_seconds"]

        if baseline_time and baseline_time > 0:
            result["speedup_ratio"] = baseline_time / result["inference_time_seconds"]
        else:
            result["speedup_ratio"] = 1.0

        results.append(result)

        print(f"  PR-AUC: {result['validation_pr_auc']:.6f}")
        print(f"  ROC-AUC: {result['validation_roc_auc']:.6f}")
        print(f"  Best F1: {result['best_f1']:.4f}")
        print(f"  Fixed F1: {result['fixed_threshold_f1']:.4f}")
        print(f"  推理时间: {result['inference_time_seconds']:.3f}s")
        print(f"  加速比: {result['speedup_ratio']:.2f}x")
        print()

    # Create results DataFrame
    results_df = pd.DataFrame(results)
    results_df["candidate_name"] = results_df["tree_count"].apply(lambda x: f"tree_{x}")
    results_df["feature_count"] = len(feature_columns)
    results_df["model_size_mb"] = model_path.stat().st_size / (1024 * 1024)

    # Calculate relative PR-AUC drop
    baseline_pr_auc = results_df[results_df["tree_ratio"] == 1.0]["validation_pr_auc"].iloc[0]
    results_df["pr_auc_relative_drop_pct"] = (
        (baseline_pr_auc - results_df["validation_pr_auc"]) / baseline_pr_auc * 100
    )

    # Reorder columns
    column_order = [
        "candidate_name",
        "tree_count",
        "tree_ratio",
        "feature_count",
        "model_size_mb",
        "validation_pr_auc",
        "validation_roc_auc",
        "best_f1",
        "best_threshold",
        "fixed_threshold_f1",
        "inference_time_seconds",
        "speedup_ratio",
        "pr_auc_relative_drop_pct",
    ]
    results_df = results_df[column_order]

    # Save results
    args.output.parent.mkdir(parents=True, exist_ok=True)
    results_df.to_csv(args.output, index=False)

    print("=" * 60)
    print("评估完成")
    print("=" * 60)
    print(f"\n结果已保存到: {args.output}")
    print()
    print("汇总表：")
    print(results_df.to_string(index=False))


if __name__ == "__main__":
    main()
