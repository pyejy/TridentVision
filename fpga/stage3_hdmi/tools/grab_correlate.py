#!/usr/bin/env python
# grab_correlate.py — 采集卡抓帧 + 与 DDR fb 渲染图互相关，提取残余水平/垂直偏移
import cv2, numpy as np, time, sys, os

HERE = os.path.dirname(os.path.abspath(__file__))
FB = os.path.join(HERE, "..", "dumps", "fb_dump.bin")
OUT = os.path.join(HERE, "..", "dumps")

# ---- 1. 抓帧（预热 ~80 帧） ----
cap = cv2.VideoCapture(0, cv2.CAP_DSHOW)
if not cap.isOpened():
    print("CAP_OPEN_FAIL"); sys.exit(2)
best, bm = None, -1
t0 = time.time()
while time.time() - t0 < 5:
    ok, frm = cap.read()
    if ok and frm.mean() > bm:
        bm = frm.mean(); best = frm.copy()
cap.release()
if best is None:
    print("NO_FRAME"); sys.exit(3)
h, w = best.shape[:2]
print("frame %dx%d mean=%.1f" % (w, h, bm))
cv2.imwrite(os.path.join(OUT, "cap_latest.png"), best)

# ---- 2. fb 渲染 ----
import array
a = array.array("H"); a.frombytes(open(FB, "rb").read())
fb = np.zeros((480, 640, 3), np.uint8)
v = np.frombuffer(open(FB, "rb").read(), dtype="<u2").reshape(480, 640)
fb[..., 2] = ((v >> 11) & 31) * 255 // 31
fb[..., 1] = ((v >> 5) & 63) * 255 // 63
fb[..., 0] = (v & 31) * 255 // 31

# ---- 3. 互相关（水平按 mod 640 回卷匹配，垂直直接匹配） ----
g_cap = cv2.cvtColor(best, cv2.COLOR_BGR2GRAY).astype(np.float32)
g_fb = cv2.cvtColor(fb, cv2.COLOR_BGR2GRAY).astype(np.float32)

# 内容掩码：fb 非黑区域
content = (g_fb > 8)

best_dx, best_dy, best_score = 0, 0, -1e18
# 垂直：-20..+20；水平：0..639（回卷）
for dy in range(-20, 21):
    fb_shift_v = np.roll(g_fb, dy, axis=0)
    m_shift_v = np.roll(content, dy, axis=0)
    for dx in range(0, 640):
        fb_s = np.roll(fb_shift_v, dx, axis=1)
        m_s = np.roll(m_shift_v, dx, axis=1)
        if m_s.sum() < 100000:
            continue
        diff = np.abs(g_cap - fb_s)
        score = -diff[m_s].mean()
        if score > best_score:
            best_score, best_dx, best_dy = score, dx, dy

print("BEST dx=%d dy=%d score=%.2f (cap = fb 右移dx/下移dy)" % (best_dx, best_dy, best_score))

# ---- 4. 量化：用最佳偏移比对内容区 ----
fb_s = np.roll(np.roll(g_fb, best_dy, axis=0), best_dx, axis=1)
m_s = np.roll(np.roll(content, best_dy, axis=0), best_dx, axis=1)
diff = np.abs(g_cap - fb_s)
print("内容区 |diff|: mean=%.2f p95=%.0f" % (diff[m_s].mean(), np.percentile(diff[m_s], 95)))
# 内容 bbox（cap 上）
cap_content = g_cap > 8
ys, xs = np.where(cap_content)
print("cap 内容 bbox: x %d..%d y %d..%d" % (xs.min(), xs.max(), ys.min(), ys.max()))
