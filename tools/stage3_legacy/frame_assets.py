# -*- coding: utf-8 -*-
"""frame_assets.py — 实况帧资产生成：bin → npy（C 模型输入）+ hex（仿真 mem 输入）
用法：python frame_assets.py <fid> [<fid>...]   （fid=3 处理 live_input3.bin）
产物：yolo26_c/live_input<fid>.npy、accel/sim/net/mem_input_live<fid>.hex
映射已与 live_input2 全量核对：npy=lane 低字节 CHW int16；hex=每像素 32B 整反转 64 hex。
"""
import os, sys
import numpy as np

ROOT = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work"

def make(fid):
    binp = os.path.join(ROOT, "stage3_hdmi", "dumps", "live_input%d.bin" % fid)
    b = open(binp, "rb").read()
    assert len(b) == 294912, len(b)
    u = np.frombuffer(b, dtype="<u2").reshape(9216, 16)
    img = np.stack([u[:, 0] & 0xFF, u[:, 1] & 0xFF, u[:, 2] & 0xFF], 0).reshape(3, 96, 96).astype(np.int16)
    npy = os.path.join(ROOT, "yolo26_c", "live_input%d.npy" % fid)
    np.save(npy, img)
    hx = os.path.join(ROOT, "accel", "sim", "net", "mem_input_live%d.hex" % fid)
    with open(hx, "w", newline="\n") as f:
        for i in range(9216):
            f.write(b[i * 32:(i + 1) * 32][::-1].hex() + "\n")
    print("fid=%d npy=%s hex=%s mean=%.1f max=%d" % (fid, npy, hx, img.mean(), img.max()))

if __name__ == "__main__":
    for a in sys.argv[1:]:
        make(int(a))
