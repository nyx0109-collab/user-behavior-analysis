# Notebook拆分与验证说明

## 拆分目的

原 `01_data_loading.ipynb` 同时承担步骤1—5，包含180个单元，既有正式主流程，也有质量检查、重启恢复和7天版本修正。单文件过长会增加阅读、复现和Git审查难度。

本次将其拆为7本职责明确的Notebook：步骤1—4各一本，正式步骤5按“基础特征、高级特征、预处理与采样”拆为05a、05b、05c。原06、07保持不变。

## 保留策略

- 原0—177号非空有效单元全部保留且仅出现一次；
- 原178、179号空单元省略；
- 所有历史执行输出清空，减少Git体积；
- 每个原单元记录 `original_cell_index`，可以反查原长Notebook；
- 原长Notebook移动到 `notebooks/archive/01_data_loading_full.ipynb`，不直接删除。

## 为独立运行做的最小修正

1. 每本Notebook增加公共初始化，自动查找项目根目录并统一工作目录；
2. 05b增加DuckDB视图恢复，从05a已保存的Parquet恢复依赖；
3. 05c增加独立DuckDB连接；
4. 修复原单元68缺失的f-string前缀；
5. 将原单元164从误设的Markdown恢复为Python代码，并移除本机绝对路径；
6. 修复原单元176把 `{PROJECT_ROOT}` 当普通字符串使用的问题。

没有改变标签窗口、特征公式、筛选标准、模型输入或正式指标口径。

## 已完成验证

- Notebook JSON结构全部通过校验；
- 178个有效原单元覆盖率100%；
- 无遗漏单元；
- 无重复单元；
- 156个普通Python代码单元通过语法解析；
- 含Jupyter magic或shell语法的单元保留，由Jupyter内核运行。

## 尚需本机执行验证

当前拆分环境没有项目完整的12,256,906行原始数据和全部中间Parquet，因此没有在云端重新执行步骤1—5。合并前应在项目Mac环境按顺序运行，或至少逐本验证其前置产出存在并运行关键恢复单元。

执行完整验证可使用：

```bash
python3 -m jupyter nbconvert --execute --to notebook --inplace \
  notebooks/01_data_loading_and_quality.ipynb
```

后续Notebook同理。步骤3和步骤5计算量较大，应预留内存、磁盘和运行时间。
