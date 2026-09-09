#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
gen_color_dataset.py — 合成色块检测数据集（COCO instances 格式）
================================================================
场景：固定机位俯拍传送带/平板上的彩色塑料碎片。
- 直接生成 640×640（letterbox 恒等，标签 xywhn 直通 pool_feed 管线）
- 目标：3~8 顶点不规则凸多边形塑料片，6 色类（红/绿/蓝/黄/黑/白）
- 背景：暗色皮带纹理 / 中灰 LCD 风渐变 / letterbox 灰，三族随机
- 烘入增强：亮度/对比度/gamma/色温(逐通道增益,模拟 TrueTone 摆动)/噪声/轻模糊/暗角
- 干扰：非类色小斑点（橙/紫/灰）+ 微小类色点（尺寸拒止学习）
- ~10% 纯背景图（无目标，学拒止）

用法：
  python training/gen_color_dataset.py --train 8000 --val 1000
输出：
  datasets/colorblocks/{train2017,val2017}/*.png
  datasets/colorblocks/annotations/instances_{train2017,val2017}.json
"""
from __future__ import annotations
import argparse
import json
import os
from pathlib import Path

import cv2
import numpy as np

ROOT = Path(__file__).resolve().parent          # training/
PROJ = ROOT.parent                               # TridentVision_auto_work/
OUT = PROJ / "datasets" / "colorblocks"
IMG = 640

#            label   name      base BGR（塑料实色）
CLASSES = [
    (0, "red",    np.array([40, 40, 210], np.float32)),
    (1, "green",  np.array([60, 170, 60], np.float32)),
    (2, "blue",   np.array([200, 120, 40], np.float32)),
    (3, "yellow", np.array([40, 200, 230], np.float32)),
    (4, "black",  np.array([32, 32, 32], np.float32)),
    (5, "white",  np.array([225, 225, 218], np.float32)),
]
DISTRACTOR_BGR = [(30, 120, 230), (180, 60, 160), (110, 110, 110)]  # 橙/紫/灰


def rand_poly(rng: np.random.Generator, cx: float, cy: float, r: float) -> np.ndarray:
    """以 (cx,cy) 为中心、半径 r 附近的不规则凸多边形（3~8 顶点，极角排序保证凸性）。"""
    n = int(rng.integers(3, 9))
    ang = np.sort(rng.uniform(0, 2 * np.pi, n))
    rad = r * rng.uniform(0.55, 1.0, n)
    pts = np.stack([cx + rad * np.cos(ang), cy + rad * np.sin(ang)], axis=1)
    return pts.astype(np.int32)


def draw_piece(img: np.ndarray, rng: np.random.Generator, cls_idx: int,
               cx: float, cy: float, r: float, light: float) -> tuple[float, float, float, float]:
    """画一片塑料：实色填充 + 内部明暗梯度 + 高光边缘。返回 bbox [x,y,w,h]。"""
    base = CLASSES[cls_idx][2] * rng.uniform(0.85, 1.15, 3) * light
    base = np.clip(base, 8, 255)
    poly = rand_poly(rng, cx, cy, r)
    # 实色（抗锯齿边缘）
    cv2.fillPoly(img, [poly], tuple(float(v) for v in base), lineType=cv2.LINE_AA)
    # 内部线性明暗梯度（塑料片不平整反光）
    x0, y0 = poly[:, 0].min(), poly[:, 1].min()
    x1, y1 = poly[:, 0].max(), poly[:, 1].max()
    gw, gh = max(x1 - x0, 2), max(y1 - y0, 2)
    grad = np.linspace(0.82, 1.10, gh, dtype=np.float32)[:, None] * np.ones((1, gw), np.float32)
    mask = np.zeros((gh, gw), np.uint8)
    cv2.fillPoly(mask, [poly - [x0, y0]], 255, lineType=cv2.LINE_AA)
    roi = img[y0:y0 + gh, x0:x0 + gw].astype(np.float32)
    roi[mask > 0] *= grad[mask > 0][:, None]
    img[y0:y0 + gh, x0:x0 + gw] = np.clip(roi, 0, 255)
    # 高光边缘（塑料光泽）：轮廓描一笔亮色
    rim = np.clip(base * 1.35 + 20, 0, 255)
    cv2.polylines(img, [poly], True, tuple(float(v) for v in rim),
                  thickness=1, lineType=cv2.LINE_AA)
    return float(x0), float(y0), float(x1 - x0), float(y1 - y0)


def gen_background(rng: np.random.Generator) -> np.ndarray:
    """三族背景：暗色皮带(55%) / 中灰 LCD 风(30%) / letterbox 灰(15%)。"""
    u = rng.uniform()
    if u < 0.55:      # 皮带：暗灰 50~90 + 噪点 + 条痕
        base = rng.uniform(50, 90)
    elif u < 0.85:    # LCD 风：中灰 120~200
        base = rng.uniform(120, 200)
    else:             # letterbox 灰
        base = rng.uniform(104, 124)
    img = np.full((IMG, IMG, 3), base, np.float32)
    img += rng.normal(0, 3.5, img.shape)                      # 细噪
    gx = np.linspace(0, 1, IMG, dtype=np.float32)[None, :]
    gy = np.linspace(0, 1, IMG, dtype=np.float32)[:, None]
    img += (rng.uniform(-14, 14) * gx + rng.uniform(-14, 14) * gy)[..., None]  # 大梯度
    if u < 0.55 and rng.uniform() < 0.6:                      # 皮带条痕/划痕
        for _ in range(int(rng.integers(1, 4))):
            y = int(rng.integers(0, IMG))
            cv2.line(img, (0, y), (IMG, int(y + rng.uniform(-40, 40))),
                     (float(base + rng.uniform(-10, 12)),) * 3,
                     thickness=int(rng.integers(1, 4)), lineType=cv2.LINE_AA)
    return img


def gen_image(rng: np.random.Generator):
    """生成一张图 + 标注列表 [(cls, [x,y,w,h]), ...]。"""
    img = gen_background(rng)
    light = rng.uniform(0.72, 1.28)                            # 全局光强
    img = np.clip(img * light, 0, 255)
    anns = []
    if rng.uniform() < 0.88:                                   # 12% 纯背景
        n_obj = int(rng.integers(1, 9))
        for _ in range(n_obj):
            cls_idx = int(rng.integers(0, len(CLASSES)))
            r = float(rng.uniform(22, 110))                    # 半径（640 坐标）
            cx = float(rng.uniform(r + 2, IMG - r - 2))
            cy = float(rng.uniform(r + 2, IMG - r - 2))
            x, y, w, h = draw_piece(img, rng, cls_idx, cx, cy, r, light=1.0)
            x0, y0 = max(x, 0), max(y, 0)
            x1, y1 = min(x + w, IMG), min(y + h, IMG)
            if x1 - x0 > 4 and y1 - y0 > 4:
                anns.append((cls_idx, [x0, y0, x1 - x0, y1 - y0]))
    # 干扰斑点：非类色小块（不算目标）
    for _ in range(int(rng.integers(0, 5))):
        c = DISTRACTOR_BGR[int(rng.integers(0, len(DISTRACTOR_BGR)))]
        r = float(rng.uniform(8, 30))
        cx = float(rng.uniform(r, IMG - r)); cy = float(rng.uniform(r, IMG - r))
        cv2.fillPoly(img, [rand_poly(rng, cx, cy, r)],
                     tuple(float(v) for v in np.array(c) * rng.uniform(0.8, 1.2)), lineType=cv2.LINE_AA)
    # 微小类色点（尺寸拒止）
    for _ in range(int(rng.integers(0, 6))):
        cls_idx = int(rng.integers(0, len(CLASSES)))
        r = float(rng.uniform(3, 9))
        cx = float(rng.uniform(r, IMG - r)); cy = float(rng.uniform(r, IMG - r))
        cv2.fillPoly(img, [rand_poly(rng, cx, cy, r)],
                     tuple(float(v) for v in CLASSES[cls_idx][2]), lineType=cv2.LINE_AA)
    # ---- 烘入增强 ----
    gamma = float(rng.uniform(0.75, 1.35))                     # gamma
    img = 255.0 * (np.clip(img, 0, 255) / 255.0) ** gamma
    gain = rng.uniform(0.85, 1.15, 3).astype(np.float32)       # 色温/TrueTone 摆动
    img = np.clip(img * gain, 0, 255)
    img += rng.normal(0, rng.uniform(1.0, 4.5), img.shape)     # 传感器噪声
    if rng.uniform() < 0.35:                                   # 轻模糊（失焦/运动）
        k = int(rng.choice([3, 5]))
        img = cv2.GaussianBlur(img.astype(np.float32), (k, k), 0)
    if rng.uniform() < 0.4:                                    # 暗角
        yy, xx = np.mgrid[0:IMG, 0:IMG].astype(np.float32)
        d = np.sqrt((xx - IMG / 2) ** 2 + (yy - IMG / 2) ** 2) / (IMG * 0.72)
        img = img * (1.0 - rng.uniform(0.10, 0.25) * d[..., None] ** 2)
    return np.clip(img, 0, 255).astype(np.uint8), anns


def _gen_one(args):
    """子进程 worker：逐图独立种子（与调度顺序无关，可复现）。"""
    seed, i = args
    rng = np.random.default_rng([seed, i])
    img, anns = gen_image(rng)
    ok, buf = cv2.imencode(".png", img)
    assert ok
    return i, buf.tobytes(), anns


def build_split(name: str, n_img: int, seed: int, workers: int = 0):
    import multiprocessing as mp
    img_dir = OUT / name
    img_dir.mkdir(parents=True, exist_ok=True)
    (OUT / "annotations").mkdir(parents=True, exist_ok=True)
    tasks = [(seed, i) for i in range(n_img)]
    results: dict[int, tuple[bytes, list]] = {}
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
        images.append({"id": i + 1, "file_name": fn, "width": IMG, "height": IMG})
        for cls_idx, (x, y, w, h) in anns:
            annotations.append({
                "id": ann_id, "image_id": i + 1, "category_id": cls_idx + 1,
                "bbox": [round(x, 1), round(y, 1), round(w, 1), round(h, 1)],
                "area": round(w * h, 1), "iscrowd": 0,
            })
            ann_id += 1
    js = {
        "images": images,
        "annotations": annotations,
        "categories": [{"id": c + 1, "name": n} for c, n, _ in CLASSES],
    }
    out_json = OUT / "annotations" / f"instances_{name}.json"
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(js, f)
    print(f"[gen] {name}: {n_img} 图 / {len(annotations)} 框 → {out_json}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--train", type=int, default=8000)
    ap.add_argument("--val", type=int, default=1000)
    ap.add_argument("--workers", type=int, default=max(1, (os.cpu_count() or 4) - 2))
    args = ap.parse_args()
    build_split("train2017", args.train, seed=17, workers=args.workers)
    build_split("val2017", args.val, seed=91, workers=args.workers)
    print("[gen] 完成 →", OUT)


if __name__ == "__main__":
    main()
