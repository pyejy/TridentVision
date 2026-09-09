# -*- coding: utf-8 -*-
# draw_gw2ar_schematic.py — TridentVision GW2AR 六片系统连接原理图（TI 数据手册应用原理图风格）
# 白底黑线 1px、矩形器件+引脚短线、网名/总线位宽/差分对/轨旗标/接地/标题栏
import sys
from pathlib import Path
sys.path.insert(0, str(Path(sys.executable).parent.parent.parent))
from daimon_runtime import setup_plot
setup_plot()
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle, Polygon
import matplotlib.lines as mlines

FIGW, FIGH = 240.0, 130.0          # 虚拟坐标
fig, ax = plt.subplots(figsize=(24, 13), dpi=200)
ax.set_xlim(0, FIGW); ax.set_ylim(0, FIGH)
ax.axis("off"); fig.patch.set_facecolor("white")

LW = 1.0
FS_IC = 8.5; FS_ROLE = 6.8; FS_PIN = 6.0; FS_NET = 6.2; FS_NOTE = 6.0; FS_TINY = 5.4

def L(x1, y1, x2, y2, lw=LW, ls="-", color="black"):
    ax.add_line(mlines.Line2D([x1, x2], [y1, y2], lw=lw, ls=ls, color=color,
                              solid_capstyle="butt", zorder=2))

def PL(xs, ys, lw=LW, ls="-", color="black"):
    ax.add_line(mlines.Line2D(xs, ys, lw=lw, ls=ls, color=color,
                              solid_capstyle="butt", zorder=2))

def box(x, y, w, h, lw=LW):
    ax.add_patch(Rectangle((x, y), w, h, fill=False, ec="black", lw=lw, zorder=3))

def T(x, y, s, size=FS_NET, ha="center", va="center", rot=0, weight="normal"):
    ax.text(x, y, s, fontsize=size, ha=ha, va=va, rotation=rot, color="black",
            fontweight=weight, zorder=5)

def pin(x, y, side, name_in, name_out, plen=2.6):
    """器件引脚：side='l'/'r'/'t'/'b'，框内名 name_in、框外网名 name_out"""
    if side == "l":
        L(x - plen, y, x, y); T(x + 0.5, y, name_in, FS_PIN, "left"); T(x - plen - 0.4, y, name_out, FS_NET, "right")
    elif side == "r":
        L(x, y, x + plen, y); T(x - 0.5, y, name_in, FS_PIN, "right"); T(x + plen + 0.4, y, name_out, FS_NET, "left")
    elif side == "t":
        L(x, y, x, y + plen); T(x, y - 0.6, name_in, FS_PIN, "center", "top"); T(x, y + plen + 0.5, name_out, FS_NET, "center", "bottom")
    else:
        L(x, y - plen, x, y); T(x, y + 0.6, name_in, FS_PIN, "center", "bottom"); T(x, y - plen - 0.5, name_out, FS_NET, "center", "top")

def bus_slash(x, y, n, angle=0):
    """总线斜杠+位宽"""
    dx, dy = 1.0, 1.0
    L(x - dx, y - dy, x + dx, y + dy, lw=0.9)
    T(x + 1.6, y + 1.2, str(n), FS_TINY, "left")

def diff_pair(x1, x2, y, gap=1.1):
    """水平差分双线"""
    L(x1, y - gap / 2, x2, y - gap / 2); L(x1, y + gap / 2, x2, y + gap / 2)

def rail_flag(x, y, name, direction="up"):
    """电源轨旗标：杆+三角旗+名"""
    if direction == "up":
        L(x, y, x, y + 2.2)
        ax.add_patch(Polygon([(x - 1.8, y + 2.2), (x + 1.8, y + 2.2), (x, y + 4.0)],
                             closed=True, fill=False, ec="black", lw=LW, zorder=3))
        T(x, y + 4.8, name, FS_NOTE, "center", "bottom")
    else:
        L(x, y - 2.2, x, y)
        ax.add_patch(Polygon([(x - 1.8, y - 2.2), (x + 1.8, y - 2.2), (x, y - 4.0)],
                             closed=True, fill=False, ec="black", lw=LW, zorder=3))
        T(x, y - 4.6, name, FS_NOTE, "center", "top")

def gnd(x, y):
    L(x, y, x, y - 1.6)
    for i, w in enumerate([3.0, 2.0, 1.1]):
        L(x - w / 2, y - 1.6 - i * 0.7, x + w / 2, y - 1.6 - i * 0.7)

# ============================ 布局常数 ============================
# 片框：U1 预处理（大），U2..U6 推理（同尺寸）
CHIPS = {
    "U1": dict(x=42, y=52, w=26, h=34),
    "U2": dict(x=82, y=58, w=20, h=28),
    "U3": dict(x=112, y=58, w=20, h=28),
    "U4": dict(x=142, y=58, w=20, h=28),
    "U5": dict(x=172, y=58, w=20, h=28),
    "U6": dict(x=202, y=58, w=20, h=28),
}
ROLES = {
    "U1": ("预处理/显示/主控", "相机接收·scaler/crop", "激活分发·画框overlay·HDMI", None, None, "帧缓冲+行缓存 · TF启动/JTAG主机"),
    "U2": ("推理片0", "jobs 0-36", "16lane CONV 引擎", "4.73 MB", "67%", None),
    "U3": ("推理片1", "jobs 37-59", "16lane CONV 引擎", "6.88 MB", "90%", None),
    "U4": ("推理片2", "jobs 60-101", "16lane CONV 引擎", "6.83 MB", "89%", None),
    "U5": ("推理片3", "jobs 102-122", "16lane CONV 引擎", "5.57 MB", "77%", None),
    "U6": ("推理片4(尾片)", "jobs 123-138 + topK", "BBOX 回传·主控/看门狗", "6.67 MB", "91%", None),
}

# ============================ 片框与标注 ============================
for u, c in CHIPS.items():
    box(c["x"], c["y"], c["w"], c["h"])
    r = ROLES[u]
    cx = c["x"] + c["w"] / 2
    T(c["x"] + 0.6, c["y"] + c["h"] + 1.4, u, FS_IC, "left", "bottom", weight="bold")
    T(cx, c["y"] + c["h"] - 2.6, "GW2AR-LV18QN88C8", FS_ROLE, weight="bold")
    if u == "U1":
        T(cx, c["y"] + c["h"] - 4.0, "VCCO5=3.3V", FS_TINY)
    T(cx, c["y"] + c["h"] - 5.4, r[0], FS_ROLE)
    T(cx, c["y"] + c["h"] - 8.0, r[1], FS_TINY)
    T(cx, c["y"] + c["h"] - 10.4, r[2], FS_TINY)
    if r[3]:
        T(cx, c["y"] + 6.8, f"权重 {r[3]}", FS_ROLE)
        T(cx, c["y"] + 4.2, f"SDRAM {r[4]}", FS_ROLE)
    else:
        T(cx, c["y"] + 4.6, "无权重 / " + r[5], FS_ROLE)
    # 底部注记：去耦+复位配置
    T(c["x"] + c["w"] / 2, c["y"] - 2.2, "100nF×6+10µF×2 · nRST←U6 分发", FS_TINY)

# ============================ 左链：J1 RJ45 → U7 PHY → U1 ============================
box(3, 62, 10, 12); T(8, 71, "J1", FS_IC, weight="bold"); T(8, 67.5, "RJ45\n带变压器", FS_TINY)
box(20, 60, 14, 16); T(27, 74.8, "U7", FS_IC, weight="bold"); T(27, 71.5, "GbE PHY", FS_ROLE); T(27, 69, "RTL8211 / JL2101", FS_TINY)
T(27, 63.5, "RGMII", FS_ROLE)
# J1→U7 MDI
diff_pair(13, 20, 70.6); diff_pair(13, 20, 66.4)
T(16.5, 72.6, "MDI[1:0]±", FS_TINY); T(16.5, 63.9, "MDI[3:2]±", FS_TINY)
# U7→U1 RGMII
pin(34, 64.5, "r", "TXD/TXC/TX_CTL", "")
pin(42, 64.5, "l", "", "")
PL([36.6, 42], [64.5, 64.5]); bus_slash(39.3, 64.5, 7)
T(39.3, 66.3, "RGMII[3:0]·TXC·TX_CTL", FS_TINY)
pin(34, 70.5, "r", "RXD/RXC/RX_CTL", "")
PL([36.6, 42], [70.5, 70.5]); bus_slash(39.3, 70.5, 7)
T(39.3, 72.3, "RGMII[3:0]·RXC·RX_CTL", FS_TINY)
rail_flag(27, 60, "VCC3V3", "down")

# U1 左侧引脚
pin(42, 70.5, "l", "GMAC_RX", "")
pin(42, 64.5, "l", "GMAC_TX", "")

# ============================ J5 TF 卡座 → U1（SDIO 4bit，Rev B） ============================
box(3, 42, 12, 12); T(9, 51.2, "J5", FS_IC, weight="bold"); T(9, 48.0, "TF 卡座", FS_TINY); T(9, 45.2, "模型+整机升级", FS_TINY)
PL([15, 17.6], [48, 48]); PL([17.6, 17.6], [48, 53]); PL([17.6, 42], [53, 53])
bus_slash(30, 53, 6)
T(18, 51.2, "SDIO: CLK/CMD/D[3:0]+CD · 50MHz", FS_TINY, "left")
T(18, 49.0, "软实现 ≈20MB/s", FS_TINY, "left")
pin(42, 53, "l", "SDIO", "")

# ============================ LVDS 菊花链 U1→U2→…→U6 ============================
chain = ["U1", "U2", "U3", "U4", "U5", "U6"]
for i in range(5):
    a, b = CHIPS[chain[i]], CHIPS[chain[i + 1]]
    y = 72.0
    xa = a["x"] + a["w"]; xb = b["x"]
    diff_pair(xa + 2.6, xb - 2.6, y)
    pin(xa, y, "r", "ACT_D±", "")
    pin(xb, y, "l", "", "")
    y2 = y - 3.0
    diff_pair(xa + 2.6, xb - 2.6, y2)
    pin(xa, y2, "r", "ACT_CLK±", "")
    xm = (xa + xb) / 2
    T(xm, y + 2.2, "LVDS 2P · 1Gbps/对", FS_TINY)
    if i == 0:
        T(xm, y2 - 2.4, "跨片激活≤18KB/帧", FS_TINY)

# ============================ U6 → U1 BBOX 回传（上绕通道 y=118） ============================
x6t = CHIPS["U6"]["x"] + 4.0
x1t = CHIPS["U1"]["x"] + 4.0
yu6 = CHIPS["U6"]["y"] + CHIPS["U6"]["h"]
yu1 = CHIPS["U1"]["y"] + CHIPS["U1"]["h"]
PL([x6t, x6t], [yu6 + 2.6, 118]); PL([x6t + 0.9, x6t + 0.9], [yu6 + 2.6, 118])
PL([x6t, x1t], [118, 118]);   PL([x6t + 0.9, x1t + 0.9], [118.9, 118.9])
PL([x1t, x1t], [118, yu1 + 2.6]); PL([x1t + 0.9, x1t + 0.9], [118.9, yu1 + 2.6])
pin(x6t, yu6, "t", "BBOX_TX±", "")
pin(x1t, yu1, "t", "BBOX_RX±", "")
T((x1t + x6t) / 2 + 30, 120.6, "LVDS 1P: BBOX_D± 坐标回传 · 1Gbps", FS_TINY)

# ============================ U1 → HDMI 前端 → J2（Rev C：AC 耦合+499+RCLAMP） ============================
yu = CHIPS["U1"]["y"] + CHIPS["U1"]["h"]
# 前端子框：AC耦合100nF×8 + 499Ω下拉×8 + RCLAMP0524P×2
box(46, 92, 22, 9)
T(57, 99.0, "HDMI 前端（Rev C）", FS_TINY, weight="bold")
T(57, 96.6, "AC耦合 100nF×8 + 499Ω↓×8", FS_TINY)
T(57, 94.4, "RCLAMP0524P ESD×2", FS_TINY)
T(60, 90.4, "共模≈3.0V · 仿 Tang Nano 20K", FS_TINY)
# 4 对 TMDS：U1 顶 → 前端子框底 → J2 顶
for k in range(4):
    xx = 49 + k * 3.0
    PL([xx, xx], [yu + 2.6, 92])
    PL([xx + 0.8, xx + 0.8], [yu + 2.6, 92])
    pin(xx, yu, "t", "", "")
# 子框 → J2
box(52, 104, 16, 12); T(60, 113.6, "J2", FS_IC, weight="bold"); T(60, 109.5, "HDMI 插座", FS_ROLE); T(60, 107, "Type-A", FS_TINY)
for k in range(4):
    xx = 55 + k * 2.6
    PL([xx, xx], [104, 101])
    PL([xx + 0.7, xx + 0.7], [104, 101])
T(71, 96.5, "TMDS 4 对: D[2:0]±/CLK±\n742Mbps max (720p@60)\nLVCMOS33D 伪差分 · AC耦合", FS_TINY, "left")
# DDC/HPD/CEC 辅助（Bank4）→ J2 左侧
pin(42, 82, "l", "DDC_SCL/SDA", "")
PL([39.4, 30], [82, 82]); PL([30, 30], [82, 110]); PL([30, 52], [110, 110])
T(31, 111.5, "DDC(2N7002→5V)", FS_TINY, "left")
pin(42, 79, "l", "HPD / CEC", "")
PL([39.4, 33], [79, 79]); PL([33, 33], [79, 108]); PL([33, 52], [108, 108])
T(34, 106.6, "HPD(5.1K+ESD)·CEC(27K+100R)", FS_TINY, "left")

# ============================ 每片外围：晶振 Xn + W25Q64（片正下方行） ============================
for i, u in enumerate(chain):
    c = CHIPS[u]
    yy = c["y"] - 13.0
    # 晶振（左）
    xx = c["x"] + 0.5
    box(xx, yy, 8, 5.6)
    T(xx + 4, yy + 4.3, f"X{i+1}", FS_NOTE, weight="bold")
    T(xx + 4, yy + 1.6, "50MHz", FS_TINY)
    PL([c["x"] + 4.5, c["x"] + 4.5], [yy + 5.6, c["y"]])
    pin(c["x"] + 4.5, c["y"], "b", "XI/XO", "")
    gnd(c["x"] + 2.0, yy)
    # SPI NOR（右）
    xf = c["x"] + c["w"] - 8.5
    box(xf, yy, 8, 5.6)
    T(xf + 4, yy + 4.3, f"U{u[1]}F", FS_NOTE, weight="bold")
    T(xf + 4, yy + 1.4, "W25Q128", FS_TINY)
    PL([c["x"] + c["w"] - 4.5, c["x"] + c["w"] - 4.5], [yy + 5.6, c["y"]])
    bus_slash(c["x"] + c["w"] - 4.5, c["y"] - 5.2, 6)
    T(xf + 4, yy - 1.4, "比特流+权重缓存", FS_TINY)
    pin(c["x"] + c["w"] - 4.5, c["y"], "b", "MSPI", "")

# ============================ JTAG 星型 + U9 总线开关（Rev B）+ J3 + UART ============================
box(104, 14, 18, 10); T(113, 21.8, "J3", FS_IC, weight="bold"); T(113, 18, "调试座 2×7P", FS_ROLE); T(113, 15.6, "JTAG+UART×2", FS_TINY)
xj = [CHIPS[u]["x"] + CHIPS[u]["w"] / 2 for u in chain]
# TCK/TMS 星型广播直连六片
PL([110, 110], [24, 35.2])
PL([110, xj[5] + 1.0], [35.2, 35.2])
for i in range(6):
    PL([xj[i] + 1.0, xj[i] + 1.0], [35.2, CHIPS[chain[i]]["y"]])
T(138, 36.8, "TCK/TMS 星型广播 · 六片直连", FS_TINY)
# 每片 TDI/TDO 底引脚（短桩 + 网名连接 U9 通道；桩长避开底部注记）
for i, u in enumerate(chain):
    c = CHIPS[u]
    pl = 1.0 if u == "U1" else 1.6
    pin(c["x"] + c["w"] / 2 - 1.2, c["y"], "b", "TDI", "", plen=pl)
    pin(c["x"] + c["w"] / 2 + 1.2, c["y"], "b", "TDO", "", plen=pl)
T(150, 32.8, "TDI/TDO 经 U9a/b 8:1 选择 · 网名连接各片", FS_TINY)
# U9a/b 74CBT3251 ×2（J3 下方）：TDI/TDO 8:1 FET 总线开关
box(124, 2.5, 16, 10)
T(132, 10.4, "U9a/b", FS_NOTE, weight="bold")
T(132, 8.2, "74CBT3251 ×2", FS_TINY)
T(132, 6.2, "TDI/TDO 8:1 选择", FS_TINY)
T(132, 4.4, "1~10MHz", FS_TINY)
# 公共口：J3 底 → U9 顶（TDI/TDO）
PL([114, 114], [14, 13.4]); PL([114, 128], [13.4, 13.4]); PL([128, 128], [13.4, 12.5])
T(128.8, 13.9, "TDI", FS_TINY, "left")
PL([118, 118], [14, 12.9]); PL([118, 132], [12.9, 12.9]); PL([132, 132], [12.9, 12.5])
T(133, 13.6, "TDO", FS_TINY, "left")
# 选择线 S[2:0] ← U1 GPIO（下拉默认选 U1）
PL([136, 136], [12.5, 14.2]); bus_slash(136, 13.4, 3)
T(138.2, 13.3, "S[2:0]←U1 GPIO · 下拉默认选 U1", FS_TINY, "left")
# 通道侧短桩（左缘）+ 网名注记
for k in range(6):
    PL([124, 121.4], [4.2 + 1.4 * k, 4.2 + 1.4 * k])
T(119, 12.6, "CH1~6→各片 TDI/TDO", FS_TINY, "right")
# UART：U1 走左外侧(y=13 低通道避电源旗)、U6 走右外侧，汇入 J3 顶
pin(42, 56, "l", "UART_TXD", "")
PL([39.4, 39.4], [56, 13]); PL([39.4, 106], [13, 13]); PL([106, 106], [13, 24])
T(40.8, 44, "U1_UART_TXD", FS_TINY, rot=90)
pin(222, 61.6, "r", "UART_TXD", "U6_UART_TXD")
PL([224.6, 224.6], [61.6, 27.8]); PL([224.6, 120], [27.8, 27.8]); PL([120, 120], [27.8, 24])

# ============================ 电源：DC in → 三轨 ============================
box(3, 14, 10, 8); T(8, 18, "J4\nDC 12V", FS_ROLE)
for k, (vx, name) in enumerate([(30, "VCC1V0 核"), (48, "VCC2V5"), (66, "VCC3V3 IO")]):
    box(vx - 7, 15, 14, 7)
    T(vx, 20.4, f"U8{chr(97 + k)}", FS_NOTE, weight="bold")
    T(vx, 17.4, "DCDC" if k == 0 else "LDO", FS_TINY)
    PL([13, vx - 7], [18, 18])
    rail_flag(vx, 22, name, "up")
# 各片轨旗标（简化：每片右上角一杆旗标注三轨）
for u in chain:
    c = CHIPS[u]
    T(c["x"] + c["w"] + 0.6, c["y"] + c["h"] - 2.0, "VCC1V0/2V5/3V3", FS_TINY, "left")
T(36, 10.5, "各片去耦: VCC1V0 100nF×4+10µF · VCC2V5/VCC3V3 100nF×2+10µF", FS_TINY, "left")
T(36, 8.6, "VCC2V5 轨: U2~U6 B1/B4/B5 ×5 + U1 B1/B4 · VCC3V3 轨: B0/B2/B3/B6/B7 ×6 + U1 B5(Rev C)", FS_TINY, "left")

# ============================ 启动流程注记（Rev B，空白区） ============================
T(140, 100.5, "启动流程: 上电 → U1 读 TF 卡模型(31MB) → LVDS 链分发 → 各片写 SDRAM → U1 拉齐 nRST → 全线运行 (~5s)", FS_TINY)

# ============================ 标题栏（底部右侧） ============================
tx, ty, tw, th = 158, 2, 79, 11
box(tx, ty, tw, th)
L(tx, ty + th / 2, tx + tw, ty + th / 2)
L(tx + 52, ty, tx + 52, ty + th)
T(tx + 26, ty + th * 0.75, "TridentVision GW2AR 6-Chip System Schematic", FS_ROLE, weight="bold")
T(tx + 26, ty + th * 0.25, "六片系统连接原理图（相机→预处理→5×推理→显示）", FS_TINY)
T(tx + 55, ty + th * 0.75, "Rev C", FS_ROLE, "left")
T(tx + 55, ty + th * 0.25, "2026-07-31 · Sheet 1/1", FS_TINY, "left")
# Rev C 变更行（标题栏上方空白）
T(tx + 2, ty + th + 1.6, "Rev C: HDMI 前端按 Tang Nano 20K 订正 · U1 VCCO5 3.3V · TMDS AC耦合+499+RCLAMP · +DDC/HPD/CEC", FS_TINY, "left")

# ============================ 保存 ============================
out = Path(r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\GW2AR_6chip_schematic.png")
fig.savefig(out, bbox_inches="tight", facecolor="white")
fig.savefig(out.with_suffix(".pdf"), bbox_inches="tight", facecolor="white")
print("saved:", out)
