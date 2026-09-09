# -*- coding: utf-8 -*-
# UART 无干扰监听：fw [M5b] infer 行 → 真实帧周期/mac/tot/util
import serial, time, sys, re
sys.stdout.reconfigure(encoding="utf-8")
port = sys.argv[1] if len(sys.argv) > 1 else "COM10"
dur  = float(sys.argv[2]) if len(sys.argv) > 2 else 90
ser = serial.Serial(port, 115200, timeout=1)
ser.reset_input_buffer()
t0 = time.time()
rows = []
print(f"listen {port} {dur}s ...")
while time.time() - t0 < dur:
    line = ser.readline().decode("ascii", "ignore").strip()
    if not line: continue
    ts = time.time() - t0
    m = re.search(r"infer #(\d+) ndet=(\d+) shown=(\d+) bank=(\d+) mac=(\d+) tot=(\d+) util=(\d+)", line)
    if m:
        rows.append((ts,) + tuple(int(x) for x in m.groups()))
        print(f"[{ts:7.2f}s] {line}")
    elif line:
        print(f"[{ts:7.2f}s] >> {line}")
ser.close()
if len(rows) >= 2:
    print("\n== 帧周期 ==")
    for i in range(1, len(rows)):
        dt = rows[i][0] - rows[i-1][0]
        print(f"infer {rows[i-1][1]}→{rows[i][1]}: {dt*1000:.0f} ms  fps={1/dt:.3f}")
    dts = [rows[i][0]-rows[i-1][0] for i in range(1, len(rows))]
    dts.sort()
    print(f"中位帧周期 {dts[len(dts)//2]*1000:.0f} ms → fps={1/dts[len(dts)//2]:.3f}")
