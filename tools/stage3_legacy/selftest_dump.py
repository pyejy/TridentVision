# -*- coding: utf-8 -*-
"""selftest_dump.py — 离线自检：仿真最终 ckpt_0138.hex → dump 格式 → check_stage3 应 134/134 PASS"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
CKPT = os.path.join(ROOT, "accel", "sim", "net", "ckpt_0138.hex")
DUMPS = os.path.join(ROOT, "stage3", "dumps")
ACT_BASE = 0x100000
IN_WORDS, ACT_WORDS = 9216, 1159294 - ACT_BASE
os.makedirs(DUMPS, exist_ok=True)

buf_in = bytearray()
buf_act = bytearray()
w = 0                                   # 数据字索引（注释行不计）
with open(CKPT) as f:
    for i, line in enumerate(f):
        line = line.strip()
        if not line or line.startswith("//"):
            continue
        assert len(line) == 64, (i, len(line))
        b = bytes(32) if line[0] in "xXzZ" else bytes.fromhex(line)[::-1]  # $writememh 洞区=x→0
        if w < IN_WORDS:
            buf_in += b
        if w >= ACT_BASE:
            buf_act += b
        w += 1
assert w == 1159294, w
assert len(buf_in) == IN_WORDS * 32, len(buf_in)
assert len(buf_act) == ACT_WORDS * 32, len(buf_act)
open(os.path.join(DUMPS, "input_dump.bin"), "wb").write(buf_in)
open(os.path.join(DUMPS, "act_dump.bin"), "wb").write(buf_act)
print("[selftest] dumps 生成：input=%dB act=%dB" % (len(buf_in), len(buf_act)))
