#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
colorblocks_dataset.py — 640×480 矩形帧 → 96² 直池训练数据管线
================================================================
与 coco_fpga_dataset.py 的唯一差异：**不做 letterbox**。
现网 PL pool_feed 是 640×480 → 96×96 各向异性均值池化（横 6.67×/纵 5×），
训练端必须直池同一几何（adaptive_avg_pool2d(96) 非方输入同样成立），
标签 xywhn 归一化坐标与分辨率无关 → 直通（同 pool_feed.py 口径）。
索引/JSON 格式/collate 全部复用 coco_fpga_dataset。
"""
from __future__ import annotations
from pathlib import Path

import cv2
import numpy as np
import torch
from torch.utils.data import Dataset

from coco_fpga_dataset import build_index, collate_fn  # noqa: F401  (collate 复用)
from pool_feed import ENGINE_RES


class ColorBlocksDataset(Dataset):
    """COCO instances JSON（640×480 图）→ 96² pool_feed 训练样本（直池无 letterbox）。"""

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
        bb = it["bboxes"].copy()          # 已为原图归一化 xywhn → 直通
        x = torch.from_numpy(img).permute(2, 0, 1).float()[None] / 255.0
        import torch.nn.functional as F
        x = F.adaptive_avg_pool2d(x, ENGINE_RES)[0]   # (3,96,96)，各向异性直池
        return {
            "img": x,
            "cls": torch.from_numpy(it["cls"]),
            "bboxes": torch.from_numpy(bb.astype(np.float32)),
        }
