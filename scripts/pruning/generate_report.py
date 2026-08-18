#!/usr/bin/env python3
"""生成剪枝实验报告 - 纯HTML+CSS可视化，无需matplotlib"""

import json
import pandas as pd
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parents[2]
REPORTS_DIR = PROJECT_ROOT / "reports/pruning"

# 加载数据
df = pd.read_csv(REPORTS_DIR / "pruning_comparison.csv")
with open(REPORTS_DIR / "experiment_report.json", "r", encoding="utf-8") as f:
    report = json.load(f)

baseline = df[df["pruning_type"] == "baseline"].iloc[0]
tree_df = df[df["pruning_type"] == "tree_count"].copy()
struct_df = df[df["pruning_type"] == "structure"].copy()
feature_df = df[df["pruning_type"] == "feature"].copy()

baseline_metrics = report["baseline_metrics"]
exp_info = report["experiment_info"]

# 特征重要性
try:
    imp_df = pd.read_csv(REPORTS_DIR / "training_feature_importance.csv")
    top20 = imp_df.head(20)
    max_imp = top20["importance"].max()
except:
    top20 = pd.DataFrame()
    max_imp = 1

# 生成CSS柱状图数据
def bar_chart_html(items, max_val, color="#4C78A8", height=30):
    """生成CSS柱状图HTML"""
    html = '<div style="display:flex;align-items:center;gap:8px;margin:4px 0;">'
    for label, val in items:
        pct = (val / max_val * 100) if max_val > 0 else 0
        html += f'''
        <div style="flex:1;text-align:center;">
            <div style="background:{color};height:{height}px;width:{pct:.1f}%;margin:0 auto;border-radius:4px 4px 0 0;min-width:2px;"></div>
            <div style="font-size:11px;color:#666;margin-top:4px;">{label}</div>
            <div style="font-size:10px;color:#999;">{val:.3f}</div>
        </div>'''
    html += '</div>'
    return html

# 横向柱状图（特征重要性）
def hbar_chart_html(items, max_val, color="#4C78A8"):
    html = ''
    for label, val in items:
        pct = (val / max_val * 100) if max_val > 0 else 0
        html += f'''
        <div style="display:flex;align-items:center;margin:3px 0;">
            <div style="width:180px;font-size:12px;text-align:right;padding-right:10px;color:#333;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;">{label}</div>
            <div style="flex:1;background:#f0f0f0;border-radius:3px;height:18px;position:relative;">
                <div style="background:{color};height:100%;width:{pct:.1f}%;border-radius:3px;"></div>
                <span style="position:absolute;left:8px;top:0;font-size:10px;color:#fff;line-height:18px;">{val:.2f}</span>
            </div>
        </div>'''
    return html

# 对比卡片
def comparison_card(title, baseline_val, pruned_val, unit="", higher_is_better=True):
    diff = pruned_val - baseline_val
    pct = (diff / baseline_val * 100) if baseline_val != 0 else 0
    if higher_is_better:
        good = diff >= 0
    else:
        good = diff <= 0
    color = "#54A24B" if good else "#E45756"
    arrow = "↑" if (higher_is_better and good) or (not higher_is_better and not good) else "↓"
    
    return f'''
    <div style="background:#f8f9fa;border-radius:8px;padding:15px;margin:8px;display:inline-block;min-width:180px;text-align:center;vertical-align:top;">
        <div style="font-size:12px;color:#666;margin-bottom:8px;">{title}</div>
        <div style="font-size:13px;color:#999;text-decoration:line-through;">{baseline_val:.4f}{unit}</div>
        <div style="font-size:22px;font-weight:bold;color:{color};margin:4px 0;">{pruned_val:.4f}{unit}</div>
        <div style="font-size:13px;color:{color};font-weight:600;">{arrow} {abs(pct):.1f}%</div>
    </div>'''

# 生成HTML
html_content = f'''<!DOCTYPE html>
<html lang="zh-CN">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>XGBoost 模型剪枝实验报告</title>
    <style>
        * {{ margin: 0; padding: 0; box-sizing: border-box; }}
        body {{
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang SC", "Microsoft YaHei", sans-serif;
            line-height: 1.6;
            color: #333;
            background: #f5f7fa;
            padding: 20px;
        }}
        .container {{
            max-width: 1000px;
            margin: 0 auto;
            background: white;
            padding: 40px;
            border-radius: 12px;
            box-shadow: 0 2px 12px rgba(0,0,0,0.08);
        }}
        h1 {{
            font-size: 28px;
            color: #1a1a2e;
            margin-bottom: 8px;
            border-bottom: 3px solid #4C78A8;
            padding-bottom: 12px;
        }}
        .subtitle {{
            color: #666;
            font-size: 14px;
            margin-bottom: 30px;
        }}
        h2 {{
            font-size: 20px;
            color: #1a1a2e;
            margin: 35px 0 15px 0;
            padding-left: 12px;
            border-left: 4px solid #4C78A8;
        }}
        h3 {{
            font-size: 16px;
            color: #333;
            margin: 20px 0 10px 0;
        }}
        p {{ margin-bottom: 12px; }}
        table {{
            width: 100%;
            border-collapse: collapse;
            margin: 15px 0;
            font-size: 14px;
        }}
        th, td {{
            padding: 10px 12px;
            text-align: left;
            border-bottom: 1px solid #eee;
        }}
        th {{
            background: #f8f9fa;
            font-weight: 600;
            color: #444;
        }}
        tr:hover {{ background: #f8f9fa; }}
        .highlight {{ background: #e8f5e9 !important; }}
        .bad {{ color: #E45756; font-weight: 600; }}
        .good {{ color: #54A24B; font-weight: 600; }}
        .metric-grid {{
            display: flex;
            flex-wrap: wrap;
            gap: 10px;
            margin: 20px 0;
            justify-content: center;
        }}
        .metric-card {{
            background: #f8f9fa;
            border-radius: 8px;
            padding: 15px 20px;
            text-align: center;
            min-width: 130px;
            flex: 1;
            max-width: 160px;
        }}
        .metric-value {{
            font-size: 24px;
            font-weight: bold;
            color: #4C78A8;
        }}
        .metric-label {{
            font-size: 12px;
            color: #666;
            margin-top: 4px;
        }}
        .chart-container {{
            background: #fafbfc;
            border-radius: 8px;
            padding: 20px;
            margin: 15px 0;
            border: 1px solid #eee;
        }}
        .chart-title {{
            font-size: 14px;
            font-weight: 600;
            color: #444;
            margin-bottom: 15px;
            text-align: center;
        }}
        .info-box {{
            background: #e3f2fd;
            border-left: 4px solid #2196F3;
            padding: 15px 20px;
            margin: 15px 0;
            border-radius: 0 8px 8px 0;
        }}
        .success-box {{
            background: #e8f5e9;
            border-left: 4px solid #4CAF50;
            padding: 15px 20px;
            margin: 15px 0;
            border-radius: 0 8px 8px 0;
        }}
        .warning-box {{
            background: #fff3e0;
            border-left: 4px solid #FF9800;
            padding: 15px 20px;
            margin: 15px 0;
            border-radius: 0 8px 8px 0;
        }}
        ul {{ margin-left: 20px; margin-bottom: 12px; }}
        li {{ margin-bottom: 6px; }}
        .footer {{
            margin-top: 40px;
            padding-top: 20px;
            border-top: 1px solid #eee;
            color: #999;
            font-size: 12px;
            text-align: center;
        }}
        .tag {{
            display: inline-block;
            padding: 2px 8px;
            border-radius: 12px;
            font-size: 12px;
            font-weight: 600;
        }}
        .tag-success {{ background: #e8f5e9; color: #2e7d32; }}
        .tag-warning {{ background: #fff3e0; color: #e65100; }}
        .tag-danger {{ background: #ffebee; color: #c62828; }}
        code {{
            background: #f5f5f5;
            padding: 2px 6px;
            border-radius: 4px;
            font-size: 13px;
            color: #e91e63;
        }}
        .comparison-section {{
            text-align: center;
            margin: 20px 0;
        }}
    </style>
</head>
<body>
    <div class="container">
        <h1>XGBoost 模型剪枝实验报告</h1>
        <p class="subtitle">实验日期：{exp_info['date']} | 数据规模：{exp_info['sample_size']:,} 样本 | 特征数：{exp_info['feature_count']}</p>

        <h2>一、实验概述</h2>
        <p>本实验对 XGBoost 推荐模型进行<strong>三类剪枝实验</strong>，目标是在保证预测性能（PR-AUC下降不超过1%）的前提下，减少模型体积、提升推理速度。</p>

        <div class="info-box">
            <strong>剪枝合格标准：</strong>
            <ul>
                <li>验证集 PR-AUC 相对下降 ≤ <strong>1%</strong></li>
                <li>模型体积减少 ≥ <strong>20%</strong></li>
                <li>推理速度提升 ≥ <strong>15%</strong></li>
            </ul>
        </div>

        <h2>二、基线模型（剪枝前）</h2>
        <div class="metric-grid">
            <div class="metric-card">
                <div class="metric-value">{baseline_metrics['tree_count']}</div>
                <div class="metric-label">树数量</div>
            </div>
            <div class="metric-card">
                <div class="metric-value">{baseline_metrics['total_nodes']:,}</div>
                <div class="metric-label">总节点数</div>
            </div>
            <div class="metric-card">
                <div class="metric-value">{baseline_metrics['model_size_mb']:.2f}</div>
                <div class="metric-label">模型大小 (MB)</div>
            </div>
            <div class="metric-card">
                <div class="metric-value">{baseline_metrics['pr_auc']:.4f}</div>
                <div class="metric-label">PR-AUC</div>
            </div>
            <div class="metric-card">
                <div class="metric-value">{baseline_metrics['roc_auc']:.4f}</div>
                <div class="metric-label">ROC-AUC</div>
            </div>
            <div class="metric-card">
                <div class="metric-value">{baseline_metrics['inference_time']*1000:.1f}ms</div>
                <div class="metric-label">推理时间</div>
            </div>
        </div>

        <h3>基线模型参数</h3>
        <table>
            <tr><th>参数</th><th>值</th><th>说明</th></tr>
            <tr><td><code>max_depth</code></td><td>6</td><td>树最大深度</td></tr>
            <tr><td><code>n_estimators</code></td><td>300 (early stopping后 {baseline_metrics['tree_count']} 棵)</td><td>树数量</td></tr>
            <tr><td><code>learning_rate</code></td><td>0.1</td><td>学习率</td></tr>
            <tr><td><code>gamma</code></td><td>0</td><td>最小分裂增益</td></tr>
            <tr><td><code>min_child_weight</code></td><td>1</td><td>叶节点最小样本权重</td></tr>
            <tr><td><code>reg_alpha</code></td><td>0</td><td>L1正则化</td></tr>
            <tr><td><code>reg_lambda</code></td><td>1</td><td>L2正则化</td></tr>
        </table>

        <h2>三、实验结果总览</h2>
        
        <div class="chart-container">
            <div class="chart-title">三类剪枝方法效果对比（PR-AUC变化 vs 体积减少）</div>
            <div style="position:relative;height:250px;padding:20px 0;">
                <!-- 坐标轴 -->
                <div style="position:absolute;left:60px;right:20px;top:20px;bottom:40px;border-left:2px solid #ccc;border-bottom:2px solid #ccc;">
                    <!-- 合格区域 -->
                    <div style="position:absolute;left:0;top:0;width:80%;height:50%;background:rgba(76,175,80,0.08);border-right:1px dashed #4CAF50;border-bottom:1px dashed #4CAF50;">
                        <span style="position:absolute;top:5px;right:5px;font-size:11px;color:#4CAF50;">合格区域</span>
                    </div>
'''

# 散点数据点
scatter_points = []
for _, row in df.iterrows():
    x = row["size_reduction_pct"]  # 体积减少%
    y = -row["pr_auc_relative_drop_pct"]  # PR-AUC变化（负值=提升）
    color = {
        "baseline": "#333333",
        "tree_count": "#4C78A8",
        "structure": "#54A24B",
        "feature": "#E45756",
    }[row["pruning_type"]]
    marker = "★" if row["pruning_type"] == "baseline" else ("●" if row["accepted"] else "✕")
    scatter_points.append((x, y, color, marker, row["candidate_name"]))

# 归一化坐标
max_x = 60  # 体积减少最大60%
max_y = 6   # PR-AUC变化范围 -5% 到 +1%

for x, y, color, marker, name in scatter_points:
    # x: 0-100% (left to right)
    # y: -5% to +1% (bottom to top)
    left_pct = (x / max_x) * 100
    bottom_pct = ((y + 5) / 6) * 100  # -5到+1映射到0-100%
    
    html_content += f'''
                    <div style="position:absolute;left:{left_pct:.1f}%;bottom:{bottom_pct:.1f}%;transform:translate(-50%,50%);">
                        <span style="color:{color};font-size:18px;">{marker}</span>
                        <div style="font-size:10px;color:#666;white-space:nowrap;margin-top:2px;">{name}</div>
                    </div>'''

html_content += f'''
                </div>
                <!-- Y轴标签 -->
                <div style="position:absolute;left:0;top:20px;bottom:40px;width:55px;display:flex;flex-direction:column;justify-content:space-between;font-size:11px;color:#666;text-align:right;padding-right:5px;">
                    <span>+1%</span>
                    <span>-1%</span>
                    <span>-3%</span>
                    <span>-5%</span>
                </div>
                <div style="position:absolute;left:0;top:5px;width:55px;text-align:right;font-size:11px;color:#666;padding-right:5px;">PR-AUC变化</div>
                <!-- X轴标签 -->
                <div style="position:absolute;left:60px;right:20px;bottom:10px;display:flex;justify-content:space-between;font-size:11px;color:#666;">
                    <span>0%</span>
                    <span>20%</span>
                    <span>40%</span>
                    <span>60%</span>
                </div>
                <div style="position:absolute;left:60px;right:20px;bottom:0;text-align:center;font-size:11px;color:#666;">体积减少比例</div>
            </div>
            <div style="text-align:center;margin-top:10px;font-size:12px;">
                <span style="color:#333;">★ 基线</span> &nbsp;
                <span style="color:#4C78A8;">● 树数量剪枝</span> &nbsp;
                <span style="color:#54A24B;">● 结构剪枝(合格)</span> &nbsp;
                <span style="color:#E45756;">✕ 特征剪枝(不合格)</span>
            </div>
        </div>

        <p>共测试了 <strong>13个</strong> 剪枝候选模型，其中 <span class="tag tag-success">3个合格</span>（均为结构剪枝）。</p>

        <h2>四、三类剪枝方法详细对比</h2>

        <div class="chart-container">
            <div class="chart-title">三类剪枝代表性候选对比</div>
            <div style="display:flex;gap:20px;margin-top:15px;">
                <!-- PR-AUC变化 -->
                <div style="flex:1;">
                    <div style="font-size:12px;color:#666;margin-bottom:8px;text-align:center;">PR-AUC 变化 (%)</div>
'''

# 三个方法的PR-AUC变化
pr_items = [
    ("树数量\n(90%)", tree_df[tree_df["candidate_name"] == "tree_90pct"]["pr_auc_relative_drop_pct"].values[0]),
    ("结构剪枝\n(d5)", struct_df[struct_df["candidate_name"] == "struct_d5_g0.1_mcw3"]["pr_auc_relative_drop_pct"].values[0]),
    ("特征剪枝\n(Top80)", feature_df[feature_df["candidate_name"] == "feature_top80"]["pr_auc_relative_drop_pct"].values[0]),
]

for label, val in pr_items:
    color = "#54A24B" if val <= 1 else "#E45756"
    # 负值（提升）向上，正值（下降）向下
    if val <= 0:
        height_pct = abs(val) / 5 * 100  # 最多提升5%
        html_content += f'''
                    <div style="flex:1;display:flex;flex-direction:column;align-items:center;">
                        <div style="font-size:11px;color:{color};font-weight:600;">{val:+.2f}%</div>
                        <div style="width:40px;background:{color};height:{height_pct:.0f}px;border-radius:4px 4px 0 0;"></div>
                        <div style="width:40px;height:60px;background:#f0f0f0;border-radius:0 0 4px 4px;"></div>
                        <div style="font-size:11px;color:#666;margin-top:5px;text-align:center;">{label.replace(chr(10),"<br>")}</div>
                    </div>'''
    else:
        height_pct = val / 10 * 100  # 最多下降10%
        html_content += f'''
                    <div style="flex:1;display:flex;flex-direction:column;align-items:center;">
                        <div style="width:40px;height:60px;background:#f0f0f0;border-radius:4px 4px 0 0;"></div>
                        <div style="width:40px;background:{color};height:{height_pct:.0f}px;border-radius:0 0 4px 4px;"></div>
                        <div style="font-size:11px;color:{color};font-weight:600;">+{val:.2f}%</div>
                        <div style="font-size:11px;color:#666;margin-top:5px;text-align:center;">{label.replace(chr(10),"<br>")}</div>
                    </div>'''

html_content += f'''
                </div>
                <!-- 体积减少 -->
                <div style="flex:1;">
                    <div style="font-size:12px;color:#666;margin-bottom:8px;text-align:center;">体积减少 (%)</div>
                    <div style="display:flex;align-items:flex-end;justify-content:space-around;height:140px;padding-bottom:30px;position:relative;">
                        <div style="position:absolute;left:0;right:0;top:40px;border-top:1px dashed #E45756;">
                            <span style="position:absolute;right:-5px;top:-8px;font-size:10px;color:#E45756;">20%线</span>
                        </div>
'''

size_items = [
    ("树数量\n(90%)", tree_df[tree_df["candidate_name"] == "tree_90pct"]["size_reduction_pct"].values[0]),
    ("结构剪枝\n(d5)", struct_df[struct_df["candidate_name"] == "struct_d5_g0.1_mcw3"]["size_reduction_pct"].values[0]),
    ("特征剪枝\n(Top80)", feature_df[feature_df["candidate_name"] == "feature_top80"]["size_reduction_pct"].values[0]),
]

for label, val in size_items:
    color = "#54A24B" if val >= 20 else "#E45756"
    height_pct = max(0, val) / 60 * 100  # 最多60%
    if val < 0:
        html_content += f'''
                        <div style="text-align:center;">
                            <div style="font-size:11px;color:#E45756;font-weight:600;">{val:.1f}%</div>
                            <div style="width:40px;background:#f0f0f0;height:100px;border-radius:4px;display:flex;align-items:flex-end;justify-content:center;">
                                <div style="width:100%;background:#E45756;height:{abs(val)/60*100:.0f}%;border-radius:0 0 4px 4px;"></div>
                            </div>
                            <div style="font-size:11px;color:#666;margin-top:5px;">{label.replace(chr(10),"<br>")}</div>
                        </div>'''
    else:
        html_content += f'''
                        <div style="text-align:center;">
                            <div style="font-size:11px;color:{color};font-weight:600;">{val:.1f}%</div>
                            <div style="width:40px;background:{color};height:{height_pct:.0f}px;border-radius:4px 4px 0 0;min-height:2px;"></div>
                            <div style="font-size:11px;color:#666;margin-top:5px;">{label.replace(chr(10),"<br>")}</div>
                        </div>'''

html_content += f'''
                    </div>
                </div>
                <!-- 速度提升 -->
                <div style="flex:1;">
                    <div style="font-size:12px;color:#666;margin-bottom:8px;text-align:center;">速度提升 (%)</div>
                    <div style="display:flex;align-items:flex-end;justify-content:space-around;height:140px;padding-bottom:30px;position:relative;">
                        <div style="position:absolute;left:0;right:0;top:90px;border-top:1px dashed #E45756;">
                            <span style="position:absolute;right:-5px;top:-8px;font-size:10px;color:#E45756;">15%线</span>
                        </div>
'''

speed_items = [
    ("树数量\n(90%)", tree_df[tree_df["candidate_name"] == "tree_90pct"]["speedup_pct"].values[0]),
    ("结构剪枝\n(d5)", struct_df[struct_df["candidate_name"] == "struct_d5_g0.1_mcw3"]["speedup_pct"].values[0]),
    ("特征剪枝\n(Top80)", feature_df[feature_df["candidate_name"] == "feature_top80"]["speedup_pct"].values[0]),
]

for label, val in speed_items:
    color = "#54A24B" if val >= 15 else "#E45756"
    height_pct = max(0, val) / 200 * 100  # 最多200%
    html_content += f'''
                        <div style="text-align:center;">
                            <div style="font-size:11px;color:{color};font-weight:600;">{val:.1f}%</div>
                            <div style="width:40px;background:{color};height:{height_pct:.0f}px;border-radius:4px 4px 0 0;min-height:2px;"></div>
                            <div style="font-size:11px;color:#666;margin-top:5px;">{label.replace(chr(10),"<br>")}</div>
                        </div>'''

html_content += f'''
                    </div>
                </div>
            </div>
        </div>

        <h3>4.1 树数量剪枝</h3>
        <p>通过 XGBoost 的 <code>iteration_range</code> 参数，只使用前 N 棵树进行预测，<strong>无需重新训练</strong>。</p>

        <div class="chart-container">
            <div class="chart-title">树数量剪枝：PR-AUC 随树数量变化</div>
            <div style="position:relative;height:200px;padding:20px 40px;">
                <div style="position:absolute;left:50px;right:20px;top:20px;bottom:40px;border-left:2px solid #ccc;border-bottom:2px solid #ccc;">
'''

# 树数量曲线
tree_ratios_pct = [25, 50, 75, 90, 100]
tree_pr_aucs = tree_df["validation_pr_auc"].values
min_auc = tree_pr_aucs.min() * 0.995
max_auc = tree_pr_aucs.max() * 1.005

# 画折线点
prev_x, prev_y = None, None
for i, (ratio, auc) in enumerate(zip(tree_ratios_pct, tree_pr_aucs)):
    x_pct = (ratio / 100) * 100
    y_pct = ((auc - min_auc) / (max_auc - min_auc)) * 100
    
    if prev_x is not None:
        html_content += f'''
                    <svg style="position:absolute;left:0;top:0;width:100%;height:100%;pointer-events:none;">
                        <line x1="{prev_x:.1f}%" y1="{100-prev_y:.1f}%" x2="{x_pct:.1f}%" y2="{100-y_pct:.1f}%" stroke="#4C78A8" stroke-width="2"/>
                    </svg>'''
    
    html_content += f'''
                    <div style="position:absolute;left:{x_pct:.1f}%;bottom:{y_pct:.1f}%;transform:translate(-50%,50%);">
                        <div style="width:10px;height:10px;background:#4C78A8;border-radius:50%;border:2px solid white;"></div>
                        <div style="font-size:10px;color:#666;white-space:nowrap;margin-top:5px;text-align:center;">{auc:.4f}</div>
                    </div>'''
    prev_x, prev_y = x_pct, y_pct

html_content += f'''
                </div>
                <div style="position:absolute;left:0;top:20px;bottom:40px;width:45px;display:flex;flex-direction:column;justify-content:space-between;font-size:10px;color:#666;text-align:right;padding-right:5px;">
                    <span>{max_auc:.4f}</span>
                    <span>{min_auc:.4f}</span>
                </div>
                <div style="position:absolute;left:50px;right:20px;bottom:10px;display:flex;justify-content:space-between;font-size:11px;color:#666;">
                    <span>25%</span><span>50%</span><span>75%</span><span>90%</span><span>100%</span>
                </div>
                <div style="position:absolute;left:50px;right:20px;bottom:0;text-align:center;font-size:11px;color:#666;">树数量比例</div>
            </div>
        </div>

        <table>
            <tr><th>树数量比例</th><th>树数量</th><th>PR-AUC</th><th>PR-AUC变化</th><th>体积减少</th><th>加速比</th><th>状态</th></tr>
'''

for _, row in tree_df.iterrows():
    status = '<span class="tag tag-success">合格</span>' if row["accepted"] else '<span class="tag tag-danger">不合格</span>'
    pr_change = f"{row['pr_auc_relative_drop_pct']:+.2f}%"
    pr_class = "good" if row["pr_auc_relative_drop_pct"] <= 1 else "bad"
    ratio = int(row["candidate_name"].split("_")[1].replace("pct", ""))
    html_content += f'''            <tr>
                <td>{ratio}%</td>
                <td>{int(row['tree_count'])}</td>
                <td>{row['validation_pr_auc']:.4f}</td>
                <td class="{pr_class}">{pr_change}</td>
                <td>{row['size_reduction_pct']:.1f}%</td>
                <td>{row['speedup_ratio']:.2f}x</td>
                <td>{status}</td>
            </tr>
'''

html_content += f'''        </table>

        <div class="warning-box">
            <strong>结论：</strong>树数量剪枝在90%树时PR-AUC仅下降0.9%（接近合格），但体积只减少10%，不满足20%的体积减少要求。
            原因是基线模型只有50棵树（early stopping提前停止），本身已经比较精简。
        </div>

        <h3>4.2 结构剪枝</h3>
        <p>通过调整 <code>max_depth</code>、<code>gamma</code>、<code>min_child_weight</code>、<code>reg_alpha</code>、<code>reg_lambda</code> 等正则化参数，重新训练更简单的模型。</p>

        <table>
            <tr><th>候选名称</th><th>max_depth</th><th>gamma</th><th>min_child_weight</th><th>reg_lambda</th><th>树数量</th><th>PR-AUC</th><th>PR-AUC变化</th><th>体积减少</th><th>加速比</th><th>状态</th></tr>
'''

for _, row in struct_df.iterrows():
    status = '<span class="tag tag-success">合格</span>' if row["accepted"] else '<span class="tag tag-danger">不合格</span>'
    pr_change = f"{row['pr_auc_relative_drop_pct']:+.2f}%"
    pr_class = "good" if row["pr_auc_relative_drop_pct"] <= 1 else "bad"
    row_class = "highlight" if row["accepted"] else ""
    html_content += f'''            <tr class="{row_class}">
                <td>{row['candidate_name']}</td>
                <td>{int(row.get('max_depth', 0))}</td>
                <td>{row.get('gamma', 0)}</td>
                <td>{int(row.get('min_child_weight', 0))}</td>
                <td>{row.get('reg_lambda', 0)}</td>
                <td>{int(row['tree_count'])}</td>
                <td>{row['validation_pr_auc']:.4f}</td>
                <td class="{pr_class}">{pr_change}</td>
                <td>{row['size_reduction_pct']:.1f}%</td>
                <td>{row['speedup_ratio']:.2f}x</td>
                <td>{status}</td>
            </tr>
'''

html_content += f'''        </table>

        <div class="success-box">
            <strong>结论：</strong>结构剪枝效果最好，3个候选全部满足标准，且PR-AUC反而提升了2%-4%。
            说明基线模型（max_depth=6）存在过拟合，更浅的树+更强的正则化泛化能力更好。
        </div>

        <h3>4.3 特征剪枝</h3>
'''

if len(top20) > 0:
    html_content += f'''
        <div class="chart-container">
            <div class="chart-title">Top 20 最重要特征 (Gain)</div>
            <div style="margin-top:10px;">
'''
    items = [(row["feature_name"], row["importance"]) for _, row in top20.iterrows()]
    html_content += hbar_chart_html(items, max_imp, "#4C78A8")
    html_content += '''
            </div>
        </div>
'''

html_content += f'''
        <p>基于训练集计算特征重要性（Gain），保留 Top N 个特征重新训练模型。</p>

        <table>
            <tr><th>特征数量</th><th>树数量</th><th>PR-AUC</th><th>PR-AUC变化</th><th>体积变化</th><th>加速比</th><th>状态</th></tr>
'''

for _, row in feature_df.iterrows():
    status = '<span class="tag tag-success">合格</span>' if row["accepted"] else '<span class="tag tag-danger">不合格</span>'
    pr_change = f"{row['pr_auc_relative_drop_pct']:+.2f}%"
    pr_class = "good" if row["pr_auc_relative_drop_pct"] <= 1 else "bad"
    size_change = f"{row['size_reduction_pct']:+.1f}%"
    html_content += f'''            <tr>
                <td>{int(row['feature_count'])}</td>
                <td>{int(row['tree_count'])}</td>
                <td>{row['validation_pr_auc']:.4f}</td>
                <td class="{pr_class}">{pr_change}</td>
                <td>{size_change}</td>
                <td>{row['speedup_ratio']:.2f}x</td>
                <td>{status}</td>
            </tr>
'''

html_content += f'''        </table>

        <div class="warning-box">
            <strong>结论：</strong>特征剪枝效果不理想。减少特征后，模型需要更多的树来补偿信息损失，
            导致模型体积反而增大（Top50特征时体积增加53%）。PR-AUC下降不大（0.3%-0.9%），但体积不达标。
        </div>

        <h2>五、最优方案推荐</h2>

        <div class="success-box">
            <strong>推荐方案：struct_d5_g0.1_mcw3（结构剪枝）</strong>
            <p style="margin-top:8px;">体积减半，性能反而提升，是性价比最高的剪枝方案。</p>
        </div>

        <div class="comparison-section">
'''

# 最优方案对比
best_struct = struct_df[struct_df["candidate_name"] == "struct_d5_g0.1_mcw3"].iloc[0]

html_content += comparison_card("树数量", baseline_metrics["tree_count"], best_struct["tree_count"], "", higher_is_better=False)
html_content += comparison_card("总节点数", baseline_metrics["total_nodes"], best_struct["total_nodes"], "", higher_is_better=False)
html_content += comparison_card("模型大小", baseline_metrics["model_size_mb"], best_struct["model_size_mb"], "MB", higher_is_better=False)
html_content += comparison_card("PR-AUC", baseline_metrics["pr_auc"], best_struct["validation_pr_auc"], "", higher_is_better=True)
html_content += comparison_card("推理速度", 1/baseline_metrics["inference_time"], 1/best_struct["inference_time_seconds"], "", higher_is_better=True)

html_content += f'''
        </div>

        <table>
            <tr><th>指标</th><th>基线模型</th><th>剪枝后</th><th>变化</th></tr>
            <tr><td>max_depth</td><td>6</td><td>5</td><td class="good">-1</td></tr>
            <tr><td>gamma</td><td>0</td><td>0.1</td><td>+0.1</td></tr>
            <tr><td>min_child_weight</td><td>1</td><td>3</td><td>+2</td></tr>
            <tr><td>reg_lambda</td><td>1</td><td>3</td><td>+2</td></tr>
            <tr><td>树数量</td><td>{baseline_metrics['tree_count']}</td><td>{int(best_struct['tree_count'])}</td><td class="good">-48%</td></tr>
            <tr><td>总节点数</td><td>{baseline_metrics['total_nodes']:,}</td><td>{int(best_struct['total_nodes']):,}</td><td class="good">-61%</td></tr>
            <tr><td>模型大小</td><td>{baseline_metrics['model_size_mb']:.2f} MB</td><td>{best_struct['model_size_mb']:.2f} MB</td><td class="good">-{best_struct['size_reduction_pct']:.1f}%</td></tr>
            <tr><td>PR-AUC</td><td>{baseline_metrics['pr_auc']:.4f}</td><td>{best_struct['validation_pr_auc']:.4f}</td><td class="good">+{abs(best_struct['pr_auc_relative_drop_pct']):.2f}%</td></tr>
            <tr><td>推理时间</td><td>{baseline_metrics['inference_time']*1000:.1f}ms</td><td>{best_struct['inference_time_seconds']*1000:.1f}ms</td><td class="good">+{best_struct['speedup_pct']:.1f}% 加速</td></tr>
        </table>

        <h2>六、关键发现与建议</h2>

        <h3>主要发现</h3>
        <ul>
            <li><strong>结构剪枝效果最佳</strong>：不仅压缩了模型，还提升了预测性能，说明原模型存在过拟合</li>
            <li><strong>树数量剪枝空间有限</strong>：基线模型已经通过early stopping精简到50棵树，进一步压缩会损失较多性能</li>
            <li><strong>特征剪枝效果不佳</strong>：减少特征后模型需要更多树补偿，体积反而增大</li>
            <li><strong>正则化是关键</strong>：增加gamma、min_child_weight、reg_lambda等正则化参数，可以有效控制模型复杂度</li>
        </ul>

        <h3>后续建议</h3>
        <ul>
            <li>在测试集上验证最优剪枝方案的泛化性能</li>
            <li>尝试组合剪枝（结构剪枝 + 少量特征剪枝）进一步压缩</li>
            <li>考虑使用更激进的结构参数（如max_depth=4 + 更强正则）探索极限压缩比</li>
            <li>线上部署前进行A/B测试验证实际业务效果</li>
        </ul>

        <h2>七、实验配置</h2>
        <table>
            <tr><th>配置项</th><th>值</th></tr>
            <tr><td>数据来源</td><td>{exp_info['data_source']}</td></tr>
            <tr><td>采样数量</td><td>{exp_info['sample_size']:,} 行</td></tr>
            <tr><td>特征数量</td><td>{exp_info['feature_count']} 个</td></tr>
            <tr><td>训练/验证比例</td><td>{1-exp_info['val_ratio']:.0%} / {exp_info['val_ratio']:.0%}</td></tr>
            <tr><td>随机种子</td><td>{exp_info['random_seed']}</td></tr>
            <tr><td>评估指标</td><td>PR-AUC, ROC-AUC, F1, Recall</td></tr>
        </table>

        <div class="footer">
            <p>本报告由 XGBoost 剪枝实验脚本自动生成 | 生成时间：{exp_info['date']}</p>
        </div>
    </div>
</body>
</html>
'''

report_path = REPORTS_DIR / "pruning_experiment_report.html"
with open(report_path, "w", encoding="utf-8") as f:
    f.write(html_content)

print(f"✅ HTML报告已生成: {report_path}")
print(f"   包含: 散点图、对比柱状图、树数量曲线、特征重要性图")
