#!/usr/bin/env python3
"""Combined pruning experiment.

Combines feature pruning and structure pruning to find the best trade-off
between model size, inference speed, and prediction quality.

Selects the best combination from previous experiments and trains a final
combined model for comparison with the baseline.

Usage:
    python3 scripts/pruning/train_combined_pruned.py \
        --train-features data/processed/step5_7d/splits/train_model_ready.parquet \
        --train-labels data/processed/step5_7d/splits/train_labels.parquet \
        --val-features data/processed/step5_7d/splits/validation_model_ready.parquet \
        --val-labels data/processed/step5_7d/splits/validation_labels.parquet \
        --feature-count 80 \
        --max-depth 4 \
        --gamma 0.5 \
        --min-child-weight 5 \
        --reg-alpha 0.1 \
        --reg-lambda 5.0 \
        --output-dir models/pruning_candidates \
        --report reports/pruning/combined_pruning_results.csv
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
        description="组合剪枝：结合特征剪枝和结构剪枝训练最终候选模型",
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
        "--importance-file",
        type=Path,
        default=PROJECT_ROOT / "reports" / "pruning" / "training_feature_importance.csv",
        help="特征重要性文件路径",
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
        default=PROJECT_ROOT / "reports" / "pruning" / "combined_pruning_results.csv",
        help="结果报告CSV路径",
    )
    parser.add_argument(
        "--feature-count",
        type=int,
        default=80,
        help="使用的特征数量（Top N）",
    )
    parser.add_argument(
        "--max-depth",
        type=int,
        default=4,
        help="树最大深度",
    )
    parser.add_argument(
        "--gamma",
        type=float,
        default=0.5,
        help="最小分裂增益",
    )
    parser.add_argument(
        "--min-child-weight",
        type=int,
        default=5,
        help="叶节点最小样本权重和",
    )
    parser.add_argument(
        "--reg-alpha",
        type=float,
        default=0.1,
        help="L1正则化系数",
    )
    parser.add_argument(
        "--reg-lambda",
        type=float,
        default=5.0,
        help="L2正则化系数",
    )
    parser.add_argument(
        "--n-estimators",
        type=int,
        default=500,
        help="最大树数量",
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
        "--candidate-name",
        default=None,
        help="候选模型名称（自动生成）",
    )
    return parser.parse_args()


def count_tree_nodes(model: XGBClassifier) -> tuple[int, int]:
    """Count total nodes and leaf nodes."""
    dump = model.get_booster().get_dump()
    total_nodes = 0
    leaf_nodes = 0
    for tree in dump:
        for line in tree.strip().split("\n"):
            if "leaf" in line:
                leaf_nodes += 1
            else:
                total_nodes += 1
    return total_nodes, leaf_nodes


def main() -> None:
    args = parse_args()

    config = load_json(args.config_dir / "inference_config.json")
    all_feature_columns = load_json(args.config_dir / "feature_columns.json")

    # Generate candidate name
    if args.candidate_name is None:
        candidate_name = (
            f"combined_top{args.feature_count}_d{args.max_depth}"
            f"_g{args.gamma}_mcw{args.min_child_weight}"
            f"_ra{args.reg_alpha}_rl{args.reg_lambda}"
        )
    else:
        candidate_name = args.candidate_name

    print("=" * 60)
    print("组合剪枝实验")
    print("=" * 60)
    print(f"候选名称: {candidate_name}")
    print(f"特征数量: {args.feature_count}")
    print(f"max_depth: {args.max_depth}")
    print(f"gamma: {args.gamma}")
    print(f"min_child_weight: {args.min_child_weight}")
    print(f"reg_alpha: {args.reg_alpha}")
    print(f"reg_lambda: {args.reg_lambda}")
    print()

    # Load feature importance
    if args.importance_file.exists():
        print(f"加载特征重要性: {args.importance_file}")
        importance_df = pd.read_csv(args.importance_file)
        top_features = importance_df.head(args.feature_count)["feature_name"].tolist()
    else:
        print(f"特征重要性文件不存在，使用全部特征")
        top_features = all_feature_columns[:args.feature_count]

    print(f"使用 {len(top_features)} 个特征")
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
    X_train = train_df[top_features].to_numpy(dtype=np.float32)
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
    X_val = val_df[top_features].to_numpy(dtype=np.float32)
    y_val = val_df[args.label_column].to_numpy()
    print(f"验证集: {len(val_df):,} 行, 正例: {y_val.sum():,}")
    print()

    # Train model
    print("训练组合剪枝模型...")
    start_time = time.perf_counter()

    model = XGBClassifier(
        n_estimators=args.n_estimators,
        max_depth=args.max_depth,
        gamma=args.gamma,
        min_child_weight=args.min_child_weight,
        reg_alpha=args.reg_alpha,
        reg_lambda=args.reg_lambda,
        learning_rate=0.1,
        objective="binary:logistic",
        eval_metric="aucpr",
        early_stopping_rounds=args.early_stopping_rounds,
        random_state=args.random_seed,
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
    best_iteration = model.best_iteration
    best_tree_count = best_iteration + 1

    print(f"训练完成，最佳迭代: {best_iteration}, 树数量: {best_tree_count}")
    print()

    # Evaluate
    print("评估验证集性能...")
    pred_start = time.perf_counter()
    val_probs = model.predict_proba(X_val)[:, 1]
    pred_time = time.perf_counter() - pred_start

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

    # Recall at best threshold
    best_preds = (val_probs >= best_thresh).astype(int)
    tp = int(((best_preds == 1) & (y_val == 1)).sum())
    fn = int(((best_preds == 0) & (y_val == 1)).sum())
    recall = tp / (tp + fn) if (tp + fn) > 0 else 0.0

    # Count nodes
    total_nodes, leaf_nodes = count_tree_nodes(model)

    # Model size
    model_size_bytes = len(joblib.dumps(model))

    print(f"PR-AUC: {pr_auc:.6f}")
    print(f"ROC-AUC: {roc_auc:.6f}")
    print(f"Best F1: {best_f1:.4f} (阈值: {best_thresh:.4f})")
    print(f"Recall: {recall:.4f}")
    print(f"总节点数: {total_nodes} (叶节点: {leaf_nodes})")
    print(f"模型大小: {model_size_bytes / (1024*1024):.2f} MB")
    print(f"推理时间: {pred_time:.4f}s")
    print()

    # Save model
    args.output_dir.mkdir(parents=True, exist_ok=True)
    model_path = args.output_dir / f"{candidate_name}.joblib"
    bundle = {
        "model": model,
        "feature_columns": top_features,
        "best_f1_threshold": best_thresh,
        "prediction_horizon_days": config["prediction_horizon_days"],
        "feature_cutoff_time": config["feature_cutoff_time"],
        "best_iteration": best_iteration,
        "best_tree_count": best_tree_count,
        "training_strategy": f"组合剪枝: {candidate_name}",
        "random_seed": args.random_seed,
        "pruning_type": "combined",
        "feature_count": args.feature_count,
        "pruning_params": {
            "max_depth": args.max_depth,
            "gamma": args.gamma,
            "min_child_weight": args.min_child_weight,
            "reg_alpha": args.reg_alpha,
            "reg_lambda": args.reg_lambda,
        },
    }
    joblib.dump(bundle, model_path)
    print(f"模型已保存到: {model_path}")

    # Save feature config
    config_path = PROJECT_ROOT / "config" / "pruning" / f"feature_columns_{candidate_name}.json"
    config_path.parent.mkdir(parents=True, exist_ok=True)
    with open(config_path, "w", encoding="utf-8") as f:
        json.dump(top_features, f, indent=2, ensure_ascii=False)
    print(f"特征配置已保存到: {config_path}")

    # Save results
    result = {
        "candidate_name": candidate_name,
        "pruning_type": "combined",
        "feature_count": args.feature_count,
        "tree_count": best_tree_count,
        "total_nodes": total_nodes,
        "leaf_nodes": leaf_nodes,
        "model_size_mb": model_size_bytes / (1024 * 1024),
        "train_time_seconds": round(train_time, 2),
        "inference_time_seconds": round(pred_time, 4),
        "validation_pr_auc": round(pr_auc, 6),
        "validation_roc_auc": round(roc_auc, 6),
        "validation_f1": round(best_f1, 4),
        "validation_recall": round(recall, 4),
        "best_threshold": round(best_thresh, 6),
        "max_depth": args.max_depth,
        "gamma": args.gamma,
        "min_child_weight": args.min_child_weight,
        "reg_alpha": args.reg_alpha,
        "reg_lambda": args.reg_lambda,
        "model_path": str(model_path),
        "config_path": str(config_path),
    }

    results_df = pd.DataFrame([result])
    args.report.parent.mkdir(parents=True, exist_ok=True)
    results_df.to_csv(args.report, index=False)
    print(f"结果已保存到: {args.report}")

    print()
    print("=" * 60)
    print("组合剪枝实验完成")
    print("=" * 60)


if __name__ == "__main__":
    main()
