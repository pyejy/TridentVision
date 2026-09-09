#!/usr/bin/env python
# uart_job_watch.py — 打开 UART 后重启 M4D 固件，全程记录固件打印
import serial, subprocess, sys, time, os

ROOT = os.path.dirname(os.path.abspath(__file__))
TCL = r"C:\Users\ASUS\AppData\Local\Temp\redow_m4d.tcl"
ELF = os.path.join(ROOT, "..", "fw", "build", "tv3h_fw_m4d.elf").replace("\\", "/")

with open(TCL, "w") as f:
    f.write(f"""connect
targets -set -filter {{name =~ "*MicroBlaze #*"}}
catch {{stop}}
after 300
dow {ELF}
con
after 2000
exit
""")

ser = serial.Serial("COM10", 115200, timeout=0.5)
env = dict(os.environ); env["PROCESSOR_ARCHITECTURE"] = "AMD64"
p = subprocess.Popen(
    ["cmd", "/c", r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat " + TCL],
    env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
print("xsct 启动，UART 监听 75s...")
t0 = time.time()
buf = b""
while time.time() - t0 < 75:
    try:
        d = ser.read(256)
    except Exception as e:
        print(f"UART_ERR: {e}"); break
    if d:
        buf += d
        sys.stdout.write(d.decode("utf-8", "replace")); sys.stdout.flush()
p.wait(timeout=30)
ser.close()
print(f"\nUART_WATCH_END bytes={len(buf)}")
