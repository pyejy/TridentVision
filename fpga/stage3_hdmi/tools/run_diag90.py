#!/usr/bin/env python
# run_diag90.py — 同步跑 _selfboot_diag90.tcl，stdout 落 tools/_diag90_out.txt，结束后打印
import subprocess, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

p = os.path.join(HERE, "_diag90_out.txt")
if os.path.exists(p):
    os.remove(p)

with open(p, "wb") as out:
    proc = subprocess.Popen(
        ["cmd", "/c", r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat", "_selfboot_diag90.tcl"],
        cwd=HERE, env=env, stdout=out, stderr=subprocess.STDOUT)
    rc = proc.wait(timeout=180)
print(f"DIAG90_RC={rc}")
