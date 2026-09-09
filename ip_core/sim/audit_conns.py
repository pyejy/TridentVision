# audit_conns.py — 一次性审计：旧顶层 vs tv3_ip_core 逐实例端口连接 diff
# 预期差异仅：demux 三路化（u_axil/u_romdma 的 *VALID）、门控1（u_eng.rst_n）、
# 门控3（u_topk_pp AWVALID/WVALID+done_pulse）、vid taps（u_hdmi_display +4）、
# sxg 内部全宽线改名（u_axi_master_write_g2d AWID/WSTRB）。
import re, pathlib

ROOT = pathlib.Path(r"C:\Users\ASUS\Documents\kimi\workspace")
OLD = (ROOT / r"TridentVision_auto_work\stage3_hdmi\hdl\stage3_hdmi_top.v.bak_ip3").read_text(encoding="utf-8")
NEW = (ROOT / r"TridentVision_ip\ip_core\rtl\tv3_ip_core.v").read_text(encoding="utf-8")

def strip_comments(t):
    t = re.sub(r"/\*.*?\*/", "", t, flags=re.S)
    return re.sub(r"//[^\n]*", "", t)

def inst_conns(text, inst):
    text = strip_comments(text)
    m = re.search(r"\b" + re.escape(inst) + r"\s*\(", text)
    if not m:
        return None
    # 平衡括号扫描取实例体
    i = text.index("(", m.end() - 1)
    depth, j = 0, i
    while True:
        c = text[j]
        if c == "(": depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0: break
        j += 1
    body = text[i + 1:j]
    conns = {}
    for pm in re.finditer(r"\.([A-Za-z0-9_]+)\s*\(([^)]*)\)", body):
        conns[pm.group(1)] = re.sub(r"\s+", "", pm.group(2))
    return conns

INSTS = ["u_axim", "u_axil", "u_tfload", "u_romdma", "u_eng",
         "u_axi_master_read", "u_frame_reader", "u_fifo_line_buffer", "u_hdmi_display",
         "u_udp_rx_top", "u_gvsp_wd", "u_gvsp_parser", "u_gvsp_to_ddr_adapter",
         "u_axi_master_write_g2d", "u_pool_feed", "u_snap_pp", "u_topk_pp"]

total_diff = 0
for inst in INSTS:
    co, cn = inst_conns(OLD, inst), inst_conns(NEW, inst)
    assert co and cn, f"{inst} missing"
    diffs = [(k, co.get(k), cn.get(k)) for k in sorted(set(co) | set(cn)) if co.get(k) != cn.get(k)]
    if diffs:
        total_diff += len(diffs)
        print(f"--- {inst}（差异 {len(diffs)} 条）---")
        for k, a, b in diffs:
            print(f"    .{k}: 旧({a}) -> 新({b})")
    else:
        print(f"OK  {inst}: {len(co)} 条连接逐字一致")
print()
print(f"差异合计 {total_diff} 条（应全部落在任务书文档化改动内）")
