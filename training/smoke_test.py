#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
smoke_test.py — REARCH-v1 端到端冒烟验证
==========================================
步骤：
  S0 应用两处补丁（patches.apply_all）
  S1 yolo26m_fpga.yaml → 模型实例化
  S2 96² 合成前向 → 逐层输出 (res,ch) 与规格书 §2.3 表核对
  S3 激活审计（SiLU 应=0，ReLU>0）
  S4 cv3 审计（DWConv 应=0）
  S5 teacher yolo26m.pt 加载 + 96² 前向
  S6 蒸馏 loss 合成计算（feature L2 + logit distill）
  S7 训练 loop 冒烟（合成 batch，前向+loss+backward+step ×3）
用法： python training/smoke_test.py [--device cpu|cuda]
"""
from __future__ import annotations
import argparse, copy, sys, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent          # training/
PROJ = ROOT.parent                               # TridentVision_auto_work/
sys.path.insert(0, str(ROOT))
import torch

RESULTS = []
DEVICE = torch.device("cpu")  # main 里按 --device 覆盖

def step(name):
    def deco(fn):
        def wrapped(*a, **k):
            t = time.time()
            try:
                msg = fn(*a, **k)
                RESULTS.append((name, "PASS", f"{msg} ({time.time()-t:.1f}s)"))
                print(f"  [{name}] PASS  {msg}")
                return True
            except Exception as e:
                RESULTS.append((name, "FAIL", f"{type(e).__name__}: {e}"))
                print(f"  [{name}] FAIL  {type(e).__name__}: {e}")
                return False
        return wrapped
    return deco

# 预期逐层输出（来源：规格书 §2.3 / specs 脚本定稿宽度 [32,64,128,288,384]）
EXPECT = {0:(48,32), 1:(24,64), 2:(24,128), 3:(12,128), 4:(12,288), 5:(6,288), 6:(6,288),
          7:(3,384), 8:(3,384), 9:(3,384), 10:(3,384), 11:(6,384), 12:(6,672), 13:(6,288),
          14:(12,288), 15:(12,576), 16:(12,128), 17:(6,128), 18:(6,416), 19:(6,288),
          20:(3,288), 21:(3,672), 22:(3,384)}
EXPECT_PARAMS = 11.836e6   # 脚本口径（conv 核，不含 BN/bias）
PARAM_TOL = 0.02           # BN+bias 容差 2%

@step("S0 补丁")
def s0():
    import patches
    return "; ".join(patches.apply_all(verbose=False))

@step("S1 模型实例化")
def s1():
    global model
    from ultralytics.nn.tasks import DetectionModel
    model = DetectionModel(str(PROJ / "yolo26m_fpga.yaml"), ch=3, nc=80, verbose=False).to(DEVICE)
    n = sum(p.numel() for p in model.parameters())
    model._nparam = n
    return f"DetectionModel 构建 OK, 参数 {n/1e6:.3f}M (含 BN/bias), device={DEVICE}"

@step("S2 逐层形状核对")
def s2():
    dev = next(model.parameters()).device
    x = torch.zeros(1, 3, 96, 96, device=dev)
    outs = {}
    hooks = []
    for i, m in enumerate(model.model):
        if i == 23: continue
        hooks.append(m.register_forward_hook(lambda _m,_i,o,i=i: outs.__setitem__(i, o[0] if isinstance(o,(list,tuple)) else o)))
    with torch.no_grad():
        y = model(x)
    for h in hooks: h.remove()
    bad = []
    for i, (er, ec) in EXPECT.items():
        o = outs.get(i)
        if o is None: bad.append(f"L{i} 无输出"); continue
        r, c = o.shape[-1], o.shape[1]
        if (r, c) != (er, ec): bad.append(f"L{i} 得({r},{c}) 期({er},{ec})")
    # Detect 输出（train→dict(one2many/one2one);eval→(preds,dict)）
    import distill
    d = distill.unwrap_head(y)
    if isinstance(d, dict) and "boxes" in d:
        nb = d["boxes"].shape[-1]; ns = d["scores"].shape[-1]
        if not (nb == ns == 189): bad.append(f"Detect 锚格 {nb}/{ns} 期 189")
    else:
        bad.append(f"Detect 输出解包失败: {type(y).__name__}")
    d = abs(model._nparam - EXPECT_PARAMS) / EXPECT_PARAMS
    if d > PARAM_TOL: bad.append(f"参数 {model._nparam/1e6:.3f}M vs 脚本 11.836M 偏差 {d:.1%} > 2%")
    if bad: raise AssertionError("; ".join(bad))
    return f"22 层形状全对 + Detect 锚格 189 + 参数偏差 {d:.2%} ≤2%"

@step("S3 激活审计")
def s3():
    import torch.nn as nn
    silu = sum(1 for m in model.modules() if isinstance(m, nn.SiLU))
    relu = sum(1 for m in model.modules() if isinstance(m, nn.ReLU))
    if silu: raise AssertionError(f"SiLU 残留 {silu} 处")
    return f"SiLU=0, ReLU={relu}"

@step("S4 cv3 审计")
def s4():
    from ultralytics.nn.modules.conv import DWConv
    dw = sum(1 for m in model.modules() if isinstance(m, DWConv))
    if dw: raise AssertionError(f"DWConv 残留 {dw} 处")
    det = model.model[23]
    return f"DWConv=0; Detect 类型 {type(det).__name__}"

@step("S5 teacher 加载前向")
def s5():
    global teacher
    import distill
    pt = PROJ / "yolov26" / "yolo26m.pt"
    teacher, msg = distill.load_teacher(str(pt), device=next(model.parameters()).device)
    x = torch.zeros(1, 3, 96, 96, device=next(model.parameters()).device)
    with torch.no_grad():
        y = teacher(x)
    kind = type(y).__name__
    if isinstance(y, dict): kind += f"(keys={list(y.keys())})"
    return f"{msg}; 96² 前向 OK → {kind}"

@step("S6 蒸馏 loss 合成")
def s6():
    import distill
    dev = next(model.parameters()).device
    x = torch.rand(1, 3, 96, 96, device=dev)
    ts, tt = distill.FeatureTap(model), distill.FeatureTap(teacher)
    with torch.no_grad():
        ps, pt_ = model(x), teacher(x)
    fl = distill.feature_l2(ts.feats, tt.feats)
    ll, parts = distill.logit_distill(ps, pt_)
    ts.close(); tt.close()
    return f"feature_l2={float(fl):.4f} logit={float(ll):.4f} (box {parts['l_box']:.4f} kl {parts['l_kl']:.4f})"

@step("S7 训练 loop ×3")
def s7():
    dev = next(model.parameters()).device
    from ultralytics.cfg import DEFAULT_CFG
    if not hasattr(model, "args"):
        model.args = DEFAULT_CFG  # trainer 正常会挂；裸建模型补默认超参(box/cls/dfl 增益)
    model.train()
    opt = torch.optim.SGD(model.parameters(), lr=1e-3, momentum=0.9)
    x = torch.rand(2, 3, 96, 96, device=dev)
    batch = {
        "img": x,
        "batch_idx": torch.tensor([0, 1], device=dev, dtype=torch.float32),
        "cls": torch.tensor([[3.0], [7.0]], device=dev),
        "bboxes": torch.tensor([[0.5, 0.5, 0.3, 0.3], [0.2, 0.6, 0.25, 0.2]], device=dev),
    }
    losses = []
    for _ in range(3):
        opt.zero_grad()
        loss, items = model.loss(batch)
        loss.sum().backward()  # v8/v26 loss 返回分项向量(box/cls/dfl)
        opt.step()
        losses.append(float(loss.sum()))
    return f"3 iter OK, loss {losses[0]:.3f}→{losses[-1]:.3f}"

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--device", default="cuda" if torch.cuda.is_available() else "cpu")
    args = ap.parse_args()
    DEVICE = torch.device(args.device)
    print(f"[smoke] torch {torch.__version__} device={DEVICE} cuda_avail={torch.cuda.is_available()}")
    ok = True
    for s in (s0, s1, s2, s3, s4, s5, s6, s7):
        ok = s() and ok
        if not ok and s in (s1, s2):  # 模型挂了则后续无意义
            break
    print("\n===== 冒烟汇总 =====")
    for n, st, msg in RESULTS:
        print(f"  {st:4s}  {n}: {msg}")
    sys.exit(0 if ok else 1)
