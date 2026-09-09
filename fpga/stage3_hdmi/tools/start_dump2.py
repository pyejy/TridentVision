#!/usr/bin/env python
# start_dump2.py — 分离启动线 2 dump（dump_board_hdmi.tcl），立即返回
import subprocess, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

p = os.path.join(HERE, "dump2_out.txt")
if os.path.exists(p):
    os.remove(p)

out = open(p, "wb")
proc = subprocess.Popen(
    ["cmd", "/c", r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat", "dump_board_hdmi.tcl"],
    cwd=HERE, env=env, stdout=out, stderr=subprocess.STDOUT)
print(f"DUMP2_PID={proc.pid}")
print("FLOW: started. 轮询 dump2_out.txt 与 dumps/ 目录")
