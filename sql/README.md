# SQL目录说明

本目录保存从正式Notebook中拆出的 DuckDB SQL，便于导师单独审查数据加工逻辑。

- `step2_intermediate_tables.sql`：用户、商品、品类、时间和用户—商品中间表；
- `step3_feature_engineering.sql`：多时间窗口、偏好、SVD、关联规则等特征；
- `step5_sample_construction.sql`：7天标签、候选样本、时间切分和质量检查。

这些SQL来自 `notebooks/01_data_loading.ipynb` 的真实查询。Notebook使用 Python f-string 注入路径和日期，因此SQL文件中保留了 `{...}` 占位符。它们用于代码审查和复现逻辑；直接运行前，需要由Notebook或执行脚本替换相应路径、表名和时间参数。

模型训练、推理和SHAP主要由Python库完成，因此步骤6—9没有为了形式而伪造SQL。
