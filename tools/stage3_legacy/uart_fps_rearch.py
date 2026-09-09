#!/usr/bin/env python
# uart_fps_rearch.py — REARCH 帧率监听：COM 口逐行打主机时间戳，结束算 fps 统计
# 用法：python uart_fps_rearch.py [COM口] [秒数]     默认 \\.\COM10 600s
# 停止：到时 / uart_stop.flag / 收到 "FAILED" 后立即停。
# 输出：uart_rearch_log.txt（"毫秒时间戳<TAB>行"）；退出前打印 fps 统计。
import ctypes, time, os, sys, re

PORT = sys.argv[1] if len(sys.argv) > 1 else r"\\.\COM10"
SECS = float(sys.argv[2]) if len(sys.argv) > 2 else 600.0
HERE = os.path.dirname(os.path.abspath(__file__))
LOG = os.path.join(HERE, "uart_rearch_log.txt")
STOP = os.path.join(HERE, "uart_stop.flag")
BAUD = 115200

kernel32 = ctypes.windll.kernel32
h = kernel32.CreateFileW(PORT, 0x80000000, 0, None, 3, 0, None)
if h is None or h == ctypes.c_void_p(-1).value or h == -1:
    print(f"UART: cannot open {PORT} err={ctypes.GetLastError()}", flush=True)
    sys.exit(2)

class DCB(ctypes.Structure):
    _fields_ = [("DCBlength", ctypes.c_ulong), ("BaudRate", ctypes.c_ulong),
                ("flags", ctypes.c_ulong), ("wReserved", ctypes.c_ushort),
                ("XonLim", ctypes.c_ushort), ("XoffLim", ctypes.c_ushort),
                ("ByteSize", ctypes.c_ubyte), ("Parity", ctypes.c_ubyte),
                ("StopBits", ctypes.c_ubyte), ("XonChar", ctypes.c_char),
                ("XoffChar", ctypes.c_char), ("ErrorChar", ctypes.c_char),
                ("EofChar", ctypes.c_char), ("EvtChar", ctypes.c_char),
                ("wReserved1", ctypes.c_ushort)]

dcb = DCB()
dcb.DCBlength = ctypes.sizeof(DCB)
kernel32.GetCommState(h, ctypes.byref(dcb))
dcb.BaudRate = BAUD
dcb.ByteSize = 8
dcb.Parity = 0
dcb.StopBits = 0
dcb.flags = 1
kernel32.SetCommState(h, ctypes.byref(dcb))

class COMMTIMEOUTS(ctypes.Structure):
    _fields_ = [("ReadIntervalTimeout", ctypes.c_ulong),
                ("ReadTotalTimeoutMultiplier", ctypes.c_ulong),
                ("ReadTotalTimeoutConstant", ctypes.c_ulong),
                ("WriteTotalTimeoutMultiplier", ctypes.c_ulong),
                ("WriteTotalTimeoutConstant", ctypes.c_ulong)]

kernel32.SetCommTimeouts(h, ctypes.byref(COMMTIMEOUTS(50, 0, 200, 0, 1000)))

t0 = time.time()
buf = b""
lines = []           # (t_ms, text)
nread = 0
failed = False
with open(LOG, "wb") as log:
    while True:
        if os.path.exists(STOP):
            break
        if time.time() - t0 > SECS:
            break
        chunk = ctypes.create_string_buffer(4096)
        nr = ctypes.c_ulong(0)
        ok = kernel32.ReadFile(h, chunk, 4096, ctypes.byref(nr), None)
        if ok and nr.value:
            data = chunk.raw[:nr.value]
            nread += nr.value
            log.write(data)
            buf += data
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                txt = line.decode("utf-8", "replace").strip()
                if txt:
                    lines.append((time.time() - t0, txt))
                    if "FAILED" in txt:
                        failed = True
        else:
            time.sleep(0.02)
        if failed:
            time.sleep(1.0)
            break

# ---- 统计 ----
frames = [(t, s) for t, s in lines if s.startswith("[FRAME]")]
stat = [s for _t, s in lines if s.startswith("[STAT]")]
slow = [s for _t, s in lines if s.startswith("[SLOW]")]
done = [s for _t, s in lines if "JOBS DONE" in s]
print(f"UART: bytes={nread} lines={len(lines)} frames={len(frames)} failed={failed}", flush=True)
for s in done[-1:]:
    print("BANNER: " + s)
for s in stat[-1:]:
    print("STAT: " + s)
for s in slow[-1:]:
    print(s)
if len(frames) >= 2:
    iv = [frames[i + 1][0] - frames[i][0] for i in range(len(frames) - 1)]
    fps = [1000.0 / (x * 1000.0) for x in iv if x > 0]
    n = len(fps)
    mean = sum(fps) / n
    print(f"FPS: n={n} mean={mean:.3f} min={min(fps):.3f} max={max(fps):.3f}", flush=True)
    print(f"FPS: frame_ms mean={1000.0/mean:.1f} min={1000.0/max(fps):.1f} max={1000.0/min(fps):.1f}", flush=True)
    # 尾 30 间隔稳态
    tail = fps[-30:] if n > 30 else fps
    if tail:
        print(f"FPS(tail): n={len(tail)} mean={sum(tail)/len(tail):.3f}", flush=True)
print("UART: done", flush=True)
