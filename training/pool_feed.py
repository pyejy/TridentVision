#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
pool_feed.py — pool_feed 96² 前端（规格书 §5.2）
=================================================
训练-部署一致：数据管线内 640² → 96² 均值降采样，标签坐标同比例缩放。
教师与学生前向吃**同一份** 96² 图。

口径说明：现网 PL pool_feed 为 5×5 均值 + 抽取（640×480→96×96，等效 ~6.67×）；
训练端用 adaptive_avg_pool2d(96) 近似（同为均值降采样语义）。
bit 级差异 → golden 比对门 G4 核对（规格书 §6），不在本模块承诺。
"""
from __future__ import annotations
import torch
import torch.nn.functional as F

ENGINE_RES = 96       # 引擎输入边长
SRC_RES = 640         # 源图边长（训练输入口径）
SCALE = ENGINE_RES / SRC_RES  # 0.15


def pool_feed_sim(img: torch.Tensor) -> torch.Tensor:
    """640²×3 (B,C,H,W) float [0,1] → 96²×3，模拟 pool_feed 均值降采样。"""
    assert img.shape[-1] == img.shape[-2], f"期望方图，得到 {tuple(img.shape)}"
    return F.adaptive_avg_pool2d(img, ENGINE_RES)


def scale_boxes(boxes: torch.Tensor, fmt: str = "xywhn") -> torch.Tensor:
    """标签坐标换算：640² 坐标 → 96² 坐标。
    fmt: 'xywhn'（归一化，值域不变——归一化坐标与分辨率无关，直接直通）
         'xyxy'/'xywh'（像素坐标，×SCALE）
    """
    if fmt == "xywhn":
        return boxes  # 归一化坐标天然分辨率无关
    return boxes * SCALE


class PoolFeedTransform:
    """可组合到 ultralytics 数据管线的 transform（v1 冒烟用；全量训练时替换为
    Dataset 预处理或自定义 dataloader，见 README）。"""

    def __call__(self, labels: dict) -> dict:
        img = labels["img"]  # uint8 (H,W,3) 或 float tensor
        if not torch.is_tensor(img):
            img = torch.from_numpy(img)
        img = img.permute(2, 0, 1).float()[None] / 255.0
        labels["img"] = pool_feed_sim(img)[0]
        if "instances" in labels and labels["instances"] is not None:
            inst = labels["instances"]
            if hasattr(inst, "bboxes") and len(inst.bboxes):
                inst.bboxes = scale_boxes(torch.as_tensor(inst.bboxes), fmt="xywhn")
        return labels
