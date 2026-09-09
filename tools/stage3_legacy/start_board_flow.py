#!/usr/bin/env python
# start_board_flow.py — 分离启动 UART 监听 + xsct run_board_v2 预灌流程，然后退出
# 轮询：tools/uart_log.txt（固件进度）与 tools/preload_out.txt（xsct 输出）
import subprocess, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
PY = sys.executable
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

# 清上一轮的日志与停止旗标
for fn in ("uart_log.txt", "preload_out.txt"):
    p = os.path.join(HERE, fn)
    if os.path.exists(p):
        os.remove(p)
sf = os.path.join(HERE, "uart_stop.flag")
if os.path.exists(sf):
    os.remove(sf)

# 1) UART 监听（COM10）
uart = subprocess.Popen(
    [PY, os.path.join(HERE, "uart_listen.py"), r"\\.\COM10"],
    cwd=HERE, env=env,
    stdout=open(os.path.join(HERE, "uart_listen_out.txt"), "wb"),
    stderr=subprocess.STDOUT)
print(f"UART_LISTEN_PID={uart.pid}")

# 2) xsct run_board_v2（烧 bit + 31MB 预灌 + dow + con）
out = open(os.path.join(HERE, "preload_out.txt"), "wb")
xsct = subprocess.Popen(
    ["cmd", "/c", r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat", "run_board_v2.tcl"],
    cwd=HERE, env=env, stdout=out, stderr=subprocess.STDOUT)
print(f"XSCT_PID={xsct.pid}")
print("FLOW: started. 轮询 preload_out.txt / uart_log.txt")
