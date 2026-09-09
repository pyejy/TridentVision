#!/usr/bin/env python
# start_dump.py — 分离启动 xsct dump_board.tcl（dump 4.2MB 约 2-4 分钟），然后退出
import subprocess, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")
p = os.path.join(HERE, "dump_out.txt")
if os.path.exists(p):
    os.remove(p)
out = open(p, "wb")
xsct = subprocess.Popen(
    ["cmd", "/c", r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat", "dump_board.tcl"],
    cwd=HERE, env=env, stdout=out, stderr=subprocess.STDOUT)
print(f"DUMP_PID={xsct.pid}  轮询 dump_out.txt 与 dumps/ 目录")
