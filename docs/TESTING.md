# 测试与验收说明

## 1. 安装依赖

```bash
python3 -m pip install -r requirements-step8.txt
```

`requirements-step8.txt` 已包含 `pytest`。建议使用项目独立虚拟环境和兼容的Python版本。

## 2. 运行全部推理测试

```bash
python3 -m pytest tests/test_step8_inference.py tests/test_end_to_end_inference.py -v
```

测试分为两层：

1. 输入校验测试：重复 `user_id + item_id` 主键必须被拒绝，NaN或无穷值必须被拒绝；
2. 端到端测试：读取版本化示例、转换120个特征、验证模型哈希、加载正式XGBoost模型并产生预测。

端到端测试检查：

- 输入输出行数一致；
- 用户—商品主键不重复；
- 预测概率位于 `[0,1]`；
- 分类结果只能为0或1；
- 模型版本是 `xgboost_undersampling_7d_v1`；
- 摘要文件与预测结果一致；
- 推理过程没有使用测试标签。

## 3. 手工运行复用演示

```bash
python3 scripts/run_inference_demo.py
```

验收文件：

```text
outputs/inference_demo/model_ready_features.csv
outputs/inference_demo/purchase_predictions.csv
outputs/inference_demo/purchase_predictions.csv.summary.json
```

## 4. 步骤9质量检查

- `step9_evaluation_quality.json`：预测与标签匹配、主键、概率和阈值检查；
- `step9_explanation_quality.json`：SHAP样本量、输出完整性和解释检查；
- `step9_final_test_metrics.csv`：正式测试指标；
- `step9_confusion_matrix.csv`：TN、FP、FN、TP；
- `step9_ranking_metrics.csv`：Top-K排序效果。

测试集只用于一次最终评价，不得依据测试结果重新训练模型、筛选特征或调整阈值。

## 5. 当前正式结果口径

- 测试集：357,467行；
- PR-AUC：0.152862；
- ROC-AUC：0.945962；
- Precision：19.89%；
- Recall：27.36%；
- F1：23.04%；
- 混淆矩阵：TN 355,508、FP 1,027、FN 677、TP 255。
