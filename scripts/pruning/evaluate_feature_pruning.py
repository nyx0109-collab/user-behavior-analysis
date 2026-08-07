#!/usr/bin/env python3
"""Feature pruning evaluation.

Evaluates the effect of using fewer features by retraining XGBoost models
with the top N most important features.

Feature importance is computed on the TRAINING set only (no test set leakage).

Tests: Top 30, Top 50, Top 80, Top 100, all 120 features.

Each candidate model gets its own config file in config/pruning/.

Usage:
    python3 scripts/pruning/evaluate_feature_pruning.py \
        --train-features data/processed/step5_7d/splits/train_model_ready.parquet \
        --train-labels data/processed/step5_7d/splits/train_labels.parquet \
        --val-features data/processed/step5_7d/splits/validation_model_ready.parquet \
        --val-labels data/processed/step5_7d/splits/validation_labels.parquet \
        --output-dir models/pruning_candidates \
        --config-dir config/pruning \
        --report reports/pruning/feature_pruning_results.csv
"""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

import joblib
import numpy as np
import pandas as pd
from sklearn.metrics import average_precision_score, roc_auc_score, f1_score
from xgboost import XGBClassifier

PROJECT_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT_ROOT))

from src.inference_common import load_json  # noqa: E402


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="特征剪枝：基于训练集特征重要性选择Top N特征重新训练",
    )
    parser.add_argument(
        "--train-features",
        type=Path,
        required=True,
        help="训练集特征文件路径（model_ready格式）",
    )
    parser.add_argument(
        "--train-labels",
        type=Path,
        required=True,
        help="训练集标签文件路径",
    )
    parser.add_argument(
        "--val-features",
        type=Path,
        required=True,
        help="验证集特征文件路径（model_ready格式）",
    )
    parser.add_argument(
        "--val-labels",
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
        "--config-dir",
        type=Path,
        default=PROJECT_ROOT / "config",
        help="原始配置文件目录",
    )
    parser.add_argument(
        "--pruning-config-dir",
        type=Path,
        default=PROJECT_ROOT / "config" / "pruning",
        help="剪枝配置输出目录",
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=PROJECT_ROOT / "models" / "pruning_candidates",
        help="候选模型输出目录",
    )
    parser.add_argument(
        "--report",
        type=Path,
        default=PROJECT_ROOT / "reports" / "pruning" / "feature_pruning_results.csv",
        help="结果报告CSV路径",
    )
    parser.add_argument(
        "--feature-counts",
        type=int,
        nargs="+",
        default=[30, 50, 80, 100, 120],
        help="测试的特征数量，默认：30 50 80 100 120",
    )
    parser.add_argument(
        "--importance-type",
        choices=["weight", "gain", "cover", "total_gain", "total_cover"],
        default="gain",
        help="特征重要性类型",
    )
    parser.add_argument(
        "--n-estimators",
        type=int,
        default=500,
        help="最大树数量（使用early stopping）",
    )
    parser.add_argument(
        "--early-stopping-rounds",
        type=int,
        default=50,
        help="early stopping轮数",
    )
    parser.add_argument(
        "--random-seed",
        type=int,
        default=42,
        help="随机种子",
    )
    return parser.parse_args()


def compute_feature_importance(
    model: XGBClassifier,
    feature_columns: list[str],
    importance_type: str,
) -> pd.DataFrame:
    """Compute feature importance and return sorted DataFrame."""
    booster = model.get_booster()
    importance = booster.get_score(importance_type=importance_type)

    # Create DataFrame
    df = pd.DataFrame({
        "feature_name": list(importance.keys()),
        "importance": list(importance.values()),
    })
    df = df.sort_values("importance", ascending=False).reset_index(drop=True)
    df["rank"] = df.index + 1
    df["importance_pct"] = df["importance"] / df["importance"].sum() * 100
    df["cumulative_pct"] = df["importance_pct"].cumsum()

    return df


def train_with_features(
    X_train: np.ndarray,
    y_train: np.ndarray,
    X_val: np.ndarray,
    y_val: np.ndarray,
    feature_indices: list[int],
    feature_names: list[str],
    n_estimators: int,
    early_stopping_rounds: int,
    random_seed: int,
) -> dict:
    """Train XGBoost with a subset of features and evaluate."""
    X_train_sub = X_train[:, feature_indices]
    X_val_sub = X_val[:, feature_indices]

    start_time = time.perf_counter()

    model = XGBClassifier(
        n_estimators=n_estimators,
        max_depth=6,  # default baseline depth
        learning_rate=0.1,
        objective="binary:logistic",
        eval_metric="aucpr",
        early_stopping_rounds=early_stopping_rounds,
        random_state=random_seed,
        tree_method="hist",
        n_jobs=-1,
    )

    model.fit(
        X_train_sub,
        y_train,
        eval_set=[(X_val_sub, y_val)],
        verbose=False,
    )

    train_time = time.perf_counter() - start_time

    best_iteration = model.best_iteration
    best_tree_count = best_iteration + 1

    # Predict
    pred_start = time.perf_counter()
    val_probs = model.predict_proba(X_val_sub)[:, 1]
    pred_time = time.perf_counter() - pred_start

    # Metrics
    pr_auc = average_precision_score(y_val, val_probs)
    roc_auc = roc_auc_score(y_val, val_probs)

    # Best F1
    thresholds = np.linspace(0, 1, 101)
    best_f1 = 0.0
    best_thresh = 0.0
    for thresh in thresholds:
        preds = (val_probs >= thresh).astype(int)
        f1 = f1_score(y_val, preds, zero_division=0)
        if f1 > best_f1:
            best_f1 = f1
            best_thresh = thresh

    # Count nodes
    dump = model.get_booster().get_dump()
    total_nodes = sum(1 for tree in dump for line in tree.strip().split("\n") if "leaf" not in line)
    leaf_nodes = sum(1 for tree in dump for line in tree.strip().split("\n") if "leaf" in line)

    model_size_bytes = len(joblib.dumps(model))

    return {
        "model": model,
        "feature_names": feature_names,
        "feature_count": len(feature_names),
        "best_iteration": best_iteration,
        "tree_count": best_tree_count,
        "total_nodes": total_nodes,
        "leaf_nodes": leaf_nodes,
        "model_size_bytes": model_size_bytes,
        "train_time_seconds": train_time,
        "inference_time_seconds": pred_time,
        "validation_pr_auc": pr_auc,
        "validation_roc_auc": roc_auc,
        "best_f1": best_f1,
        "best_threshold": best_thresh,
    }


def main() -> None:
    args = parse_args()

    config = load_json(args.config_dir / "inference_config.json")
    all_feature_columns = load_json(args.config_dir / "feature_columns.json")

    print("=" * 60)
    print("特征剪枝评估")
    print("=" * 60)
    print(f"总特征数量: {len(all_feature_columns)}")
    print(f"测试特征数: {args.feature_counts}")
    print(f"重要性类型: {args.importance_type}")
    print()

    # Load data
    print("加载训练集...")
    train_features = pd.read_parquet(args.train_features)
    train_labels = pd.read_parquet(args.train_labels)
    train_df = train_features.merge(
        train_labels[["user_id", "item_id", args.label_column]],
        on=["user_id", "item_id"],
        how="inner",
    )
    X_train = train_df[all_feature_columns].to_numpy(dtype=np.float32)
    y_train = train_df[args.label_column].to_numpy()
    print(f"训练集: {len(train_df):,} 行, 正例: {y_train.sum():,}")

    print("加载验证集...")
    val_features = pd.read_parquet(args.val_features)
    val_labels = pd.read_parquet(args.val_labels)
    val_df = val_features.merge(
        val_labels[["user_id", "item_id", args.label_column]],
        on=["user_id", "item_id"],
        how="inner",
    )
    X_val = val_df[all_feature_columns].to_numpy(dtype=np.float32)
    y_val = val_df[args.label_column].to_numpy()
    print(f"验证集: {len(val_df):,} 行, 正例: {y_val.sum():,}")
    print()

    # Step 1: Train baseline model with all features to get importance
    print("训练基线模型（全部特征）以计算特征重要性...")
    baseline_result = train_with_features(
        X_train=X_train,
        y_train=y_train,
        X_val=X_val,
        y_val=y_val,
        feature_indices=list(range(len(all_feature_columns))),
        feature_names=all_feature_columns,
        n_estimators=args.n_estimators,
        early_stopping_rounds=args.early_stopping_rounds,
        random_seed=args.random_seed,
    )
    print(f"  基线 PR-AUC: {baseline_result['validation_pr_auc']:.6f}")
    print(f"  基线树数量: {baseline_result['tree_count']}")
    print()

    # Compute and save feature importance
    print("计算特征重要性...")
    importance_df = compute_feature_importance(
        baseline_result["model"],
        all_feature_columns,
        args.importance_type,
    )

    importance_path = PROJECT_ROOT / "reports" / "pruning" / "training_feature_importance.csv"
    importance_path.parent.mkdir(parents=True, exist_ok=True)
    importance_df.to_csv(importance_path, index=False)
    print(f"特征重要性已保存到: {importance_path}")
    print()

    # Show top 10
    print("Top 10 重要特征：")
    print(importance_df.head(10)[["rank", "feature_name", "importance", "importance_pct", "cumulative_pct"]].to_string(index=False))
    print()

    # Step 2: Train models with different feature counts
    args.output_dir.mkdir(parents=True, exist_ok=True)
    args.pruning_config_dir.mkdir(parents=True, exist_ok=True)

    results = []
    baseline_time = None

    for n_features in sorted(args.feature_counts, reverse=True):
        if n_features > len(all_feature_columns):
            continue

        # Get top N features
        top_features = importance_df.head(n_features)["feature_name"].tolist()
        feature_indices = [all_feature_columns.index(f) for f in top_features]

        candidate_name = f"feature_top{n_features}"
        print(f"训练 {candidate_name} ({n_features} 个特征)...")

        result = train_with_features(
            X_train=X_train,
            y_train=y_train,
            X_val=X_val,
            y_val=y_val,
            feature_indices=feature_indices,
            feature_names=top_features,
            n_estimators=args.n_estimators,
            early_stopping_rounds=args.early_stopping_rounds,
            random_seed=args.random_seed,
        )

        if n_features == len(all_feature_columns):
            baseline_time = result["inference_time_seconds"]

        if baseline_time and baseline_time > 0:
            result["speedup_ratio"] = baseline_time / result["inference_time_seconds"]
        else:
            result["speedup_ratio"] = 1.0

        # Save model
        model_path = args.output_dir / f"{candidate_name}.joblib"
        bundle = {
            "model": result["model"],
            "feature_columns": top_features,
            "best_f1_threshold": result["best_threshold"],
            "prediction_horizon_days": config["prediction_horizon_days"],
            "feature_cutoff_time": config["feature_cutoff_time"],
            "best_iteration": result["best_iteration"],
            "best_tree_count": result["tree_count"],
            "training_strategy": f"特征剪枝: Top {n_features}",
            "random_seed": args.random_seed,
            "pruning_type": "feature",
            "feature_count": n_features,
        }
        joblib.dump(bundle, model_path)

        # Save feature config
        config_path = args.pruning_config_dir / f"feature_columns_top{n_features}.json"
        with open(config_path, "w", encoding="utf-8") as f:
            json.dump(top_features, f, indent=2, ensure_ascii=False)

        # Record results
        row = {
            "candidate_name": candidate_name,
            "feature_count": n_features,
            "tree_count": result["tree_count"],
            "total_nodes": result["total_nodes"],
            "leaf_nodes": result["leaf_nodes"],
            "model_size_mb": result["model_size_bytes"] / (1024 * 1024),
            "train_time_seconds": round(result["train_time_seconds"], 2),
            "inference_time_seconds": round(result["inference_time_seconds"], 4),
            "speedup_ratio": round(result["speedup_ratio"], 2),
            "validation_pr_auc": round(result["validation_pr_auc"], 6),
            "validation_roc_auc": round(result["validation_roc_auc"], 6),
            "validation_f1": round(result["best_f1"], 4),
            "best_threshold": round(result["best_threshold"], 6),
            "model_path": str(model_path),
            "config_path": str(config_path),
        }
        results.append(row)

        print(f"  树数量: {result['tree_count']}")
        print(f"  节点数: {result['total_nodes']}")
        print(f"  PR-AUC: {result['validation_pr_auc']:.6f}")
        print(f"  ROC-AUC: {result['validation_roc_auc']:.6f}")
        print(f"  Best F1: {result['best_f1']:.4f}")
        print(f"  模型大小: {result['model_size_bytes'] / (1024*1024):.2f} MB")
        print()

    # Save results
    results_df = pd.DataFrame(results)
    args.report.parent.mkdir(parents=True, exist_ok=True)
    results_df.to_csv(args.report, index=False)

    # Calculate relative PR-AUC drop
    baseline_pr_auc = results_df[results_df["feature_count"] == len(all_feature_columns)]["validation_pr_auc"].iloc[0]
    results_df["pr_auc_relative_drop_pct"] = (
        (baseline_pr_auc - results_df["validation_pr_auc"]) / baseline_pr_auc * 100
    ).round(2)

    print("=" * 60)
    print("特征剪枝评估完成")
    print("=" * 60)
    print(f"结果已保存到: {args.report}")
    print()
    print("汇总表：")
    print(results_df[["candidate_name", "feature_count", "tree_count", "validation_pr_auc", "pr_auc_relative_drop_pct", "model_size_mb", "speedup_ratio"]].to_string(index=False))


if __name__ == "__main__":
    main()
