# 代码目录与步骤对应关系

```text
user-behavior-analysis/
├── config/                  # 特征、预处理和推理冻结配置
├── data/                    # 原始数据与处理后数据（大文件默认不入库）
├── docs/                    # API、测试、目录、分支和使用说明
├── models/                  # 正式冻结模型
├── notebooks/               # 步骤1—7探索、特征和训练Notebook
├── outputs/                 # 可复现输出与小型验收样本
├── reports/                 # 各步骤报告、指标和质量检查
├── scripts/                 # 步骤8—9可直接运行的脚本
├── sql/                     # 从Notebook拆出的DuckDB SQL
├── src/                     # 可复用Python公共函数
├── tests/                   # 自动化测试
├── requirements.txt         # 步骤1—7依赖
└── requirements-step8.txt   # 步骤8—9推理依赖
```

## 步骤与文件

| 步骤 | 主要任务 | 主要位置 |
|---|---|---|
| 1 | 读取、标准化和数据质量检查 | `notebooks/01_data_loading.ipynb`、`src/data_loader.py` |
| 2 | 用户、商品、品类、时间和用户—商品中间表 | Notebook、`sql/step2_intermediate_tables.sql` |
| 3 | 多窗口、偏好、SVD、关联规则等特征 | Notebook、`sql/step3_feature_engineering.sql` |
| 4 | 字段角色、目标编码和初步筛选 | Notebook、`reports/step4_*` |
| 5 | 7天标签、时间切分、120特征和标准化 | Notebook、`sql/step5_sample_construction.sql`、`reports/step5_7d/` |
| 6 | 五类模型基线比较 | `notebooks/06_model_selection_baseline.ipynb` |
| 7 | Optuna、融合、Stacking、Bootstrap与最终选择 | `notebooks/07_model_training_tuning_fusion.ipynb` |
| 8 | 冻结配置、校验、特征转换和批量预测 | `scripts/`、`config/`、`src/inference_common.py` |
| 9 | 正式测试评估、SHAP和错误分析 | `scripts/evaluate_step9.py`、`scripts/explain_step9.py` |

## 分类原则

- 可执行流程放 `scripts/`；
- 多脚本共用的函数放 `src/`；
- 参数和冻结规范放 `config/`；
- SQL放 `sql/`，不再只埋在Notebook中；
- 测试代码放 `tests/`；
- 使用方法放 `docs/`；
- 指标、质量检查和轻量结果放 `reports/`；
- 大型可再生中间数据不直接提交Git。
