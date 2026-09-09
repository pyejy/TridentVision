#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
distill.py — REARCH-v1 蒸馏挂钩（规格书 §5.3 S2，代码就位，本轮不跑全量）
==========================================================================
teacher = yolo26m.pt（官方 COCO 预训练，reg_max=1 同语义 → logit 天然对齐）
方案：L2 feature distill（P3/P4/P5 三尺度）+ logit distill（boxes L2 + scores KL, T=2）
teacher 与学生前向吃同一份 96² 图（pool_feed 前端）。
"""
from __future__ import annotations
import torch
import torch.nn as nn
import torch.nn.functional as F

FEAT_LAYERS = (16, 19, 22)  # 学生/教师同拓扑索引：P3/P4/P5 输出层
T_KL = 2.0                  # scores KL 温度


def load_teacher(pt_path: str, device="cpu"):
    """加载并冻结教师。返回 (model, load_msg)。"""
    from ultralytics import YOLO
    y = YOLO(pt_path)
    m = y.model.eval().to(device)
    for p in m.parameters():
        p.requires_grad_(False)
    return m, f"teacher={pt_path} params={sum(p.numel() for p in m.parameters())/1e6:.2f}M 已冻结"


class FeatureTap:
    """前向 hook 捕获指定层输出（不修改模型）。"""

    def __init__(self, model, layers=FEAT_LAYERS):
        self.feats = {}
        self._h = []
        mods = model.model if hasattr(model, "model") else model
        for i in layers:
            self._h.append(mods[i].register_forward_hook(self._mk(i)))

    def _mk(self, i):
        def hook(_m, _in, out):
            self.feats[i] = out[0] if isinstance(out, (list, tuple)) else out
        return hook

    def close(self):
        for h in self._h:
            h.remove()


def feature_l2(student_feats: dict, teacher_feats: dict, layers=FEAT_LAYERS) -> torch.Tensor:
    """L2 feature distill：P3/P4/P5 逐层 MSE（通道数不同 → 1×1 对齐在训练脚本外挂，
    冒烟阶段 teacher 通道 ≥ student，取通道切片对齐）。"""
    loss = 0.0
    for i in layers:
        s, t = student_feats[i], teacher_feats[i]
        c = min(s.shape[1], t.shape[1])
        loss = loss + F.mse_loss(s[:, :c], t[:, :c])
    return loss / len(layers)


def unwrap_head(out):
    """v26 前向输出归一为 dict(boxes,scores)。

    train 模式 → dict(one2many=..., one2one=...)；eval 模式 → (preds, dict(...))。
    取 one2one（推理路径，与 FPGA 一致）。
    """
    if isinstance(out, (list, tuple)):
        out = out[-1]
    if isinstance(out, dict) and "one2one" in out:
        out = out["one2one"]
    return out


def logit_distill(student_pred, teacher_pred, t=T_KL):
    """logit distill：boxes L2 + scores KL。输入经 unwrap_head 归一。"""
    student_pred, teacher_pred = unwrap_head(student_pred), unwrap_head(teacher_pred)
    sb, tb = student_pred["boxes"], teacher_pred["boxes"]
    ss, ts = student_pred["scores"], teacher_pred["scores"]
    n = min(sb.shape[-1], tb.shape[-1])  # 锚格数对齐（同输入分辨率 → 相等，防御性取 min）
    l_box = F.mse_loss(sb[..., :n], tb[..., :n])
    l_kl = F.kl_div(
        F.log_softmax(ss[..., :n] / t, dim=1),
        F.softmax(ts[..., :n] / t, dim=1),
        reduction="batchmean",
    ) * t * t
    return l_box + l_kl, {"l_box": float(l_box.detach()), "l_kl": float(l_kl.detach())}
