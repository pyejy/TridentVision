#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
verify_pipeline.py — 数据管线验证（不训练）
============================================
抽 8 张真实 COCO 图走完整 transform（letterbox 640 → pool_feed 96²），
断言张量形状/标签范围，并 dump 2 张池化后可视化图（带框）到 training/verify_vis/。

用法：python training/verify_pipeline.py [--split val2017] [--n 8]
"""
from __future__ import annotations
import argparse
import sys
from pathlib import Path

import numpy as np
import torch

ROOT = Path(__file__).resolve().parent
PROJ = ROOT.parent
sys.path.insert(0, str(ROOT))
from coco_fpga_dataset import CocoFPGADataset, collate_fn  # noqa: E402
from pool_feed import ENGINE_RES, SRC_RES  # noqa: E402

COCO_ROOT = PROJ / "datasets" / "coco"
VIS_DIR = ROOT / "verify_vis"


def denorm(bb: np.ndarray, res: int = ENGINE_RES) -> np.ndarray:
    """xywhn → xyxy 像素（96² 坐标系）。"""
    out = np.empty_like(bb)
    out[:, 0] = (bb[:, 0] - bb[:, 2] / 2) * res
    out[:, 1] = (bb[:, 1] - bb[:, 3] / 2) * res
    out[:, 2] = (bb[:, 0] + bb[:, 2] / 2) * res
    out[:, 3] = (bb[:, 1] + bb[:, 3] / 2) * res
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--split", default="val2017")
    ap.add_argument("--n", type=int, default=8)
    ap.add_argument("--vis", type=int, default=2)
    args = ap.parse_args()

    ds = CocoFPGADataset(
        COCO_ROOT / args.split,
        COCO_ROOT / "annotations" / f"instances_{args.split}.json",
        subset=None,
    )
    print(f"[verify] {args.split}: 数据集 {len(ds)} 图，抽前 {args.n} 张")

    samples = [ds[i] for i in range(args.n)]
    batch = collate_fn(samples)
    img, cls, bb, bidx = batch["img"], batch["cls"], batch["bboxes"], batch["batch_idx"]

    # ---- 断言 ----
    assert img.shape == (args.n, 3, ENGINE_RES, ENGINE_RES), f"img 形状 {tuple(img.shape)}"
    assert img.dtype == torch.float32 and 0.0 <= float(img.min()) and float(img.max()) <= 1.0, \
        f"img 值域 [{float(img.min())}, {float(img.max())}]"
    assert bb.shape[1] == 4 and cls.shape[1] == 1, "标签列数错误"
    assert len(bb) == len(cls) == len(bidx), "标签三者数量不齐"
    if len(bb):
        assert float(bb.min()) >= 0.0 and float(bb.max()) <= 1.0, \
            f"xywhn 越界 [{float(bb.min())}, {float(bb.max())}]"
        assert (bb[:, 2:] > 0).all(), "存在非正 w/h"
        assert float(cls.min()) >= 0 and float(cls.max()) <= 79, "cls 越界"
        assert float(bidx.max()) < args.n, "batch_idx 越界"
    print(f"[verify] 断言全过: img {tuple(img.shape)} 值域[{float(img.min()):.3f},{float(img.max()):.3f}] "
          f"框 {len(bb)} 个 xywhn∈[{float(bb.min()):.4f},{float(bb.max()):.4f}] "
          f"cls∈[{int(cls.min()) if len(cls) else '-'}..{int(cls.max()) if len(cls) else '-'}]")

    # ---- 可视化 ----
    import cv2
    VIS_DIR.mkdir(exist_ok=True)
    paths = []
    for k in range(min(args.vis, args.n)):
        im = (img[k].permute(1, 2, 0).numpy() * 255).astype(np.uint8)
        up = cv2.resize(im, (ENGINE_RES * 4, ENGINE_RES * 4), interpolation=cv2.INTER_NEAREST)
        up = cv2.cvtColor(up, cv2.COLOR_RGB2BGR)
        sel = (bidx == k).nonzero().flatten()
        for j in sel.tolist():
            x1, y1, x2, y2 = denorm(bb[j:j + 1].numpy())[0] * 4
            cv2.rectangle(up, (int(x1), int(y1)), (int(x2), int(y2)), (0, 255, 0), 1)
            cv2.putText(up, str(int(cls[j])), (int(x1), max(int(y1) - 2, 8)),
                        cv2.FONT_HERSHEY_SIMPLEX, 0.3, (0, 255, 0), 1)
        p = VIS_DIR / f"pool96_{args.split}_{k:02d}.png"
        cv2.imwrite(str(p), up)
        paths.append(p)
        print(f"[verify] 可视化 {p}（{len(sel)} 框）")

    # ---- 尺寸一致性说明 ----
    print(f"[verify] 链路: 原图 → letterbox {SRC_RES}² → pool_feed {ENGINE_RES}²；"
          f"标签 letterbox 坐标系 xywhn 直通（归一化与池化分辨率无关）")
    print("[verify] OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
