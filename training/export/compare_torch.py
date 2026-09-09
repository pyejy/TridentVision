#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
compare_torch.py — torch QAT(fp32) 前向 vs numpy 整数黄金 逐点 LSB 比对
=======================================================================
口径（REARCH 比对标准，对齐 FIXED_VALIDATION.md 的三方语义）：
  - **C vs numpy = bit-exact 门**（同整数代码路径，见 rearch_fixed.c --selftest）。
  - **torch QAT(fp32) vs numpy/C = 统计容差**（本脚本）：fp32 累加序差 + round-half-even
    vs RHU + BN 折叠 fp32/fp64 差 → 预期 mean<0.3 LSB、max 1~3 LSB。
  - **add 点语义差（非 bug，报告注明）**：
      · Bottleneck add：QAT 为 fp32(a+b) 后 fq；引擎/golden 为 scale-ratio requant-add，
        每操作数先舍到输出网格 → 额外 ≤~1 LSB。
      · **SPPF add（model.9.add）**：QAT 未注入 `_fq_thr`（SPPF 非 Bottleneck），torch 侧
        输出 = 未量化 fp32 x+y；golden 按 thr_x+thr_y 的较粗网格 requant → 本点 max|Δ|
        偏大属预期，单独标注，不进结论统计。

用法：python training/export/compare_torch.py [--ckpt ...] [--out training/export]
产出：compare_torch.json（逐点 max/mean/p99.9 LSB 与汇总）
"""
from __future__ import annotations
import argparse
import json
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
PROJ = ROOT.parent
sys.path.insert(0, str(ROOT))

from rearch_export import expected_conv_names, load_model, C3_LAYERS   # 复用加载/清单

SEMANTIC_NOTE = {
    "model.9.add": "SPPF 残差 add：QAT 未量化此点（无 _fq_thr），golden 按 thr_x+thr_y 粗网格 requant——语义差非 bug",
}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", default=str(ROOT / "runs" / "s3_qat" / "last.pt"))
    ap.add_argument("--out", default=str(HERE))
    ap.add_argument("--tag", default="tb96")
    args = ap.parse_args()
    out = Path(args.out)

    import torch
    from ultralytics.nn.modules.conv import Conv
    from ultralytics.nn.modules.block import Bottleneck, SPPF

    model, ck = load_model(args.ckpt)
    mods = dict(model.named_modules())

    # ---- hook 点：72 卷积 + 9 Bottleneck add + SPPF add
    taps = {}
    hooks = []

    def mk(name):
        def _h(_m, _i, o):
            taps[name] = o.detach()
        return _h

    for nm in expected_conv_names():
        hooks.append(mods[nm].register_forward_hook(mk(nm)))
    for li in C3_LAYERS:
        hooks.append(mods[f"model.{li}.m.0"].register_forward_hook(mk(f"model.{li}.m.0.add")))
    hooks.append(mods["model.9"].register_forward_hook(mk("model.9.add")))

    # ---- tb96 输入（与导出同 pattern）
    H = W = 96
    yy, xx = np.meshgrid(np.arange(H), np.arange(W), indexing="ij")
    tb = np.stack([(xx + yy + c * 37) % 256 for c in range(3)]).astype(np.float32)
    with torch.no_grad():
        model(torch.from_numpy(tb[None] / 255.0))
    for h in hooks:
        h.remove()
    print(f"[compare] ckpt epoch={ck.get('epoch')}；捕获 {len(taps)} 点")

    # ---- 逐点比对
    gdir = out / "golden_int" / args.tag
    meta = json.load(open(gdir / "meta.json"))
    scales = {k: v["scale"] for k, v in json.load(open(out / "scales.json")).items()}
    rows = []
    for name in meta:
        s = scales[name]
        g = np.load(gdir / (name + ".npy")).astype(np.float64)
        if name == "input":
            t = tb  # uint8 像素，尺度 1/255 → t/s = tb 精确
            d = t - g
        else:
            if name not in taps:
                rows.append({"point": name, "error": "torch 未捕获"})
                continue
            t = taps[name][0].numpy().astype(np.float64)
            if t.shape != g.shape:
                rows.append({"point": name, "error": f"shape {t.shape} vs {g.shape}"})
                continue
            d = t / s - g          # LSB 误差（torch 值换算到整数网格 − golden 整数）
        ad = np.abs(d)
        rows.append({"point": name, "max": float(ad.max()), "mean": float(ad.mean()),
                     "p999": float(np.percentile(ad, 99.9)),
                     "frac_gt1": float((ad > 1).mean()), "frac_gt2": float((ad > 2).mean()),
                     "semantic": SEMANTIC_NOTE.get(name, "")})
    # ---- 汇总（SPPF add 单列，不进结论）
    main_rows = [r for r in rows if "error" not in r and r["point"] != "model.9.add"]
    summ = {
        "n_points": len(rows), "n_main": len(main_rows),
        "max_overall": max(r["max"] for r in main_rows),
        "mean_avg": float(np.mean([r["mean"] for r in main_rows])),
        "points_max_gt1": sum(1 for r in main_rows if r["max"] > 1),
        "points_max_gt2": sum(1 for r in main_rows if r["max"] > 2),
        "frac_gt2_overall": float(np.mean([r["frac_gt2"] for r in main_rows])),
        "sppf_add": next((r for r in rows if r["point"] == "model.9.add"), None),
    }
    json.dump({"ckpt": args.ckpt, "epoch": ck.get("epoch"), "rows": rows, "summary": summ},
              open(out / "compare_torch.json", "w"), indent=1)
    rows_s = sorted([r for r in rows if "error" not in r], key=lambda r: -r["max"])
    print(f"[compare] 主体 {summ['n_main']} 点：max|Δ| 最大 {summ['max_overall']:.3f} LSB；"
          f"mean 均值 {summ['mean_avg']:.4f}；max>1 的点 {summ['points_max_gt1']} 个，"
          f"max>2 的 {summ['points_max_gt2']} 个")
    if summ["sppf_add"]:
        r = summ["sppf_add"]
        print(f"[compare] model.9.add（语义差点）: max {r['max']:.2f} mean {r['mean']:.3f} LSB")
    print("[compare] ---- max|Δ| top 15 ----")
    for r in rows_s[:15]:
        tag = " [语义差]" if r["semantic"] else ""
        print(f"  {r['point']:34s} max {r['max']:7.3f}  mean {r['mean']:6.3f}  "
              f">1LSB {100 * r['frac_gt1']:5.2f}%{tag}")
    bad = [r for r in rows if "error" in r]
    if bad:
        print(f"[compare] 异常点 {len(bad)}: {[r['point'] for r in bad]}")
    print(f"[compare] 写出 {out / 'compare_torch.json'}")

if __name__ == "__main__":
    main()
