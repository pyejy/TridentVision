#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
train_fpga.py — REARCH-v1 S1 训练入口
======================================
链路：patches.apply_all → DetectionModel(yolo26m_fpga.yaml)
     → CocoFPGADataset（letterbox640 → pool_feed 96²）
     → loss = task + λf·feature_l2 + λl·logit_distill（teacher yolo26m.pt，冻结）
     → SGD + cosine lr；断点续训；日志落盘 training/runs/<name>/

示例：
  # 迷你训练（自检）
  python training/train_fpga.py --subset 50 --epochs 2 --batch 8 --name mini
  # S1 全量（拍板后启动）
  python training/train_fpga.py --data coco_fpga.yaml --epochs 100 --batch 64 \
      --device cuda --name s1 --lambda-feat 1.0 --lambda-logit 0.5
  # 断点续训
  python training/train_fpga.py --data coco_fpga.yaml --epochs 100 --batch 64 \
      --device cuda --name s1 --resume training/runs/s1/last.pt
"""
from __future__ import annotations
import argparse
import json
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent          # training/
PROJ = ROOT.parent                               # TridentVision_auto_work/
sys.path.insert(0, str(ROOT))

import torch
from torch.utils.data import DataLoader

RUNS = ROOT / "runs"


def log_line(fp, msg):
    print(msg, flush=True)
    fp.write(msg + "\n")
    fp.flush()


def build_student(device: str):
    import patches
    patches.apply_all(verbose=True)
    from ultralytics.nn.tasks import DetectionModel
    model = DetectionModel(str(PROJ / "yolo26m_fpga.yaml"), ch=3, nc=80, verbose=False).to(device)
    from ultralytics.cfg import DEFAULT_CFG
    model.args = DEFAULT_CFG
    return model


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default=str(PROJ / "coco_fpga.yaml"))
    ap.add_argument("--epochs", type=int, default=100)
    ap.add_argument("--batch", type=int, default=64)
    ap.add_argument("--device", default="cuda" if torch.cuda.is_available() else "cpu")
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--lr", type=float, default=0.01)
    ap.add_argument("--teacher", default=str(PROJ / "yolov26" / "yolo26m.pt"))
    ap.add_argument("--lambda-feat", type=float, default=1.0)
    ap.add_argument("--lambda-logit", type=float, default=0.5)
    ap.add_argument("--subset", type=int, default=None, help="只用前 N 张训练图（迷你训练/自检）")
    ap.add_argument("--split", default="train", choices=["train", "val"],
                    help="数据集 split（迷你训练用 val 不碰 train 索引）")
    ap.add_argument("--name", default="s1")
    ap.add_argument("--resume", default=None, help="last.pt 路径，续训")
    ap.add_argument("--qat", action="store_true",
                    help="S3 QAT int8：qat.apply_qat 实例级注入（W int8 pc / A int16，引擎口径）")
    ap.add_argument("--save-every", type=int, default=5, help="每 N epoch 存 epoch_N.pt")
    args = ap.parse_args()

    run_dir = RUNS / args.name
    run_dir.mkdir(parents=True, exist_ok=True)
    log_fp = open(run_dir / "train_log.txt", "a", encoding="utf-8")

    # ---- 数据 ----
    import yaml
    with open(args.data, encoding="utf-8") as f:
        cfg = yaml.safe_load(f)
    root = Path(cfg["path"])
    from coco_fpga_dataset import CocoFPGADataset, collate_fn
    split_dir = cfg[args.split]
    ds = CocoFPGADataset(root / split_dir, root / cfg["annotations"] / f"instances_{split_dir}.json",
                         subset=args.subset)
    dl = DataLoader(ds, batch_size=args.batch, shuffle=True, num_workers=args.workers,
                    collate_fn=collate_fn, pin_memory=(args.device == "cuda"), drop_last=True,
                    persistent_workers=args.workers > 0)
    log_line(log_fp, f"[{time.strftime('%F %T')}] run={args.name} data={len(ds)} 图 "
                     f"batch={args.batch} iters/ep={len(dl)} epochs={args.epochs} device={args.device}")

    # ---- 模型 + teacher ----
    model = build_student(args.device)
    if args.qat:
        import qat
        qat.apply_qat(model)          # resume 前注入：buffer 需先进 state_dict 位
        log_line(log_fp, "[qat] S3 QAT int8 注入完成（W int8 pc 对称 / A int16 对称，引擎口径）")
    import distill
    teacher, tmsg = distill.load_teacher(args.teacher, device=args.device)
    log_line(log_fp, f"[model] 学生 {sum(p.numel() for p in model.parameters())/1e6:.3f}M；{tmsg}")

    taps_s = distill.FeatureTap(model)          # 学生前向（loss 内部触发）
    taps_t = distill.FeatureTap(teacher)
    head_out = {}
    det = model.model[23]
    h = det.register_forward_hook(lambda _m, _i, o: head_out.__setitem__("pred", o))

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

    # ---- 训练 loop ----
    model.train()
    use_cuda = args.device.startswith("cuda")
    for ep in range(start_ep, args.epochs):
        t0, n_img = time.time(), 0
        agg = {"task": 0.0, "feat": 0.0, "logit": 0.0}
        if use_cuda:
            torch.cuda.reset_peak_memory_stats()
        for it, batch in enumerate(dl):
            for k in ("img", "cls", "bboxes", "batch_idx"):
                batch[k] = batch[k].to(args.device, non_blocking=True)
            head_out.clear(); taps_s.feats.clear(); taps_t.feats.clear()
            loss_task, _items = model.loss(batch)           # 内部前向 → hook 捕获 pred/feats
            loss_task = loss_task.sum()
            with torch.no_grad():
                t_pred = teacher(batch["img"])
            loss_feat = distill.feature_l2(taps_s.feats, taps_t.feats)
            loss_logit, _parts = distill.logit_distill(head_out["pred"], t_pred)
            loss = loss_task + args.lambda_feat * loss_feat + args.lambda_logit * loss_logit
            opt.zero_grad()
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 10.0)
            opt.step()
            n_img += len(batch["img"])
            agg["task"] += float(loss_task.detach()); agg["feat"] += float(loss_feat.detach()); agg["logit"] += float(loss_logit.detach())
            if it % 50 == 49:
                log_line(log_fp, f"  ep{ep} it{it+1}/{len(dl)} task={agg['task']/(it+1):.3f} "
                                 f"feat={agg['feat']/(it+1):.3f} logit={agg['logit']/(it+1):.3f} "
                                 f"{n_img/(time.time()-t0):.0f} img/s")
        sched.step()
        dt = time.time() - t0
        mem = f" peak_mem={torch.cuda.max_memory_allocated()/2**30:.2f}GiB" if use_cuda else ""
        log_line(log_fp, f"[epoch {ep}] {dt:.0f}s {n_img/dt:.0f} img/s lr={sched.get_last_lr()[0]:.5f} "
                         f"task={agg['task']/len(dl):.4f} feat={agg['feat']/len(dl):.4f} "
                         f"logit={agg['logit']/len(dl):.4f} total="
                         f"{(agg['task']+args.lambda_feat*agg['feat']+args.lambda_logit*agg['logit'])/len(dl):.4f}{mem}")
        ck = {"model": model.state_dict(), "opt": opt.state_dict(), "sched": sched.state_dict(),
              "epoch": ep, "args": vars(args)}
        torch.save(ck, run_dir / "last.pt")
        if (ep + 1) % args.save_every == 0 or ep == args.epochs - 1:
            torch.save(ck, run_dir / f"epoch_{ep}.pt")

    h.remove(); taps_s.close(); taps_t.close()
    log_line(log_fp, f"[done] {args.name} → {run_dir}")
    log_fp.close()


if __name__ == "__main__":
    main()
