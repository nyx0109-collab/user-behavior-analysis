# 代码目录与步骤对应关系

```text
user-behavior-analysis/
├── config/                  # 特征、预处理和推理冻结配置
├── data/                    # 原始数据与处理后数据（大文件默认不入库）
├── docs/                    # 快速开始、API、测试、目录和分支说明
├── examples/                # 可版本化的小型演示输入
├── models/                  # 正式冻结模型
├── notebooks/               # 步骤1—7探索、特征和训练Notebook
├── outputs/                 # 运行生成的输出，通常不入库
├── reports/                 # 各步骤报告、指标和质量检查
├── scripts/                 # 步骤8—9入口和一键演示脚本
├── sql/                     # 从Notebook拆出的DuckDB SQL
├── src/                     # 可复用Python公共函数
├── tests/                   # 输入校验和端到端测试
├── requirements.txt         # 步骤1—7依赖
└── requirements-step8.txt   # 可复用推理与测试依赖
```

## 步骤与文件

| 步骤 | 主要任务 | 主要位置 |
|---|---|---|
| 1 | 读取、标准化和数据质量检查 | `notebooks/01_data_loading.ipynb`、`src/data_loader.py` |
| 2 | 用户、商品、品类、时间和用户—商品中间表 | Notebook、`sql/step2_intermediate_tables.sql` |
| 3 | 多窗口、偏好、SVD、关联规则等特征 | Notebook、`sql/step3_feature_engineering.sql` |
| 4 | 字段角色、目标编码和初步筛选 | Notebook、`reports/step4_*` |
| 5 | 7天标签、时间切分、120特征和标准化 | Notebook、`sql/step5_sample_construction.sql` |
| 6 | 五类模型基线比较 | `notebooks/06_model_selection_baseline.ipynb` |
| 7 | Optuna、融合、Stacking、Bootstrap与最终选择 | `notebooks/07_model_training_tuning_fusion.ipynb` |
| 8 | 冻结配置、校验、特征转换和批量预测 | `scripts/`、`config/`、`src/inference_common.py` |
| 9 | 正式测试评估、SHAP和错误分析 | `scripts/evaluate_step9.py`、`scripts/explain_step9.py` |

## 直接复用入口

- 演示输入：`examples/sample_raw_features.csv`；
- 一键运行：`scripts/run_inference_demo.py`；
- 公共能力：`src/inference_common.py`；
- 输入校验测试：`tests/test_step8_inference.py`；
- 正式模型端到端测试：`tests/test_end_to_end_inference.py`；
- 操作说明：`docs/QUICKSTART.md`。

## 分类原则

- 可执行入口放 `scripts/`；
- 多脚本共用函数放 `src/`；
- 参数和冻结规范放 `config/`；
- 小型复现输入放 `examples/`；
- 测试代码放 `tests/`；
- 使用方法放 `docs/`；
- 指标和质量检查放 `reports/`；
- 大型可再生数据不直接提交Git。
