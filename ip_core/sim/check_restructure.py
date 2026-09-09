# ============================================================================
# check_restructure.py — IP3 顶层重构对账脚本
# 断言：
#   ① 新旧 stage3_hdmi_top 端口列表逐位一致（名称/方向/宽度/顺序）
#   ② 旧顶层全部实例名在新结构中可追踪（在 tv3_ip_core.v 或新顶层内），
#     且 u_license（新增）存在于 tv3_ip_core.v
#   ③ bd_i（tv3h_bd_wrapper）端口连接表新旧逐字一致
# 退出码：0 = 全过；1 = 有失配。
# ============================================================================
import re, sys, pathlib

ROOT = pathlib.Path(r"C:\Users\ASUS\Documents\kimi\workspace")
OLD_TOP = ROOT / r"TridentVision_auto_work\stage3_hdmi\hdl\stage3_hdmi_top.v.bak_ip3"
NEW_TOP = ROOT / r"TridentVision_auto_work\stage3_hdmi\hdl\stage3_hdmi_top.v"
IP_CORE = ROOT / r"TridentVision_ip\ip_core\rtl\tv3_ip_core.v"

def strip_comments(text):
    # 去块注释与行注释（本工程无字符串字面量内含 // 的情形）
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r"//[^\n]*", "", text)
    return text

def parse_ports(text, module):
    """抽取 module 头端口表 → [(dir, width, name), ...]（ANSI 风格，一行一个）"""
    m = re.search(r"\bmodule\s+" + re.escape(module) + r"\s*\((.*?)\);", text, re.S)
    assert m, f"module {module} header not found"
    body = m.group(1)
    ports = []
    for line in body.splitlines():
        line = line.strip().rstrip(",")
        if not line:
            continue
        mm = re.match(r"(input|output|inout)\s+(?:wire\s+|reg\s+)?(\[[^\]]*\])?\s*([A-Za-z_]\w*)$", line)
        assert mm, f"unparseable port line: {line!r}"
        direction, width, name = mm.group(1), mm.group(2) or "", mm.group(3)
        width = re.sub(r"\s+", "", width)
        ports.append((direction, width, name))
    return ports

def parse_instances(text):
    """抽取模块例化 → {实例名: 模块名}（匹配 `<mod> [#(...)] <inst> (` 形态）"""
    insts = {}
    # 参数化与非参数化两种形态；实例名限定合法标识符
    pat = re.compile(
        r"^\s*([A-Za-z_]\w*)\s*(?:#\s*\([^;]*?\)\s*)?\b(u_[A-Za-z0-9_]+|bd_i)\s*\(",
        re.M | re.S)
    for m in pat.finditer(text):
        mod, inst = m.group(1), m.group(2)
        insts[inst] = mod
    return insts

def parse_bd_conns(text):
    """抽取 bd_i 例化的 .PORT(expr) 连接表 → {port: normalized_expr}"""
    m = re.search(r"tv3h_bd_wrapper\s+bd_i\s*\((.*?)\n\s*\);", text, re.S)
    assert m, "bd_i instance not found"
    body = m.group(1)
    conns = {}
    for pm in re.finditer(r"\.([A-Za-z0-9_]+)\s*\(([^)]*)\)", body):
        port, expr = pm.group(1), re.sub(r"\s+", "", pm.group(2))
        assert port not in conns, f"bd_i port {port} bound twice"
        conns[port] = expr
    return conns

old = strip_comments(OLD_TOP.read_text(encoding="utf-8"))
new = strip_comments(NEW_TOP.read_text(encoding="utf-8"))
ipc = strip_comments(IP_CORE.read_text(encoding="utf-8"))

errors = 0
def chk(cond, msg):
    global errors
    print(("PASS: " if cond else "FAIL: ") + msg)
    if not cond:
        errors += 1

# ---------- ① 顶层端口列表逐位一致 ----------
po, pn = parse_ports(old, "stage3_hdmi_top"), parse_ports(new, "stage3_hdmi_top")
chk(po == pn, f"① 顶层端口列表逐位一致（旧 {len(po)} 个 / 新 {len(pn)} 个）")
if po != pn:
    for i, (a, b) in enumerate(zip(po, pn)):
        if a != b:
            print(f"    首个差异 #{i}: 旧 {a} vs 新 {b}")
            break
    so, sn = {p[2] for p in po}, {p[2] for p in pn}
    if so - sn: print(f"    仅旧有: {sorted(so - sn)}")
    if sn - so: print(f"    仅新有: {sorted(sn - so)}")

# ---------- ② 实例可追踪 ----------
inst_old = parse_instances(old)
inst_new_top = parse_instances(new)
inst_new_ipc = parse_instances(ipc)
print(f"    旧顶层实例 {len(inst_old)} 个；新顶层 {len(inst_new_top)} 个，tv3_ip_core {len(inst_new_ipc)} 个")
for inst, mod in sorted(inst_old.items()):
    if inst in inst_new_top:
        loc, mod_now = "stage3_hdmi_top", inst_new_top[inst]
    elif inst in inst_new_ipc:
        loc, mod_now = "tv3_ip_core", inst_new_ipc[inst]
    else:
        loc, mod_now = None, None
    chk(loc is not None and mod_now == mod,
        f"② 实例 {inst}（{mod}）→ {loc or '丢失!'}" + ("" if mod_now == mod else f" 模块名变为 {mod_now}"))
chk("u_license" in inst_new_ipc and inst_new_ipc["u_license"] == "dna_license",
    "② 新增实例 u_license（dna_license）存在于 tv3_ip_core")
chk("bd_i" in inst_new_top and "bd_i" not in inst_new_ipc,
    "② bd_i 留在胶合顶层且未搬入 IP 内核")
chk(inst_new_top.get("u_ip_core") == "tv3_ip_core",
    "② 新顶层例化 u_ip_core（tv3_ip_core）")

# ---------- ③ bd_i 端口连接表不变 ----------
co, cn = parse_bd_conns(old), parse_bd_conns(new)
chk(co == cn, f"③ bd_i 端口连接表逐字一致（旧 {len(co)} 条 / 新 {len(cn)} 条）")
if co != cn:
    for k in sorted(set(co) | set(cn)):
        if co.get(k) != cn.get(k):
            print(f"    差异 .{k}: 旧({co.get(k)}) vs 新({cn.get(k)})")

print()
if errors:
    print(f"CHECK FAILED: {errors} 项失配")
    sys.exit(1)
print("ALL CHECKS PASS")
