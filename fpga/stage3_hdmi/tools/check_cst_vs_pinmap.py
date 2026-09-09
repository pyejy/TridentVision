#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
check_cst_vs_pinmap.py — 比对 Gowin .cst 约束与 PINMAP 分配表，必须零 mismatch。

检查项：
  ① cst 焊盘必须在该片 used 表内
  ② cst port 名 == PINMAP 网名（逐字）
  ③ IO_TYPE 基值 == 电平标准基值（LVCMOS33/LVCMOS25/LVDS25）
  ④ 方向合法矩阵：输出↔LVCMOS*/LVDS25；输入↔LVCMOS33/LVDS25；双向↔LVCMOS33
  ⑤ 网名尾 _P → 焊盘==该 LVDS 对 P 端；_N → N 端（内嵌 22 对表，残缺对不受限）
  ⑥ Diff_RESISTOR=ON 恰好只出现在 RX 差分对 P 端 port 上
  ⑦ 覆盖：used 表每一行都有对应 cst IO_LOC（零缺失）
  ⑧ OPEN_DRAIN=ON 恰好只出现在 U1 的 DDC_SCL/SDA、CEC（I2C 开漏用法）

用法：python stage3_hdmi/tools/check_cst_vs_pinmap.py
退出码：0 = 零 mismatch；1 = 有 mismatch（清单打到 stdout）
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]          # TridentVision_auto_work/
PINMAP = ROOT / "GW2AR_QN88_PINMAP_6CHIPS.md"
CST_DIR = ROOT / "gw2ar_cst"

# ---------------------------------------------------------------- LVDS 22 对（P端焊盘, N端焊盘）
PAIR = {
    1: (86, 85), 2: (84, 83), 3: (77, 76), 4: (75, 74), 5: (73, 72),
    6: (71, 70), 7: (6, 7), 8: (62, 61), 9: (54, 53), 10: (49, 48),
    11: (35, 36), 12: (37, 38), 13: (39, 40), 14: (25, 26), 15: (27, 28),
    16: (29, 30), 17: (31, 32), 18: (33, 34), 19: (10, 11), 20: (15, 16),
    21: (17, 18), 22: (19, 20),
}
# 完整对（A/B 均引出且成对使用）；残缺对的成员单独按单端校验，不走 P/N 检查
BROKEN_PADS = {6, 7, 62, 61, 54, 53, 49, 48, 15, 16, 17, 18, 19, 20}

# 每片期望 Diff_RESISTOR=ON 的 port（RX 对 P 端）
EXPECT_DIFF = {
    "U1": ["BBOX_RX_P"],
    "U2_U5": ["ACT_D_RX_P", "ACT_CLK_RX_P"],
    "U6": ["ACT_D_RX_P", "ACT_CLK_RX_P"],
}
CST_FILES = {
    "U1": "U1_pre.cst",
    "U2_U5": "U2_U5_infer.cst",
    "U6": "U6_tail.cst",
}
# PINMAP 三张表所在行区段（表头行之后到下一个空行）
TABLE_HEAD = "| 焊盘 | 管脚名 | Bank | 分配功能 | 网名 | 方向 | 电平标准 | 备注 |"

LV_BASE = re.compile(r"(LVCMOS33D|LVCMOS25D|LVCMOS18D|LVCMOS15D|LVCMOS12D|LVCMOS33|LVCMOS25|LVDS25E|LVDS25|LVDS|LVPECL33E)", re.I)


def norm_iotype(md_cell: str) -> str:
    """从 md 电平单元格提取基值：'LVDS25（#14 P）' -> LVDS25；'LVDS（对 #6 N）' -> LVDS25；
    'LVCMOS33D' 保留尾缀 D（伪差分，Rev C TMDS）。"""
    m = LV_BASE.search(md_cell)
    if not m:
        return ""
    v = m.group(1).upper()
    return "LVDS25" if v == "LVDS" else v


def parse_pinmap_tables(text: str):
    """返回 {chip: {pad: (net, direction, iotype)}}"""
    lines = text.splitlines()
    heads = [i for i, l in enumerate(lines) if l.strip() == TABLE_HEAD]
    if len(heads) != 3:
        raise RuntimeError(f"PINMAP 已用脚表头应出现 3 次，实际 {len(heads)}")
    chips = ["U1", "U2_U5", "U6"]
    out = {}
    for chip, h in zip(chips, heads):
        tbl = {}
        i = h + 2  # 跳过表头与分隔行
        while i < len(lines) and lines[i].strip().startswith("|"):
            cells = [c.strip() for c in lines[i].strip().strip("|").split("|")]
            if len(cells) >= 7:
                pad_s, _, _, _, net, direction, lv = cells[:7]
                if pad_s.isdigit() and net:
                    tbl[int(pad_s)] = (net, direction, norm_iotype(lv))
            i += 1
        out[chip] = tbl
    return out


RE_LOC = re.compile(r'IO_LOC\s+"([^"]+)"\s+(\d+)\s*;')
RE_PORT = re.compile(r'IO_PORT\s+"([^"]+)"\s+(.+?);')


def parse_cst(text: str):
    """返回 {port: {"pad":int, "attrs":{KEY:VAL}}}"""
    ports = {}
    for m in RE_LOC.finditer(text):
        ports.setdefault(m.group(1), {"attrs": {}})["pad"] = int(m.group(2))
    for m in RE_PORT.finditer(text):
        name, attr_s = m.group(1), m.group(2)
        entry = ports.setdefault(name, {"attrs": {}})
        for kv in re.finditer(r"([A-Za-z_]+)\s*=\s*([A-Za-z0-9_.]+)", attr_s):
            entry["attrs"][kv.group(1).upper()] = kv.group(2).upper()
    return ports


def pair_pad_role(pad: int):
    """返回 ('P'|'N'|None, pair_no)。残缺对成员返回 (None, None)。"""
    if pad in BROKEN_PADS:
        return None, None
    for no, (p, n) in PAIR.items():
        if pad == p:
            return "P", no
        if pad == n:
            return "N", no
    return None, None


def check_chip(chip: str, md_tbl: dict, cst: dict):
    errs = []
    used_pads = set(md_tbl)
    # ①②③④⑤
    for port, info in cst.items():
        pad = info.get("pad")
        attrs = info["attrs"]
        if pad is None:
            continue  # 无 IO_LOC 的 port（本工程不存在）
        if pad not in used_pads:  # ①
            errs.append(f"[{chip}] 焊盘 {pad}（{port}）不在 PINMAP used 表")
            continue
        net, direction, md_lv = md_tbl[pad]
        if port != net:  # ②
            errs.append(f"[{chip}] 焊盘 {pad}：cst 名 {port} != PINMAP 网名 {net}")
        cst_lv = attrs.get("IO_TYPE", "")
        if cst_lv != md_lv:  # ③
            errs.append(f"[{chip}] {port}：IO_TYPE={cst_lv} != PINMAP {md_lv}")
        ok_dir = {  # ④
            "输出": cst_lv.startswith("LVCMOS") or cst_lv == "LVDS25",
            "输入": cst_lv in ("LVCMOS33", "LVDS25"),
            "双向": cst_lv == "LVCMOS33",
        }.get(direction, True)
        if not ok_dir:
            errs.append(f"[{chip}] {port}：方向 {direction} 与 IO_TYPE {cst_lv} 不匹配")
        # ⑤ P/N 极性
        if port.endswith("_P") or port.endswith("_N"):
            want = port[-1]
            role, pno = pair_pad_role(pad)
            if role is not None and role != want:
                errs.append(f"[{chip}] {port}：焊盘 {pad} 是对 #{pno} 的 {role} 端，网名却标 {want}")
    # ⑥ Diff_RESISTOR
    actual_diff = sorted(p for p, i in cst.items() if i["attrs"].get("DIFF_RESISTOR") == "ON")
    if actual_diff != sorted(EXPECT_DIFF[chip]):
        errs.append(f"[{chip}] Diff_RESISTOR=ON 集合 {actual_diff} != 期望 {sorted(EXPECT_DIFF[chip])}")
    # ⑧ OPEN_DRAIN 期望集合（仅 U1 的 DDC/CEC；SD 卡 CD 等无上拉属性需求）
    EXPECT_OD = {"U1": ["CEC", "DDC_SCL", "DDC_SDA"], "U2_U5": [], "U6": []}
    actual_od = sorted(p for p, i in cst.items() if i["attrs"].get("OPEN_DRAIN") == "ON")
    if actual_od != sorted(EXPECT_OD[chip]):
        errs.append(f"[{chip}] OPEN_DRAIN=ON 集合 {actual_od} != 期望 {sorted(EXPECT_OD[chip])}")
    # ⑦ 覆盖
    cst_pads = {i["pad"] for i in cst.values() if "pad" in i}
    missing = sorted(used_pads - cst_pads)
    for p in missing:
        errs.append(f"[{chip}] PINMAP 焊盘 {p}（{md_tbl[p][0]}）缺 cst IO_LOC")
    return errs


def main():
    md = parse_pinmap_tables(PINMAP.read_text(encoding="utf-8"))
    all_errs = []
    for chip, fname in CST_FILES.items():
        path = CST_DIR / fname
        if not path.exists():
            all_errs.append(f"[{chip}] 缺文件 {path}")
            continue
        cst = parse_cst(path.read_text(encoding="utf-8"))
        all_errs += check_chip(chip, md[chip], cst)
    if all_errs:
        print(f"MISMATCH × {len(all_errs)}")
        for e in all_errs:
            print(" -", e)
        return 1
    for chip in CST_FILES:
        n = len(md[chip])
        print(f"[{chip}] {n} 行全部对齐 ✓")
    print("ZERO MISMATCH ✓")
    return 0


if __name__ == "__main__":
    sys.exit(main())
