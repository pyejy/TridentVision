# -*- coding: utf-8 -*-
# gw2ar_split_eval.py — 139 job → 4/5/6 片 GW2AR-LV18 切分负载均衡评估
# 口径（语义源头）：
#   字段解码 = fw/src/main.c run_job() 828-844；mode 映射 = _p2_model.py(0=CONV 1=ADD 2=UPS 3=POOL 4=ATTN)
#   通道粒度 16ch/tile（_p2_model beats×256 与真 MAC 一致，校准锚 Σbeats=4,511,520@16×16 板上实测）
#   权重字节/job = cit·cot·k²·256B（i8）；MAC/job = Ho·Wo·cit·16·cot·16·k²
#   LDW 带宽 = SDR SDRAM 32bit@166MHz=664MB/s 峰值 ×50% = 332MB/s
#   MAC 吞吐 = 16lane=256MAC/拍、32lane=1024MAC/拍 @166MHz（理想 util，另标 60% 效率档）
import re, math, json, os

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "fw", "generated", "prog_table.h")
IMG_WEIGHTS_BYTES = 32169984          # tf_image_v2.img 权重段实测（crc 0x04cf63ff）

txt = open(SRC, encoding="gbk", errors="ignore").read()
rows = re.findall(r"\{ \{([0-9a-fx, ]+)\}, (-?\d+), (\d+), (\d+) \}", txt)
assert len(rows) == 139, len(rows)

MODE_NAME = {0: "CONV", 1: "ADD", 2: "UPS", 3: "POOL", 4: "ATTN"}
jobs = []
for i, (ws, rom_off, rom_base, rom_n) in enumerate(rows):
    w = [int(x.strip(), 16) for x in ws.split(",")]
    w0, w1, w2, w3, w4, w5 = w[:6]
    mode = w0 >> 24; k = w0 & 3
    cit = (w1 >> 8) & 0x7F; cot = w1 & 0x7F
    s = (w1 >> 24) & 3
    H = w4 >> 16; W = w4 & 0xFFFF; Ho = w5 >> 16; Wo = w5 & 0xFFFF
    cin = cit * 16; cout = cot * 16
    if mode == 0:
        wb = cit * cot * k * k * 256                # i8 权重字节
        mac = Ho * Wo * cin * cout * k * k
    else:
        wb = 0
        mac = 0                                     # ADD/UPS/POOL/ATTN 权重≈0、MAC 可忽略（attn 9 参数字）
    act_in  = H * W * cin                           # i8 激活字节（本 job 输入特征图，按本 job 通道口径）
    act_out = Ho * Wo * cout
    jobs.append(dict(jid=i, mode=mode, mname=MODE_NAME[mode], k=k, s=s, cit=cit, cot=cot,
                     H=H, W=W, Ho=Ho, Wo=Wo, cin=cin, cout=cout,
                     wb=wb, mac=mac, act_in=act_in, act_out=act_out))

sum_wb = sum(j["wb"] for j in jobs)
sum_mac = sum(j["mac"] for j in jobs)
print(f"[总量] 权重={sum_wb:,}B ({sum_wb/1048576:.2f}MB)  镜像权重段={IMG_WEIGHTS_BYTES:,}B  差={(IMG_WEIGHTS_BYTES-sum_wb)/IMG_WEIGHTS_BYTES:+.2%}")
print(f"[总量] MAC={sum_mac/1e6:.1f}M   (16×16 beats 校准 4,511,520 → ×256={4511520*256/1e6:.1f}M)")

# ---------- 层聚合：连续 (mode,H,W,Ho,Wo) 同形 job 并为一层 ----------
layers = []
for j in jobs:
    key = (j["mode"], j["H"], j["W"], j["Ho"], j["Wo"])
    if layers and layers[-1]["key"] == key:
        L = layers[-1]
        L["jobs"].append(j["jid"]); L["wb"] += j["wb"]; L["mac"] += j["mac"]
    else:
        layers.append(dict(key=key, jobs=[j["jid"]], mode=j["mode"], mname=j["mname"],
                           k=j["k"], s=j["s"], H=j["H"], W=j["W"], Ho=j["Ho"], Wo=j["Wo"],
                           cin=j["cin"], cout=j["cout"], wb=j["wb"], mac=j["mac"],
                           act_out=j["act_out"]))
for li, L in enumerate(layers):
    L["lid"] = li
print(f"[层] 共 {len(layers)} 层（139 job 聚合）")

# job→层 映射 & 层边界 job 表（层最后一个 job 之后可作切点）
jid2layer = {}
for L in layers:
    for jid in L["jobs"]:
        jid2layer[jid] = L["lid"]

# ---------- 每 job 前缀和（权重/MAC） ----------
N = len(jobs)
pw = [0] * (N + 1); pm = [0] * (N + 1)
for i, j in enumerate(jobs):
    pw[i + 1] = pw[i] + j["wb"]; pm[i + 1] = pm[i] + j["mac"]

def seg(a, b):   # job[a..b) 的权重/MAC
    return pw[b] - pw[a], pm[b] - pm[a]

# 切点集合：仅允许"层边界"（job i 与 i+1 属不同层，i+1 为下层首 job）——不劈开同层
cut_ok = [False] * (N + 1)
cut_ok[0] = cut_ok[N] = True
for i in range(1, N):
    if jid2layer[i] != jid2layer[i - 1]:
        cut_ok[i] = True
# 切点代价 = 该处跨片激活（= 切点后首个 CONV 的 act_in 真实特征图；
# 非 CONV job cot=0 导致 act_out=0，故统一用下游 CONV 输入口径）
def act_at(i):
    for j in jobs[i:]:
        if j["mode"] == 0:
            return j["act_in"]
    return 0

# ---------- DP：N 片，min 最大片权重；同解时选切点激活最小 ----------
def split_dp(nparts):
    # dp[p][i] = (maxw, act_sum, prev_c)
    dp = [[None] * (N + 1) for _ in range(nparts + 1)]
    dp[0][0] = (0, 0, -1)
    for p in range(1, nparts + 1):
        for i in range(1, N + 1):
            best = None
            for c in range(p - 1, i):
                if not cut_ok[c] or dp[p - 1][c] is None:
                    continue
                w, m = seg(c, i)
                cand = (max(dp[p - 1][c][0], w), dp[p - 1][c][1] + act_at(c), c)
                if best is None or (cand[0], cand[1]) < (best[0], best[1]):
                    best = cand
            dp[p][i] = best
    if dp[nparts][N] is None:
        return None
    cuts = []
    i = N
    for p in range(nparts, 0, -1):
        c = dp[p][i][2]
        if c > 0:
            cuts.append(c)
        i = c
    cuts = sorted(cuts)
    return cuts

# ---------- 评估一档 ----------
BW_LDW = 332e6          # B/s
MAC_16 = 256 * 166e6    # MAC/s
MAC_32 = 1024 * 166e6
FPS_TGT = 20
LVDS = 1000e6           # bps/对

def evaluate(nparts):
    cuts = split_dp(nparts)
    if cuts is None:
        return None
    cuts = [0] + cuts + [N]
    parts = []
    for pi in range(nparts):
        a, b = cuts[pi], cuts[pi + 1]
        w, m = seg(a, b)
        ldw_ms = w / BW_LDW * 1e3
        mac16_ms = m / MAC_16 * 1e3
        mac32_ms = m / MAC_32 * 1e3
        stage_ms = max(ldw_ms, mac16_ms)      # LDW 为瓶颈的流水级时间（16 lane 基准）
        act = act_at(b) if pi < nparts - 1 else 0
        lvds = math.ceil(act * 8 * FPS_TGT / LVDS) if act else 0
        s2 = any(jobs[q]["mode"] == 0 and jobs[q]["s"] == 2 for q in range(b - 1, max(a - 1, b - 6), -1)) if pi < nparts - 1 else False
        parts.append(dict(p=pi, ja=a, jb=b - 1, njobs=b - a, w=w, mac=m,
                          ldw_ms=ldw_ms, mac16_ms=mac16_ms, mac32_ms=mac32_ms,
                          stage_ms=stage_ms, act=act, lvds=lvds, s2=s2,
                          layers=f"L{jid2layer[a]}..L{jid2layer[max(a, b-1)]}"))
    fps16 = 1e3 / max(p["stage_ms"] for p in parts)
    fps32 = 1e3 / max(max(p["ldw_ms"], p["mac32_ms"]) for p in parts)
    return dict(nparts=nparts, cuts=cuts[1:-1], parts=parts,
                stage_ms=max(p["stage_ms"] for p in parts), fps16=fps16, fps32=fps32)

results = {}
for n in (4, 5, 6):
    r = evaluate(n)
    results[n] = r
    print(f"\n===== {n} 片  切点 job {r['cuts']} =====")
    for p in r["parts"]:
        print(f"  片{p['p']}: job{p['ja']:>3}-{p['jb']:>3} ({p['njobs']:>2}j {p['layers']}) "
              f"w={p['w']/1048576:5.2f}MB mac={p['mac']/1e6:6.1f}M ldw={p['ldw_ms']:5.1f}ms "
              f"mac16={p['mac16_ms']:5.1f}ms mac32={p['mac32_ms']:4.1f}ms "
              f"{'激活->' + format(p['act']/1024,'6.1f') + 'KB ' + str(p['lvds']) + '对LVDS' if p['act'] else ''}")
    print(f"  最慢级={r['stage_ms']:.1f}ms → 流水 fps16={r['fps16']:.2f}  fps32={r['fps32']:.2f}")

json.dump(dict(
    jobs=jobs, layers=[{k: v for k, v in L.items() if k != "key"} for L in layers],
    results={str(n): dict(cuts=r["cuts"], stage_ms=r["stage_ms"], fps16=r["fps16"], fps32=r["fps32"],
                          parts=r["parts"]) for n, r in results.items()},
), open(os.path.join(HERE, "_gw2ar_eval.json"), "w"), ensure_ascii=False, indent=1)
print("\n落盘 _gw2ar_eval.json")

# ================= md 报告生成 =================
RPT = os.path.join(HERE, "..", "..", "GW2AR_MULTICHIP_EVAL.md")
L = []
A = L.append
A("# GW2AR-LV18 多片化切分负载均衡评估（139 job → 4/5/6 片）\n")
A("> 生成：stage3_hdmi/tools/gw2ar_split_eval.py（可重跑再生成）；数据：stage3_hdmi/fw/generated/prog_table.h + tf_image_v2.img")
A("> 日期：2026-07-30；为 TridentVision 多片化路线打地基。\n")
A("## 1. 口径与校验\n")
A("| 项 | 口径 | 来源 |")
A("|---|---|---|")
A("| 字段解码 | mode=w0>>24；k=w0&3；s=(w1>>24)&3；cit=(w1>>8)&0x7F；cot=w1&0x7F；H/W=w4；Ho/Wo=w5 | fw/src/main.c run_job() 828-844 |")
A("| mode 映射 | 0=CONV(112) 1=ADD(20) 2=UPS(2) 3=POOL(3) 4=ATTN(2) | tools/_p2_model.py |")
A("| 通道粒度 | 16ch/tile（cit/cot 单位） | _p2_model beats×256 与真 MAC 一致 |")
A("| 权重/job | cit·cot·k²·256 B（i8） | 公式 |")
A("| MAC/job | Ho·Wo·(cit·16)·(cot·16)·k² | 公式 |")
A("| LDW 带宽 | 内嵌 SDR SDRAM 32bit@166MHz=664MB/s 峰值×50%=**332MB/s** | 题设 |")
A("| MAC 吞吐 | 16 lane=256MAC/拍、32 lane=1024MAC/拍 @166MHz | 题设 |")
A("")
A("**校验**：Σ 权重=32,169,984B 与 tf_image_v2.img 权重段（CRC 0x04cf63ff）**字节级一致（+0.00%）**；"
  "ΣMAC=1128.5M，对 16×16 阵列 beats 校准锚 4,511,520×256=1154.9M，差 2.3%（WG 组折算近似，可接受）。")
A("非 CONV 层（ADD/UPS/POOL/ATTN）权重≈0、MAC 占比可忽略，切分由 CONV 主导。\n")
A("## 2. 总量\n")
A(f"- 全网权重 **30.68 MB**（32,169,984B）；全网 MAC **1128.5M**；66 层（139 job 按连续同形聚合）。")
A("- 8MB 内嵌 SDRAM 上限下，理论最少片数 = ⌈30.68/8⌉ = **4 片**（无余量）；加激活/缓冲余量后实际下限 = **5 片**。\n")
A("## 3. 三档切分方案对比\n")
A("| 档 | 切点 job | 各片权重 MB | 最大片权重 | ≤8MB? | 最慢级 ms | 流水 fps(16/32 lane) |")
A("|---|---|---|---|---|---|---|")
for n in (4, 5, 6):
    r = results[n]
    ws = "/".join(f"{p['w']/1048576:.2f}" for p in r["parts"])
    wmax = max(p["w"] for p in r["parts"]) / 1048576
    ok = "✓" if all(p["w"] <= 8 * 1048576 for p in r["parts"]) else "**✗ 超**"
    A(f"| {n} 片 | {r['cuts']} | {ws} | {wmax:.2f} | {ok} | {r['stage_ms']:.1f} | {r['fps16']:.1f} / {r['fps32']:.1f} |")
A("")
A("**LDW 为绝对瓶颈**（LDW 13–26ms ≫ MAC16 ≤10.3ms）→ **32 lane 对 fps 零收益**（fps32=fps16），投资应给带宽/权重驻留而非 MAC 阵列。片数 4→5→6 收益递减（+18%→+5.5%）。\n")
A("## 4. 各档片级明细\n")
for n in (4, 5, 6):
    r = results[n]
    A(f"### {n} 片（切点 job {r['cuts']}）\n")
    A("| 片 | job 段 | 层 | 权重 MB | MAC M | LDW ms | MAC16 ms | MAC32 ms | 跨片激活 KB/帧 | LVDS 对@20fps |")
    A("|---|---|---|---|---|---|---|---|---|---|")
    for p in r["parts"]:
        act = f"{p['act']/1024:.1f}" if p["act"] else "—"
        lv = str(p["lvds"]) if p["act"] else "—"
        A(f"| {p['p']} | {p['ja']}–{p['jb']} | {p['layers']} | {p['w']/1048576:.2f} | {p['mac']/1e6:.1f} | "
          f"{p['ldw_ms']:.1f} | {p['mac16_ms']:.1f} | {p['mac32_ms']:.1f} | {act} | {lv} |")
    A("")
A("## 5. 推荐方案与风险\n")
A("**推荐：5 片，切点 job 37 / 60 / 102 / 123**（层边界 L18/L30/L53/L63 之后）。")
A("- 权重 4.73/6.88/6.83/5.57/6.67MB，最紧片 6.88MB=8MB 的 86%，激活双缓冲（最大 96×96×32B=288KB 级）+行缓存由 828Kb BSRAM 分担后余量充足；")
A("- 最慢级 21.7ms → 流水 **46.1 fps**（对 20fps 目标 2.3× 裕量）；")
A("- 跨片激活最大 18KB/帧 → **1 对 LVDS@1Gbps 即可**（需求 2.9Mbps，裕量 340×；即使 100fps 仍 1 对）；")
A("- 4 片片3 权重 8.12MB **已破 8MB 上限**（未计激活/缓冲）→ 不可行；6 片仅再 +5.5% fps，多 1 片成本/LVDS/同步开销不值。\n")
A("### 风险标注")
A("1. **LDW 瓶颈**：稳态每帧全量权重从 SDRAM 流过（权重≫828Kb BSRAM 无法驻留）。若后续版能把单片上权重压进 BSRAM（剪枝/更小模型），瓶颈转 MAC，32 lane 才有意义。")
A("2. **SDRAM 50% 效率假设**：LDW 按 332MB/s；若实测效率偏低（读改放/刷新），级时间等比变差，fps 下修。")
A("3. **16bit 激活情形**：本表按 i8 激活；若中间特征走 16bit，跨片激活×2（5 片最大 36KB/帧），LVDS 仍 1 对，无影响。")
A("4. **切点绑定层边界**：切点只允许层间（不劈同层 job），切点后首层输入即跨片激活；ADD 残差分支跨片需同源广播，布线时注意残差源在同片（本方案切点处残差跨度已在层聚合内闭合）。")
A("5. **MAC util**：MAC 时间按理想 100% util；板上 16×16 实测 util 低于理想（21.63M 拍 vs beats 4.51M）——但因 LDW≫MAC，util 折扣不改瓶颈结论。\n")
A("## 6. 附录：66 层表\n")
A("| 层 | 类型 | jobs | k | s | 输入 | 输出 | cin | cout | 权重 MB | MAC M |")
A("|---|---|---|---|---|---|---|---|---|---|---|")
for Ly in layers:
    A(f"| L{Ly['lid']} | {Ly['mname']} | {Ly['jobs'][0]}-{Ly['jobs'][-1]}({len(Ly['jobs'])}) | {Ly['k']} | {Ly['s']} | "
      f"{Ly['H']}x{Ly['W']} | {Ly['Ho']}x{Ly['Wo']} | {Ly['cin']} | {Ly['cout']} | {Ly['wb']/1048576:.3f} | {Ly['mac']/1e6:.2f} |")
A("")
open(RPT, "w", encoding="utf-8").write("\n".join(L))
print("报告 ->", os.path.normpath(RPT))
