#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
eval_map.py — 学生模型快速 mAP 评估（学习信号检查用，非官方 COCO eval）
========================================================================
在 val2017 前 N 张上跑学生（96² pool_feed 管线，与训练同分布），
end2end 输出直接在 letterbox 96² 坐标系下与 GT 匹配：
  mAP@0.5 与 mAP@[.5:.95]（101 点插值，逐类 AP 后取均值，仅计入 GT 出现的类）。
用法：python training/eval_map.py --ckpt training/runs/pilot/last.pt [--n 500]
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

COCO_ROOT = PROJ / "datasets" / "coco"


def xywhn2xyxy(bb: np.ndarray, res: float = 96.0) -> np.ndarray:
    out = np.empty_like(bb)
    out[:, 0] = (bb[:, 0] - bb[:, 2] / 2) * res
    out[:, 1] = (bb[:, 1] - bb[:, 3] / 2) * res
    out[:, 2] = (bb[:, 0] + bb[:, 2] / 2) * res
    out[:, 3] = (bb[:, 1] + bb[:, 3] / 2) * res
    return out


def iou_matrix(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """a (N,4) xyxy, b (M,4) xyxy → (N,M) IoU。"""
    if not len(a) or not len(b):
        return np.zeros((len(a), len(b)), dtype=np.float32)
    lt = np.maximum(a[:, None, :2], b[None, :, :2])
    rb = np.minimum(a[:, None, 2:], b[None, :, 2:])
    wh = np.clip(rb - lt, 0, None)
    inter = wh[..., 0] * wh[..., 1]
    area_a = (a[:, 2] - a[:, 0]) * (a[:, 3] - a[:, 1])
    area_b = (b[:, 2] - b[:, 0]) * (b[:, 3] - b[:, 1])
    return inter / (area_a[:, None] + area_b[None, :] - inter + 1e-9)


def ap_from_pr(rec: np.ndarray, prec: np.ndarray) -> float:
    """101 点插值 AP。"""
    mrec = np.concatenate(([0.0], rec, [1.0]))
    mpre = np.concatenate(([0.0], prec, [0.0]))
    for i in range(len(mpre) - 2, -1, -1):
        mpre[i] = max(mpre[i], mpre[i + 1])
    xs = np.linspace(0, 1, 101)
    idx = np.searchsorted(mrec, xs, side="left")
    return float(np.mean(mpre[np.minimum(idx, len(mpre) - 1)]))


def evaluate(model, device: str, n: int = 500, conf_thr: float = 0.001):
    from coco_fpga_dataset import CocoFPGADataset
    ds = CocoFPGADataset(COCO_ROOT / "val2017", COCO_ROOT / "annotations" / "instances_val2017.json",
                         subset=n)
    model.eval()
    preds_per_img, gts_per_img = [], []
    with torch.no_grad():
        for i in range(len(ds)):
            s = ds[i]
            x = s["img"][None].to(device)
            y = model(x)
            p = y[0] if isinstance(y, (list, tuple)) else None
            if p is None:  # 防御：非 eval tuple 时走 unwrap
                import distill
                d = distill.unwrap_head(y)
                raise RuntimeError(f"eval 输出结构异常: {type(y)} / keys={list(d) if isinstance(d, dict) else '?'}")
            p = p[0]  # (K,6) xyxy conf cls @96²
            keep = p[:, 4] > conf_thr
            preds_per_img.append(p[keep].cpu().numpy())
            gts_per_img.append((s["cls"].numpy().flatten(), xywhn2xyxy(s["bboxes"].numpy())))
    classes = sorted({int(c) for cls, _ in gts_per_img for c in cls})
    aps = {}
    for thr in [0.5, 0.55, 0.6, 0.65, 0.7, 0.75, 0.8, 0.85, 0.9, 0.95]:
        per_cls = []
        for c in classes:
            tp, fp, scores, n_gt = [], [], [], 0
            for pred, (gcls, gbb) in zip(preds_per_img, gts_per_img):
                gm = gcls == c
                n_gt += int(gm.sum())
                sel = pred[pred[:, 5] == c]
                scores.extend(sel[:, 4].tolist())
                if not len(sel):
                    continue
                iou = iou_matrix(sel[:, :4], gbb[gm])
                matched = np.zeros(int(gm.sum()), dtype=bool)
                for j in np.argsort(-sel[:, 4]):
                    if iou.shape[1] == 0:
                        tp.append(0.0); fp.append(1.0); continue
                    k = int(np.argmax(iou[j]))
                    if iou[j, k] >= thr and not matched[k]:
                        tp.append(1.0); fp.append(0.0); matched[k] = True
                    else:
                        tp.append(0.0); fp.append(1.0)
            if n_gt == 0:
                continue
            order = np.argsort(-np.array(scores))
            tp = np.array(tp)[order].cumsum()
            fp = np.array(fp)[order].cumsum()
            rec, prec = tp / n_gt, tp / np.maximum(tp + fp, 1e-9)
            per_cls.append(ap_from_pr(rec, prec))
        aps[thr] = float(np.mean(per_cls)) if per_cls else 0.0
    map50 = aps[0.5]
    map5095 = float(np.mean(list(aps.values())))
    return map50, map5095, len(classes)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", required=True)
    ap.add_argument("--n", type=int, default=500)
    ap.add_argument("--device", default="cuda" if torch.cuda.is_available() else "cpu")
    args = ap.parse_args()

    import patches
    patches.apply_all(verbose=False)
    from ultralytics.nn.tasks import DetectionModel
    model = DetectionModel(str(PROJ / "yolo26m_fpga.yaml"), ch=3, nc=80, verbose=False)
    ck = torch.load(args.ckpt, map_location="cpu", weights_only=False)
    if any("_fq_thr" in k for k in ck["model"]):   # QAT 检查点：先注入再载（buffer 对齐）
        import qat
        qat.apply_qat(model, verbose=False)
    model.load_state_dict(ck["model"])
    model.to(args.device)
    print(f"[eval] ckpt={args.ckpt} (epoch {ck.get('epoch')}) n={args.n} device={args.device}")
    map50, map5095, nc = evaluate(model, args.device, args.n)
    print(f"[eval] mAP@0.5 = {map50:.4f}  mAP@[.5:.95] = {map5095:.4f}  (GT 覆盖 {nc} 类)")
    print("[eval] OK")


if __name__ == "__main__":
    main()
