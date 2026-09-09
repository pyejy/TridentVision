#!/usr/bin/env python
# start_uart_rerun.py — 启动 UART2 监听（分离）→ xsct 复位重跑固件 → 立即返回
# 轮询 tools/uart2_log.txt 拿 DISPLAY READY 与 det 坐标
import subprocess, os, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT2 = os.path.abspath(os.path.join(HERE, "..", ".."))
PY = sys.executable
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

for fn in ("uart2_log.txt", "uart2_listen_out.txt"):
    p = os.path.join(HERE, fn)
    if os.path.exists(p):
        os.remove(p)
sf = os.path.join(HERE, "uart2_stop.flag")
if os.path.exists(sf):
    os.remove(sf)

uart = subprocess.Popen(
    [PY, os.path.join(HERE, "uart_listen2.py"), r"\\.\COM10"],
    cwd=HERE, env=env,
    stdout=open(os.path.join(HERE, "uart2_listen_out.txt"), "wb"),
    stderr=subprocess.STDOUT)
print(f"UART2_LISTEN_PID={uart.pid}")
time.sleep(2)

rerun = os.path.join(HERE, "rerun_fw2.tcl")
with open(rerun, "w") as f:
    f.write("connect -url tcp:127.0.0.1:3121\n")
    f.write('targets -set -filter {name =~ "MicroBlaze #0*"}\n')
    f.write("catch {stop}\n")
    f.write("rst -processor\n")
    f.write("con\n")
    f.write('puts "RERUN: fw restarted"\n')
    f.write("exit\n")

xsct = subprocess.Popen(
    ["cmd", "/c", r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat", rerun],
    cwd=HERE, env=env,
    stdout=open(os.path.join(HERE, "rerun2_out.txt"), "wb"),
    stderr=subprocess.STDOUT)
print(f"XSCT_RERUN_PID={xsct.pid}")
print("FLOW: started. 轮询 uart2_log.txt（等 DISPLAY READY）")
