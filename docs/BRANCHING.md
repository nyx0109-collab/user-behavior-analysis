# 分支管理说明

## 当前分支

本次步骤8、步骤9和交付文档在以下功能分支整理：

```text
feature/step8-step9-delivery
```

`main` 保持为稳定、可展示的版本。在功能分支完成文件分类、测试和审查后，再合并到 `main`。

## 分支命名

- `feature/<name>`：新增功能，如推理封装、Tableau数据源；
- `fix/<name>`：修复代码或数据口径；
- `docs/<name>`：只修改文档；
- `experiment/<name>`：模型实验，不保证合并；
- `release/<version>`：需要独立发布时使用。

## 推荐流程

```bash
git switch main
git pull origin main
git switch -c feature/任务名称
# 修改、测试、提交
git push -u origin feature/任务名称
```

提交合并前至少确认：

1. `git status` 中没有临时压缩包或中文中转目录；
2. 不包含 `.DS_Store`、`__pycache__`、Notebook checkpoint；
3. 单元测试通过；
4. 文档中的模型、阈值和指标与结果文件一致；
5. 大文件符合GitHub限制，且可再生数据没有重复提交；
6. 通过 Pull Request 审查后再合并 `main`。

## 本次建议提交拆分

1. `feat: add frozen step8 inference pipeline`
2. `eval: add step9 final evaluation and SHAP outputs`
3. `docs: add API testing SQL and repository guides`

如果时间紧，可以合并为一次完整交付提交，但仍应保留当前功能分支，不直接在 `main` 上堆叠未检查文件。
