#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
coco_fpga_dataset.py — COCO2017 → pool_feed 96² 训练数据管线
=============================================================
链路：JPEG → letterbox 640² → pool_feed_sim → 96² tensor；标签同步换算为
letterbox 坐标系下的 xywhn（归一化坐标与 96² 池化分辨率无关 → 直通，见 pool_feed.py）。

输出 batch 与 ultralytics `model.loss(batch)` 口径一致：
  img       (B,3,96,96) float [0,1]
  cls       (N,1)       float，0..79（COCO cat id → 连续索引，按 JSON categories 顺序）
  bboxes    (N,4)       float xywhn（letterbox 坐标系）
  batch_idx (N,)        float
"""
from __future__ import annotations
import json
import pickle
import time
from pathlib import Path

import cv2
import numpy as np
import torch
from torch.utils.data import Dataset

SRC_RES = 640


def build_index(img_dir: Path, ann_json: Path, cache: Path):
    """解析 instances JSON → [{file, w, h, cls[N], bboxes[N,4] xywhn(原图坐标系)}]。
    结果 pickle 缓存（train2017 全量解析 ~40s，缓存后 <2s）。"""
    if cache.exists() and cache.stat().st_mtime > ann_json.stat().st_mtime:
        with open(cache, "rb") as f:
            return pickle.load(f)
    t0 = time.time()
    with open(ann_json, encoding="utf-8") as f:
        js = json.load(f)
    cat_ids = [c["id"] for c in js["categories"]]           # JSON 顺序 = 连续标签顺序
    cat2idx = {cid: i for i, cid in enumerate(cat_ids)}
    imgs = {im["id"]: im for im in js["images"]}
    anns: dict[int, list] = {}
    for a in js["annotations"]:
        if a.get("iscrowd"):
            continue
        x, y, w, h = a["bbox"]
        if w <= 1 or h <= 1:
            continue
        anns.setdefault(a["image_id"], []).append((cat2idx[a["category_id"]], (x, y, w, h)))
    out = []
    for iid, im in imgs.items():
        W, H = im["width"], im["height"]
        lst = anns.get(iid, [])
        cls = np.array([c for c, _ in lst], dtype=np.float32).reshape(-1, 1)
        bb = np.array(
            [[(x + w / 2) / W, (y + h / 2) / H, w / W, h / H] for _, (x, y, w, h) in lst],
            dtype=np.float32,
        ).reshape(-1, 4)
        out.append({"file": im["file_name"], "w": W, "h": H, "cls": cls, "bboxes": bb})
    with open(cache, "wb") as f:
        pickle.dump(out, f)
    print(f"[dataset] 索引 {ann_json.name}: {len(out)} 图 / "
          f"{sum(len(v) for v in anns.values())} 框 / {time.time()-t0:.0f}s（已缓存 {cache.name}）")
    return out


def letterbox(img: np.ndarray, new: int = SRC_RES, color=(114, 114, 114)):
    """等比缩放 + 灰边填充到 new×new。返回 (img, scale, (pad_w, pad_h))。"""
    h, w = img.shape[:2]
    s = new / max(h, w)
    nw, nh = round(w * s), round(h * s)
    img = cv2.resize(img, (nw, nh), interpolation=cv2.INTER_LINEAR)
    canvas = np.full((new, new, 3), color, dtype=np.uint8)
    top, left = (new - nh) // 2, (new - nw) // 2
    canvas[top:top + nh, left:left + nw] = img
    return canvas, s, (left, top)


class CocoFPGADataset(Dataset):
    """COCO → 96² pool_feed 训练样本。"""

    def __init__(self, img_dir: str | Path, ann_json: str | Path, cache: str | Path | None = None,
                 subset: int | None = None):
        self.img_dir = Path(img_dir)
        ann_json = Path(ann_json)
        cache = Path(cache) if cache else ann_json.with_suffix(".index.pkl")
        self.items = build_index(self.img_dir, ann_json, cache)
        if subset:
            self.items = self.items[:subset]
        self.missing = 0

    def __len__(self):
        return len(self.items)

    def __getitem__(self, i: int):
        it = self.items[i]
        path = self.img_dir / it["file"]
        img = cv2.imread(str(path))
        if img is None:
            self.missing += 1
            raise FileNotFoundError(path)
        img = cv2.cvtColor(img, cv2.COLOR_BGR2RGB)
        H0, W0 = it["h"], it["w"]
        canvas, s, (padw, padh) = letterbox(img, SRC_RES)
        # 原图 xywhn → letterbox 像素 → letterbox xywhn
        bb = it["bboxes"].copy()
        if len(bb):
            bb[:, [0, 2]] *= W0
            bb[:, [1, 3]] *= H0
            bb[:, [0, 2]] = bb[:, [0, 2]] * s + padw
            bb[:, [1, 3]] = bb[:, [1, 3]] * s + padh
            bb /= SRC_RES
            np.clip(bb, 0.0, 1.0, out=bb)
        x = torch.from_numpy(canvas).permute(2, 0, 1).float()[None] / 255.0
        from pool_feed import pool_feed_sim
        x = pool_feed_sim(x)[0]  # (3,96,96)
        return {
            "img": x,
            "cls": torch.from_numpy(it["cls"]),
            "bboxes": torch.from_numpy(bb.astype(np.float32)),
        }


def collate_fn(batch: list[dict]) -> dict:
    imgs = torch.stack([b["img"] for b in batch])
    cls, bb, idx = [], [], []
    for i, b in enumerate(batch):
        n = len(b["cls"])
        if n:
            cls.append(b["cls"])
            bb.append(b["bboxes"])
            idx.append(torch.full((n,), i, dtype=torch.float32))
    return {
        "img": imgs,
        "cls": torch.cat(cls) if cls else torch.zeros(0, 1),
        "bboxes": torch.cat(bb) if bb else torch.zeros(0, 4),
        "batch_idx": torch.cat(idx) if idx else torch.zeros(0),
    }
