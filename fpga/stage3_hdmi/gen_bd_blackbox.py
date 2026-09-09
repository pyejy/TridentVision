#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# ============================================================================
# gen_bd_blackbox.py — 从 tv3h.gen 的 synth/tv3h_bd.v 截取 tv3h_bd 模块声明
#   （端口名列表 + X_INTERFACE 属性 + input/output/inout 方向声明），
#   生成仅含端口声明的黑盒桩 vivado_tv3h_bd_bb.v，供 check_elab_ip3.tcl 使用。
# 背景：BD 本体含 56 个子模块（microblaze/mdm 等为加密 IP，elab 读不了），
#       而 -rtl elab 对 unbound module 报 ERROR 8-439，故需要端口精确的空壳。
# 用法：python gen_bd_blackbox.py   （在 stage3_hdmi/ 下运行）
# ============================================================================
import re, sys, pathlib

SRC = pathlib.Path("vivado/tv3h.gen/sources_1/bd/tv3h_bd/synth/tv3h_bd.v")
DST = pathlib.Path("vivado_tv3h_bd_bb.v")

lines = SRC.read_text(encoding="utf-8", errors="ignore").splitlines()

# 1) 定位 "module tv3h_bd"（排除 tv3h_bd_xxx 子模块）
start = None
for i, l in enumerate(lines):
    if re.match(r"^module tv3h_bd\s*(\(.*)?$", l.strip()) and not re.match(r"^module tv3h_bd_", l.strip()):
        start = i
        break
if start is None:
    sys.exit("FATAL: module tv3h_bd not found in %s" % SRC)

# 2) 两阶段收集：
#    阶段 names：module 头 + 端口名列表（首行以 "(" 起，末行形如 "video_locked);"）；
#    阶段 decls：X_INTERFACE 属性行 + input/output/inout 方向声明行；
#    遇到第一个其他成员（wire/assign/实例化）即结束端口块。
out = []
phase = "names"
for l in lines[start:]:
    s = l.strip()
    if phase == "names":
        out.append(l)
        if ");" in s:
            phase = "decls"
        continue
    if s.startswith("(*") or re.match(r"^(input|output|inout)\b", s):
        out.append(l)
        continue
    break
else:
    sys.exit("FATAL: port block never terminated")

body = "\n".join(out)
# 防御：必须包含 ); 且至少一个 input/output 声明
assert ");" in body, "port list terminator missing"
assert re.search(r"\binput\b", body) and re.search(r"\boutput\b", body), "no ports captured"

header = (
    "// ============================================================================\n"
    "// vivado_tv3h_bd_bb.v — tv3h_bd 黑盒桩（gen_bd_blackbox.py 自动生成，勿手改）\n"
    "// 仅供 check_elab_ip3.tcl 综合前 elab 使用：端口声明与 BD 生成物 synth/tv3h_bd.v\n"
    "// 逐字一致，内部为空（output 悬空，elab 阶段不致命）。不进工程、不参与综合。\n"
    "// ============================================================================\n"
    "`timescale 1 ps / 1 ps\n\n"
)
DST.write_text(header + body + "\n\nendmodule\n", encoding="utf-8")

n_in = len(re.findall(r"^\s*input\b", body, re.M))
n_out = len(re.findall(r"^\s*output\b", body, re.M))
n_inout = len(re.findall(r"^\s*inout\b", body, re.M))
print("OK: %s  (input=%d output=%d inout=%d, lines=%d)" % (DST, n_in, n_out, n_inout, len(out)))
