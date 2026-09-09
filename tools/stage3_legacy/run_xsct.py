#!/usr/bin/env python
# run_xsct.py — 经 python subprocess 原生调 xsct.bat（绕开 MSYS bash 的 dll/管道坑）
# 关键：Bash 工具环境缺 PROCESSOR_ARCHITECTURE → loader.bat 静默 exit（与
# build_run_stage3.py:69 的 vivado 坑同源），必须 setdefault 补上。
# 用法：python run_xsct.py <script.tcl> <out.txt> [cwd]
import subprocess, sys, os

script, out = sys.argv[1], sys.argv[2]
cwd = sys.argv[3] if len(sys.argv) > 3 else os.path.dirname(os.path.abspath(__file__))
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")
r = subprocess.run(["cmd", "/c", r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat", script],
                   cwd=cwd, capture_output=True, timeout=3600, env=env)
with open(out, "wb") as f:
    f.write(r.stdout)
    f.write(b"\n=== STDERR ===\n")
    f.write(r.stderr)
print(f"rc={r.returncode} out={out} bytes={len(r.stdout)}+{len(r.stderr)}")
