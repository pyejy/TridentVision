# dump_jobtab.py — 板上逐 job MAC/TOT 全表 dump 成 CSV（分析用）
# MAC[0..127] @0x8C300400 + TOT 全表 @0x8C300600 (jobs段早中期时 [0..10]=真TOT)
import re, sys, statistics as st

txt = open("prof_dump_out.txt", encoding="ascii", errors="replace").read().splitlines()

def collect(tag, n_first_inline):
    """收集某轮某段的值（行内首值+后续行）"""
    vals = []
    cur = None
    for ln in txt:
        m = re.match(r"PROF_R(\d+)_(\w+)\s*(?:[0-9A-Fa-f]{8}:\s+([0-9A-Fa-f]{8}))?", ln)
        if m:
            cur = (int(m.group(1)), m.group(2)) if m.group(3) else None
            if cur and m.group(3):
                rounds.setdefault(cur[0], {}).setdefault(cur[1], []).append(int(m.group(3), 16))
            elif m.group(3) is None:
                cur = (int(m.group(1)), m.group(2))
                rounds.setdefault(cur[0], {}).setdefault(cur[1], [])
            continue
        m2 = re.match(r"\s*([0-9A-Fa-f]{8}):\s+([0-9A-Fa-f]{8})\s*$", ln)
        if m2 and cur:
            rounds[cur[0]][cur[1]].append(int(m2.group(2), 16))

rounds = {}
collect(None, 0)

# 多轮中位数合成（帧间摆动滤波）
def med_col(key, idx):
    vs = [rounds[r][key][idx] for r in sorted(rounds) if len(rounds[r].get(key, [])) > idx]
    return int(st.median(vs)) if vs else None

mac = [med_col("MAC0_127", i) for i in range(128)]
tot = [med_col("OVL", i) for i in range(11)] + [med_col("TOT11_138", i) for i in range(128)]

with open("jobtab_r11.csv", "w") as f:
    f.write("jid,mac,tot\n")
    for j in range(139):
        f.write(f"{j},{mac[j] if j < 128 else ''},{tot[j]}\n")

print(f"ΣMAC[0..127]={sum(mac)}  ΣTOT={sum(tot)}  ΣTOT@75MHz={sum(tot)/75000.0:.2f}ms")
print("慢 job 榜 top10（by tot）:")
top = sorted(range(139), key=lambda j: -(tot[j] or 0))[:10]
for j in top:
    print(f"  job{j:3d}: tot={tot[j]:>9d} ({tot[j]/75000.0:6.2f}ms)  mac={mac[j] if j<128 else '?':>9}")
