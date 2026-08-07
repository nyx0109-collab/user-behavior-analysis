# Notebook运行顺序

## 正式顺序

```text
01_data_loading_and_quality.ipynb
02_intermediate_tables.ipynb
03_feature_engineering.ipynb
04_feature_preprocessing.ipynb
05a_sample_and_base_features_7d.ipynb
05b_advanced_features_7d.ipynb
05c_preprocessing_and_sampling_7d.ipynb
06_model_selection_baseline.ipynb
07_model_training_tuning_fusion.ipynb
```

## 每本Notebook的职责

| 文件 | 单一职责 | 依赖的上一步产出 |
|---|---|---|
| 01 | 原始数据读取、质量检查和标准化 | 原始CSV |
| 02 | 用户、商品、品类、时间和用户—商品中间表 | 标准化Parquet |
| 03 | 多窗口、生命周期、偏好、SVD、关联规则等特征 | 步骤1—2产出 |
| 04 | 1天旧版本的字段识别、编码和筛选，作为过程留档 | 步骤3宽表和标签 |
| 05a | 正式7天标签、候选样本、基础特征和SVD向量 | 标准化Parquet |
| 05b | 7天SVD匹配、关联规则和最终特征宽表 | 步骤5a持久化文件 |
| 05c | 7:2:1切分、无泄漏编码、三层筛选、标准化和采样 | 步骤5b宽表和标签 |
| 06 | 五类模型基线比较 | 步骤5c模型输入 |
| 07 | 调参、融合、Stacking、Bootstrap和最终选择 | 步骤6结果 |

## 运行原则

1. 从仓库根目录启动Jupyter，或直接打开 `notebooks/` 下文件；公共初始化会自动定位项目根目录。
2. 不要跳过前置Notebook，除非对应Parquet产出已经存在且通过质量检查。
3. 05a、05b、05c虽然属于同一个业务步骤，但被拆开是为了降低内核状态依赖和单文件长度。
4. 每本Notebook运行结束后先确认断言和输出路径，再继续下一本。
5. 原长Notebook保存到 `notebooks/archive/01_data_loading_full.ipynb`，只用于追溯，不再作为正式运行入口。

## 拆分追溯

`notebook_split_manifest.csv` 记录每个新Notebook对应的原始单元范围、单元数量和文件大小。每个保留单元的metadata还包含 `original_cell_index`。
