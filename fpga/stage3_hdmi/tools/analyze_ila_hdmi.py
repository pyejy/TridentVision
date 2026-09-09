#!/usr/bin/env python
# analyze_ila_hdmi.py — 解析 ila_display CSV（列名=信号名）：
#   每显示行写拍/读拍计数、FIFO 占用轨迹、reader 事件时序、帧起点 flush/kick
import csv, sys

path = sys.argv[1] if len(sys.argv) > 1 else "ila_capture/line_req.csv"
with open(path, newline='') as f:
    rd = csv.reader(f)
    hdr = next(rd)
    radix = next(rd)
    cols = {name: i for i, name in enumerate(hdr)}
    rows = []
    for r in rd:
        if not r or not r[0].isdigit():
            continue
        rows.append(r)

def g(r, name):
    i = cols.get(name)
    if i is None:
        for k, v in cols.items():
            if k == name or k.startswith(name + "["):
                i = v
                break
    v = r[i]
    try:
        return int(v, 16)
    except ValueError:
        try:
            return int(v)
        except ValueError:
            return 0

print(f"file={path} samples={len(rows)} cols={len(cols)}")
trig = [i for i, r in enumerate(rows) if g(r, "TRIGGER")]
print(f"TRIGGER 位置: {trig[:4]}")

# ---- 信号沿检测 ----
def edges(name):
    out = []
    prev = 0
    for i, r in enumerate(rows):
        v = g(r, name)
        if v and not prev:
            out.append(i)
        prev = v
    return out

ev_names = ["next_line_req_sync", "next_frame_sync", "fifo_flush", "rd_start",
            "rd_done", "line_wr_en", "fifo_rd_en"]
ev = {n: edges(n) for n in ev_names}
print("事件计数:", {n: len(v) for n, v in ev.items()})

# ---- FIFO 占用轨迹（line_wr_en 为电平型：每拍高电平=写 1 拍；fifo_rd_en 为像素域脉冲：上升沿=读 1 拍） ----
wrset = set(ev["line_wr_en"]); rdset = set(ev["fifo_rd_en"])
q = 0; qmax = 0; qmin = 0
qtrace = []
for i, r in enumerate(rows):
    if g(r, "line_wr_en"): q += 1          # 电平型：每高拍写 1 拍
    if i in rdset: q -= 1                  # 脉冲型：每沿读 1 拍
    qmax = max(qmax, q); qmin = min(qmin, q)
    qtrace.append(q)
print(f"FIFO 占用(拍): min={qmin} max={qmax} 末值={qtrace[-1]}")
print("占用直方图:", {v: qtrace.count(v) for v in sorted(set(qtrace))[:20]})

# ---- 按 active 分行：每行 wr/rd 拍数 ----
lines = []
in_act = False; st = 0
for i, r in enumerate(rows):
    a = g(r, "dbg_active_px")
    if a and not in_act:
        in_act = True; st = i
    elif not a and in_act:
        in_act = False; lines.append((st, i))
if in_act: lines.append((st, len(rows)))

print(f"\nactive 行段数: {len(lines)}")
print(f"{'行':>3} {'样点区间':>13} {'hcnt':>9} {'line_cnt':>8} {'wr拍':>4} {'rd拍':>4} {'q@行首':>6} {'q@行末':>6} {'full':>4}")
for li, (s, e) in enumerate(lines[:24]):
    seg = range(s, e)
    wrn = sum(1 for i in seg if g(rows[i], "line_wr_en"))   # 高电平拍数=写拍数
    rdn = sum(1 for i in seg if i in rdset)                 # 上升沿数=读拍数
    h0, h1 = g(rows[s], "hcnt"), g(rows[e-1], "hcnt")
    lc = g(rows[s], "line_cnt")
    full = any(g(rows[i], "line_fifo_full") for i in seg)
    print(f"{li:>3} {s:>6}..{e:<6} {h0:>4}..{h1:<4} {lc:>8} {wrn:>4} {rdn:>4} {qtrace[s]:>6} {qtrace[e-1]:>6} {int(full):>4}")

# ---- reader 事件时间线 ----
print("\nreader 事件（sample, line_cnt, beat_cnt, state, q, hcnt）:")
tl = []
for n in ["next_line_req_sync", "next_frame_sync", "fifo_flush", "rd_start", "rd_done"]:
    for i in ev[n][:12]:
        tl.append((i, n))
for i, n in sorted(tl)[:40]:
    r = rows[i]
    print(f"  {i:>6} {n:<18} lc={g(r,'line_cnt'):>3} beat={g(r,'beat_cnt'):>3} st={g(r,'state')} q={qtrace[i]:>3} hcnt={g(r,'hcnt'):>4}")

# ---- rd_start → 首 wr_en 延迟（AXI 行取延迟） ----
print("\nrd_start → 首个 wr_en 延迟(clk_50 拍):")
wr_all = sorted(ev["line_wr_en"])
for i in ev["rd_start"][:8]:
    nxt = next((w for w in wr_all if w >= i), None)
    if nxt is not None:
        print(f"  rd_start@{i} lc={g(rows[i],'line_cnt')} → wr@{nxt}  Δ={nxt-i}")
