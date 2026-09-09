#!/usr/bin/env python
# uart_watch.py — 监听板载 UART，同时由调用方触发固件运行
# 用法: python uart_watch.py <com> <seconds>
import serial, sys, time

port = sys.argv[1] if len(sys.argv) > 1 else "COM10"
secs = float(sys.argv[2]) if len(sys.argv) > 2 else 70

ser = serial.Serial(port, 115200, timeout=0.5)
t0 = time.time()
buf = b""
while time.time() - t0 < secs:
    try:
        d = ser.read(256)
    except Exception as e:
        print(f"UART_ERR: {e}")
        break
    if d:
        buf += d
        sys.stdout.write(d.decode("utf-8", "replace"))
        sys.stdout.flush()
ser.close()
print(f"\nUART_WATCH_END bytes={len(buf)}")
