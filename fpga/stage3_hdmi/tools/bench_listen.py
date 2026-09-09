# bench_listen.py — §16.1 微基准捕获：B</E> 标记配对，host 时戳算每模式耗时与拍数（MB=50MHz）
import sys, time, serial

port = sys.argv[1] if len(sys.argv) > 1 else "COM10"
wait_s = int(sys.argv[2]) if len(sys.argv) > 2 else 40

ser = serial.Serial(port, 115200, timeout=0.05)
time.sleep(0.3)
ser.reset_input_buffer()

marks = []   # (t, kind, tag)  kind: 'B' or 'E'
buf = b""
t0 = time.perf_counter()
while time.perf_counter() - t0 < wait_s:
    n = ser.in_waiting
    if not n:
        time.sleep(0.001)
        continue
    t = time.perf_counter()
    buf += ser.read(n)
    while b"\n" in buf:
        line, buf = buf.split(b"\n", 1)
        s = line.decode(errors="ignore").strip()
        if s.startswith("B<"):
            marks.append((t, "B", s[2:]))
        elif s.startswith("E>"):
            marks.append((t, "E", s[2:]))
        elif s.startswith("BENCHv1"):
            marks.append((t, "X", s))
print(f"{'pattern':>10} {'ms':>9} {'note':>8}")
open_d = {}
for t, k, tag in marks:
    if k == "B":
        open_d[tag] = t
    elif k == "E" and tag in open_d:
        ms = (t - open_d.pop(tag)) * 1000
        print(f"{tag:>10} {ms:9.1f}")
ser.close()
