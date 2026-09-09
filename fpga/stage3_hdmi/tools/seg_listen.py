# seg_listen.py — P0 归因：host 侧打时戳，测帧内各段真实 ms
# 标记流（每帧）：[M5b]（上帧末）→ J（jobs 窗口末）→ C（crop 保险末）→ F（finish 保险末）→ S（快照末）→ B（stamp 末）→ [M5b]
import sys, time, serial

port = sys.argv[1] if len(sys.argv) > 1 else "COM10"
n_frames = int(sys.argv[2]) if len(sys.argv) > 2 else 12

ser = serial.Serial(port, 115200, timeout=0.05)
time.sleep(0.3)
ser.reset_input_buffer()

events = []  # (t_host, tag)
m5b_count = 0
buf = b""
t_end = time.perf_counter() + 60
while m5b_count < n_frames + 2 and time.perf_counter() < t_end:
    n = ser.in_waiting
    if not n:
        time.sleep(0.001)
        continue
    t = time.perf_counter()
    buf += ser.read(n)
    while b"\n" in buf:
        line, buf = buf.split(b"\n", 1)
        s = line.decode(errors="ignore").strip()
        if s in ("J", "C", "F", "S", "B"):
            events.append((t, s))
        elif s.startswith("[M5b] infer"):
            events.append((t, "M"))
            m5b_count += 1

print("帧段归因（host 时戳 ms；M→J=jobs窗口 J→C=crop保险 C→F=finish保险 F→S=快照 S→B=stamp B→M=printf M→M=帧周期）")
segs = {"M->J": [], "J->C": [], "C->F": [], "F->S": [], "S->B": [], "B->M": [], "M->M": []}
for i in range(1, len(events)):
    t0, a = events[i - 1]
    t1, b = events[i]
    key = f"{a}->{b}"
    if key in segs:
        segs[key].append((t1 - t0) * 1000)
for k, v in segs.items():
    if v:
        v2 = sorted(v)
        med = v2[len(v2) // 2]
        print(f"{k:>6}: n={len(v):3d}  中位 {med:8.1f} ms   min {min(v):8.1f}  max {max(v):8.1f}")
ser.close()
