# analyze_ila.py — 解析 grab_ila_uart.tcl 导出的 ILA CSV，判定四种终局
# 用法：python analyze_ila.py [ila_capture 目录]
import csv, os, sys, glob

D = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "ila_capture")

def load(path):
    with open(path, newline='', encoding='utf-8', errors='replace') as f:
        rows = list(csv.reader(f))
    hdr = rows[0]
    data = [[c.strip() for c in r] for r in rows[1:] if r and any(c.strip() for c in r)]
    return hdr, data

def col(hdr, *pats):
    for i, h in enumerate(hdr):
        hl = h.lower()
        if any(p in hl for p in pats):
            return i
    return None

def vals(data, i, cast=lambda x: x):
    if i is None: return None
    out = []
    for r in data:
        try: out.append(cast(r[i]))
        except Exception: out.append(None)
    return out

def hx(v):
    if v is None: return "?"
    try: return format(int(str(v), 0) if str(v).startswith("0x") else int(str(v)), "08X")
    except Exception: return str(v)

def report_levels(path):
    print(f"\n===== {os.path.basename(path)}（电平快照）=====")
    hdr, data = load(path)
    print("列:", hdr)
    # probe0 为 3 位拼接：bit0=peripheral_aresetn(In0), bit1=interconnect_aresetn(In1), bit2=uart_txd(In2)
    i = col(hdr, "probe0")
    v = vals(data, i, lambda x: int(str(x), 0) if str(x).startswith("0x") else int(float(x)))
    if v:
        for bit, name in [(0, "peripheral_aresetn"), (1, "interconnect_aresetn"), (2, "uart_txd")]:
            ones = sum(1 for x in v if x is not None and (x >> bit) & 1)
            print(f"  bit{bit} {name}: 1 占比 {ones}/{len(v)} {'=恒1(释放)' if ones==len(v) else '=恒0(钳位!)' if ones==0 else '=有翻转'}")
    else:
        for name, pats in [("probe0(peripheral_aresetn)", ["probe0"]),
                           ("probe1(interconnect_aresetn)", ["probe1"]),
                           ("probe2(uart_txd)", ["probe2"])]:
            i = col(hdr, *pats)
            v = vals(data, i, lambda x: int(float(x)) if x not in ("", None) else None)
            if v:
                ones = sum(1 for x in v if x == 1)
                print(f"  {name}: 1 占比 {ones}/{len(v)} {'=恒1(释放)' if ones==len(v) else '=恒0(钳位!)' if ones==0 else '=有翻转'}")

def report_axi(path, tag):
    print(f"\n===== {os.path.basename(path)}（{tag}）=====")
    hdr, data = load(path)
    n = len(data)
    i_arv = col(hdr, "slot_0_axi_arvalid", "arvalid")
    i_arr = col(hdr, "slot_0_axi_arready", "arready")
    i_rv  = col(hdr, "slot_0_axi_rvalid", "rvalid")
    i_rr  = col(hdr, "slot_0_axi_rready", "rready")
    i_rd  = col(hdr, "slot_0_axi_rdata", "rdata")
    i_rp  = col(hdr, "slot_0_axi_rresp", "rresp")
    i_awv = col(hdr, "slot_0_axi_awvalid", "awvalid")
    i_awr = col(hdr, "slot_0_axi_awready", "awready")
    i_wv  = col(hdr, "slot_0_axi_wvalid", "wvalid")
    i_wr  = col(hdr, "slot_0_axi_wready", "wready")
    i_bv  = col(hdr, "slot_0_axi_bvalid", "bvalid")
    i_bp  = col(hdr, "slot_0_axi_bresp", "bresp")
    g = lambda i: vals(data, i, lambda x: int(float(x)) if x not in ("", None) else None)
    arv, arr, rv, rr = g(i_arv), g(i_arr), g(i_rv), g(i_rr)
    rd, rp = vals(data, i_rd), vals(data, i_rp)
    awv, awr, wv, wr, bv, bp = g(i_awv), g(i_awr), g(i_wv), g(i_wr), g(i_bv), vals(data, i_bp)
    def edges(sig):
        if not sig: return []
        return [k for k in range(1, len(sig)) if sig[k-1] == 0 and sig[k] == 1]
    ev = []
    for nm, sig in [("ARVALID", arv), ("ARREADY", arr), ("RVALID", rv), ("AWVALID", awv), ("AWREADY", awr), ("WVALID", wv), ("WREADY", wr), ("BVALID", bv)]:
        e = edges(sig)
        if e: ev.append((nm, e[:6]))
    if not ev:
        print("  无任何握手信号跳变（触发失败或总线完全静止）")
    for nm, e in ev:
        print(f"  {nm} 上升沿@样本 {e}")
    # 事务序列：围绕第一个 ARVALID 边打印窗口
    base = None
    for nm, e in ev:
        if nm in ("ARVALID", "AWVALID") and e: base = max(0, e[0] - 2); break
    if base is not None:
        print("  事务窗口(样本: ARV ARR RV RR RDATA RRESP | AWV AWR WV WR BV BRESP):")
        for k in range(base, min(base + 40, n)):
            def b(sig): return "?" if not sig or sig[k] is None else str(sig[k])
            print(f"    [{k:5d}] {b(arv)} {b(arr)} {b(rv)} {b(rr)} {hx(rd[k]) if rd else '?'} {hx(rp[k])[-2:] if rp else '?'} | {b(awv)} {b(awr)} {b(wv)} {b(wr)} {b(bv)} {hx(bp[k])[-2:] if bp else '?'}")
    # 终局判定
    print("  --- 终局判定 ---")
    if arv and any(arv):
        if arr and not any(arr):
            print("  >> ARVALID 发出但 ARREADY 从未拉高 = 从机不应答（终局2）")
        elif rv and any(rv):
            zeros = all((x in (None, "0", 0, "0x0")) for x in rd if True)
            print(f"  >> RVALID 出现，RDATA 全零={zeros}（{'数据通断裂/从机返0（终局4）' if zeros else '有真数据'}）")
        else:
            print("  >> AR 完成但无 RVALID = 从机应答不完整")
    else:
        print("  >> 未见 ARVALID：触发条件未命中或 MB 未发事务（查 XSCT 触发侧）")

for f in sorted(glob.glob(os.path.join(D, "*.csv"))):
    bn = os.path.basename(f)
    if "levels" in bn: report_levels(f)
    elif "read" in bn: report_axi(f, "读事务")
    elif "write" in bn: report_axi(f, "写事务")
    else: report_axi(f, "未知")
