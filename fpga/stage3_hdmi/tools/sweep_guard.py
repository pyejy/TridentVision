#!/usr/bin/env python3
# sweep_guard.py — P5 topup 门控窗口采集卡实测扫描
# 对每个 guard 值：xsct mwr 0x44A00080 → 采集卡录 N 帧 → 顶行 |dx|>2px 比率
# 用法: python sweep_guard.py [N=250] [v0,v1,v2,...]
import subprocess, sys, os, json, time
import numpy as np, cv2

XSCT = r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat"
TOOLS = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi\tools"
N = int(sys.argv[1]) if len(sys.argv) > 1 else 250
VALUES = [int(x) for x in sys.argv[2].split(",")] if len(sys.argv) > 2 else [0, 12, 16, 20, 24, 32]

def set_guard(v):
    tcl = os.path.join(TOOLS, "_set_guard_run.tcl")
    with open(tcl, "w") as f:
        f.write("connect\n"
                "targets -set -filter {name =~ \"*MicroBlaze #*\"}\n"
                f"mwr -force 0x44A00080 {v}\n"
                "after 50\n"
                "puts \"GUARD_RB [mrd -force 0x44A00080 1]\"\n"
                "exit\n")
    env = dict(os.environ); env["PROCESSOR_ARCHITECTURE"] = "AMD64"
    r = subprocess.run([XSCT, "_set_guard_run.tcl"], capture_output=True, text=True,
                       env=env, cwd=TOOLS, timeout=120)
    rb = [l for l in r.stdout.splitlines() if "GUARD_RB" in l]
    ok = rb and f"{v:08X}" in rb[0].upper().replace(" ", "")
    return ok, (rb[0] if rb else r.stdout[-200:])

def capture_rate(n):
    cap = cv2.VideoCapture(0, cv2.CAP_DSHOW)
    if not cap.isOpened():
        print("FATAL: cannot open device 0"); sys.exit(1)
    for _ in range(80):
        ok, _ = cap.read()
        if not ok: print("FATAL warmup"); sys.exit(1)
    frames = []
    for _ in range(n):
        ok, fr = cap.read()
        if not ok: break
        frames.append(fr)
    cap.release()
    g = np.stack([cv2.cvtColor(f, cv2.COLOR_BGR2GRAY).astype(np.float32) for f in frames])
    med = np.median(g, axis=0)
    hits, kdist = 0, {}
    for t in range(13, len(g)):
        (dx, dy), resp = cv2.phaseCorrelate(med[0:16, :], g[t][0:16, :])
        if abs(dx) > 2.0:
            hits += 1
            k = int(round(abs(dx) / 8.0))
            kdist[k] = kdist.get(k, 0) + 1
    return hits, len(g), kdist

results = []
for v in VALUES:
    ok, msg = set_guard(v)
    print(f"[guard={v}] write/readback: {'OK' if ok else 'MISMATCH'}  ({msg.strip()})")
    if not ok:
        results.append({"v": v, "error": msg.strip()}); continue
    time.sleep(0.5)
    hits, n, kdist = capture_rate(N)
    rate = 100.0 * hits / n
    print(f"[guard={v}] misaligned {hits}/{n} = {rate:.2f}%  k={dict(sorted(kdist.items()))}")
    results.append({"v": v, "hits": hits, "n": n, "rate": rate, "k": kdist})

out = os.path.join(TOOLS, "guard_sweep_results.json")
with open(out, "w") as f:
    json.dump(results, f, indent=1)
print("saved", out)
