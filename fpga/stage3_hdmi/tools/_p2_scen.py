# -*- coding: utf-8 -*-
# Phase 2 场景评估：基于 _p2_model.py 校准模型
# 场景：A=16x32(ICH 翻倍)  B=32x16/WG2(OCH 翻倍,BRAM 中性)  C=32x16/WG4(BRAM 爆)
# 校准：CONV 模型 ×α=1.34 + 非 CONV 残差 ≈ 实测 21.63M
import json, math

jobs = json.load(open(r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi\tools\_jobs_decoded.json", encoding="utf-8"))
WG = 4

def conv_model(j, ICH_T=16, OCH_T=16, WG_EFF=4):
    taps = j["k"] * j["k"]
    it_n = math.ceil(j["cit"] * 16 / ICH_T)
    tiles_o = math.ceil(j["cot"] / (OCH_T // 16))   # OCH_T 粒度输出 tile 数
    n_og = math.ceil(tiles_o / WG_EFF)
    beats = 0.0; ldw_w = 0.0; fill_w = 0.0; wr_w = 0.0; tot = 0.0
    for og in range(n_og):
        na = min((og + 1) * WG_EFF, tiles_o) - og * WG_EFF
        if na <= 0: continue
        beats += j["Ho"] * j["Wo"] * it_n * taps * na
        ldw_w += j["cit"] * taps * na * 8 * (OCH_T // 16)      # 256b mem 字
        fill_rows = 1 if j["k"] == 1 else 3
        fill_w += j["Ho"] * it_n * fill_rows * j["W"]          # 行填 mem 字（无滑行复用）
        wr_w += j["Ho"] * j["Wo"] * na                          # 输出写 256b 字
        mac_seg = j["Ho"] * (it_n * (fill_rows * j["W"] * 1.3 + 20)
                             + j["Wo"] * it_n * (taps * (1 + na) + 9))
        rq_ch = 16 * (OCH_T // 16)
        rq_seg = j["Ho"] * j["Wo"] * na * (2 + rq_ch + 8 + 1 + 4)
        tot += ldw_w and 0  # placeholder
        tot += mac_seg + rq_seg
    # LDW 拍 ≈ mem 字 ×1.3
    tot += (j["cit"] * taps * tiles_o * 8) * 1.3
    return beats, tot, ldw_w, fill_w, wr_w

def run(name, ICH_T, OCH_T, WG_EFF):
    mb = tot = lw = fw = ww = 0
    k1t = k3t = k1b = k3b = 0
    for j in jobs:
        if j["mode"] != 0: continue
        b, t, l, f, w = conv_model(j, ICH_T, OCH_T, WG_EFF)
        mb += b; tot += t; lw += l; fw += f; ww += w
        if j["k"] == 1: k1t += t; k1b += b
        else: k3t += t; k3b += b
    print(f"[{name}] CONV: beats={mb:,.0f} tot={tot:,.0f} util={mb/tot:.1%} | k=1 tot={k1t:,.0f}(util {k1b/k1t:.0%}) k=3 tot={k3t:,.0f}(util {k3b/k3t:.0%})")
    print(f"   流量/帧(256b字): LDW={lw:,.0f} fill={fw:,.0f} wr={ww:,.0f} 合计={(lw+fw+ww)*32/1e6:.2f} MB")
    return mb, tot

mb0, t0 = run("A0 现状 16x16", 16, 16, 4)
ALPHA = 1.34
NONC = 21.63e6 - ALPHA * t0
print(f"\n校准：α={ALPHA}，非 CONV+残差={NONC/1e6:.2f}M（模型 {ALPHA*t0/1e6:.2f}M + 残差 = 21.63M ✓）")

for name, it, ot, wg in [("A 16x32 ICH翻倍", 32, 16, 4), ("B 32x16/WG2", 16, 32, 2), ("C 32x16/WG4", 16, 32, 4)]:
    mb1, t1 = run(name, it, ot, wg)
    eng0 = 21.63e6; eng1 = ALPHA * t1 + NONC
    print(f"   → 板上口径 engine: {eng0/1e6:.2f}M → {eng1/1e6:.2f}M clk（{eng1/eng0:.1%}），"
          f"engine {eng1/50e6*1e3:.0f}ms，帧={eng1/50e6*1e3+343:.0f}ms，fps={1e3/(eng1/50e6*1e3+343):.2f}")

# util 三档外推（MAC 工作总量 = 4.51M beats × 256 = 1.155G MAC；512 阵列满配 2.256M clk）
print("\nutil 三档 fps 预测（fw 侧 343ms 不变，engine=2.256M/util clk）：")
for u in (0.20, 0.40, 0.60):
    eng = 2.256e6 / u / 50e6 * 1e3
    print(f"  util={u:.0%}: engine={eng:.0f}ms  帧={eng+343:.0f}ms  fps={1e3/(eng+343):.2f}")
print("注： fw 侧 343ms（ROM67+snap40+finish160+服务60+残余15）构成 fps 天花板 ≈2.9；")
print("     10+fps 需 fw 侧 ≤40ms（DMA 直灌 ROM+snapshot 摊藏+finish 有相机自愈）且 engine ≤60ms（util≈75%）。")
