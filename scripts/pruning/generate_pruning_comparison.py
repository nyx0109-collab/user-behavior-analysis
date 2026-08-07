#!/usr/bin/env python3
"""Generate pruning comparison report.

Aggregates results from all pruning experiments (tree count, structure,
feature, combined) and generates a unified comparison table.

Output: reports/pruning/pruning_comparison.csv

Fields:
- candidate_name
- feature_count
- tree_count
- node_count
- model_size_mb
- validation_pr_auc
- validation_roc_auc
- validation_f1
- inference_time_100k_seconds
- speedup_ratio
- pr_auc_relative_drop_pct
- accepted

Usage:
    python3 scripts/pruning/generate_pruning_comparison.py \
        --baseline-model models/xgboost_undersampling_7d_v1.joblib \
        --reports-dir reports/pruning \
        --output reports/pruning/pruning_comparison.csv
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import pandas as pd

PROJECT_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT_ROOT))


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="生成剪枝实验对比表",
    )
    parser.add_argument(
        "--baseline-name",
        default="baseline_full",
        help="基线模型名称",
    )
    parser.add_argument(
        "--baseline-pr-auc",
        type=float,
        default=None,
        help="基线PR-AUC（从验证集结果读取）",
    )
    parser.add_argument(
        "--baseline-size-mb",
        type=float,
        default=None,
        help="基线模型大小(MB)",
    )
    parser.add_argument(
        "--baseline-inference-time",
        type=float,
        default=None,
        help="基线推理时间(s)",
    )
    parser.add_argument(
        "--reports-dir",
        type=Path,
        default=PROJECT_ROOT / "reports" / "pruning",
        help="剪枝报告目录",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=PROJECT_ROOT / "reports" / "pruning" / "pruning_comparison.csv",
        help="输出对比表路径",
    )
    parser.add_argument(
        "--max-pr-drop-pct",
        type=float,
        default=1.0,
        help="PR-AUC最大允许相对下降百分比",
    )
    parser.add_argument(
        "--min-size-reduction-pct",
        type=float,
        default=20.0,
        help="模型体积最小减少百分比",
    )
    parser.add_argument(
        "--min-speedup-pct",
        type=float,
        default=15.0,
        help="推理速度最小提升百分比",
    )
    return parser.parse_args()


def load_results(reports_dir: Path) -> pd.DataFrame:
    """Load all pruning result CSVs and combine them."""
    all_results = []

    # Tree pruning results
    tree_file = reports_dir / "tree_pruning_results.csv"
    if tree_file.exists():
        df = pd.read_csv(tree_file)
        df["pruning_type"] = "tree_count"
        all_results.append(df)

    # Structure pruning results
    struct_file = reports_dir / "structure_pruning_results.csv"
    if struct_file.exists():
        df = pd.read_csv(struct_file)
        df["pruning_type"] = "structure"
        all_results.append(df)

    # Feature pruning results
    feature_file = reports_dir / "feature_pruning_results.csv"
    if feature_file.exists():
        df = pd.read_csv(feature_file)
        df["pruning_type"] = "feature"
        all_results.append(df)

    # Combined pruning results
    combined_file = reports_dir / "combined_pruning_results.csv"
    if combined_file.exists():
        df = pd.read_csv(combined_file)
        df["pruning_type"] = "combined"
        all_results.append(df)

    if not all_results:
        return pd.DataFrame()

    combined = pd.concat(all_results, ignore_index=True)
    return combined


def normalize_columns(df: pd.DataFrame) -> pd.DataFrame:
    """Normalize column names for comparison."""
    # Map common column names
    column_mapping = {
        "candidate_name": "candidate_name",
        "feature_count": "feature_count",
        "tree_count": "tree_count",
        "total_nodes": "node_count",
        "model_size_mb": "model_size_mb",
        "validation_pr_auc": "validation_pr_auc",
        "validation_roc_auc": "validation_roc_auc",
        "validation_f1": "validation_f1",
        "best_f1": "validation_f1",
        "inference_time_seconds": "inference_time_seconds",
        "speedup_ratio": "speedup_ratio",
        "pr_auc_relative_drop_pct": "pr_auc_relative_drop_pct",
        "pruning_type": "pruning_type",
    }

    result = pd.DataFrame()
    for src_col, dst_col in column_mapping.items():
        if src_col in df.columns:
            result[dst_col] = df[src_col]

    return result


def main() -> None:
    args = parse_args()

    print("=" * 60)
    print("剪枝实验对比表生成")
    print("=" * 60)
    print()

    # Load all results
    print(f"加载报告目录: {args.reports_dir}")
    raw_results = load_results(args.reports_dir)

    if raw_results.empty:
        print("未找到任何剪枝实验结果")
        print("请先运行各剪枝实验脚本：")
        print("  - evaluate_tree_pruning.py")
        print("  - train_pruned_xgboost.py")
        print("  - evaluate_feature_pruning.py")
        print("  - train_combined_pruned.py")
        return

    print(f"找到 {len(raw_results)} 个候选模型结果")
    print()

    # Normalize columns
    results = normalize_columns(raw_results)

    # Find baseline (full model, 100% trees, all features)
    baseline_mask = (
        (results["pruning_type"] == "tree_count") &
        (results["tree_count"] == results["tree_count"].max())
    )
    if baseline_mask.any():
        baseline = results[baseline_mask].iloc[0]
        baseline_name = args.baseline_name
    else:
        # Use first result as baseline fallback
        baseline = results.iloc[0]
        baseline_name = results.iloc[0]["candidate_name"]

    baseline_pr_auc = args.baseline_pr_auc or baseline["validation_pr_auc"]
    baseline_size = args.baseline_size_mb or baseline["model_size_mb"]
    baseline_time = args.baseline_inference_time or baseline["inference_time_seconds"]

    print(f"基线模型: {baseline_name}")
    print(f"基线 PR-AUC: {baseline_pr_auc:.6f}")
    print(f"基线模型大小: {baseline_size:.2f} MB")
    print(f"基线推理时间: {baseline_time:.4f}s")
    print()

    # Calculate comparison metrics
    results["pr_auc_relative_drop_pct"] = (
        (baseline_pr_auc - results["validation_pr_auc"]) / baseline_pr_auc * 100
    ).round(2)

    results["size_reduction_pct"] = (
        (baseline_size - results["model_size_mb"]) / baseline_size * 100
    ).round(2)

    results["speedup_ratio"] = (baseline_time / results["inference_time_seconds"]).round(2)
    results["speedup_pct"] = ((results["speedup_ratio"] - 1) * 100).round(1)

    # Determine acceptance
    results["accepted"] = (
        (results["pr_auc_relative_drop_pct"] <= args.max_pr_drop_pct) &
        (results["size_reduction_pct"] >= args.min_size_reduction_pct) &
        (results["speedup_pct"] >= args.min_speedup_pct)
    )

    # Add baseline row
    baseline_row = pd.DataFrame([{
        "candidate_name": baseline_name,
        "pruning_type": "baseline",
        "feature_count": baseline.get("feature_count", 120),
        "tree_count": baseline.get("tree_count", 0),
        "node_count": baseline.get("node_count", 0),
        "model_size_mb": baseline_size,
        "validation_pr_auc": baseline_pr_auc,
        "validation_roc_auc": baseline.get("validation_roc_auc", 0),
        "validation_f1": baseline.get("validation_f1", 0),
        "inference_time_seconds": baseline_time,
        "speedup_ratio": 1.0,
        "speedup_pct": 0.0,
        "pr_auc_relative_drop_pct": 0.0,
        "size_reduction_pct": 0.0,
        "accepted": True,
    }])

    # Combine baseline with results
    comparison = pd.concat([baseline_row, results], ignore_index=True)

    # Reorder columns
    column_order = [
        "candidate_name",
        "pruning_type",
        "feature_count",
        "tree_count",
        "node_count",
        "model_size_mb",
        "size_reduction_pct",
        "validation_pr_auc",
        "validation_roc_auc",
        "validation_f1",
        "pr_auc_relative_drop_pct",
        "inference_time_seconds",
        "speedup_ratio",
        "speedup_pct",
        "accepted",
    ]
    # Only include columns that exist
    column_order = [col for col in column_order if col in comparison.columns]
    comparison = comparison[column_order]

    # Sort by acceptance and PR-AUC
    comparison = comparison.sort_values(
        by=["accepted", "validation_pr_auc"],
        ascending=[False, False],
    ).reset_index(drop=True)

    # Save
    args.output.parent.mkdir(parents=True, exist_ok=True)
    comparison.to_csv(args.output, index=False)

    print(f"对比表已保存到: {args.output}")
    print()

    # Print summary
    print("=" * 60)
    print("剪枝实验对比汇总")
    print("=" * 60)
    print()

    # Print table
    pd.set_option("display.max_columns", None)
    pd.set_option("display.width", 120)
    print(comparison.to_string(index=False))
    print()

    # Print accepted candidates
    accepted = comparison[comparison["accepted"] & (comparison["pruning_type"] != "baseline")]
    if len(accepted) > 0:
        print(f"满足剪枝标准的候选模型: {len(accepted)} 个")
        print()
        print("推荐候选（按PR-AUC降序）：")
        for _, row in accepted.head(5).iterrows():
            print(f"  - {row['candidate_name']}")
            print(f"    PR-AUC: {row['validation_pr_auc']:.6f} (下降 {row['pr_auc_relative_drop_pct']:.2f}%)")
            print(f"    模型大小: {row['model_size_mb']:.2f} MB (减少 {row['size_reduction_pct']:.1f}%)")
            print(f"    推理加速: {row['speedup_ratio']:.2f}x ({row['speedup_pct']:.1f}%)")
            print()
    else:
        print("没有候选模型完全满足所有剪枝标准")
        print("建议调整参数或尝试更多组合")

    print()
    print("剪枝标准：")
    print(f"  - PR-AUC相对下降 ≤ {args.max_pr_drop_pct}%")
    print(f"  - 模型体积减少 ≥ {args.min_size_reduction_pct}%")
    print(f"  - 推理速度提升 ≥ {args.min_speedup_pct}%")


if __name__ == "__main__":
    main()
