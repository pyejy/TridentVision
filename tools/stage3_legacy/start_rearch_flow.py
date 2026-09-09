#!/usr/bin/env python
# start_rearch_flow.py — 分离启动 REARCH 上板流：UART 帧率监听 + xsct run_board_rearch
# 轮询：tools/uart_rearch_log.txt（[FRAME] 流）与 tools/preload_rearch_out.txt（xsct 输出）
# 停止监听：echo. > tools\uart_stop.flag
import subprocess, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
PY = sys.executable
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

for fn in ("uart_rearch_log.txt", "preload_rearch_out.txt", "uart_fps_out.txt"):
    p = os.path.join(HERE, fn)
    if os.path.exists(p):
        os.remove(p)
sf = os.path.join(HERE, "uart_stop.flag")
if os.path.exists(sf):
    os.remove(sf)

# 1) UART 帧率监听（COM10，1800s 上限）
uart = subprocess.Popen(
    [PY, os.path.join(HERE, "uart_fps_rearch.py"), r"\\.\COM10", "1800"],
    cwd=HERE, env=env,
    stdout=open(os.path.join(HERE, "uart_fps_out.txt"), "wb"),
    stderr=subprocess.STDOUT)
print(f"UART_LISTEN_PID={uart.pid}")

# 2) xsct run_board_rearch（烧 ReLU bit + 10MB 预灌 + dow + con）
out = open(os.path.join(HERE, "preload_rearch_out.txt"), "wb")
xsct = subprocess.Popen(
    ["cmd", "/c", r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat", "run_board_rearch.tcl"],
    cwd=HERE, env=env, stdout=out, stderr=subprocess.STDOUT)
print(f"XSCT_PID={xsct.pid}")
print("FLOW: started. 轮询 preload_rearch_out.txt / uart_rearch_log.txt")
