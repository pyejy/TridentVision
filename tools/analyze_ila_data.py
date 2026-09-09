# -*- coding: utf-8 -*-
"""分析数据面 ILA — frame_done 触发, 定案全黑根因"""
import csv, os

BASE = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\TridentVision\TridentVision.runs\ila_GigEtoHDMI_synth_1"
FILES = ["iladata_1.csv", "iladata_2.csv", "iladata_3.csv"]

def load(path):
    with open(path, newline='', encoding='utf-8', errors='replace') as f:
        rows = list(csv.reader(f))
    return rows[0], rows[2:]

def hx(v):
    v = v.strip()
    if not v: return None
    try: return int(v, 16)
    except: return None

for fname in FILES:
    header, data = load(os.path.join(BASE, fname))
    H = {h.strip(): i for i, h in enumerate(header)}
    def col(name): return H.get(name)
    def val(r, name):
        i = col(name)
        return hx(r[i]) if i is not None and i < len(r) else None

    n = len(data)
    trigs = [i for i, r in enumerate(data) if r[col('TRIGGER')].strip() == '1']

    # 关键数据序列
    def series(name):
        i = col(name)
        return [hx(r[i]) if i is not None and i < len(r) else None for r in data]

    pkt_parsed = series('r_gvsp_pkt_2[15:0]')     # parser 本帧解析包数
    wr_data    = series('g2d_dbg_wr_data[31:0]')  # 写 DDR 数据
    wline      = series('g2d_dbg_line_cnt[8:0]')  # 写侧行号
    rd_data    = series('line_wr_data[31:0]')     # 读 DDR 数据
    rline      = series('line_cnt[8:0]')          # 读侧行号
    wr_start   = series('g2d_wr_start')
    line_wr_en = series('line_wr_en')

    # 触发点(frame_done 瞬间)快照
    t0 = trigs[0] if trigs else 0
    snap = {k: val(data[t0], k) for k in
            ['r_gvsp_pkt_2[15:0]', 'g2d_dbg_wr_data[31:0]', 'g2d_dbg_line_cnt[8:0]',
             'line_wr_data[31:0]', 'line_cnt[8:0]', 'g2d_capture_bank[0:0]', 'gvcp_ready_sync']}

    # 统计非零
    def nonzero(s): return sum(1 for x in s if x not in (0, None))
    def uniq(s, k=10):
        seen, out = set(), []
        for x in s:
            if x is not None and x not in seen:
                seen.add(x); out.append(x)
            if len(out) >= k: break
        return out

    print(f"===== {fname} ({n} 样本, 触发点={trigs}) =====")
    print(f"  [frame_done 瞬间快照]")
    print(f"    parser 本帧解析包数 = {snap['r_gvsp_pkt_2[15:0]']}  (满帧应为 221)")
    print(f"    写侧当前行号 cur_line = {snap['g2d_dbg_line_cnt[8:0]']}  (写满应为 479)")
    print(f"    写 DDR 数据 wr_data = 0x{snap['g2d_dbg_wr_data[31:0]']:08x}" if snap['g2d_dbg_wr_data[31:0]'] is not None else "    写数据读取失败")
    print(f"    读 DDR 数据 rd_data = 0x{snap['line_wr_data[31:0]']:08x}" if snap['line_wr_data[31:0]'] is not None else "    读数据读取失败")
    print(f"    读侧行号 line_cnt = {snap['line_cnt[8:0]']}  bank = {snap['g2d_capture_bank[0:0]']}")
    print(f"  [全窗统计]")
    print(f"    写数据非零样本: {nonzero(wr_data)}/{n}   唯一值样例: {[f'0x{x:08x}' for x in uniq(wr_data, 8)]}")
    print(f"    读数据非零样本: {nonzero(rd_data)}/{n}   唯一值样例: {[f'0x{x:08x}' for x in uniq(rd_data, 8)]}")
    print(f"    写侧行号范围: {min(x for x in wline if x is not None)} ~ {max(x for x in wline if x is not None)}")
    print(f"    parser 包数范围: {min(x for x in pkt_parsed if x is not None)} ~ {max(x for x in pkt_parsed if x is not None)}")
    wr_pulses = sum(1 for a, b in zip(wr_start, wr_start[1:]) if a == 0 and b == 1)
    lw_pulses = sum(1 for a, b in zip(line_wr_en, line_wr_en[1:]) if a == 0 and b == 1)
    print(f"    wr_start 脉冲={wr_pulses}  line_wr_en(读侧写FIFO) 脉冲={lw_pulses}")
    print()
