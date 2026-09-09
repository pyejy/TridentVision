# -*- coding: utf-8 -*-
"""精确分析 ILA CSV: 提取 FIFO 写/读/满/空 + 视频时序信号的跳变"""
import csv, sys

COLS = {
    'frame_done': 5, 'wr_start': 6, 'wr_done': 7, 'wr_idle': 8,
    'rd_start': 9, 'rd_done': 10, 'line_cnt': 11, 'next_line_req': 12,
    'line_wr_en': 15, 'fifo_full': 16, 'fifo_empty': 17, 'fifo_rd_en': 18,
    'act': 19, 'hsync': 20, 'vsync': 21, 'locked': 22, 'gvcp_ready': 23,
    'state': 24, 'pkt_gvsp': 32,
}

def load(path):
    rows = []
    with open(path, newline='', encoding='utf-8', errors='replace') as f:
        r = csv.reader(f)
        next(r); next(r)  # header + radix
        for row in r:
            if len(row) < 37: continue
            rows.append(row)
    return rows

def v(row, name):
    s = row[COLS[name]].strip()
    try:
        return int(s, 16)
    except ValueError:
        return -1

def analyze(path):
    rows = load(path)
    print(f"===== {path}  ({len(rows)} samples) =====")
    # 电平信号: 记录跳变沿
    for sig in ['frame_done','wr_start','wr_done','rd_start','rd_done','next_line_req',
                'line_wr_en','fifo_full','fifo_empty','fifo_rd_en','act','hsync','vsync','gvcp_ready']:
        edges = []
        prev = v(rows[0], sig)
        for i in range(1, len(rows)):
            cur = v(rows[i], sig)
            if cur != prev:
                edges.append((i, prev, cur))
                prev = cur
        # 压缩显示: 脉冲类信号只显示上升沿和计数
        rises = [e for e in edges if e[2] == 1]
        if len(edges) > 24:
            print(f"  {sig:14s}: {len(rises)} 次上升沿, 前12个位置: {[e[0] for e in rises[:12]]}")
        else:
            print(f"  {sig:14s}: 跳变 {edges}")
    # line_cnt 变化范围
    lcs = [v(r,'line_cnt') for r in rows]
    print(f"  line_cnt: min={min(lcs)} max={max(lcs)} 首尾=({lcs[0]},{lcs[-1]})")
    sts = set(v(r,'state') for r in rows)
    print(f"  state 值集合: {sorted(sts)}")
    # wr_en 连段统计
    segs = []
    i = 0
    while i < len(rows):
        if v(rows[i],'line_wr_en') == 1:
            j = i
            while j < len(rows) and v(rows[j],'line_wr_en') == 1: j += 1
            segs.append((i, j-1, j-i)); i = j
        else: i += 1
    print(f"  line_wr_en 连段: {segs[:20]}")
    # rd_en 脉冲位置
    rd = [i for i in range(len(rows)) if v(rows[i],'fifo_rd_en')==1]
    print(f"  fifo_rd_en=1 的样本数: {len(rd)}, 位置(前40): {rd[:40]}")
    # full
    fu = [i for i in range(len(rows)) if v(rows[i],'fifo_full')==1]
    print(f"  fifo_full=1 的样本数: {len(fu)}")

for p in sys.argv[1:]:
    analyze(p)
