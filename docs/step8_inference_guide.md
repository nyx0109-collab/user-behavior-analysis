# 步骤8：模型推理与本地部署说明

## 冻结规范

- 正式模型：Step 6 XGBoost Baseline
- 模型版本：`xgboost_undersampling_7d_v1`
- 输入粒度：`user_id + item_id`
- 输入特征：120个，顺序固定
- 预测目标：未来7天是否购买
- 固定决策阈值：`0.9146966338157654`（展示为`0.914697`）
- 模型选择和阈值均来自验证集；步骤8不读取测试标签，也不重新训练模型

## 输入边界

步骤8支持“已完成用户—商品特征工程”的数据，不会从五字段原始行为日志重新计算SVD、目标编码和全部时序聚合特征。原因是这些计算需要步骤3—5保存的拟合映射和特征生成状态。当前封装不会在新数据上重新拟合这些对象，以免产生训练—推理偏差或数据泄漏。

输入支持两种状态：

1. `raw_features`：已有120个原始特征，脚本按训练集参数执行Z-score或保持0/1；
2. `model_ready`：特征已经使用步骤5参数转换完成，仅校验名称、顺序和数值。

两个主键字段必须是`user_id`和`item_id`。输入不得包含购买标签，主键不得重复，120个特征必须全部为有限数值。

## 目录

```text
scripts/
├── freeze_model_spec.py
├── build_inference_features.py
├── validate_inference_input.py
└── predict_purchase.py
config/
├── feature_columns.json
├── feature_preprocessing.json
└── inference_config.json
models/
└── xgboost_undersampling_7d_v1.joblib
```

## 运行

先把原始特征转成模型输入：

```bash
python scripts/build_inference_features.py \
  --input data/new/user_item_raw_features.parquet \
  --input-kind raw_features \
  --output outputs/step8/model_ready_features.parquet
```

如果输入已经是步骤5口径的标准化特征，将`raw_features`改为`model_ready`。

再运行预测：

```bash
python scripts/predict_purchase.py \
  --input outputs/step8/model_ready_features.parquet \
  --output outputs/step8/purchase_predictions.parquet
```

输出字段包括主键、购买概率、购买判断、模型版本、特征截止时间、预测窗口和固定阈值。脚本还会生成同名的`.summary.json`运行摘要。

## 时间泄漏检查

如果输入表保存了特征计算所用的最后行为时间，可增加：

```bash
python scripts/build_inference_features.py \
  --input data/new/user_item_raw_features.parquet \
  --input-kind raw_features \
  --event-time-column max_source_event_time \
  --output outputs/step8/model_ready_features.parquet
```

任何晚于冻结截止时间的记录都会被拒绝。实际部署到新预测批次时，应在上游特征工程中将截止时间参数化，并保证全部聚合窗口只读取该批次截止时间之前的数据。

## 步骤9衔接

步骤9只需把封存测试集的模型输入特征交给同一个`predict_purchase.py`。测试集标签只在预测完成后用于评价；不得用测试结果重新修改模型、特征或阈值。
