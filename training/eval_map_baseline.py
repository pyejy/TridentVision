#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
eval_map_baseline.py — 旧模型基线 mAP（与 eval_map.py 同口径：val2017 前 N 张、96² pool_feed）
====================================================================================
教师/旧版 .pt 直接加载（不打 patches.py 的任何补丁：SiLU/DWConv 保持官方原状），
走与 eval_map.py 完全相同的 CocoFPGADataset 96² 管线与 101 点 AP 实现，
保证新旧对照只差模型本身。

用法：python training/eval_map_baseline.py --ckpt yolov26/yolo26m.pt [--n 500]
"""
from __future__ import annotations
import argparse
import sys
from pathlib import Path

import torch

ROOT = Path(__file__).resolve().parent
PROJ = ROOT.parent
sys.path.insert(0, str(ROOT))

from eval_map import evaluate          # 同一 metric 实现（数据集/AP 计算逐行复用）


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", required=True)
    ap.add_argument("--n", type=int, default=500)
    ap.add_argument("--device", default="cuda" if torch.cuda.is_available() else "cpu")
    args = ap.parse_args()

    # 官方教师直接加载：不打 relu/detect_fpga/c3_fpga 任何补丁（回滚路径 = 不 import patches）
    from ultralytics import YOLO
    yolo = YOLO(args.ckpt)
    model = yolo.model
    model.to(args.device)
    names = getattr(yolo, "names", None)
    print(f"[baseline] ckpt={args.ckpt} n={args.n} device={args.device} "
          f"nc={getattr(model, 'nc', '?')} end2end={getattr(model, 'end2end', '?')}")
    map50, map5095, nc = evaluate(model, args.device, args.n)
    print(f"[baseline] mAP@0.5 = {map50:.4f}  mAP@[.5:.95] = {map5095:.4f}  (GT 覆盖 {nc} 类)")
    print("[baseline] OK")


if __name__ == "__main__":
    main()
