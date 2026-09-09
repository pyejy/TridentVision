# gen_charts.py — TridentVision 实测图表生成器（仓库内可复现）
# 用法: python docs/scripts/gen_charts.py     （从仓库根或本目录运行均可）
# 输出: docs/images/*.png
# 数据来源: 全部为板上/训练实测值，逐图在注释与图注中标明出处文档；
#           QAT 曲线读同目录 qat_epoch_log.csv（提取自 training/runs/s3_qat/train_log.txt）。
import os
import sys

# Daimon 托管 Python 的 CJK 字体设置；独立环境无 daimon_runtime 时退化为默认字体
try:
    sys.path.insert(0, __import__("pathlib").Path(sys.executable).parent.parent.parent.as_posix())
    from daimon_runtime import setup_plot
    setup_plot()
except Exception:
    pass

import csv
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

HERE = os.path.dirname(os.path.abspath(__file__))
IMG = os.path.normpath(os.path.join(HERE, "..", "images"))
os.makedirs(IMG, exist_ok=True)

C_MAIN = "#2b6cb0"; C_ACC = "#dd6b20"; C_OK = "#38a169"; C_MUT = "#a0aec0"; C_WARN = "#c53030"

def save(fig, name):
    p = os.path.join(IMG, name)
    fig.savefig(p, bbox_inches="tight", dpi=110)
    plt.close(fig)
    print("[img]", p)

# ---------- 1. 产线 fps 演进（显示税战役） ----------
# 数据源: REARCH_V1_OPTIMIZATION_SUMMARY.md §1（V1.0 基线 3.7）、§7.2 逐项实测表
labels = ["V1.0 基线\n(yolo26m 1.14G MACs)", "REARCH 产线基线\n(rrC bit, 重构后)",
          "③ finish\n全非阻塞化", "④ printf\n抽帧", "①② burst64+QoS\n最终态"]
vals = [3.7, 7.756, 9.161, 9.640, 9.679]
fig, ax = plt.subplots(figsize=(9.5, 4.8))
bars = ax.bar(labels, vals, color=[C_MUT, C_MAIN, C_MAIN, C_MAIN, C_OK], width=0.62)
for b, v in zip(bars, vals):
    ax.text(b.get_x() + b.get_width() / 2, v + 0.08, f"{v:.3f}", ha="center", fontsize=11, fontweight="bold")
deltas = ["", "+110%\n(模型重构+移植)", "+18.1%", "+5.2%", "+0.4%（中性保留）"]
for i, d in enumerate(deltas):
    if d:
        ax.text(i, vals[i] * 0.45, d, ha="center", fontsize=9, color="white", fontweight="bold")
ax.set_ylabel("fps（产线：HDMI 显示+画框+OSD，板上实测）")
ax.set_ylim(0, 10.8)
ax.set_title("产线帧率演进：3.7 → 9.679 fps（K325T @75MHz，数据源：REARCH_V1_OPTIMIZATION_SUMMARY.md §1/§7.2）\n"
             "注：V1.0 基线 3.7 为 REARCH 接手文档口径；V1.0 冻结文档另载 3.20/3.46 fps 口径",
             fontsize=10.5)
ax.grid(axis="y", alpha=0.3)
save(fig, "fps_evolution_production.png")

# ---------- 2. 六杠杆验证线 fps（REARCH 引擎提速） ----------
# 数据源: REARCH_V1_OPTIMIZATION_SUMMARY.md §2.3（验证线=无显示 stage3，板上实测）
labels2 = ["接手基线", "A WGROUP\n1→4", "B sc ROM 裁剪\n+printf 抽帧", "C 50→57.14\nMHz",
           "D →72.73\nMHz", "E sc 装载\nDMA 直灌", "G FILL/MAC\n重叠预取"]
vals2 = [0.831, 2.857, 6.061, 6.79, 8.343, 10.762, 12.897]
fig, ax = plt.subplots(figsize=(10, 4.8))
ax.plot(range(len(vals2)), vals2, "-o", color=C_MAIN, lw=2, ms=7)
for i, v in enumerate(vals2):
    ax.text(i, v + 0.35, f"{v:.3g}", ha="center", fontsize=10, fontweight="bold")
ax.set_xticks(range(len(labels2))); ax.set_xticklabels(labels2, fontsize=9)
ax.set_ylabel("fps（验证线：无显示，板上实测）")
ax.set_ylim(0, 14.5)
ax.set_title("REARCH 引擎提速六杠杆：0.831 → 12.897 fps（15.5×，每步改动后 82/82 点硅上 bit-exact 回归）\n"
             "数据源：REARCH_V1_OPTIMIZATION_SUMMARY.md §2.3；杠杆 F（多 outstanding）经定量分解后暂缓，如实记录",
             fontsize=10.5)
ax.grid(alpha=0.3)
save(fig, "fps_levers_validation.png")

# ---------- 3. 显示税归因 + 优化贡献 ----------
# 数据源: §7.1（基线帧 128.9ms 内 bisect 实测）与 §7.2/§7.4（各项 Δfps）
fig, (a1, a2) = plt.subplots(1, 2, figsize=(11.5, 4.6))
fig.subplots_adjust(wspace=0.55)
tax_l = ["finish 暴露", "romdma 争用", "printf 阻塞", "snapshot", "stamp"]
tax_v = [29.3, 9.0, 7.8, 7.7, 2.2]
b1 = a1.barh(tax_l[::-1], tax_v[::-1], color=C_ACC)
for b, v in zip(b1, tax_v[::-1]):
    if v >= 25:
        a1.text(v - 0.6, b.get_y() + b.get_height() / 2, f"{v} ms", va="center", ha="right",
                fontsize=10, color="white", fontweight="bold")
    else:
        a1.text(v + 0.4, b.get_y() + b.get_height() / 2, f"{v} ms", va="center", fontsize=10)
a1.set_xlabel("毫秒 / 帧（基线帧周期 128.9ms 内）")
a1.set_title("显示税归因（SCRATCH[7] 位控 bisect 实测，§7.1）", fontsize=10.5)
a1.grid(axis="x", alpha=0.3); a1.set_xlim(0, 34)
opt_l = ["③ finish 非阻塞化", "④ printf 抽帧", "① ROM burst 16→64", "② QoS 优先级 tie"]
opt_v = [9.161 - 7.756, 9.640 - 9.161, 0.039, 0.0]
colors3 = [C_OK, C_OK, C_MUT, C_MUT]
b2 = a2.barh(opt_l[::-1], opt_v[::-1], color=colors3[::-1])
for b, v in zip(b2, opt_v[::-1]):
    a2.text(v + 0.015, b.get_y() + b.get_height() / 2, f"+{v:.3f} fps" if v > 0.001 else "≈0（中性保留）",
            va="center", fontsize=10)
a2.annotate("romdma 等待减半但未变现 fps\n（被邻居 master 仲裁吸收）",
            xy=(0.04, 1), xytext=(0.55, 0.72), fontsize=8.5, color="#555",
            arrowprops=dict(arrowstyle="->", color="#888", lw=0.8))
a2.annotate("axi_interconnect+MIG 7-series\n不采纳 QoS 提示（三项探针同值）",
            xy=(0.02, 0), xytext=(0.55, -0.28), fontsize=8.5, color="#555",
            arrowprops=dict(arrowstyle="->", color="#888", lw=0.8))
a2.set_xlabel("Δfps（25.2s 窗 ×2 取稳态）")
a2.set_title("各优化项实测收益（§7.2/§7.4）：0 收益项如实保留", fontsize=10.5)
a2.grid(axis="x", alpha=0.3); a2.set_xlim(0, 1.7); a2.set_ylim(-0.8, 3.6)
fig.suptitle("显示税战役：归因 → 逐项施策（7.756 → 9.679 fps，+24.8%）", fontsize=11.5, y=1.02)
save(fig, "opt_attribution.png")

# ---------- 4. K325T 资源占用 ----------
# 数据源: docs/reports/hdmi_utilization_impl.rpt（stage3_hdmi impl 报告，入库可核对）
items = [("Slice", 41596, 50950), ("BRAM Tile", 346.5, 445), ("Slice LUTs", 113808, 203800),
         ("DSP48", 387, 840), ("Slice Registers", 98740, 407600)]
fig, ax = plt.subplots(figsize=(9.5, 4.4))
names = [i[0] for i in items][::-1]
pcts = [i[1] / i[2] * 100 for i in items][::-1]
used = [i[1] for i in items][::-1]; tot = [i[2] for i in items][::-1]
bars = ax.barh(names, pcts, color=[C_WARN if p > 75 else C_MAIN for p in pcts])
for b, p, u, t in zip(bars, pcts, used, tot):
    u_s = f"{u:g}"; t_s = f"{t:g}"
    ax.text(p + 1.2, b.get_y() + b.get_height() / 2, f"{p:.2f}%  ({u_s} / {t_s})", va="center", fontsize=10)
ax.set_xlim(0, 108); ax.set_xlabel("利用率 %（xc7k325tffg676-2）")
ax.set_title("K325T 资源占用（stage3_hdmi 产线全系统）——BRAM 与 Slice 为最紧资源\n"
             "数据源：docs/reports/hdmi_utilization_impl.rpt", fontsize=10.5)
ax.grid(axis="x", alpha=0.3)
save(fig, "resources_k325t.png")

# ---------- 5. 回归测试汇总 ----------
# 数据源: REARCH_V1_OPTIMIZATION_SUMMARY.md §2.2/§2.3/§7.3/§7.4；YoloV26M_FPGA_V1.0_总结.md §4
suites = [
    ("fmul_u16_bits 穷举（BOX 整数乘算法级证明）", 196608, 196608),
    ("四帧闸门对拍点（fid2/3/4/5 实片帧注入 ×4 帧）", 536, 536),
    ("C vs numpy 导出链对拍", 83, 83),
    ("硅上 bit-exact（每次杠杆改动后）", 82, 82),
    ("逐层 MACs 对账（导出链门禁）", 72, 72),
    ("romdma 单元 tb（burst64 改前/改后均过）", 10, 10),
    ("tb_axim_wr 主控写通道（B15/RD63 等）", 5, 5),
    ("g_dets 排序合法性（板上握手捕获 300 条零违例）", 300, 300),
]
fig, ax = plt.subplots(figsize=(10.5, 4.8))
names = [s[0] for s in suites][::-1]
passn = [s[1] for s in suites][::-1]; totn = [s[2] for s in suites][::-1]
bars = ax.barh(names, [100.0] * len(suites), color=C_OK, alpha=0.85)
for b, p, t in zip(bars, passn, totn):
    ax.text(1.5, b.get_y() + b.get_height() / 2, f"{p:,} / {t:,} 通过（100%）", va="center", fontsize=10)
ax.set_xlim(0, 105); ax.set_xlabel("通过率 %")
ax.set_xticklabels([""] * 6) if False else None
ax.set_title("验证与回归套件全绿一览（另有 dna_license 测试台 tb_dna_license.v 入库，可 iverilog 自跑）\n"
             "数据源：REARCH_V1_OPTIMIZATION_SUMMARY.md §2.2/§2.3/§7.3/§7.4、YoloV26M_FPGA_V1.0_总结.md §4",
             fontsize=10.5)
ax.get_xaxis().set_visible(False)
save(fig, "regression_suites.png")

# ---------- 6. 帧耗时分解（优化前后） ----------
# 数据源: §7.1（前：帧 128.9ms，成分 bisect 实测）、§7.7（后：帧 ≈103.3ms @9.679fps，显示税残量 ~15ms）
fig, ax = plt.subplots(figsize=(10, 4.1))
segs_pre = [("引擎 ΣJOB_TOT", 73.6, C_MAIN), ("finish 暴露", 29.3, C_ACC), ("romdma 争用", 9.0, "#ed8936"),
            ("printf 阻塞", 7.8, "#f6ad55"), ("snapshot", 7.7, "#fbd38d"), ("stamp", 2.2, "#feebc8")]
segs_post = [("引擎 ΣJOB_TOT（不变）", 73.6, C_MAIN), ("显示税残量", 15.0, C_ACC),
             ("其他帧开销", 103.3 - 73.6 - 15.0, C_MUT)]
for row, (segs, total, tag) in enumerate([(segs_pre, 128.9, "优化前  7.756 fps / 帧 128.9ms"),
                                          (segs_post, 103.3, "优化后  9.679 fps / 帧 ≈103.3ms")]):
    left = 0.0
    for name, v, c in segs:
        ax.barh(1 - row, v, left=left, color=c, edgecolor="white", height=0.5)
        if v >= 25:
            ax.text(left + v / 2, 1 - row, f"{name}\n{v:.1f}ms", ha="center", va="center",
                    fontsize=9, color="white", fontweight="bold")
        left += v
    ax.text(left + 2, 1 - row, tag, va="center", fontsize=10, fontweight="bold")
# 前柱小分段：柱上方汇总标注，避免内标互叠
ax.annotate("显示税合计 ≈56ms：finish 29.3 / romdma 9.0 / printf 7.8 / snapshot 7.7 / stamp 2.2",
            xy=(102, 1.26), xytext=(55, 1.62), fontsize=9, color="#9c4221",
            arrowprops=dict(arrowstyle="->", color="#c05621", lw=0.9))
ax.annotate("显示税残量 ~15ms\n（snapshot 7.7 + stamp 2.2 + 杂项）",
            xy=(81, 0.26), xytext=(60, -0.42), fontsize=9, color="#9c4221",
            arrowprops=dict(arrowstyle="->", color="#c05621", lw=0.9))
ax.annotate("其他帧开销 ~14.7ms\n（差值归属，未逐项 bisect）",
            xy=(96, 0.0), xytext=(112, -0.42), fontsize=9, color="#4a5568",
            arrowprops=dict(arrowstyle="->", color="#718096", lw=0.9))
ax.set_yticks([]); ax.set_xlabel("毫秒 / 帧")
ax.set_xlim(0, 178); ax.set_ylim(-0.85, 2.05)
ax.set_title("帧耗时分解：finish/printf/romdma 税消除后，引擎 73.6ms 本体成为下一瓶颈（§7.1/§7.7）",
             fontsize=10.5)
ax.grid(axis="x", alpha=0.3)
save(fig, "frame_breakdown.png")

# ---------- 7. QAT 训练收敛 ----------
# 数据源: docs/scripts/qat_epoch_log.csv（training/runs/s3_qat/train_log.txt 提取，2026-08-05，COCO 118287 图）
ep, total, task = [], [], []
with open(os.path.join(HERE, "qat_epoch_log.csv"), encoding="utf-8") as fh:
    for r in csv.reader(ln for ln in fh if not ln.startswith("#")):
        if r and r[0] != "epoch":
            ep.append(int(r[0])); total.append(float(r[7])); task.append(float(r[4]))
fig, ax = plt.subplots(figsize=(9.5, 4.4))
ax.plot(ep, total, color=C_MAIN, lw=1.8, label="total loss")
ax.plot(ep, task, color=C_ACC, lw=1.2, alpha=0.8, label="task loss（检测）")
ax.set_xlabel("epoch"); ax.set_ylabel("loss")
ax.set_title("QAT int8 训练收敛（100 epochs / ~11.5h / 349 img/s；收官 mAP@0.5=0.2066 @96²，教师 0.2229）\n"
             "数据源：training/runs/s3_qat/train_log.txt → docs/scripts/qat_epoch_log.csv；mAP 口径见 REARCH §2.1/§4",
             fontsize=10.5)
ax.legend(); ax.grid(alpha=0.3)
save(fig, "qat_convergence.png")

# ---------- 8. 相机病态案例 ----------
# 数据源: docs/gige_debug_summary.md 第十九章（相机半锁死案实测）+ 消费端消失场景复现
labels8 = ["病态涓流\n（消费端消失后\n流引擎楔死）", "GUARD 防护下\n病态期识别\n（输入消退,shown=0）",
           "健康板上\n（相机直推）", "PC 直连\n（满血参照）"]
vals8 = [1.3, 10.2, 16.0, 98.0]
fig, ax = plt.subplots(figsize=(9.5, 4.4))
bars = ax.bar(labels8, vals8, color=[C_WARN, C_ACC, C_OK, C_MAIN], width=0.58)
for b, v in zip(bars, vals8):
    ax.text(b.get_x() + b.get_width() / 2, v + 1.5, f"{v:g} fps", ha="center", fontsize=11, fontweight="bold")
ax.set_ylabel("fps（相机输出 / 系统识别，实测）")
ax.set_ylim(0, 112)
ax.set_title("GigE 相机病态案例与 GUARD 固件防护（数据源：docs/gige_debug_summary.md 第十九章）\n"
             "病态根因：消费端消失 → 相机流引擎楔死为涓流；GUARD 检测停驻率 EMA 进入病态期禁画框，防误导",
             fontsize=10.5)
ax.grid(axis="y", alpha=0.3)
save(fig, "camera_pathology.png")

print("[done] 8 charts")
