#!/usr/bin/env python
# grab_live.py — M5b 采集卡多帧抓图：证明 HDMI 上是相机 live 画面
# 1. 抓 3 帧（间隔 ~4s）→ cap_live_0/1/2.png（给用户看）
# 2. 相邻帧像素差 → 证明画面随时间变化（live，非静态图残留）
# 3. 与 M4D 静态测试图特征对照（384x384 居中图+白框），确认不再是静态图
import cv2, numpy as np, time, sys, os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "dumps")
os.makedirs(OUT, exist_ok=True)

cap = cv2.VideoCapture(0, cv2.CAP_DSHOW)
if not cap.isOpened():
    print("CAP_OPEN_FAIL"); sys.exit(2)

# 预热
t0 = time.time()
while time.time() - t0 < 2:
    cap.read()

frames = []
for i in range(3):
    best, bm = None, -1
    t0 = time.time()
    while time.time() - t0 < 2:          # 每轮 2s 内取最亮帧（抗采集卡抖动）
        ok, frm = cap.read()
        if ok and frm.mean() > bm:
            bm = frm.mean(); best = frm.copy()
    if best is None:
        print("NO_FRAME"); cap.release(); sys.exit(3)
    frames.append(best)
    cv2.imwrite(os.path.join(OUT, f"cap_live_{i}.png"), best)
    print(f"cap_live_{i}.png mean={best.mean():.1f} std={best.std():.1f}")
    if i < 2:
        time.sleep(4)
cap.release()

print("--- 相邻帧差异（live 判据） ---")
live = True
for i in range(2):
    d = cv2.absdiff(frames[i], frames[i+1])
    frac = (d.max(axis=2) > 12).mean()
    print(f"frame{i} vs frame{i+1}: |diff|>12 像素占比 = {frac*100:.2f}%  mean_diff={d.mean():.2f}")
    if frac < 0.001:
        live = False
print("LIVE:", "是——画面随时间变化" if live else "否——画面静止（疑似静态残留）")

print("--- 静态测试图特征排除 ---")
# M4D 静态图特征：黑底 + 中央 384x384 图 + 粗白框（亮度>200 的像素呈规则矩形分布）
g = cv2.cvtColor(frames[0], cv2.COLOR_BGR2GRAY)
white = (g > 200)
print(f"亮白(>200)像素占比 = {white.mean()*100:.2f}%（静态图约 3~5% 且呈规则白框）")
