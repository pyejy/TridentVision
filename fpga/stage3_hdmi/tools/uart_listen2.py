#!/usr/bin/env python
# uart_listen.py — ctypes 裸 Win32 读 COM 口（无 pyserial 依赖），追加写 uart2_log.txt
# 退出条件：收到 "DISPLAY READY"/"FAILED" 横幅后再读 5s 静默；或存在 uart2_stop.flag；或超时 3600s
import ctypes, time, os, sys

PORT = sys.argv[1] if len(sys.argv) > 1 else r"\\.\COM10"
HERE = os.path.dirname(os.path.abspath(__file__))
LOG = os.path.join(HERE, "uart2_log.txt")
STOP = os.path.join(HERE, "uart2_stop.flag")
BAUD = 115200

kernel32 = ctypes.windll.kernel32
GENERIC_READ = 0x80000000
OPEN_EXISTING = 3
FILE_FLAG_OVERLAPPED = 0

h = kernel32.CreateFileW(PORT, GENERIC_READ, 0, None, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, None)
if h == ctypes.c_void_p(-1).value or h is None or h == -1:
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
dcb.flags = 1  # fBinary
kernel32.SetCommState(h, ctypes.byref(dcb))

class COMMTIMEOUTS(ctypes.Structure):
    _fields_ = [("ReadIntervalTimeout", ctypes.c_ulong),
                ("ReadTotalTimeoutMultiplier", ctypes.c_ulong),
                ("ReadTotalTimeoutConstant", ctypes.c_ulong),
                ("WriteTotalTimeoutMultiplier", ctypes.c_ulong),
                ("WriteTotalTimeoutConstant", ctypes.c_ulong)]

to = COMMTIMEOUTS(50, 0, 200, 0, 1000)
kernel32.SetCommTimeouts(h, ctypes.byref(to))
kernel32.PurgeComm(h, 0x0004 | 0x0008)  # PURGE_RXCLEAR|PURGE_TXCLEAR

print(f"UART: listening {PORT} @{BAUD} -> {LOG}", flush=True)
f = open(LOG, "ab", buffering=0)
buf = ctypes.create_string_buffer(4096)
n = ctypes.c_ulong(0)
t0 = time.time()
done_at = None
while True:
    ok = kernel32.ReadFile(h, buf, 4096, ctypes.byref(n), None)
    if ok and n.value:
        chunk = buf.raw[: n.value]
        f.write(chunk)
        if b"DISPLAY READY" in chunk or b"FAILED" in chunk:
            done_at = time.time()
    now = time.time()
    if done_at and now - done_at > 5:
        print("UART: 完成横幅已捕获，退出", flush=True)
        break
    if os.path.exists(STOP):
        print("UART: stop flag，退出", flush=True)
        break
    if now - t0 > 3600:
        print("UART: 超时退出", flush=True)
        break
f.close()
kernel32.CloseHandle(h)
