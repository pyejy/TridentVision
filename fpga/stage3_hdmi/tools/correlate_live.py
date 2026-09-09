#!/usr/bin/env python
# correlate_live.py — M5b 几何复核：cap_live 帧 vs 相机 bank 渲染图互相关 → dx/dy
# 复用 grab_correlate 的算法（水平 mod 640 回卷，垂直 ±20，内容掩码）
# 显示链路（frame_reader/FIFO/unpacker）与 M4D 相同，dx/dy 应仍为 0
import cv2, numpy as np, sys, os

HERE = os.path.dirname(os.path.abspath(__file__))
D = os.path.join(HERE, "..", "dumps")

capf = os.path.join(D, "cap_live_0.png")
best_img = cv2.imread(capf)
if best_img is None:
    print("NO_CAP"); sys.exit(3)
print(f"cap {best_img.shape[1]}x{best_img.shape[0]} mean={best_img.mean():.1f}")
g_cap = cv2.cvtColor(best_img, cv2.COLOR_BGR2GRAY).astype(np.float32)

def render(p):
    v = np.frombuffer(open(p, "rb").read(), dtype="<u2").reshape(480, 640)
    fb = np.zeros((480, 640, 3), np.uint8)
    fb[..., 2] = ((v >> 11) & 31) * 255 // 31
    fb[..., 1] = ((v >> 5) & 63) * 255 // 63
    fb[..., 0] = (v & 31) * 255 // 31
    return fb

for k in (0, 1, 2):
    p = os.path.join(D, f"cambank{k}.bin")
    if not os.path.exists(p):
        print(f"bank{k} 缺文件"); continue
    fb = render(p)
    cv2.imwrite(os.path.join(D, f"cambank{k}_render.png"), fb)
    g_fb = cv2.cvtColor(fb, cv2.COLOR_BGR2GRAY).astype(np.float32)
    content = (g_fb > 8)
    if content.sum() < 100000:
        print(f"bank{k}: 内容不足（可能场景太暗），掩码像素 {int(content.sum())}")
    best_dx, best_dy, best_score = 0, 0, -1e18
    for dy in range(-20, 21):
        fb_shift_v = np.roll(g_fb, dy, axis=0)
        m_shift_v = np.roll(content, dy, axis=0)
        for dx in range(0, 640):
            fb_s = np.roll(fb_shift_v, dx, axis=1)
            m_s = np.roll(m_shift_v, dx, axis=1)
            if m_s.sum() < 100000:
                continue
            diff = np.abs(g_cap - fb_s)[m_s].mean()
            score = -diff
            if score > best_score:
                best_score, best_dx, best_dy = score, dx, dy
    print(f"bank{k}: BEST dx={best_dx} dy={best_dy} score={best_score:.2f}（cap = bank 右移dx/下移dy）")
