#!/usr/bin/env python
# m5_scale_experiment.py — M5a 任务 3：相机 480×480 → 96×96 降采样方案精度对比
#   (a) 5×5 box 均值（整数 (sum+12)//25 四舍五入，贴近 FPGA 实现）
#   (b) 5×5 抽样（块中心像素 [2,2]）
#   源图：bus.jpg 中心裁 480×480（YOLO 标准测试图，含多尺度目标）
#   推理：export_fixed.forward_int（定点整数管线，与板端 bit 对齐的 golden）
import os, sys, json
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import export_fixed as ef
import golden_np

def center_crop(img, size=480):
    w, h = img.size
    x0, y0 = (w - size) // 2, (h - size) // 2
    return img.crop((x0, y0, x0 + size, y0 + size))

def down_pool(arr):  # (480,480,3) uint8 -> (96,96,3) 5×5 均值（整数四舍五入）
    a = arr.reshape(96, 5, 96, 5, 3).astype(np.uint32)
    return ((a.sum(axis=(1, 3)) + 12) // 25).astype(np.uint8)

def down_sample(arr):  # 块中心 [2,2] 抽样
    return arr[2::5, 2::5, :].copy()

def run96(tag, img96):
    xq = img96.transpose(2, 0, 1).astype(np.int16)   # (3,96,96) CHW uint8 值域
    dets, _, _ = ef.forward_int(xq, 96, 96)
    print(f"[{tag}] dets={len(dets)}")
    for d in dets[:8]:
        print(f"   box=({d[0]:.1f},{d[1]:.1f},{d[2]:.1f},{d[3]:.1f}) score={d[4]:.4f} cls={int(d[5])}")
    return dets

def iou(a, b):
    x1, y1 = max(a[0], b[0]), max(a[1], b[1])
    x2, y2 = min(a[2], b[2]), min(a[3], b[3])
    inter = max(0, x2 - x1) * max(0, y2 - y1)
    if inter == 0: return 0.0
    aa = (a[2] - a[0]) * (a[3] - a[1]); bb = (b[2] - b[0]) * (b[3] - b[1])
    return inter / (aa + bb - inter)

def main():
    ef.build_wq()
    img = Image.open(os.path.join(golden_np.ASSETS, "bus.jpg")).convert("RGB")
    src = center_crop(img, 480)
    src.save(os.path.join(HERE, "m5_src480.png"))
    arr = np.asarray(src)

    d_pool = run96("pool5x5", down_pool(arr))
    d_samp = run96("samp5x5", down_sample(arr))

    # 位置对齐（同 cls 贪心 IoU 匹配）
    used = [False] * len(d_samp); matched = 0; dscore = []
    for a in d_pool:
        best, bi = 0, -1
        for j, b in enumerate(d_samp):
            if used[j] or int(a[5]) != int(b[5]): continue
            v = iou(a[:4], b[:4])
            if v > best: best, bi = v, j
        if best > 0.3 and bi >= 0:
            used[bi] = True; matched += 1
            dscore.append(abs(a[4] - d_samp[bi][4]))
    print(f"\n匹配(IoU>0.3): {matched}/{len(d_pool)} pool dets")
    if dscore:
        print(f"匹配对 score 差: mean={np.mean(dscore):.4f} max={np.max(dscore):.4f}")
    # 图像层面差异
    diff = down_pool(arr).astype(int) - down_sample(arr).astype(int)
    print(f"像素差: mean|d|={np.abs(diff).mean():.2f} p95={np.percentile(np.abs(diff),95):.0f}")

if __name__ == "__main__":
    main()
