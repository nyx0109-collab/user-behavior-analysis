# XGBoost模型轻量化与推理效率优化：基于树数量、树结构和特征重要性的分层剪枝实验

## 概述

本实验通过三种剪枝策略对XGBoost模型进行轻量化，在保证预测性能的前提下，减少模型体积、提升推理速度。

**重要原则**：
- 不修改正式模型和配置
- 不使用测试集进行调参（剪枝只能用训练集和验证集）
- 所有候选模型保存在独立目录
- 最终只做到验证集对比，不重新看步骤9测试集

## 实验目录结构

```
scripts/pruning/
├── evaluate_tree_pruning.py      # 树数量剪枝评估
├── train_pruned_xgboost.py       # 结构剪枝（重新训练）
├── evaluate_feature_pruning.py   # 特征剪枝评估
├── train_combined_pruned.py      # 组合剪枝实验
└── generate_pruning_comparison.py # 生成对比表

reports/pruning/
├── tree_pruning_results.csv      # 树数量剪枝结果
├── structure_pruning_results.csv # 结构剪枝结果
├── feature_pruning_results.csv   # 特征剪枝结果
├── combined_pruning_results.csv  # 组合剪枝结果
├── training_feature_importance.csv # 训练集特征重要性
└── pruning_comparison.csv        # 最终对比表

models/pruning_candidates/        # 候选模型
config/pruning/                   # 候选模型特征配置
```

## 剪枝策略

### 1. 树数量剪枝（Tree Count Pruning）

**原理**：使用XGBoost的`iteration_range`参数，只使用前N棵树进行预测。

**优点**：
- 不需要重新训练，风险最低
- 可以快速评估后面的树贡献是否很小

**测试比例**：25%、50%、75%、90%、100%

**运行命令**：
```bash
python3 scripts/pruning/evaluate_tree_pruning.py \
    --validation-features data/processed/step5_7d/splits/validation_model_ready.parquet \
    --validation-labels data/processed/step5_7d/splits/validation_labels.parquet \
    --output reports/pruning/tree_pruning_results.csv
```

### 2. 结构剪枝（Structure Pruning）

**原理**：重新训练更简单的XGBoost模型，通过正则化参数控制模型复杂度。

**参数网格**：
- `max_depth`: 3, 4, 5（限制树的最大深度）
- `gamma`: 0, 0.1, 0.5, 1（只有收益足够大的分裂才保留）
- `min_child_weight`: 1, 5, 10（避免建立样本支持过少的叶节点）
- `reg_alpha`: 0, 0.1, 1（L1正则化）
- `reg_lambda`: 1, 5, 10（L2正则化）

**注意**：使用Early Stopping，自动停止无效的后续树。

**运行命令**：
```bash
python3 scripts/pruning/train_pruned_xgboost.py \
    --train-features data/processed/step5_7d/splits/train_model_ready.parquet \
    --train-labels data/processed/step5_7d/splits/train_labels.parquet \
    --val-features data/processed/step5_7d/splits/validation_model_ready.parquet \
    --val-labels data/processed/step5_7d/splits/validation_labels.parquet \
    --output-dir models/pruning_candidates \
    --report reports/pruning/structure_pruning_results.csv
```

### 3. 特征剪枝（Feature Pruning）

**原理**：基于训练集特征重要性，保留Top N个特征重新训练模型。

**特征数量**：Top 30、Top 50、Top 80、Top 100、全部120

**重要性计算**：在训练集上计算，避免测试集信息泄漏。

**运行命令**：
```bash
python3 scripts/pruning/evaluate_feature_pruning.py \
    --train-features data/processed/step5_7d/splits/train_model_ready.parquet \
    --train-labels data/processed/step5_7d/splits/train_labels.parquet \
    --val-features data/processed/step5_7d/splits/validation_model_ready.parquet \
    --val-labels data/processed/step5_7d/splits/validation_labels.parquet \
    --output-dir models/pruning_candidates \
    --report reports/pruning/feature_pruning_results.csv
```

### 4. 组合剪枝（Combined Pruning）

**原理**：结合特征剪枝和结构剪枝的最佳参数，训练最终候选模型。

**运行命令**：
```bash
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
```

## 剪枝成功标准

不能只看PR-AUC，也不能只看速度。建议设定明确标准：

1. **验证集PR-AUC下降不超过基线的1%**
2. **验证集Recall不能明显恶化**
3. **模型体积至少减少20%**
4. **10万行推理时间至少降低15%**
5. **特征数量或树节点数量明显减少**
6. **相同输入重复预测结果一致**
7. **输入校验和端到端测试全部通过**

### 相对PR-AUC下降计算公式

```
相对下降率 = (基线PR-AUC - 剪枝PR-AUC) / 基线PR-AUC × 100%
```

## 生成对比表

运行所有实验后，生成统一对比表：

```bash
python3 scripts/pruning/generate_pruning_comparison.py \
    --reports-dir reports/pruning \
    --output reports/pruning/pruning_comparison.csv
```

### 对比表字段

| 字段 | 含义 |
|------|------|
| candidate_name | 候选模型名称 |
| pruning_type | 剪枝类型（tree_count/structure/feature/combined） |
| feature_count | 特征数量 |
| tree_count | 树数量 |
| node_count | 节点数量 |
| model_size_mb | 模型大小(MB) |
| size_reduction_pct | 体积减少百分比 |
| validation_pr_auc | 验证集PR-AUC |
| validation_roc_auc | 验证集ROC-AUC |
| validation_f1 | 验证集F1 |
| pr_auc_relative_drop_pct | PR-AUC相对下降 |
| inference_time_seconds | 推理时间(秒) |
| speedup_ratio | 相对基线加速比 |
| speedup_pct | 速度提升百分比 |
| accepted | 是否满足剪枝标准 |

## 与现有工程的衔接

**实验阶段不要修改正式步骤8**。只有剪枝候选确认优于基线或获得明显效率收益后，才增加新版本：

```
models/xgboost_pruned_7d_v2.joblib
config/feature_columns_pruned_v2.json
config/inference_config_pruned_v2.json
```

然后让现有的：
- `scripts/predict_purchase.py`
- `src/inference_common.py`

通过配置选择模型版本，而不是重写推理代码。

最后再运行：
```bash
python3 -m pytest tests/test_step8_inference.py -v
python3 -m pytest tests/test_end_to_end_inference.py -v
```

## 实验顺序

正确顺序是：

1. **保留正式基线**
2. **训练集确定剪枝方案**
3. **验证集选择候选模型**
4. **比较速度、体积与验证性能**
5. **冻结剪枝版本**
6. **最后决定是否安排一次新的独立测试**

## 注意事项

- ❌ 不能直接拿步骤9测试集SHAP选择特征（信息泄漏）
- ❌ 不能用测试集反复比较来选模型
- ❌ 不能修改正式模型和配置
- ✅ 特征重要性必须在训练集上计算
- ✅ 模型选择只能用验证集
- ✅ 保持阶段边界，不混洗数据
