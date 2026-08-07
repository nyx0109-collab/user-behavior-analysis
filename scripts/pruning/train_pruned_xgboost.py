#!/usr/bin/env python3
"""XGBoost structure pruning via retraining with regularization.

Retrains XGBoost models with different regularization parameters to find
smaller, faster models with minimal performance loss.

Parameter grid (small grid search, not Optuna):
- max_depth: 3, 4, 5
- gamma: 0, 0.1, 0.5, 1
- min_child_weight: 1, 5, 10
- reg_alpha: 0, 0.1, 1
- reg_lambda: 1, 5, 10

Uses early stopping to automatically stop adding trees.

IMPORTANT: Uses the same training/validation split and undersampling rules
as the original model. No test set data is used.

Usage:
    python3 scripts/pruning/train_pruned_xgboost.py \
        --train-features data/processed/step5_7d/splits/train_model_ready.parquet \
        --train-labels data/processed/step5_7d/splits/train_labels.parquet \
        --val-features data/processed/step5_7d/splits/validation_model_ready.parquet \
        --val-labels data/processed/step5_7d/splits/validation_labels.parquet \
        --output-dir models/pruning_candidates \
        --report reports/pruning/structure_pruning_results.csv
"""

from __future__ import annotations

import argparse
import itertools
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
        description="结构剪枝：通过正则化重新训练更简单的XGBoost模型",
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
        help="配置文件目录",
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
        default=PROJECT_ROOT / "reports" / "pruning" / "structure_pruning_results.csv",
        help="结果报告CSV路径",
    )
    parser.add_argument(
        "--max-depth",
        type=int,
        nargs="+",
        default=[3, 4, 5],
        help="max_depth候选值",
    )
    parser.add_argument(
        "--gamma",
        type=float,
        nargs="+",
        default=[0, 0.1, 0.5, 1.0],
        help="gamma候选值",
    )
    parser.add_argument(
        "--min-child-weight",
        type=int,
        nargs="+",
        default=[1, 5, 10],
        help="min_child_weight候选值",
    )
    parser.add_argument(
        "--reg-alpha",
        type=float,
        nargs="+",
        default=[0, 0.1, 1.0],
        help="reg_alpha候选值",
    )
    parser.add_argument(
        "--reg-lambda",
        type=float,
        nargs="+",
        default=[1.0, 5.0, 10.0],
        help="reg_lambda候选值",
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
    parser.add_argument(
        "--max-combinations",
        type=int,
        default=0,
        help="最大测试组合数（0=全部）",
    )
    return parser.parse_args()


def count_tree_nodes(model: XGBClassifier) -> tuple[int, int]:
    """Count total nodes and leaf nodes in the model."""
    # Get model dump as text
    dump = model.get_booster().get_dump()
    total_nodes = 0
    leaf_nodes = 0
    for tree in dump:
        lines = tree.strip().split("\n")
        for line in lines:
            if "leaf" in line:
                leaf_nodes += 1
            else:
                total_nodes += 1
    return total_nodes, leaf_nodes


def train_and_evaluate(
    X_train: np.ndarray,
    y_train: np.ndarray,
    X_val: np.ndarray,
    y_val: np.ndarray,
    params: dict,
    n_estimators: int,
    early_stopping_rounds: int,
    random_seed: int,
    feature_columns: list[str],
) -> dict:
    """Train a single XGBoost model and evaluate on validation set."""
    start_time = time.perf_counter()

    model = XGBClassifier(
        n_estimators=n_estimators,
        max_depth=params["max_depth"],
        gamma=params["gamma"],
        min_child_weight=params["min_child_weight"],
        reg_alpha=params["reg_alpha"],
        reg_lambda=params["reg_lambda"],
        learning_rate=0.1,
        objective="binary:logistic",
        eval_metric="aucpr",
        early_stopping_rounds=early_stopping_rounds,
        random_state=random_seed,
        tree_method="hist",
        n_jobs=-1,
    )

    model.fit(
        X_train,
        y_train,
        eval_set=[(X_val, y_val)],
        verbose=False,
    )

    train_time = time.perf_counter() - start_time

    # Get best iteration
    best_iteration = model.best_iteration
    best_tree_count = best_iteration + 1

    # Predict on validation set
    pred_start = time.perf_counter()
    val_probs = model.predict_proba(X_val)[:, 1]
    pred_time = time.perf_counter() - pred_start

    # Calculate metrics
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
    total_nodes, leaf_nodes = count_tree_nodes(model)

    # Model size estimate (in memory)
    model_size_bytes = len(joblib.dumps(model))

    return {
        "params": params,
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
        "model": model,
    }


def main() -> None:
    args = parse_args()

    config = load_json(args.config_dir / "inference_config.json")
    feature_columns = load_json(args.config_dir / "feature_columns.json")

    print("=" * 60)
    print("结构剪枝：正则化XGBoost训练")
    print("=" * 60)
    print(f"特征数量: {len(feature_columns)}")
    print(f"max_depth: {args.max_depth}")
    print(f"gamma: {args.gamma}")
    print(f"min_child_weight: {args.min_child_weight}")
    print(f"reg_alpha: {args.reg_alpha}")
    print(f"reg_lambda: {args.reg_lambda}")
    print()

    # Generate parameter combinations
    param_grid = list(itertools.product(
        args.max_depth,
        args.gamma,
        args.min_child_weight,
        args.reg_alpha,
        args.reg_lambda,
    ))
    print(f"总参数组合数: {len(param_grid)}")

    if args.max_combinations > 0 and len(param_grid) > args.max_combinations:
        rng = np.random.RandomState(args.random_seed)
        indices = rng.choice(len(param_grid), args.max_combinations, replace=False)
        param_grid = [param_grid[i] for i in indices]
        print(f"随机抽样: {len(param_grid)} 个组合")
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
    X_train = train_df[feature_columns].to_numpy(dtype=np.float32)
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
    X_val = val_df[feature_columns].to_numpy(dtype=np.float32)
    y_val = val_df[args.label_column].to_numpy()
    print(f"验证集: {len(val_df):,} 行, 正例: {y_val.sum():,}")
    print()

    # Train and evaluate each combination
    args.output_dir.mkdir(parents=True, exist_ok=True)
    results = []

    for i, (max_depth, gamma, min_child_weight, reg_alpha, reg_lambda) in enumerate(param_grid):
        params = {
            "max_depth": max_depth,
            "gamma": gamma,
            "min_child_weight": min_child_weight,
            "reg_alpha": reg_alpha,
            "reg_lambda": reg_lambda,
        }

        candidate_name = f"struct_d{max_depth}_g{gamma}_mcw{min_child_weight}_ra{reg_alpha}_rl{reg_lambda}"
        print(f"[{i+1}/{len(param_grid)}] 训练 {candidate_name}...")

        try:
            result = train_and_evaluate(
                X_train=X_train,
                y_train=y_train,
                X_val=X_val,
                y_val=y_val,
                params=params,
                n_estimators=args.n_estimators,
                early_stopping_rounds=args.early_stopping_rounds,
                random_seed=args.random_seed,
                feature_columns=feature_columns,
            )

            # Save model
            model_path = args.output_dir / f"{candidate_name}.joblib"
            bundle = {
                "model": result["model"],
                "feature_columns": feature_columns,
                "best_f1_threshold": result["best_threshold"],
                "prediction_horizon_days": config["prediction_horizon_days"],
                "feature_cutoff_time": config["feature_cutoff_time"],
                "best_iteration": result["best_iteration"],
                "best_tree_count": result["tree_count"],
                "training_strategy": f"结构剪枝: {candidate_name}",
                "random_seed": args.random_seed,
                "pruning_type": "structure",
                "pruning_params": params,
            }
            joblib.dump(bundle, model_path)

            # Record results
            row = {
                "candidate_name": candidate_name,
                "max_depth": max_depth,
                "gamma": gamma,
                "min_child_weight": min_child_weight,
                "reg_alpha": reg_alpha,
                "reg_lambda": reg_lambda,
                "feature_count": len(feature_columns),
                "tree_count": result["tree_count"],
                "total_nodes": result["total_nodes"],
                "leaf_nodes": result["leaf_nodes"],
                "model_size_mb": result["model_size_bytes"] / (1024 * 1024),
                "train_time_seconds": round(result["train_time_seconds"], 2),
                "inference_time_seconds": round(result["inference_time_seconds"], 4),
                "validation_pr_auc": round(result["validation_pr_auc"], 6),
                "validation_roc_auc": round(result["validation_roc_auc"], 6),
                "validation_f1": round(result["best_f1"], 4),
                "best_threshold": round(result["best_threshold"], 6),
                "model_path": str(model_path),
            }
            results.append(row)

            print(f"  树数量: {result['tree_count']}")
            print(f"  节点数: {result['total_nodes']} (叶节点: {result['leaf_nodes']})")
            print(f"  PR-AUC: {result['validation_pr_auc']:.6f}")
            print(f"  ROC-AUC: {result['validation_roc_auc']:.6f}")
            print(f"  Best F1: {result['best_f1']:.4f}")
            print()

        except Exception as e:
            print(f"  失败: {e}")
            print()

    # Save results
    results_df = pd.DataFrame(results)
    args.report.parent.mkdir(parents=True, exist_ok=True)
    results_df.to_csv(args.report, index=False)

    print("=" * 60)
    print("训练完成")
    print("=" * 60)
    print(f"成功训练: {len(results)} 个模型")
    print(f"结果已保存到: {args.report}")
    print()

    # Show top 5 by PR-AUC
    if len(results) > 0:
        print("PR-AUC Top 5:")
        top5 = results_df.nlargest(5, "validation_pr_auc")
        print(top5[["candidate_name", "tree_count", "total_nodes", "validation_pr_auc", "validation_f1"]].to_string(index=False))


if __name__ == "__main__":
    main()
