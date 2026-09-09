#!/usr/bin/env python
# run_mbprobe.py — 同步跑 _mbprobe.tcl，stdout 落 tools/_mbprobe_out.txt
import subprocess, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

tcl = sys.argv[1] if len(sys.argv) > 1 else "_mbprobe.tcl"
tag = os.path.splitext(os.path.basename(tcl))[0]
p = os.path.join(HERE, f"{tag}_out.txt")
if os.path.exists(p):
    os.remove(p)

with open(p, "wb") as out:
    proc = subprocess.Popen(
        ["cmd", "/c", r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat", tcl],
        cwd=HERE, env=env, stdout=out, stderr=subprocess.STDOUT)
    rc = proc.wait(timeout=240)
print(f"{tag.upper()}_RC={rc} -> {p}")
