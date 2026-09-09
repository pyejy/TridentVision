#!/usr/bin/env python
# uart_wire_test.py — 单进程联动测试：开 COM10 读 8s，期间 xsct 直写 uartlite TX FIFO
import ctypes, time, subprocess, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

kernel32 = ctypes.windll.kernel32
GENERIC_READ = 0x80000000
h = kernel32.CreateFileW(r"\\.\COM10", GENERIC_READ, 0, None, 3, 0, None)
if h in (None, -1, ctypes.c_void_p(-1).value):
    print("OPEN FAIL err=%d" % ctypes.GetLastError(), flush=True)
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
if not kernel32.GetCommState(h, ctypes.byref(dcb)):
    print("GetCommState FAIL err=%d" % ctypes.GetLastError(), flush=True)
dcb.BaudRate = 115200
dcb.ByteSize = 8
dcb.Parity = 0
dcb.StopBits = 0
dcb.flags = (dcb.flags & ~0xFFFF) | 0x0003  # fBinary|fDtrEnable... 保守：只保 binary+dtr
if not kernel32.SetCommState(h, ctypes.byref(dcb)):
    print("SetCommState FAIL err=%d" % ctypes.GetLastError(), flush=True)

class COMMTIMEOUTS(ctypes.Structure):
    _fields_ = [("ReadIntervalTimeout", ctypes.c_ulong),
                ("ReadTotalTimeoutMultiplier", ctypes.c_ulong),
                ("ReadTotalTimeoutConstant", ctypes.c_ulong),
                ("WriteTotalTimeoutMultiplier", ctypes.c_ulong),
                ("WriteTotalTimeoutConstant", ctypes.c_ulong)]
to = COMMTIMEOUTS(200, 0, 200, 0, 0)
kernel32.SetCommTimeouts(h, ctypes.byref(to))
kernel32.PurgeComm(h, 0x0001 | 0x0002)  # RXCLEAR|TXCLEAR

# 启动 xsct 写 TX FIFO
probe = os.path.join(HERE, "uart_probe.tcl")
p = subprocess.Popen(["cmd", "/c", r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat", probe],
                     cwd=HERE, env=env,
                     stdout=open(os.path.join(HERE, "wire_probe_out.txt"), "wb"),
                     stderr=subprocess.STDOUT)

buf = ctypes.create_string_buffer(1024)
n = ctypes.c_ulong(0)
got = b""
t0 = time.time()
while time.time() - t0 < 10:
    ok = kernel32.ReadFile(h, buf, 1024, ctypes.byref(n), None)
    if ok and n.value:
        got += buf.raw[: n.value]
    time.sleep(0.05)
print("RECV %d bytes: %r" % (len(got), got), flush=True)
p.wait()
kernel32.CloseHandle(h)
