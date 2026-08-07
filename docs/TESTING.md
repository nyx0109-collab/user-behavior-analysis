# 测试与验收说明

## 1. 安装依赖

```bash
python3 -m pip install -r requirements-step8.txt
```

建议使用项目独立虚拟环境。正式环境应优先采用项目已验证的 Python 版本，避免仅因本机升级到 Python 3.14 而出现第三方包兼容问题。

## 2. 单元测试

```bash
python3 -m pytest tests/test_step8_inference.py -v
```

当前测试验证两条关键防线：

1. 重复的 `user_id + item_id` 主键必须被拒绝；
2. 特征中的 NaN、正无穷或负无穷必须被拒绝。

## 3. 步骤8验收流程

依次执行：

```bash
python3 scripts/build_inference_features.py \
  --input outputs/step8_validation/core_features_100.parquet \
  --input-kind raw_features \
  --output outputs/step8_validation/model_ready_100.parquet

python3 scripts/validate_inference_input.py \
  --input outputs/step8_validation/model_ready_100.parquet

python3 scripts/predict_purchase.py \
  --input outputs/step8_validation/model_ready_100.parquet \
  --output outputs/step8_validation/purchase_predictions_100.parquet
```

验收重点：输入输出行数一致、主键唯一、120个特征齐全、概率位于 `[0,1]`、阈值与模型配置一致，并生成预测摘要 JSON。

## 4. 步骤9质量检查

重点文件：

- `step9_evaluation_quality.json`：预测与标签匹配、主键、概率和阈值检查；
- `step9_explanation_quality.json`：SHAP样本量、输出完整性和解释检查；
- `step9_final_test_metrics.csv`：正式测试指标；
- `step9_confusion_matrix.csv`：TN、FP、FN、TP；
- `step9_ranking_metrics.csv`：Top-K排序效果。

验收原则：测试集只允许做一次最终评价；不得依据测试结果重新训练模型、筛选特征或调整阈值。

## 5. 当前正式结果口径

- 测试集：357,467行；
- PR-AUC：0.152862；
- ROC-AUC：0.945962；
- Precision：19.89%；
- Recall：27.36%；
- F1：23.04%；
- 混淆矩阵：TN 355,508、FP 1,027、FN 677、TP 255。
