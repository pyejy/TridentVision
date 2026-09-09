# -*- coding: utf-8 -*-
"""分析 4 份 g2d_wr_start 触发的 ILA 数据 — 定位'模拟器全黑'"""
import csv, sys, os

BASE = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\TridentVision\TridentVision.runs\ila_GigEtoHDMI_synth_1"
FILES = [f"iladata_g2d_wr_start_upedge{i}.csv" for i in range(1, 5)]

def load(path):
    with open(path, newline='', encoding='utf-8', errors='replace') as f:
        rows = list(csv.reader(f))
    header, radix, data = rows[0], rows[1], rows[2:]
    return header, data

def col_idx(header, name):
    for i, h in enumerate(header):
        if h.strip() == name:
            return i
    return None

def hx(v):
    v = v.strip()
    if v.lower().startswith('0x'): v = v[2:]
    try: return int(v, 16)
    except: return None

def bn(v):
    v = v.strip()
    try: return int(v, 2)
    except:
        try: return int(v, 16)
        except: return None

for fname in FILES:
    path = os.path.join(BASE, fname)
    header, data = load(path)
    H = {h.strip(): i for i, h in enumerate(header)}
    def get(row, name, base='hex'):
        i = H.get(name)
        if i is None or i >= len(row): return None
        v = row[i].strip()
        if not v: return None
        if base == 'hex': return hx(v)
        if base == 'bin': return bn(v)
        if base == 'dec':
            try: return int(v)
            except: return None
        return v

    n = len(data)
    # 关键信号序列
    def series(name, base='hex'):
        return [get(r, name, base) for r in data]

    wr_start  = series('g2d_wr_start')
    frame_done= series('g2d_frame_done')
    wr_idle   = series('wr_idle')
    wr_done   = series('wr_done')
    rd_start  = series('rd_start')
    rd_done   = series('rd_done')
    line_wr_en= series('line_wr_en')
    line_cnt  = series('line_cnt[8:0]')
    nlr       = series('next_line_req_sync')
    fifo_emp  = series('dbg_fifo_empty_sync')
    fifo_rd   = series('dbg_fifo_rd_en_sync')
    hdmi_act  = series('dbg_hdmi_active_sync')
    vsync     = series('dbg_hdmi_vsync_sync')
    bank_w    = series('g2d_capture_bank[0:0]')
    ready     = series('gvcp_ready_sync')
    state     = series('r_gvcp_state_2[4:0]')
    pkt_tot   = series('r_pkt_total_2[7:0]')
    pkt_gvsp  = series('r_pkt_gvsp_2[7:0]')
    dport     = series('r_last_dport_2[15:0]')

    def pulses(s):
        c = 0
        for a, b in zip(s, s[1:]):
            if a == 0 and b == 1: c += 1
        return c

    # 窗口边界 (TRIGGER=1 的位置)
    trigs = [i for i, r in enumerate(data) if r[H['TRIGGER']].strip() == '1']

    # line_cnt 跳变统计 (跨窗口边界忽略)
    lc_changes = []
    for a in range(n - 1):
        if line_cnt[a] is None or line_cnt[a+1] is None: continue
        if (a + 1) in trigs and a + 1 != 0: continue  # 跨窗口
        if line_cnt[a+1] != line_cnt[a]:
            lc_changes.append((a, line_cnt[a], line_cnt[a+1]))

    print(f"===== {fname} ({n} 样本, 窗口触发点={trigs}) =====")
    print(f"  wr_start 脉冲={pulses(wr_start)}  frame_done 脉冲={pulses(frame_done)}  wr_done 脉冲={pulses(wr_done)}")
    print(f"  rd_start 脉冲={pulses(rd_start)}  rd_done 脉冲={pulses(rd_done)}  line_wr_en 脉冲={pulses(line_wr_en)}  next_line_req 脉冲={pulses(nlr)}")
    print(f"  读侧 line_cnt: 首={line_cnt[0]:03x} 尾={line_cnt[-1]:03x} 跳变次数={len(lc_changes)} (窗口内)")
    if lc_changes[:5]:
        print(f"    前5次跳变: {[(i, f'{a:x}->{b:x}') for i,a,b in lc_changes[:5]]}")
    print(f"  FIFO: empty 占空={sum(1 for x in fifo_emp if x==1)}/{n}  rd_en 占空={sum(1 for x in fifo_rd if x==1)}/{n}")
    print(f"  HDMI: active 占空={sum(1 for x in hdmi_act if x==1)}/{n}  vsync 翻转={sum(1 for a,b in zip(vsync,vsync[1:]) if a!=b)}")
    print(f"  bank(写侧capture) 首={bank_w[0]} 尾={bank_w[-1]}  gvcp_ready 恒={set(ready)}  gvcp_state 恒={set(state)}")
    print(f"  pkt_total 首={pkt_tot[0]:02x} 尾={pkt_tot[-1]:02x}  pkt_gvsp 首={pkt_gvsp[0]:02x} 尾={pkt_gvsp[-1]:02x}  dport={dport[0]:04x}" if pkt_tot[0] is not None else "  pkt 计数读取失败")
    print()
