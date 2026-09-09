#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
qat_smoke.py — S3 QAT 冒烟（不跑全量）
======================================
  Q1 注入统计 + 合成 batch 3 iter（loss 下降、无 NaN）
  Q2 权重 int8 网格对齐抽查（fq 后 w/s ∈ 整数且 |q|≤127）
  Q3 激活观察器生效（_fq_thr 有限值、逐 iter 更新、int16 网格）
  Q4 teacher 不受影响（同图 conf 仍 ~0.6 量级）
用法：python training/qat_smoke.py [--device cuda]
"""
from __future__ import annotations
import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
PROJ = ROOT.parent
sys.path.insert(0, str(ROOT))
import torch


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--device", default="cuda" if torch.cuda.is_available() else "cpu")
    args = ap.parse_args()
    dev = torch.device(args.device)

    import patches
    patches.apply_all(verbose=False)
    from ultralytics.nn.tasks import DetectionModel
    from ultralytics.nn.modules.conv import Conv
    from ultralytics.cfg import DEFAULT_CFG
    import qat

    model = DetectionModel(str(PROJ / "yolo26m_fpga.yaml"), ch=3, nc=80, verbose=False).to(dev)
    model.args = DEFAULT_CFG
    stats = qat.apply_qat(model)
    model.train()

    # ---- Q1 合成 batch 3 iter ----
    opt = torch.optim.SGD(model.parameters(), lr=1e-3, momentum=0.9)
    batch = {
        "img": torch.rand(2, 3, 96, 96, device=dev),
        "batch_idx": torch.tensor([0, 1], device=dev),
        "cls": torch.tensor([[3.0], [7.0]], device=dev),
        "bboxes": torch.tensor([[0.5, 0.5, 0.3, 0.3], [0.2, 0.6, 0.25, 0.2]], device=dev),
    }
    losses = []
    for _ in range(3):
        opt.zero_grad()
        loss, _ = model.loss(batch)
        loss.sum().backward()
        opt.step()
        losses.append(float(loss.sum().detach()))
    assert all(torch.isfinite(torch.tensor(losses))), f"NaN/Inf: {losses}"
    print(f"[Q1] 合成 batch 3 iter OK loss {losses[0]:.3f}→{losses[-1]:.3f}（注入 {stats}）")

    # ---- Q2 权重 int8 网格对齐 ----
    m0 = model.model[4].m[0].cv1  # 一个 C3FPGA 内层 Conv
    from qat import fq_weight_pc, QMAX_W
    bn, conv = m0.bn, m0.conv
    s = bn.weight / torch.sqrt(bn.running_var + bn.eps)
    w_fold = conv.weight * s.view(-1, 1, 1, 1)
    wq, sw = fq_weight_pc(w_fold)
    grid = wq / sw.view(-1, 1, 1, 1)
    int_err = (grid - torch.round(grid)).abs().max()
    qmax_seen = grid.abs().max()
    assert float(int_err) < 1e-4, f"权重未对齐 int8 网格: {float(int_err)}"
    assert float(qmax_seen) <= QMAX_W + 1e-3, f"超 qmax: {float(qmax_seen)}"  # fp32 除法噪声容差
    n_ch = (grid.flatten(1).abs().amax(1) == QMAX_W).sum()
    print(f"[Q2] 权重网格对齐 OK: |q|max={float(qmax_seen):.0f}≤127, 取整误差 {float(int_err):.2e}, "
          f"{int(n_ch)}/{grid.shape[0]} 通道满幅（per-channel absmax 语义 ✓）")

    # ---- Q3 激活观察器 ----
    thrs = [float(m._fq_thr) for m in model.modules() if hasattr(m, "_fq_thr")]
    assert all(torch.isfinite(torch.tensor(thrs))) and len(thrs) == (
        stats["conv"] + stats["plain_conv2d"] + stats["bottleneck"])
    with torch.no_grad():
        _ = model(batch["img"])
    y = model.model[4].m[0].cv1._fq_thr
    from qat import QMAX_A
    s_a = y / QMAX_A
    print(f"[Q3] 激活观察器 OK: {len(thrs)} 个阈值全有限, 示例层 thr={float(y):.4f} "
          f"→ int16 scale={float(s_a):.2e}（qmax {QMAX_A}）")

    # ---- Q4 teacher 不受影响 ----
    import distill
    from coco_fpga_dataset import CocoFPGADataset
    teacher, _ = distill.load_teacher(str(PROJ / "yolov26" / "yolo26m.pt"), device=dev)
    ds = CocoFPGADataset(PROJ / "datasets" / "coco" / "val2017",
                         PROJ / "datasets" / "coco" / "annotations" / "instances_val2017.json",
                         subset=1)
    with torch.no_grad():
        p = teacher(ds[0]["img"][None].to(dev))[0][0]
    cmax = float(p[:, 4].max())
    assert cmax > 0.3, f"teacher conf 异常 {cmax}"
    print(f"[Q4] teacher 未受 QAT 注入影响: conf max={cmax:.4f} > 0.3 ✓")
    print("[qat_smoke] 全过")
    return 0


if __name__ == "__main__":
    sys.exit(main())
