#!/usr/bin/env python3
"""完整剪枝实验脚本 - 一次性跑完所有剪枝并记录对比指标。

使用现有数据重新训练基线模型，然后进行三种剪枝实验，
最后生成剪枝前后对比表，所有参数和指标都记录到报告。
"""

from __future__ import annotations

import json
import time
import warnings
from pathlib import Path

import pickle
import numpy as np
import pandas as pd
from sklearn.metrics import average_precision_score, roc_auc_score, f1_score, recall_score, precision_score
from sklearn.model_selection import train_test_split
from xgboost import XGBClassifier, DMatrix

warnings.filterwarnings("ignore")

PROJECT_ROOT = Path(__file__).resolve().parents[2]

# ==================== 配置 ====================
SAMPLE_SIZE = 200000  # 采样行数
FEATURE_COUNT = 120   # 使用的特征数量
RANDOM_SEED = 42
VAL_RATIO = 0.2       # 验证集比例

# 基线模型参数
BASELINE_PARAMS = {
    "n_estimators": 300,
    "max_depth": 6,
    "learning_rate": 0.1,
    "gamma": 0,
    "min_child_weight": 1,
    "reg_alpha": 0,
    "reg_lambda": 1,
    "objective": "binary:logistic",
    "eval_metric": "aucpr",
    "early_stopping_rounds": 30,
    "random_state": RANDOM_SEED,
    "tree_method": "hist",
    "n_jobs": -1,
}

# 树数量剪枝比例
TREE_RATIOS = [0.25, 0.50, 0.75, 0.90, 1.00]

# 结构剪枝参数（代表性组合）
STRUCTURE_CONFIGS = [
    {"name": "struct_d4_g0.5_mcw5", "max_depth": 4, "gamma": 0.5, "min_child_weight": 5, "reg_alpha": 0.1, "reg_lambda": 5},
    {"name": "struct_d3_g1_mcw10", "max_depth": 3, "gamma": 1, "min_child_weight": 10, "reg_alpha": 1, "reg_lambda": 10},
    {"name": "struct_d5_g0.1_mcw3", "max_depth": 5, "gamma": 0.1, "min_child_weight": 3, "reg_alpha": 0, "reg_lambda": 3},
]

# 特征剪枝数量
FEATURE_COUNTS = [30, 50, 80, 100, 120]

# 剪枝合格标准
ACCEPTANCE_CRITERIA = {
    "max_pr_auc_drop_pct": 1.0,
    "min_size_reduction_pct": 20.0,
    "min_speedup_pct": 15.0,
}


def load_and_prepare_data():
    """加载数据、采样、合并标签、划分训练验证集。"""
    print("=" * 60)
    print("步骤1: 数据准备")
    print("=" * 60)

    feature_file = PROJECT_ROOT / "data/processed/step3_features/final_user_item_feature_wide_v1.parquet"
    label_file = PROJECT_ROOT / "data/processed/step5_7d/candidate_purchase_labels_7d_v1.parquet"

    print(f"加载特征文件: {feature_file.name}")
    features = pd.read_parquet(feature_file)
    print(f"  原始行数: {len(features):,}")

    non_feature_cols = ["user_id", "item_id", "item_category", "feature_cutoff_time",
                        "user_first_action_time", "user_last_action_time",
                        "item_first_action_time", "item_last_action_time"]
    all_feature_cols = [c for c in features.columns if c not in non_feature_cols]
    feature_cols = all_feature_cols[:FEATURE_COUNT]
    print(f"  使用特征数: {len(feature_cols)}")

    print(f"加载标签文件: {label_file.name}")
    labels = pd.read_parquet(label_file)
    label_col = "purchase_label" if "purchase_label" in labels.columns else "purchase_next_7d_label"
    print(f"  标签列: {label_col}")

    print("合并特征和标签...")
    data = features.merge(labels[["user_id", "item_id", label_col]], on=["user_id", "item_id"], how="inner")
    print(f"  合并后行数: {len(data):,}")

    if len(data) > SAMPLE_SIZE:
        print(f"采样 {SAMPLE_SIZE:,} 行...")
        data = data.sample(n=SAMPLE_SIZE, random_state=RANDOM_SEED)

    print(f"  正例比例: {data[label_col].mean():.4f} ({data[label_col].sum():,} 正例)")

    print(f"划分训练集/验证集 (比例 {1-VAL_RATIO:.0%}/{VAL_RATIO:.0%})...")
    X = data[feature_cols].fillna(0).to_numpy(dtype=np.float32)
    y = data[label_col].to_numpy()

    X_train, X_val, y_train, y_val = train_test_split(
        X, y, test_size=VAL_RATIO, random_state=RANDOM_SEED, stratify=y
    )
    print(f"  训练集: {len(X_train):,} 行, 正例: {y_train.sum():,}")
    print(f"  验证集: {len(X_val):,} 行, 正例: {y_val.sum():,}")
    print()

    return X_train, X_val, y_train, y_val, feature_cols


def evaluate_model(model, X_val, y_val, model_name=""):
    """评估模型性能。"""
    start = time.perf_counter()
    val_probs = model.predict_proba(X_val)[:, 1]
    inference_time = time.perf_counter() - start

    pr_auc = average_precision_score(y_val, val_probs)
    roc_auc = roc_auc_score(y_val, val_probs)

    thresholds = np.linspace(0, 1, 101)
    best_f1 = 0
    best_thresh = 0
    for t in thresholds:
        preds = (val_probs >= t).astype(int)
        f1 = f1_score(y_val, preds, zero_division=0)
        if f1 > best_f1:
            best_f1 = f1
            best_thresh = t

    best_preds = (val_probs >= best_thresh).astype(int)
    recall = recall_score(y_val, best_preds, zero_division=0)
    precision = precision_score(y_val, best_preds, zero_division=0)

    dump = model.get_booster().get_dump()
    total_nodes = sum(1 for tree in dump for line in tree.strip().split("\n") if "leaf" not in line)
    leaf_nodes = sum(1 for tree in dump for line in tree.strip().split("\n") if "leaf" in line)

    model_size = len(pickle.dumps(model))

    return {
        "model_name": model_name,
        "pr_auc": pr_auc,
        "roc_auc": roc_auc,
        "best_f1": best_f1,
        "best_threshold": best_thresh,
        "recall_at_best": recall,
        "precision_at_best": precision,
        "inference_time": inference_time,
        "tree_count": model.best_iteration + 1 if hasattr(model, "best_iteration") else model.n_estimators,
        "total_nodes": total_nodes,
        "leaf_nodes": leaf_nodes,
        "model_size_bytes": model_size,
        "model_size_mb": model_size / (1024 * 1024),
    }


def train_baseline(X_train, X_val, y_train, y_val):
    """训练基线模型。"""
    print("=" * 60)
    print("步骤2: 训练基线模型")
    print("=" * 60)
    print(f"参数: max_depth={BASELINE_PARAMS['max_depth']}, n_estimators={BASELINE_PARAMS['n_estimators']}, "
          f"lr={BASELINE_PARAMS['learning_rate']}, gamma={BASELINE_PARAMS['gamma']}, "
          f"min_child_weight={BASELINE_PARAMS['min_child_weight']}")
    print()

    model = XGBClassifier(**BASELINE_PARAMS)
    start = time.perf_counter()
    model.fit(X_train, y_train, eval_set=[(X_val, y_val)], verbose=False)
    train_time = time.perf_counter() - start

    metrics = evaluate_model(model, X_val, y_val, "baseline_full")
    metrics["train_time"] = train_time

    print(f"训练时间: {train_time:.2f}s")
    print(f"树数量: {metrics['tree_count']}")
    print(f"总节点数: {metrics['total_nodes']}")
    print(f"模型大小: {metrics['model_size_mb']:.2f} MB")
    print(f"PR-AUC: {metrics['pr_auc']:.6f}")
    print(f"ROC-AUC: {metrics['roc_auc']:.6f}")
    print(f"Best F1: {metrics['best_f1']:.4f} (阈值: {metrics['best_threshold']:.4f})")
    print(f"Recall: {metrics['recall_at_best']:.4f}")
    print(f"推理时间: {metrics['inference_time']:.4f}s")
    print()

    return model, metrics


def tree_count_pruning(baseline_model, X_val, y_val, baseline_metrics):
    """树数量剪枝实验。"""
    print("=" * 60)
    print("步骤3: 树数量剪枝")
    print("=" * 60)

    results = []
    booster = baseline_model.get_booster()
    total_trees = baseline_model.best_iteration + 1
    dval = DMatrix(X_val)

    for ratio in TREE_RATIOS:
        n_trees = max(1, int(total_trees * ratio))
        name = f"tree_{int(ratio*100)}pct"
        print(f"测试 {name}: {n_trees}/{total_trees} 棵树...")

        start = time.perf_counter()
        val_probs = booster.predict(dval, iteration_range=(0, n_trees), output_margin=False)
        inference_time = time.perf_counter() - start

        if val_probs.ndim > 1:
            val_probs = val_probs[:, 1] if val_probs.shape[1] > 1 else val_probs[:, 0]

        pr_auc = average_precision_score(y_val, val_probs)
        roc_auc = roc_auc_score(y_val, val_probs)

        thresholds = np.linspace(0, 1, 101)
        best_f1 = 0
        best_thresh = 0
        for t in thresholds:
            preds = (val_probs >= t).astype(int)
            f1 = f1_score(y_val, preds, zero_division=0)
            if f1 > best_f1:
                best_f1 = f1
                best_thresh = t

        best_preds = (val_probs >= best_thresh).astype(int)
        recall = recall_score(y_val, best_preds, zero_division=0)

        size_ratio = n_trees / total_trees
        model_size = int(baseline_metrics["model_size_bytes"] * size_ratio)
        total_nodes = int(baseline_metrics["total_nodes"] * size_ratio)

        result = {
            "candidate_name": name,
            "pruning_type": "tree_count",
            "feature_count": FEATURE_COUNT,
            "tree_count": n_trees,
            "tree_ratio": ratio,
            "total_nodes": total_nodes,
            "model_size_mb": model_size / (1024 * 1024),
            "validation_pr_auc": pr_auc,
            "validation_roc_auc": roc_auc,
            "validation_f1": best_f1,
            "validation_recall": recall,
            "best_threshold": best_thresh,
            "inference_time_seconds": inference_time,
            "train_time_seconds": 0,
        }
        results.append(result)

        pr_drop = (baseline_metrics["pr_auc"] - pr_auc) / baseline_metrics["pr_auc"] * 100
        print(f"  PR-AUC: {pr_auc:.6f} (下降 {pr_drop:.2f}%)")
        print(f"  推理时间: {inference_time:.4f}s")
        print()

    return results


def structure_pruning(X_train, X_val, y_train, y_val, baseline_metrics):
    """结构剪枝实验。"""
    print("=" * 60)
    print("步骤4: 结构剪枝")
    print("=" * 60)

    results = []

    for config in STRUCTURE_CONFIGS:
        name = config["name"]
        print(f"训练 {name}...")
        print(f"  max_depth={config['max_depth']}, gamma={config['gamma']}, "
              f"min_child_weight={config['min_child_weight']}, "
              f"reg_alpha={config['reg_alpha']}, reg_lambda={config['reg_lambda']}")

        params = BASELINE_PARAMS.copy()
        params.update({
            "max_depth": config["max_depth"],
            "gamma": config["gamma"],
            "min_child_weight": config["min_child_weight"],
            "reg_alpha": config["reg_alpha"],
            "reg_lambda": config["reg_lambda"],
        })

        model = XGBClassifier(**params)
        start = time.perf_counter()
        model.fit(X_train, y_train, eval_set=[(X_val, y_val)], verbose=False)
        train_time = time.perf_counter() - start

        metrics = evaluate_model(model, X_val, y_val, name)

        result = {
            "candidate_name": name,
            "pruning_type": "structure",
            "feature_count": FEATURE_COUNT,
            "tree_count": metrics["tree_count"],
            "total_nodes": metrics["total_nodes"],
            "model_size_mb": metrics["model_size_mb"],
            "validation_pr_auc": metrics["pr_auc"],
            "validation_roc_auc": metrics["roc_auc"],
            "validation_f1": metrics["best_f1"],
            "validation_recall": metrics["recall_at_best"],
            "best_threshold": metrics["best_threshold"],
            "inference_time_seconds": metrics["inference_time"],
            "train_time_seconds": train_time,
            "max_depth": config["max_depth"],
            "gamma": config["gamma"],
            "min_child_weight": config["min_child_weight"],
            "reg_alpha": config["reg_alpha"],
            "reg_lambda": config["reg_lambda"],
        }
        results.append(result)

        pr_drop = (baseline_metrics["pr_auc"] - metrics["pr_auc"]) / baseline_metrics["pr_auc"] * 100
        print(f"  树数量: {metrics['tree_count']}, 节点数: {metrics['total_nodes']}")
        print(f"  模型大小: {metrics['model_size_mb']:.2f} MB")
        print(f"  PR-AUC: {metrics['pr_auc']:.6f} (下降 {pr_drop:.2f}%)")
        print(f"  训练时间: {train_time:.2f}s")
        print()

    return results


def feature_pruning(X_train, X_val, y_train, y_val, feature_cols, baseline_metrics):
    """特征剪枝实验。"""
    print("=" * 60)
    print("步骤5: 特征剪枝")
    print("=" * 60)

    booster = baseline_metrics.get("model")
    if booster is None:
        temp_model = XGBClassifier(**BASELINE_PARAMS)
        temp_model.fit(X_train, y_train, eval_set=[(X_val, y_val)], verbose=False)
        booster = temp_model

    importance = booster.get_booster().get_score(importance_type="gain")
    # XGBoost 返回 f0, f1... 格式，转换为实际特征名和索引
    importance_records = []
    for k, v in importance.items():
        idx = int(k[1:])  # f69 -> 69
        actual_name = feature_cols[idx] if idx < len(feature_cols) else k
        importance_records.append({"feature_index": idx, "feature_name": actual_name, "importance": v})
    importance_df = pd.DataFrame(importance_records).sort_values("importance", ascending=False).reset_index(drop=True)

    reports_dir = PROJECT_ROOT / "reports/pruning"
    reports_dir.mkdir(parents=True, exist_ok=True)
    importance_df.to_csv(reports_dir / "training_feature_importance.csv", index=False)
    print(f"特征重要性已保存: training_feature_importance.csv")
    print(f"Top 5 特征: {list(importance_df.head(5)['feature_name'])}")
    print()

    results = []

    for n_features in FEATURE_COUNTS:
        name = f"feature_top{n_features}"
        print(f"训练 {name} ({n_features} 个特征)...")

        feature_indices = importance_df.head(n_features)["feature_index"].tolist()
        feature_indices = [i for i in feature_indices if i < len(feature_cols)]

        X_train_sub = X_train[:, feature_indices]
        X_val_sub = X_val[:, feature_indices]

        params = BASELINE_PARAMS.copy()
        model = XGBClassifier(**params)
        start = time.perf_counter()
        model.fit(X_train_sub, y_train, eval_set=[(X_val_sub, y_val)], verbose=False)
        train_time = time.perf_counter() - start

        metrics = evaluate_model(model, X_val_sub, y_val, name)

        result = {
            "candidate_name": name,
            "pruning_type": "feature",
            "feature_count": len(feature_indices),
            "tree_count": metrics["tree_count"],
            "total_nodes": metrics["total_nodes"],
            "model_size_mb": metrics["model_size_mb"],
            "validation_pr_auc": metrics["pr_auc"],
            "validation_roc_auc": metrics["roc_auc"],
            "validation_f1": metrics["best_f1"],
            "validation_recall": metrics["recall_at_best"],
            "best_threshold": metrics["best_threshold"],
            "inference_time_seconds": metrics["inference_time"],
            "train_time_seconds": train_time,
        }
        results.append(result)

        pr_drop = (baseline_metrics["pr_auc"] - metrics["pr_auc"]) / baseline_metrics["pr_auc"] * 100
        print(f"  树数量: {metrics['tree_count']}, 节点数: {metrics['total_nodes']}")
        print(f"  模型大小: {metrics['model_size_mb']:.2f} MB")
        print(f"  PR-AUC: {metrics['pr_auc']:.6f} (下降 {pr_drop:.2f}%)")
        print(f"  训练时间: {train_time:.2f}s")
        print()

    return results


def generate_comparison(baseline_metrics, all_results):
    """生成最终对比表。"""
    print("=" * 60)
    print("步骤6: 生成对比表")
    print("=" * 60)

    reports_dir = PROJECT_ROOT / "reports/pruning"
    reports_dir.mkdir(parents=True, exist_ok=True)

    baseline_pr_auc = baseline_metrics["pr_auc"]
    baseline_size = baseline_metrics["model_size_mb"]
    baseline_time = baseline_metrics["inference_time"]

    baseline_row = {
        "candidate_name": "baseline_full",
        "pruning_type": "baseline",
        "feature_count": FEATURE_COUNT,
        "tree_count": baseline_metrics["tree_count"],
        "total_nodes": baseline_metrics["total_nodes"],
        "model_size_mb": baseline_size,
        "size_reduction_pct": 0.0,
        "validation_pr_auc": baseline_pr_auc,
        "validation_roc_auc": baseline_metrics["roc_auc"],
        "validation_f1": baseline_metrics["best_f1"],
        "validation_recall": baseline_metrics["recall_at_best"],
        "pr_auc_relative_drop_pct": 0.0,
        "inference_time_seconds": baseline_time,
        "speedup_ratio": 1.0,
        "speedup_pct": 0.0,
        "train_time_seconds": baseline_metrics.get("train_time", 0),
        "accepted": True,
    }

    rows = [baseline_row]

    for r in all_results:
        pr_drop = (baseline_pr_auc - r["validation_pr_auc"]) / baseline_pr_auc * 100
        size_reduction = (baseline_size - r["model_size_mb"]) / baseline_size * 100
        speedup = baseline_time / r["inference_time_seconds"] if r["inference_time_seconds"] > 0 else 1
        speedup_pct = (speedup - 1) * 100

        accepted = (
            pr_drop <= ACCEPTANCE_CRITERIA["max_pr_auc_drop_pct"] and
            size_reduction >= ACCEPTANCE_CRITERIA["min_size_reduction_pct"] and
            speedup_pct >= ACCEPTANCE_CRITERIA["min_speedup_pct"]
        )

        row = {
            "candidate_name": r["candidate_name"],
            "pruning_type": r["pruning_type"],
            "feature_count": r.get("feature_count", FEATURE_COUNT),
            "tree_count": r.get("tree_count", 0),
            "total_nodes": r.get("total_nodes", 0),
            "model_size_mb": r["model_size_mb"],
            "size_reduction_pct": round(size_reduction, 2),
            "validation_pr_auc": r["validation_pr_auc"],
            "validation_roc_auc": r.get("validation_roc_auc", 0),
            "validation_f1": r.get("validation_f1", 0),
            "validation_recall": r.get("validation_recall", 0),
            "pr_auc_relative_drop_pct": round(pr_drop, 2),
            "inference_time_seconds": r["inference_time_seconds"],
            "speedup_ratio": round(speedup, 2),
            "speedup_pct": round(speedup_pct, 1),
            "train_time_seconds": r.get("train_time_seconds", 0),
            "accepted": accepted,
        }
        rows.append(row)

    df = pd.DataFrame(rows)
    output_path = reports_dir / "pruning_comparison.csv"
    df.to_csv(output_path, index=False)

    print(f"对比表已保存: pruning_comparison.csv")
    print()

    pd.set_option("display.max_columns", None)
    pd.set_option("display.width", 150)
    print(df[["candidate_name", "pruning_type", "feature_count", "tree_count",
              "model_size_mb", "size_reduction_pct", "validation_pr_auc",
              "pr_auc_relative_drop_pct", "speedup_ratio", "accepted"]].to_string(index=False))
    print()

    accepted = df[(df["accepted"]) & (df["pruning_type"] != "baseline")]
    if len(accepted) > 0:
        print(f"满足剪枝标准的候选: {len(accepted)} 个")
        for _, row in accepted.iterrows():
            print(f"  ✅ {row['candidate_name']}: PR-AUC下降 {row['pr_auc_relative_drop_pct']:.2f}%, "
                  f"体积减少 {row['size_reduction_pct']:.1f}%, 加速 {row['speedup_pct']:.1f}%")
    else:
        print("没有候选完全满足所有剪枝标准")

    print()
    print("剪枝标准:")
    print(f"  - PR-AUC相对下降 ≤ {ACCEPTANCE_CRITERIA['max_pr_auc_drop_pct']}%")
    print(f"  - 模型体积减少 ≥ {ACCEPTANCE_CRITERIA['min_size_reduction_pct']}%")
    print(f"  - 推理速度提升 ≥ {ACCEPTANCE_CRITERIA['min_speedup_pct']}%")

    return df


def save_experiment_report(baseline_metrics, all_results, comparison_df):
    """保存完整实验报告。"""
    reports_dir = PROJECT_ROOT / "reports/pruning"

    best_idx = comparison_df.iloc[1:]["validation_pr_auc"].idxmax() if len(comparison_df) > 1 else 0
    smallest_idx = comparison_df.iloc[1:]["model_size_mb"].idxmin() if len(comparison_df) > 1 else 0
    fastest_idx = comparison_df.iloc[1:]["inference_time_seconds"].idxmin() if len(comparison_df) > 1 else 0

    report = {
        "experiment_info": {
            "date": time.strftime("%Y-%m-%d %H:%M:%S"),
            "sample_size": SAMPLE_SIZE,
            "feature_count": FEATURE_COUNT,
            "random_seed": RANDOM_SEED,
            "val_ratio": VAL_RATIO,
            "data_source": "final_user_item_feature_wide_v1.parquet + candidate_purchase_labels_7d_v1.parquet",
        },
        "baseline_params": BASELINE_PARAMS,
        "baseline_metrics": {
            k: v for k, v in baseline_metrics.items()
            if k != "model" and not isinstance(v, np.ndarray)
        },
        "acceptance_criteria": ACCEPTANCE_CRITERIA,
        "structure_pruning_configs": STRUCTURE_CONFIGS,
        "tree_ratios": TREE_RATIOS,
        "feature_counts_tested": FEATURE_COUNTS,
        "summary": {
            "total_candidates": len(all_results),
            "accepted_candidates": int(comparison_df[comparison_df["accepted"] & (comparison_df["pruning_type"] != "baseline")].shape[0]),
            "best_pr_auc_candidate": comparison_df.loc[best_idx, "candidate_name"] if best_idx > 0 else "N/A",
            "smallest_model": comparison_df.loc[smallest_idx, "candidate_name"] if smallest_idx > 0 else "N/A",
            "fastest_model": comparison_df.loc[fastest_idx, "candidate_name"] if fastest_idx > 0 else "N/A",
        },
    }

    report_path = reports_dir / "experiment_report.json"
    with open(report_path, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2, ensure_ascii=False, default=str)

    print(f"完整实验报告已保存: experiment_report.json")


def main():
    print("\n" + "=" * 60)
    print("XGBoost 剪枝实验 - 完整流程")
    print("=" * 60 + "\n")

    X_train, X_val, y_train, y_val, feature_cols = load_and_prepare_data()
    baseline_model, baseline_metrics = train_baseline(X_train, X_val, y_train, y_val)
    baseline_metrics["model"] = baseline_model

    tree_results = tree_count_pruning(baseline_model, X_val, y_val, baseline_metrics)
    struct_results = structure_pruning(X_train, X_val, y_train, y_val, baseline_metrics)
    feature_results = feature_pruning(X_train, X_val, y_train, y_val, feature_cols, baseline_metrics)

    all_results = tree_results + struct_results + feature_results
    comparison_df = generate_comparison(baseline_metrics, all_results)
    save_experiment_report(baseline_metrics, all_results, comparison_df)

    print()
    print("=" * 60)
    print("实验完成！")
    print("=" * 60)
    print("结果文件:")
    print("  - reports/pruning/pruning_comparison.csv (对比表)")
    print("  - reports/pruning/experiment_report.json (完整报告)")
    print("  - reports/pruning/training_feature_importance.csv (特征重要性)")


if __name__ == "__main__":
    main()
