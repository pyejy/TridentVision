#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
gen_color_dataset2.py — 合成色块数据集 v2（贴合实测场景：七巧板/木纹/眩光/拼合）
================================================================================
v1 教训（板上实拍诊断）：真实场景 = 7 色七巧板拼合 + 深色木纹 + 强眩光 + 整体偏暗，
v1（6 纯类/平涂灰底/互不相邻）严重 OOD。v2 修正：
  1. 7 类色值全部取自相机实拍中值（红/橙/黄/绿/青/蓝/粉）
  2. 程序化木纹背景（深棕 8~45 + 条纹 + 木节）+ 径向眩光斑 + 保留部分旧灰底族
  3. 七巧板形状（直角三角/正方形/平行四边形）+ 拼合簇布局（边贴边）
  4. 640×480 直出（对齐 PL pool_feed 640×480→96² 各向异性池化；训练端直池不 letterbox）
  5. 整体亮度下探（light 0.55~1.30）

用法：python training/gen_color_dataset2.py --train 8000 --val 1000
输出：datasets/colorblocks2/{train2017,val2017}/*.png + annotations/instances_*.json
"""
from __future__ import annotations
import argparse
import json
import os
from pathlib import Path

import cv2
import numpy as np

ROOT = Path(__file__).resolve().parent
PROJ = ROOT.parent
OUT = PROJ / "datasets" / "colorblocks2"
W, H = 640, 480

#            label   name     base BGR（bank0.png 实拍中值）
CLASSES = [
    (0, "red",    np.array([32, 44, 232], np.float32)),
    (1, "orange", np.array([32, 88, 192], np.float32)),
    (2, "yellow", np.array([16, 164, 176], np.float32)),
    (3, "green",  np.array([56, 140, 72], np.float32)),
    (4, "cyan",   np.array([248, 188, 28], np.float32)),
    (5, "blue",   np.array([248, 92, 56], np.float32)),
    (6, "pink",   np.array([168, 108, 200], np.float32)),
]
DISTRACTOR_BGR = [(110, 110, 110), (60, 60, 100), (100, 80, 140)]  # 灰/暗红棕/暗紫


# ---------------- 形状 ----------------
def shape_points(rng, kind, cx, cy, r):
    """七巧板风格形状顶点（绕 (cx,cy) 旋转随机角）。"""
    th = rng.uniform(0, 2 * np.pi)
    R = np.array([[np.cos(th), -np.sin(th)], [np.sin(th), np.cos(th)]])
    if kind == "tri":                       # 直角三角形（腿长比 1~1.4）
        k = rng.uniform(1.0, 1.4)
        pts = np.array([[-r, -r / k], [r, -r / k], [-r, r * k * 0.8]], np.float32)
    elif kind == "sq":                      # 正方形
        pts = np.array([[-r, -r], [r, -r], [r, r], [-r, r]], np.float32) * 0.8
    elif kind == "para":                    # 平行四边形（斜切 30~60°）
        s = np.tan(np.radians(rng.uniform(30, 60)))
        pts = np.array([[-r - r * s * 0.4, -r * 0.55], [r - r * s * 0.4, -r * 0.55],
                        [r + r * s * 0.4, r * 0.55], [-r + r * s * 0.4, r * 0.55]], np.float32)
    else:                                   # 通用多边形
        n = int(rng.integers(3, 8))
        ang = np.sort(rng.uniform(0, 2 * np.pi, n))
        rad = r * rng.uniform(0.55, 1.0, n)
        pts = np.stack([rad * np.cos(ang), rad * np.sin(ang)], axis=1).astype(np.float32)
    pts = pts @ R.T
    pts[:, 0] += cx; pts[:, 1] += cy
    return pts.astype(np.int32)


def draw_piece(img, rng, cls_idx, cx, cy, r):
    base = CLASSES[cls_idx][2] * rng.uniform(0.85, 1.15, 3)
    base = np.clip(base, 8, 255)
    kind = rng.choice(["tri", "tri", "tri", "sq", "para", "poly"])   # 三角居多（七巧板）
    poly = shape_points(rng, kind, cx, cy, r)
    cv2.fillPoly(img, [poly], tuple(float(v) for v in base), lineType=cv2.LINE_AA)
    # bbox 裁到图内（顶点可出界，cv2 填充自裁；mask 以裁剪后 bbox 建）
    x0, y0 = max(int(poly[:, 0].min()), 0), max(int(poly[:, 1].min()), 0)
    x1, y1 = min(int(poly[:, 0].max()), W - 1), min(int(poly[:, 1].max()), H - 1)
    gw, gh = x1 - x0, y1 - y0
    if gw < 2 or gh < 2:
        return None
    grad = np.linspace(0.82, 1.10, gh, dtype=np.float32)[:, None] * np.ones((1, gw), np.float32)
    mask = np.zeros((gh, gw), np.uint8)
    cv2.fillPoly(mask, [poly - [x0, y0]], 255, lineType=cv2.LINE_AA)
    roi = img[y0:y0 + gh, x0:x0 + gw].astype(np.float32)
    roi[mask > 0] *= grad[mask > 0][:, None]
    img[y0:y0 + gh, x0:x0 + gw] = np.clip(roi, 0, 255)
    rim = np.clip(base * 1.35 + 20, 0, 255)
    cv2.polylines(img, [poly], True, tuple(float(v) for v in rim), 1, cv2.LINE_AA)
    return float(x0), float(y0), float(gw), float(gh)


# ---------------- 背景 ----------------
def gen_wood(rng):
    """程序化木纹：深棕底 + 波浪条纹 + 木节 + 噪。"""
    base = rng.uniform(8, 45, 3).astype(np.float32)          # 深棕（BGR 各自抖动）
    base *= np.array([0.7, 1.0, 1.5], np.float32)            # 偏红棕
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    img = np.full((H, W, 3), base, np.float32)
    f = rng.uniform(2, 6) / H                                # 条纹频率
    wob = rng.uniform(2, 8) * np.sin(xx * rng.uniform(1, 3) / W * 2 * np.pi + rng.uniform(0, 6))
    grain = np.sin(2 * np.pi * (yy * f + wob / 40.0)) * rng.uniform(3, 9)
    img += grain[..., None] * np.array([0.8, 1.0, 1.2], np.float32)
    for _ in range(int(rng.integers(0, 3))):                 # 木节
        kx, ky = rng.uniform(0, W), rng.uniform(0, H)
        kr = rng.uniform(15, 60)
        d = np.sqrt(((xx - kx) / kr) ** 2 + ((yy - ky) / (kr * 0.5)) ** 2)
        img -= (np.exp(-d ** 2) * rng.uniform(4, 10))[..., None]
    img += rng.normal(0, 2.5, img.shape)
    return img


def gen_flat(rng):
    """旧灰底族：皮带深灰 / LCD 中灰 / letterbox 灰。"""
    u = rng.uniform()
    base = rng.uniform(45, 85) if u < 0.45 else (rng.uniform(115, 195) if u < 0.85 else rng.uniform(104, 124))
    img = np.full((H, W, 3), base, np.float32)
    img += rng.normal(0, 3.5, img.shape)
    gx = np.linspace(0, 1, W, dtype=np.float32)[None, :]
    gy = np.linspace(0, 1, H, dtype=np.float32)[:, None]
    img += (rng.uniform(-14, 14) * gx + rng.uniform(-14, 14) * gy)[..., None]
    return img


def add_glare(img, rng):
    """径向眩光斑（蓝白，加法模型）+ 偶发次斑。"""
    if rng.uniform() < 0.55:
        cx, cy = rng.uniform(W * 0.2, W * 0.9), rng.uniform(0, H * 0.5)
        r = rng.uniform(70, 200)
        inten = rng.uniform(50, 140)
        yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
        d2 = ((xx - cx) ** 2 + (yy - cy) ** 2) / (r ** 2)
        blob = np.exp(-d2 * 2.5) * inten
        img += blob[..., None] * np.array([1.15, 1.0, 0.92], np.float32)   # 微蓝白
        if rng.uniform() < 0.4:
            cx2, cy2 = cx + rng.uniform(-120, 120), cy + rng.uniform(-60, 60)
            d2 = ((xx - cx2) ** 2 + (yy - cy2) ** 2) / ((r * 0.45) ** 2)
            img += (np.exp(-d2 * 2.5) * inten * 0.6)[..., None]
    return img


# ---------------- 图生成 ----------------
def gen_image(rng):
    img = gen_wood(rng) if rng.uniform() < 0.55 else gen_flat(rng)
    light = rng.uniform(0.55, 1.30)
    img = np.clip(img * light, 0, 255)
    img = add_glare(img, rng)
    anns = []
    if rng.uniform() < 0.88:
        if rng.uniform() < 0.55:      # 拼合簇（边贴边）
            n_obj = int(rng.integers(3, 9))
            ccx, ccy = rng.uniform(W * 0.25, W * 0.75), rng.uniform(H * 0.25, H * 0.75)
            prev = []
            for _ in range(n_obj):
                cls_idx = int(rng.integers(0, len(CLASSES)))
                r = float(rng.uniform(18, 90))
                if not prev:
                    cx, cy = ccx, ccy
                else:                   # 贴着已有块放
                    px, py, pr = prev[int(rng.integers(0, len(prev)))]
                    th = rng.uniform(0, 2 * np.pi)
                    d = (pr + r) * rng.uniform(0.85, 1.25)
                    cx, cy = px + d * np.cos(th), py + d * np.sin(th)
                if cx - r < 0 or cx + r >= W or cy - r < 0 or cy + r >= H:
                    continue
                prev.append((cx, cy, r))
                res = draw_piece(img, rng, cls_idx, cx, cy, r)
                if res is None:
                    continue
                x, y, w, h = res
                x0, y0 = max(x, 0), max(y, 0)
                x1, y1 = min(x + w, W), min(y + h, H)
                if x1 - x0 > 4 and y1 - y0 > 4:
                    anns.append((cls_idx, [x0, y0, x1 - x0, y1 - y0]))
        else:                         # 散布
            n_obj = int(rng.integers(1, 8))
            for _ in range(n_obj):
                cls_idx = int(rng.integers(0, len(CLASSES)))
                r = float(rng.uniform(22, 110))
                cx = float(rng.uniform(r + 2, W - r - 2))
                cy = float(rng.uniform(r + 2, H - r - 2))
                res = draw_piece(img, rng, cls_idx, cx, cy, r)
                if res is None:
                    continue
                x, y, w, h = res
                x0, y0 = max(x, 0), max(y, 0)
                x1, y1 = min(x + w, W), min(y + h, H)
                if x1 - x0 > 4 and y1 - y0 > 4:
                    anns.append((cls_idx, [x0, y0, x1 - x0, y1 - y0]))
    for _ in range(int(rng.integers(0, 5))):      # 干扰斑
        c = DISTRACTOR_BGR[int(rng.integers(0, len(DISTRACTOR_BGR)))]
        r = float(rng.uniform(8, 28))
        cx = float(rng.uniform(r, W - r)); cy = float(rng.uniform(r, H - r))
        cv2.fillPoly(img, [shape_points(rng, "poly", cx, cy, r)],
                     tuple(float(v) for v in np.array(c) * rng.uniform(0.8, 1.2)), lineType=cv2.LINE_AA)
    # 亮蓝白硬负样本块（眩光色"假块"，专治 glare→blue 误检）
    for _ in range(int(rng.integers(0, 3))):
        r = float(rng.uniform(18, 70))
        cx = float(rng.uniform(r, W - r)); cy = float(rng.uniform(r, H - r))
        glare_col = np.array([230, 235, 245], np.float32) * rng.uniform(0.85, 1.1, 3)
        cv2.fillPoly(img, [shape_points(rng, rng.choice(["tri", "sq", "poly"]), cx, cy, r)],
                     tuple(float(v) for v in np.clip(glare_col, 0, 255)), lineType=cv2.LINE_AA)
    # 图标条干扰（状态栏一行小方块，无标签）
    if rng.uniform() < 0.25:
        y0 = float(rng.uniform(0, H - 30))
        x0 = float(rng.uniform(0, W - 220))
        for k in range(int(rng.integers(4, 9))):
            c = rng.uniform(60, 220, 3)
            cv2.rectangle(img, (int(x0 + k * 26), int(y0)), (int(x0 + k * 26) + 18, int(y0) + 18),
                          tuple(float(v) for v in c), -1, cv2.LINE_AA)
    for _ in range(int(rng.integers(0, 6))):      # 微小类色点（尺寸拒止）
        cls_idx = int(rng.integers(0, len(CLASSES)))
        r = float(rng.uniform(3, 9))
        cx = float(rng.uniform(r, W - r)); cy = float(rng.uniform(r, H - r))
        cv2.fillPoly(img, [shape_points(rng, "poly", cx, cy, r)],
                     tuple(float(v) for v in CLASSES[cls_idx][2]), lineType=cv2.LINE_AA)
    # ---- 烘入增强 ----
    gamma = float(rng.uniform(0.70, 1.40))
    img = 255.0 * (np.clip(img, 0, 255) / 255.0) ** gamma
    gain = rng.uniform(0.85, 1.15, 3).astype(np.float32)       # 色温/TrueTone 摆动
    img = np.clip(img * gain, 0, 255)
    img += rng.normal(0, rng.uniform(1.0, 5.0), img.shape)
    if rng.uniform() < 0.35:
        k = int(rng.choice([3, 5]))
        img = cv2.GaussianBlur(img.astype(np.float32), (k, k), 0)
    if rng.uniform() < 0.45:                                   # 暗角
        yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
        d = np.sqrt((xx - W / 2) ** 2 + (yy - H / 2) ** 2) / (W * 0.62)
        img = img * (1.0 - rng.uniform(0.10, 0.30) * d[..., None] ** 2)
    return np.clip(img, 0, 255).astype(np.uint8), anns


def _gen_one(args):
    seed, i = args
    rng = np.random.default_rng([seed, i])
    img, anns = gen_image(rng)
    ok, buf = cv2.imencode(".png", img)
    assert ok
    return i, buf.tobytes(), anns


def build_split(name, n_img, seed, workers=0):
    import multiprocessing as mp
    img_dir = OUT / name
    img_dir.mkdir(parents=True, exist_ok=True)
    (OUT / "annotations").mkdir(parents=True, exist_ok=True)
    tasks = [(seed, i) for i in range(n_img)]
    results = {}
    if workers > 0:
        with mp.Pool(workers) as pool:
            for k, (i, png, anns) in enumerate(pool.imap_unordered(_gen_one, tasks, chunksize=16)):
                results[i] = (png, anns)
                if (k + 1) % 1000 == 0:
                    print(f"  [{name}] {k + 1}/{n_img}", flush=True)
    else:
        for t in tasks:
            i, png, anns = _gen_one(t)
            results[i] = (png, anns)
    images, annotations = [], []
    ann_id = 1
    for i in range(n_img):
        png, anns = results[i]
        fn = f"cb_{seed % 100:02d}_{i:06d}.png"
        with open(img_dir / fn, "wb") as f:
            f.write(png)
        images.append({"id": i + 1, "file_name": fn, "width": W, "height": H})
        for cls_idx, (x, y, w, h) in anns:
            annotations.append({
                "id": ann_id, "image_id": i + 1, "category_id": cls_idx + 1,
                "bbox": [round(x, 1), round(y, 1), round(w, 1), round(h, 1)],
                "area": round(w * h, 1), "iscrowd": 0,
            })
            ann_id += 1
    js = {"images": images, "annotations": annotations,
          "categories": [{"id": c + 1, "name": n} for c, n, _ in CLASSES]}
    out_json = OUT / "annotations" / f"instances_{name}.json"
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(js, f)
    print(f"[gen2] {name}: {n_img} 图 / {len(annotations)} 框 → {out_json}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--train", type=int, default=8000)
    ap.add_argument("--val", type=int, default=1000)
    ap.add_argument("--workers", type=int, default=max(1, (os.cpu_count() or 4) - 2))
    args = ap.parse_args()
    build_split("train2017", args.train, seed=23, workers=args.workers)
    build_split("val2017", args.val, seed=97, workers=args.workers)
    print("[gen2] 完成 →", OUT)


if __name__ == "__main__":
    main()
