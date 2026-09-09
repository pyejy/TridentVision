#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
eval_real_frame.py — 用训练 ckpt 在实拍帧（bank 抠图）上离线验证检测效果
用法：python training/eval_real_frame.py --ckpt training/runs/color7_qat/last.pt \
        --img ../TridentVision_ResNET18/vivado_project/stage3_hdmi/bank0.png --thr 0.25
输出：training/runs/<name>/real_frame_eval.png（画框图）+ 打印每框 cls/score/xyxy
"""
from __future__ import annotations
import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
PROJ = ROOT.parent
sys.path.insert(0, str(ROOT))

import cv2
import numpy as np
import torch
import torch.nn.functional as F

NAMES = ["red", "orange", "yellow", "green", "cyan", "blue", "pink"]
COLORS = [(32, 44, 232), (32, 88, 192), (16, 164, 176), (56, 140, 72),
          (248, 188, 28), (248, 92, 56), (168, 108, 200)]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", required=True)
    ap.add_argument("--img", required=True)
    ap.add_argument("--thr", type=float, default=0.25)
    ap.add_argument("--out", default=None)
    args = ap.parse_args()

    import patches
    patches.apply_all(verbose=False)
    from ultralytics.nn.tasks import DetectionModel
    import qat

    model = DetectionModel(str(PROJ / "yolo26m_fpga.yaml"), ch=3, nc=80, verbose=False)
    qat.apply_qat(model)
    ck = torch.load(args.ckpt, map_location="cpu", weights_only=False)
    sd = ck["model"] if "model" in ck else ck
    msd = model.state_dict()
    model.load_state_dict({k: v for k, v in sd.items() if k in msd and msd[k].shape == v.shape},
                          strict=False)
    model.eval()

    img = cv2.imread(args.img)
    H, W = img.shape[:2]
    x = torch.from_numpy(cv2.cvtColor(img, cv2.COLOR_BGR2RGB)).permute(2, 0, 1).float()[None] / 255.0
    x = F.adaptive_avg_pool2d(x, 96)
    with torch.no_grad():
        pred = model(x)
    # end2end Detect eval 输出：list[B] of (M,6) xyxy+score+cls（96² 坐标）
    p = pred[0] if isinstance(pred, (list, tuple)) else pred
    if p.ndim == 3:
        p = p[0]
    p = p[p[:, 4] > args.thr]
    print(f"[eval] {len(p)} dets @thr={args.thr}")
    vis = img.copy()
    sx, sy = W / 96.0, H / 96.0
    for d in p:
        x1, y1, x2, y2, sc, cl = d.tolist()
        cl = int(cl)
        X1, Y1, X2, Y2 = int(x1 * sx), int(y1 * sy), int(x2 * sx), int(y2 * sy)
        name = NAMES[cl] if cl < len(NAMES) else f"c{cl}"
        col = COLORS[cl] if cl < len(COLORS) else (255, 255, 255)
        cv2.rectangle(vis, (X1, Y1), (X2, Y2), col, 2)
        cv2.putText(vis, f"{name}{sc:.2f}", (X1, max(Y1 - 4, 10)),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.45, col, 1, cv2.LINE_AA)
        print(f"  {name:6s} {sc:.3f} box=[{X1},{Y1},{X2},{Y2}]")
    out = args.out or str(ROOT / "runs" / "real_frame_eval.png")
    cv2.imwrite(out, vis)
    print(f"[eval] → {out}")


if __name__ == "__main__":
    main()
