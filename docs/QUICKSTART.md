# 五分钟复用指南

## 适用范围

本指南用于复用已经训练完成的购买预测模型。输入粒度为一行一个 `user_id + item_id`，预测目标是未来7天是否购买。

仓库支持两种输入：

- `raw_features`：已经完成上游特征工程，但尚未按训练集参数标准化的120个特征；
- `model_ready`：已经完成步骤5预处理、字段名称和顺序与模型完全一致的120个特征。

仓库暂不支持把只有 `time、user_id、item_id、item_category、behavior_type` 的原始行为日志直接送入模型。原始日志仍需先运行步骤1—5特征工程。

## 1. 获取代码

```bash
git clone git@github.com:nyx0109-collab/user-behavior-analysis.git
cd user-behavior-analysis
```

## 2. 创建独立环境

推荐使用 Python 3.12 或项目已经验证可用的Python版本：

```bash
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install --upgrade pip
python3 -m pip install -r requirements-step8.txt
```

## 3. 一键运行演示

```bash
python3 scripts/run_inference_demo.py
```

脚本会自动完成：

1. 读取 `examples/sample_raw_features.csv`；
2. 使用训练集冻结参数完成特征转换；
3. 校验120个特征、主键和数值；
4. 加载正式XGBoost模型并验证SHA-256；
5. 生成购买概率和固定阈值判断。

输出位于：

```text
outputs/inference_demo/model_ready_features.csv
outputs/inference_demo/purchase_predictions.csv
outputs/inference_demo/purchase_predictions.csv.summary.json
```

## 4. 运行自动化测试

```bash
python3 -m pytest tests/test_step8_inference.py tests/test_end_to_end_inference.py -v
```

前两个测试检查重复主键和非有限值，端到端测试真实加载正式模型，并检查输出行数、主键、概率范围、预测值、模型版本和运行摘要。

## 5. 换成自己的特征数据

自己的CSV或Parquet必须包含：

- `user_id`；
- `item_id`；
- `config/feature_columns.json` 中按相同顺序排列的120个特征。

如果是未标准化特征：

```bash
python3 scripts/build_inference_features.py \
  --input data/new/my_raw_features.csv \
  --input-kind raw_features \
  --output outputs/my_model_ready.csv

python3 scripts/predict_purchase.py \
  --input outputs/my_model_ready.csv \
  --output outputs/my_predictions.csv
```

如果已经完成步骤5预处理，把 `--input-kind` 改为 `model_ready`。

## 6. 输出解释

- `purchase_probability`：模型输出的购买倾向分数；
- `predicted_purchase`：是否达到冻结阈值 `0.9146966338157654`；
- `model_version`：正式模型版本；
- `prediction_horizon_days`：预测窗口7天；
- `decision_threshold`：训练/验证阶段确定并冻结的阈值。

由于训练使用1:5随机欠采样，`purchase_probability` 更适合作为排序和固定阈值决策分数，不应直接解释成未经校准的真实购买发生率。
