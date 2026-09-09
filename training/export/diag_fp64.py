#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""diag_fp64.py — 诊断：torch fp32 累加噪声 vs golden int64 精确累加。
对指定层：用 golden 的 int16 输入（引擎精确网格）+ fp64 折叠权重做 fp64 conv →
ReLU → half-even 量化，与 golden int16 对比。若 ≤1 LSB → golden 语义忠实，
torch fp32 前向的 LSB 差即 fp32 累加噪声（随机输入上被放大）。
同时打印 torch fp32 tap 值 vs fp64 仿真的差，量化 torch 自身噪声。
"""
import sys
from pathlib import Path
import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(ROOT))
from rearch_export import load_model, QMAX_A, QMAX_W

LAYER = sys.argv[1] if len(sys.argv) > 1 else "model.2.m.0.cv2"
IN_NAME = sys.argv[2] if len(sys.argv) > 2 else "model.2.m.0.cv1"

import torch
model, ck = load_model(str(ROOT / "export" / "ckpt_snapshot.pt"))
mods = dict(model.named_modules())
m = mods[LAYER]
conv, bn = m.conv, m.bn
s = bn.weight / torch.sqrt(bn.running_var + bn.eps)
w64 = (conv.weight * s.view(-1, 1, 1, 1)).detach().double().numpy()
b64 = (bn.bias - bn.running_mean * s).detach().double().numpy()
ws = np.maximum(np.abs(w64).reshape(w64.shape[0], -1).max(1), 1e-12) / QMAX_W
w_int = np.clip(np.round(w64 / ws[:, None, None, None]), -QMAX_W, QMAX_W)

import json
scales = {k: v["scale"] for k, v in json.load(open(ROOT / "export" / "scales.json")).items()}
g_in = np.load(ROOT / "export" / "golden_int" / "tb96" / (IN_NAME + ".npy")).astype(np.float64)
g_out = np.load(ROOT / "export" / "golden_int" / "tb96" / (LAYER + ".npy")).astype(np.int64)
so = scales[LAYER]
sx = scales[IN_NAME]

# fp64 conv（输入 = golden 网格精确值）
x = g_in * sx
pad = conv.padding[0]
xp = np.pad(x, ((0, 0), (pad, pad), (pad, pad)))
O, C, kh, kw = w_int.shape
Ho, Wo = g_in.shape[1], g_in.shape[2]
y = np.zeros((O, Ho, Wo))
for o in range(O):
    acc = np.zeros((Ho, Wo))
    for ky in range(kh):
        for kx in range(kw):
            acc += np.einsum("c,chw->hw", (w_int[o, :, ky, kx] * ws[o]).astype(np.float64),
                             xp[:, ky:ky + Ho, kx:kx + Wo])
    y[o] = acc + b64[o]
y = np.maximum(y, 0)
yq = np.clip(np.round(y / so), -QMAX_A, QMAX_A)   # half-even（torch 口径）
d = yq - g_out
print(f"[fp64仿真 vs golden] {LAYER}: max|Δ|={np.abs(d).max():.3f} mean={np.abs(d).mean():.4f} "
      f">1LSB {100 * (np.abs(d) > 1).mean():.3f}%")

# torch fp32 tap（同 ckpt 同输入）vs fp64 仿真
taps = {}
h = m.register_forward_hook(lambda _m, _i, o: taps.__setitem__("y", o.detach()))
yy, xx = np.meshgrid(np.arange(96), np.arange(96), indexing="ij")
tb = np.stack([(xx + yy + c * 37) % 256 for c in range(3)]).astype(np.float32)
with torch.no_grad():
    model(torch.from_numpy(tb[None] / 255.0))
h.remove()
t32 = taps["y"][0].numpy().astype(np.float64)
d2 = t32 / so - yq
print(f"[torch fp32 vs fp64仿真] {LAYER}: max|Δ|={np.abs(d2).max():.3f} mean={np.abs(d2).mean():.4f} "
      f">1LSB {100 * (np.abs(d2) > 1).mean():.3f}%")
