# -*- coding: utf-8 -*-
# Phase 2 设计文档用：逐 job 周期模型
# 解析 prog_table.h.bak_prebmp（139 job），按 engine.v FSM 精确拍数建模：
#   rowbuf_mode 下 per (ox,it): taps*(CT_FEED 1 + CT_MAC4 n_active) + RMW 9
#   RQ/WR per (rg,ox): RQ_LD 2 + RQ 16/32 + DRAIN ~8 + WR ~4
#   填行 per (oy,it): rows(k=1:1,k=3:3) x W 字 burst
#   LDW per og: cit*taps*n_active wbuf 字 x 8 mem 字
# 校准锚：Σmac beats=4,511,520（板上实读/静态期望一致）、Σcyc_tot=21.63M
import re, math, json

SRC = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi\fw\generated\prog_table.h.bak_prebmp"
txt = open(SRC, encoding="gbk", errors="ignore").read()
rows = re.findall(r"\{ \{([0-9a-fx, ]+)\}, (-?\d+), (\d+), (\d+) \}", txt)
assert len(rows) == 139, len(rows)

jobs = []
for i, (ws, rom_off, rom_base, rom_n) in enumerate(rows):
    w = [int(x.strip(), 16) for x in ws.split(",")]
    w0, w1, w2, w3, w4, w5 = w[:6]
    jobs.append(dict(
        jid=i, mode=w0 >> 24, k=w0 & 3, s=(w1 >> 24) & 3, pad=(w1 >> 16) & 3,
        cit=(w1 >> 8) & 0x7F, cot=w1 & 0x7F, split=(w2 >> 24) & 0x7F,
        tiles=(w3 >> 24) & 0x7F, H=w4 >> 16, W=w4 & 0xFFFF, Ho=w5 >> 16, Wo=w5 & 0xFFFF,
        rom_n=int(rom_n)))

modes = {}
for j in jobs:
    modes[j["mode"]] = modes.get(j["mode"], 0) + 1
print("mode 分布:", modes, "（0=CONV 1=ADD 2=UPS 3=POOL 4=ATTN）")

WG = 4  # WGROUP
def conv_cycles(j, ICH_T=16, OCH_T=16, rq_drain=8, wr_c=4, fill_c=1.3, ldw_c=10.0):
    """返回 (mac_beats, tot_cycles) 按 FSM 结构建模。ICH_T/OCH_T 为阵列 tile 尺寸。"""
    taps = j["k"] * j["k"]
    # 现引擎：it 维每 (ox,it) 独立 RMW；ICH_T=32 时两个 16ich 子 tile 合并成 1 拍 → it 数减半（ceil）
    it_n = math.ceil(j["cit"] * 16 / ICH_T)
    # OCH_T=32 时一个 tile 覆盖 32 och → 组内活跃 tile 数按 32ch 粒度折算
    tiles_out = j["cot"]                       # 输出 tile 数（16ch 粒度）
    tiles32 = math.ceil(tiles_out / (OCH_T // 16))
    n_og = math.ceil(tiles32 / WG)
    mac_beats = 0; tot = 0
    for og in range(n_og):
        t0, t1 = og * WG, min((og + 1) * WG, tiles32)
        na = t1 - t0                            # 本组活跃 tile（每拍 mg 数）
        if na <= 0: continue
        beats_og = j["Ho"] * j["Wo"] * it_n * taps * na
        mac_beats += beats_og
        # LDW：cit*taps*na 个 wbuf 字（每字 OCH_T*ICH_T*8 bit = ICH_T/2 个 mem 字）
        memw_per_wbuf = (OCH_T * ICH_T * 8) // 256
        ldw = j["cit"] * taps * na * (memw_per_wbuf / 8.0) * ldw_c * (ICH_T // 16)
        # 上行化简：LDW mem 字总数与阵列尺寸无关（同样权重比特数）= cit*taps*na*8*(OCH_T/16)
        ldw = j["cit"] * taps * na * 8 * (OCH_T // 16) * 1.3
        # MAC 段：per (ox,it) = taps*(1+na) + 9 RMW；行填 per (oy,it)
        fill_rows = 1 if j["k"] == 1 else 3
        mac_seg = j["Ho"] * (it_n * (fill_rows * j["W"] * fill_c + 20)
                             + j["Wo"] * it_n * (taps * (1 + na) + 9))
        # RQ/WR 段：per (rg,ox)：LD 2 + RQ na*16/OCH_T*16... 每 tile OCH_T 通道串行
        rq_ch = 16 * (OCH_T // 16)
        rq_seg = j["Ho"] * j["Wo"] * na * (2 + rq_ch + rq_drain + 1 + wr_c)
        tot += ldw + mac_seg + rq_seg
    return mac_beats, tot

# ---- 现状 16x16 校准 ----
mb, tot = 0, 0
per_job = []
for j in jobs:
    if j["mode"] == 0:
        b, t = conv_cycles(j)
    else:
        b, t = 0, 0   # 非 CONV 另估
    per_job.append((j, b, t))
    mb += b; tot += t

print(f"\n[16x16 现状] CONV Σmac_beats={mb:,}（板上实测 4,511,520，差 {(mb-4511520)/4511520:+.1%}）")
print(f"[16x16 现状] CONV Σtot(模型)={tot:,.0f}  实测全 job Σ=21.63M")

# k=1 / k=3 分档
for k in (1, 3):
    b1 = sum(b for j, b, t in per_job if j["mode"] == 0 and j["k"] == k)
    t1 = sum(t for j, b, t in per_job if j["mode"] == 0 and j["k"] == k)
    print(f"  k={k}: jobs={sum(1 for j,b,t in per_job if j['mode']==0 and j['k']==k):3d}  beats={b1:>10,}  tot={t1:>14,.0f}  util={b1/t1:.1%}")

# CONV 慢 job 榜（模型 tot）
rank = sorted((x for x in per_job if x[0]["mode"] == 0), key=lambda x: -x[2])
print("\n模型 CONV 慢 job 榜 top12：jid(k,cit,cot,HxW->HoxWo) beats tot util")
for j, b, t in rank[:12]:
    print(f"  job{j['jid']:>3} k={j['k']} cit={j['cit']:>2} cot={j['cot']:>2} {j['H']}x{j['W']}->{j['Ho']}x{j['Wo']}"
          f"  beats={b:>9,} tot={t:>12,.0f} util={b/t:6.1%}")

json.dump([dict(jid=j["jid"], mode=j["mode"], k=j["k"], s=j["s"], cit=j["cit"], cot=j["cot"],
                H=j["H"], W=j["W"], Ho=j["Ho"], Wo=j["Wo"], split=j["split"]) for j in jobs],
          open(r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi\tools\_jobs_decoded.json", "w"),
          ensure_ascii=False, indent=1)
print("\n已解码落盘 _jobs_decoded.json")
