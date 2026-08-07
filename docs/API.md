# 推理接口说明（CLI API）

## 1. 接口定位

本项目目前提供的是本地命令行推理接口，不是 HTTP/REST 服务。预测对象的粒度为一行一个 `user_id + item_id`，目标是预测该用户未来 7 天是否购买该商品。

正式模型为 `models/xgboost_undersampling_7d_v1.joblib`，输入特征固定为 120 个，决策阈值固定为 `0.9146966338157654`。模型、特征顺序、预处理参数和阈值均在训练/验证阶段冻结，推理时不得重新拟合。

## 2. 输入接口

支持 Parquet 和 CSV。必需字段如下：

- `user_id`：用户主键；
- `item_id`：商品主键；
- 120 个模型特征：名称和顺序见 `config/feature_columns.json`；
- 可选事件时间字段：用于检查是否晚于特征冻结时间。

输入不得包含重复的用户—商品主键、缺失特征、NaN 或无穷值。

## 3. 特征转换接口

```bash
python3 scripts/build_inference_features.py \
  --input data/new/user_item_raw_features.parquet \
  --input-kind raw_features \
  --output outputs/step8/model_ready_features.parquet
```

`--input-kind`：

- `raw_features`：已有 120 个原始特征，脚本按训练集保存的参数进行变换；
- `model_ready`：已经按步骤5口径完成预处理，仅进行结构和数值校验。

注意：该接口不会直接把五字段原始行为日志转换成全部120个特征。SVD、目标编码、时序聚合等仍由上游特征工程生成。

## 4. 输入校验接口

```bash
python3 scripts/validate_inference_input.py \
  --input outputs/step8/model_ready_features.parquet \
  --report outputs/step8/input_validation.json
```

校验内容包括字段完整性、特征顺序、主键重复、非有限值和可选的时间泄漏检查。校验失败时脚本以非零状态退出，不继续预测。

## 5. 预测接口

```bash
python3 scripts/predict_purchase.py \
  --input outputs/step8/model_ready_features.parquet \
  --output outputs/step8/purchase_predictions.parquet
```

输出主要字段：

- `user_id`、`item_id`；
- `purchase_probability`：未来7天购买概率/排序分数；
- `predicted_purchase`：是否达到冻结阈值；
- `model_version`；
- `prediction_horizon_days`；
- `decision_threshold`。

同时生成同名 `.summary.json`，记录行数、预测正例数、概率范围、模型版本和阈值。

## 6. 最终评估接口

```bash
python3 scripts/evaluate_step9.py \
  --predictions outputs/step9_evaluation/test_predictions.parquet \
  --labels data/processed/step5_7d/candidate_purchase_labels_7d_v1.parquet \
  --output-dir outputs/step9_evaluation
```

步骤9只把冻结预测与封存测试标签连接并计算指标，不在测试集重新选择特征、模型或阈值。

## 7. SHAP解释接口

```bash
python3 scripts/explain_step9.py \
  --features outputs/step9_evaluation/test_model_ready.parquet \
  --labeled-predictions outputs/step9_evaluation/step9_labeled_predictions.parquet \
  --model models/xgboost_undersampling_7d_v1.joblib \
  --config-dir config \
  --output-dir outputs/step9_evaluation \
  --shap-sample-size 20000
```

该接口生成全局特征重要性、蜂群图数据、典型样本解释、错误样本汇总与解释质量检查。
