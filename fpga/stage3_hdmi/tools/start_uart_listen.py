#!/usr/bin/env python
# start_uart_listen.py — 分离启动 UART 监听（COM10 → uart2_log.txt），立即返回
import subprocess, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

sf = os.path.join(HERE, "uart2_stop.flag")
if os.path.exists(sf):
    os.remove(sf)

uart = subprocess.Popen(
    [sys.executable, os.path.join(HERE, "uart_listen2.py"), r"\\.\COM10"],
    cwd=HERE, env=env,
    stdout=open(os.path.join(HERE, "uart2_listen_out.txt"), "wb"),
    stderr=subprocess.STDOUT)
print(f"UART2_LISTEN_PID={uart.pid}")
