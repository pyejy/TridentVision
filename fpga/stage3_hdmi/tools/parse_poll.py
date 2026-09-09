# parse_poll.py — 解析 _stage_poll 20s 轮询: 帧边界/jobs段/帧尾各段墙钟
import re, statistics as st

rows = []
for ln in open("stage_poll_out.txt", encoding="ascii", errors="replace"):
    m = re.match(r"P (\d+) ((?:[0-9A-Fa-f]{8} ?)+)", ln)
    if m:
        t = int(m.group(1))
        v = [int(x, 16) for x in m.group(2).split()]
        if len(v) >= 16:
            rows.append((t, v))
print(f"rows={len(rows)}")

# v0=infer_cnt v4=stage v5=iter累计
events = []
prev = rows[0][1]
for t, v in rows[1:]:
    if v[0] != prev[0]:
        events.append((t, "FLIP", prev[0], v[0]))
    if v[4] != prev[4]:
        events.append((t, f"STG{prev[4]}->{v[4]}", None, None))
    prev = v

flips = [e for e in events if e[1] == "FLIP"]
print(f"infer 翻转 {len(flips)} 次")
periods = [flips[i+1][0] - flips[i][0] for i in range(len(flips)-1)]
print(f"帧周期: med={st.median(periods):.1f}ms  mean={st.mean(periods):.1f}  min={min(periods)}  max={max(periods)}")

# 每帧: T_flip -> stage250首现 (crop+finish保险) ; 250首现 -> 252末现 (snapshot MB窗口) ;
#       252末现 -> 下帧260首现 (stamp+printf+帧末+job0头) ; 260首现 -> 下帧flip (jobs主体)
segs = {"crop+fin保险": [], "snapshot": [], "stamp+printf+尾": [], "jobs主体": []}
frame_ms = []
for i in range(len(flips) - 1):
    t0, t1 = flips[i][0], flips[i+1][0]
    win = [(t, v) for t, v in rows if t0 <= t < t1]
    if not win:
        continue
    stg = [(t, v[4]) for t, v in win]
    def first(val):
        for t, s in stg:
            if s == val:
                return t
        return None
    def last_in(a, b):
        ts = [t for t, s in stg if s in (a, b)]
        return ts[-1] if ts else None
    t250 = first(250)
    t260 = first(260)
    t252_last = None
    if t250:
        cand = [t for t, s in stg if t >= t250 and s in (251, 252)]
        if cand:
            t252_last = cand[-1]
    if t250 and t260 and t252_last:
        segs["crop+fin保险"].append(t250 - t0)
        segs["snapshot"].append(t252_last - t250)
        segs["stamp+printf+尾"].append(t260 - t252_last)
        segs["jobs主体"].append(t1 - t260)
        frame_ms.append(t1 - t0)

print(f"\n完整可分解帧数={len(frame_ms)}")
for k, arr in segs.items():
    if arr:
        print(f"{k:14s} n={len(arr):3d}  med={st.median(arr):7.1f}ms  mean={st.mean(arr):7.1f}  p10={sorted(arr)[len(arr)//10]:6.1f}  p90={sorted(arr)[min(len(arr)-1, len(arr)*9//10)]:6.1f}")
tot = sum(st.median(v) for v in segs.values() if v)
print(f"分段中位合计={tot:.1f}ms  vs 帧周期中位={st.median(periods):.1f}ms")

# stage 值总体占比（粗验）
from collections import Counter
c = Counter(v[4] for _, v in rows)
print("\nstage 采样点占比:")
for s, n in c.most_common(8):
    print(f"  stage={s:3d}  n={n:5d}  ({n/len(rows)*100:.1f}%)")
