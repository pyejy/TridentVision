#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
train_color.py — REARCH-v1 色块检测训练入口（数据集 nc=6 / 模型头 80ch 不变）
==============================================================================
与 train_fpga.py 的差异：
  1. 模型头保持 **80 通道不变**（引擎/导出链/RTL snap_pp/fam 解码全零改动！）——
     数据集只含 6 类（红/绿/蓝/黄/黑/白），其余 74 个 cls 通道在训练中自动学成背景。
     （80→6 的 MACs 仅占全网 0.5%，真改 nc=6 要动导出链+rearch_fixed.c+snap_pp RTL
      +fw 解码，收益≈0 风险大 —— 已拍板"数据侧 6 类、模型侧 80ch"方案）
  2. 不挂 teacher/蒸馏（80 类 COCO teacher 对色块任务无语义增益）→ loss = task 纯任务损失
  3. --init 从任意 ckpt 做"形状匹配过滤"初始化（头 80ch 与 s3_qat 快照形状全一致
     → 591/591 tensor 全量继承，含 cls 头与 QAT buffer）
  4. 数据/模型/导出链路与 S3 QAT 完全一致（patches 三件套 + qat 引擎口径）

示例：
  # 自检（CPU/GPU 均可）
  python training/train_color.py --subset 64 --epochs 1 --batch 8 --name color_smoke
  # 正式（QAT + 从 s3_qat 快照全量初始化）
  python training/train_color.py --data colorblocks_fpga.yaml --epochs 60 --batch 64 \
      --device cuda --workers 6 --name color_qat --lr 0.005 --qat \
      --init training/export/ckpt_snapshot.pt
"""
from __future__ import annotations
import argparse
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent          # training/
PROJ = ROOT.parent                               # TridentVision_auto_work/
sys.path.insert(0, str(ROOT))

import torch
from torch.utils.data import DataLoader

RUNS = ROOT / "runs"
NC_MODEL = 80   # 模型头保持 80ch（引擎/导出链/RTL 零改动）；数据集仅 6 类（见 data yaml）


def log_line(fp, msg):
    print(msg, flush=True)
    fp.write(msg + "\n")
    fp.flush()


def build_student(device: str):
    import patches
    patches.apply_all(verbose=True)
    from ultralytics.nn.tasks import DetectionModel
    model = DetectionModel(str(PROJ / "yolo26m_fpga.yaml"), ch=3, nc=NC_MODEL, verbose=False).to(device)
    from ultralytics.cfg import DEFAULT_CFG
    model.args = DEFAULT_CFG
    return model


def init_filtered(model, ckpt_path: str, device: str, log_fp):
    """形状匹配过滤初始化：只装载形状一致的 tensor（头 80ch 与 s3_qat 快照全一致
    → 全量继承含 cls 头/QAT buffer；未来换结构时形状不符项自动跳过）。"""
    ck = torch.load(ckpt_path, map_location=device, weights_only=False)
    sd = ck["model"] if "model" in ck else ck
    msd = model.state_dict()
    load = {k: v for k, v in sd.items() if k in msd and msd[k].shape == v.shape}
    skipped = [k for k in sd if k not in load]
    model.load_state_dict(load, strict=False)
    log_line(log_fp, f"[init] {ckpt_path} → 装载 {len(load)}/{len(msd)} tensor，"
                     f"跳过 {len(skipped)}（cls 头末层等形状不符项）")
    for k in skipped[:8]:
        log_line(log_fp, f"  [init-skip] {k}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default=str(PROJ / "colorblocks_fpga.yaml"))
    ap.add_argument("--epochs", type=int, default=60)
    ap.add_argument("--batch", type=int, default=64)
    ap.add_argument("--device", default="cuda" if torch.cuda.is_available() else "cpu")
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--lr", type=float, default=0.005)
    ap.add_argument("--subset", type=int, default=None, help="只用前 N 张训练图（迷你训练/自检）")
    ap.add_argument("--split", default="train", choices=["train", "val"])
    ap.add_argument("--name", default="color_qat")
    ap.add_argument("--resume", default=None, help="last.pt 路径，断点续训（同 run）")
    ap.add_argument("--init", default=None, help="任意 ckpt，形状匹配过滤初始化（换 nc 时用）")
    ap.add_argument("--qat", action="store_true",
                    help="S3 QAT int8：qat.apply_qat 实例级注入（W int8 pc / A int16，引擎口径）")
    ap.add_argument("--save-every", type=int, default=10, help="每 N epoch 存 epoch_N.pt")
    ap.add_argument("--rect", action="store_true",
                    help="矩形帧数据集（640×480 直池，不 letterbox；colorblocks_dataset.ColorBlocksDataset）")
    args = ap.parse_args()

    run_dir = RUNS / args.name
    run_dir.mkdir(parents=True, exist_ok=True)
    log_fp = open(run_dir / "train_log.txt", "a", encoding="utf-8")

    # ---- 数据 ----
    import yaml
    with open(args.data, encoding="utf-8") as f:
        cfg = yaml.safe_load(f)
    root = Path(cfg["path"])
    assert int(cfg["nc"]) <= NC_MODEL, f"data yaml nc={cfg['nc']} 超模型头 {NC_MODEL}"
    if args.rect:
        from colorblocks_dataset import ColorBlocksDataset as DS
        from coco_fpga_dataset import collate_fn
    else:
        from coco_fpga_dataset import CocoFPGADataset as DS, collate_fn
    split_dir = cfg[args.split]
    ds = DS(root / split_dir, root / cfg["annotations"] / f"instances_{split_dir}.json",
            subset=args.subset)
    dl = DataLoader(ds, batch_size=args.batch, shuffle=True, num_workers=args.workers,
                    collate_fn=collate_fn, pin_memory=(args.device == "cuda"), drop_last=True,
                    persistent_workers=args.workers > 0)
    log_line(log_fp, f"[{time.strftime('%F %T')}] run={args.name} data={len(ds)} 图 "
                     f"batch={args.batch} iters/ep={len(dl)} epochs={args.epochs} device={args.device}")

    # ---- 模型（无 teacher/蒸馏）----
    model = build_student(args.device)
    if args.qat:
        import qat
        qat.apply_qat(model)          # init/resume 前注入：buffer 需先进 state_dict 位
        log_line(log_fp, "[qat] S3 QAT int8 注入完成（W int8 pc 对称 / A int16 对称，引擎口径）")
    log_line(log_fp, f"[model] 学生 nc={NC_MODEL}（数据侧 6 类）{sum(p.numel() for p in model.parameters())/1e6:.3f}M")

    opt = torch.optim.SGD(model.parameters(), lr=args.lr, momentum=0.9, weight_decay=5e-4)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=args.epochs)
    start_ep = 0
    if args.resume:
        ck = torch.load(args.resume, map_location=args.device, weights_only=False)
        model.load_state_dict(ck["model"])
        opt.load_state_dict(ck["opt"])
        sched.load_state_dict(ck["sched"])
        start_ep = ck["epoch"] + 1
        log_line(log_fp, f"[resume] {args.resume} → epoch {start_ep}")
    elif args.init:
        init_filtered(model, args.init, args.device, log_fp)

    # ---- 训练 loop（纯任务损失）----
    model.train()
    use_cuda = args.device.startswith("cuda")
    for ep in range(start_ep, args.epochs):
        t0, n_img = time.time(), 0
        agg = 0.0
        if use_cuda:
            torch.cuda.reset_peak_memory_stats()
        for it, batch in enumerate(dl):
            for k in ("img", "cls", "bboxes", "batch_idx"):
                batch[k] = batch[k].to(args.device, non_blocking=True)
            loss_task, _items = model.loss(batch)
            loss_task = loss_task.sum()
            opt.zero_grad()
            loss_task.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 10.0)
            opt.step()
            n_img += len(batch["img"])
            agg += float(loss_task.detach())
            if it % 50 == 49:
                log_line(log_fp, f"  ep{ep} it{it+1}/{len(dl)} task={agg/(it+1):.3f} "
                                 f"{n_img/(time.time()-t0):.0f} img/s")
        sched.step()
        dt = time.time() - t0
        mem = f" peak_mem={torch.cuda.max_memory_allocated()/2**30:.2f}GiB" if use_cuda else ""
        log_line(log_fp, f"[epoch {ep}] {dt:.0f}s {n_img/dt:.0f} img/s lr={sched.get_last_lr()[0]:.5f} "
                         f"task={agg/len(dl):.4f}{mem}")
        ck = {"model": model.state_dict(), "opt": opt.state_dict(), "sched": sched.state_dict(),
              "epoch": ep, "args": vars(args)}
        torch.save(ck, run_dir / "last.pt")
        if (ep + 1) % args.save_every == 0 or ep == args.epochs - 1:
            torch.save(ck, run_dir / f"epoch_{ep}.pt")

    log_line(log_fp, f"[done] {args.name} → {run_dir}")
    log_fp.close()


if __name__ == "__main__":
    main()
