#!/usr/bin/env python
# xsct_run.py — 同步执行 xsct 脚本并透传输出。用法: python tools/xsct_run.py tools/xxx.tcl
import subprocess, os, sys
os.chdir(r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi")
tcl = sys.argv[1]
rc = subprocess.call(["cmd", "/c", "set PROCESSOR_ARCHITECTURE=AMD64&& D:\\Xilinx\\Vitis\\2024.1\\bin\\xsct.bat " + tcl])
sys.exit(rc)
