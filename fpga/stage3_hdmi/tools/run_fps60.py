#!/usr/bin/env python
# run_fps60.py — 同步跑 _fps60.tcl（3×60s 采样），stdout 落 tools/fps60_rr3_out.txt
import subprocess, os

HERE = os.path.dirname(os.path.abspath(__file__))
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

p = os.path.join(HERE, "fps60_rr3_out.txt")
if os.path.exists(p):
    os.remove(p)

with open(p, "wb") as out:
    proc = subprocess.Popen(
        ["cmd", "/c", r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat", "_fps60.tcl"],
        cwd=HERE, env=env, stdout=out, stderr=subprocess.STDOUT)
    rc = proc.wait(timeout=280)
print(f"FPS60_RC={rc}")
