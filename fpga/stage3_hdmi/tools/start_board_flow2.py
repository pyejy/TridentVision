#!/usr/bin/env python
# start_board_flow2.py — 分离启动线 2 xsct run_board_hdmi（烧 bit + 31MB 预灌 + dow + con），立即返回
# 轮询 tools/preload2_out.txt。COM10 被占用，固件进度改用 poll_fw2.tcl 轮询 STATUS。
import subprocess, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

p = os.path.join(HERE, "preload2_out.txt")
if os.path.exists(p):
    os.remove(p)

out = open(p, "wb")
proc = subprocess.Popen(
    ["cmd", "/c", r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat", "run_board_hdmi.tcl"],
    cwd=HERE, env=env, stdout=out, stderr=subprocess.STDOUT)
print(f"XSCT2_PID={proc.pid}")
print("FLOW: started. 轮询 preload2_out.txt")
