# -*- coding: utf-8 -*-
"""cam_common.py — REARCH-v1 相机实图验收公共库
管线：帧(BGR) → RGB letterbox 640²(灰114,INTER_LINEAR,居中) → adaptive_avg_pool2d(96)
      → int16 车道值(=round(f01*255), input scale=1/255) → 9216×256b 打包
      → JTAG dow 0x80000000 → fw 跑帧 → dump 6 个头张量 → PC 定点解码(镜像 rearch_fixed.c)
解码权威：training/export/rearch_fixed.c detect_fwd（box float=s16*s_box；
          cls z=sigmoid_LUT(shr(s16*multL,shiftL)) Q0.16；topk 稳定序:值降序/索引升序）
"""
import json
import os
import struct
import subprocess
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, ".."))
NET = os.path.join(ROOT, "training", "export", "sim_net")
BIN = os.path.join(ROOT, "training", "export", "rearch_int8.bin")
FIXED_EXE = os.path.join(ROOT, "training", "export", "rearch_fixed.exe")
TOOLS = os.path.join(ROOT, "stage3", "tools")
ACT_BASE = 0x100000          # 激活区起始 256b 字地址
DDR_ACT = 0x82000000         # 激活区 DDR 字节基址
DDR_IN = 0x80000000          # 输入区 DDR 字节基址

# sigmoid LUT（Q4.12→Q0.16，逐字摘自 yolo26_c/lut_tables.h，与 RTL/C 同源）
SIG_Y = np.array([
    22, 36, 60, 98, 162, 267, 439, 720,
    1179, 1921, 3108, 4971, 7812, 11955, 17625, 24743,
    32768, 40793, 47911, 53581, 57724, 60565, 62428, 63615,
    64357, 64816, 65097, 65269, 65374, 65438, 65476, 65500], dtype=np.int64)
SIG_DY = np.array([
    14, 24, 38, 64, 105, 172, 281, 459,
    742, 1187, 1863, 2841, 4143, 5670, 7118, 8025,
    8025, 7118, 5670, 4143, 2841, 1863, 1187, 742,
    459, 281, 172, 105, 64, 38, 24, 14], dtype=np.int64)

HEADS = ["model.23.one2one_cv2.%d.2", "model.23.one2one_cv3.%d.2"]
STRIDE = [8, 16, 32]


# ---------------------------------------------------------------- 预处理
def preprocess_bgr(bgr):
    """BGR uint8 任意尺寸 → (canvas_rgb uint8 640², s, padw, padh, x96 int16 (3,96,96))。
    镜像 training/coco_fpga_dataset.py:letterbox + pool_feed.pool_feed_sim。"""
    import cv2
    import torch
    import torch.nn.functional as F
    rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)
    h, w = rgb.shape[:2]
    s = 640 / max(h, w)
    nw, nh = round(w * s), round(h * s)
    img = cv2.resize(rgb, (nw, nh), interpolation=cv2.INTER_LINEAR)
    canvas = np.full((640, 640, 3), 114, dtype=np.uint8)
    padw, padh = (640 - nw) // 2, (640 - nh) // 2
    canvas[padh:padh + nh, padw:padw + nw] = img
    t = torch.from_numpy(canvas).permute(2, 0, 1).float()[None] / 255.0
    p = F.adaptive_avg_pool2d(t, 96)[0].numpy()           # (3,96,96) float [0,1]
    x96 = np.round(p * 255.0).astype(np.int64)            # 车道值 = f01/scale, scale=1/255
    x96 = np.clip(x96, 0, 32767).astype(np.int16)
    return canvas, s, padw, padh, x96


def pack_input_bin(x96, path):
    """(3,96,96) int16 CHW → 9216×32B bin：word = R | G<<16 | B<<32（镜像 rearch_gen_net.py）。"""
    assert x96.shape == (3, 96, 96)
    raw = x96.astype(np.int64).reshape(3, 9216)
    buf = bytearray()
    for yx in range(9216):
        word = 0
        for c in range(3):
            word |= (int(raw[c, yx]) & 0xFFFF) << (c * 16)
        buf += bytes.fromhex("%064x" % word)[::-1]        # 小端字节序（镜像 hex256_to_bin）
    with open(path, "wb") as f:
        f.write(buf)
    return len(buf)


# ---------------------------------------------------------------- 点表 / sig 表
def load_points():
    pts = []
    names = [l.strip() for l in open(os.path.join(NET, "points_names.txt")) if l.strip()]
    for line in open(os.path.join(NET, "points.hex")):
        line = line.strip()
        if not line:
            continue
        v = int(line, 16)
        pts.append(dict(base=(v >> 464) & 0xFFFFFFFF, flags=(v >> 456) & 0xFF,
                        H=(v >> 432) & 0xFFFF, W=(v >> 416) & 0xFFFF,
                        C=(v >> 400) & 0xFFFF, name=names[len(pts)]))
    return pts


def head_regions():
    """6 个头张量 → [(name, ddr_byte_addr, n_words256)]，区域连续。"""
    pts = {p["name"]: p for p in load_points()}
    regs = []
    for i in range(3):
        for pat in HEADS:
            nm = pat % i
            p = pts[nm]
            n_words = ((p["C"] + 15) // 16) * p["H"] * p["W"]
            addr = DDR_ACT + (p["base"] - ACT_BASE) * 32
            regs.append((nm, addr, n_words, p))
    return regs


def load_sigs():
    """export_report.json 的 sig 段（与 rearch_int8.bin 同一次导出写入，权威等价）。"""
    rep = json.load(open(os.path.join(ROOT, "training", "export", "export_report.json"),
                         encoding="utf-8"))
    out = {}
    for g in rep["sig"]:
        out[int(g["head"])] = dict(multL=g["multL"], shiftL=g["shiftL"],
                                   s_box=g["s_box"], s_cls=g["s_cls"])
    assert rep["rounding"] == "round-half-up"
    return out


# ---------------------------------------------------------------- 定点解码（镜像 detect_fwd）
def _shr(a, sh):
    """RHU 右移（g_rhu=1），a int64 标量/数组。"""
    a = np.asarray(a, dtype=np.int64)
    if sh <= 0:
        return a << (-sh)
    return (a + (np.int64(1) << (sh - 1))) >> sh


def _sigmoid_z(x412):
    off = np.clip(x412.astype(np.int64) + 32768, 0, 65535)
    idx = off >> 11
    frac = off & 2047
    return SIG_Y[idx] + ((frac * SIG_DY[idx]) >> 11)


def tensor_from_dump(buf, p):
    """从单张量 dump 字节缓冲抽 (C,H,W) int16（文件起点=张量 base 字；车道小端）。"""
    out = np.empty((p["C"], p["H"], p["W"]), dtype=np.int16)
    raw = np.frombuffer(buf, dtype=np.uint8)
    for c in range(p["C"]):
        lane = (c & 15) * 2
        gbase = ((c >> 4) * p["H"] * p["W"]) * 32 + lane
        idx = gbase + np.arange(p["H"] * p["W"], dtype=np.int64) * 32
        u16 = raw[idx].astype(np.uint16) | (raw[idx + 1].astype(np.uint16) << 8)
        out[c] = u16.view(np.int16).reshape(p["H"], p["W"])
    return out


def decode_heads(tensors):
    """tensors: {name: (C,H,W) int16}（6 个头张量）→ dets 列表（模型 96² 空间）。
    返回 [(score, cls, x1, y1, x2, y2), ...] 长度≤300，按稳定 top-k 序。"""
    sigs = load_sigs()
    hs = [12, 6, 3]
    M = sum(h * h for h in hs)
    boxes = np.empty((M, 4), dtype=np.float64)
    zall = np.empty((80, M), dtype=np.int64)
    anch = np.empty((M, 2), dtype=np.float64)
    strd = np.empty(M, dtype=np.float64)
    off = 0
    for i in range(3):
        h = hs[i]
        n = h * h
        bt = tensors[HEADS[0] % i].astype(np.int64)     # (4,h,w)
        ct = tensors[HEADS[1] % i].astype(np.int64)     # (80,h,w)
        boxes[off:off + n] = (bt.reshape(4, n).T) * sigs[i]["s_box"]
        X = _shr(ct.reshape(80, n) * sigs[i]["multL"], sigs[i]["shiftL"])
        zall[:, off:off + n] = _sigmoid_z(X)
        yy, xx = np.mgrid[0:h, 0:h]
        anch[off:off + n, 0] = (xx.reshape(-1) + 0.5)
        anch[off:off + n, 1] = (yy.reshape(-1) + 0.5)
        strd[off:off + n] = STRIDE[i]
        off += n
    # top-k（镜像 C：per-anchor max → top-300 anchor → 展平 → top-300；稳定序 值降/索引升）
    am = zall.max(axis=0)                                # (M,)
    am_ord = np.argsort(-am, kind="stable")
    k = min(M, 300)
    flat = zall[:, am_ord[:k]].T.reshape(-1)             # (k*80,) 序 i*80+c
    fo = np.argsort(-flat, kind="stable")
    k2 = min(k * 80, 300)
    dets = []
    for j in fo[:k2]:
        ai, ci = divmod(int(j), 80)
        a = int(am_ord[ai])
        l, t, r, b = boxes[a]
        dets.append((float(flat[j]) / 65536.0, ci,
                     float((anch[a, 0] - l) * strd[a]), float((anch[a, 1] - t) * strd[a]),
                     float((anch[a, 0] + r) * strd[a]), float((anch[a, 1] + b) * strd[a])))
    return dets


# ---------------------------------------------------------------- 板端交互
def make_feed_dump_tcl(input_bin, dump_dir, fps_probe=True):
    """生成 feed+dump tcl（纯 ASCII）。返回 tcl 路径。
    流程：connect → stop → dow 输入 → con → 等 600ms(≥2 帧) → stop
          → dump 输入头 16 字(回验) + 6 个头张量区域 → con。"""
    regs = head_regions()
    lines = [
        "# cam_feed_dump.tcl - auto-generated (ASCII only)",
        "connect",
        "targets -set -filter {name =~ \"*MicroBlaze #*\"}",
        "proc rd {a} {",
        "    set s [mrd -force $a]",
        "    if {[regexp {([0-9A-Fa-f]{8})\\s*$} $s -> h]} { scan $h %x v; return $v}",
        "    return -1",
        "}",
    ]
    if fps_probe:
        lines += [
            "set fa [rd 0x83F00004]",
            "after 2000",
            "set fb [rd 0x83F00004]",
            "puts [format \"CAMFPS: frm %d -> %d (2s window)\" $fa $fb]",
        ]
    lines += [
        "catch {stop}",
        "after 300",
        "puts \"CAMFEED: dow input ...\"",
        "dow -data {%s} 0x80000000" % input_bin.replace("\\", "/"),
        "puts \"CAMFEED: dow done, resume\"",
        "con",
        "after 600",
        "catch {stop}",
        "after 200",
        "puts \"CAMFEED: dump input head (verify)\"",
        "mrd -bin -file {%s} 0x80000000 128" % os.path.join(dump_dir, "in_head.bin").replace("\\", "/"),
    ]
    for nm, addr, nw, _p in regs:
        lines.append("mrd -bin -file {%s} 0x%08X %d" % (
            os.path.join(dump_dir, nm + ".bin").replace("\\", "/"), addr, nw * 8))
    lines += [
        "set fm [rd 0x83F00004]",
        "puts [format \"CAMFEED: dump done, frm=%d\" $fm]",
        "con",
    ]
    path = os.path.join(TOOLS, "_cam_feed_dump.tcl")
    with open(path, "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    return path, regs


def run_xsct(tcl_path, out_txt, timeout=280):
    """cwd 必须 stage3/tools（铁律）。"""
    r = subprocess.run([sys.executable, "run_xsct.py", os.path.basename(tcl_path), out_txt],
                       cwd=TOOLS, capture_output=True, text=True, timeout=timeout)
    log = ""
    op = os.path.join(TOOLS, out_txt)
    if os.path.exists(op):
        log = open(op, encoding="utf-8", errors="replace").read()
    return r.returncode, (r.stdout or "") + "\n" + (r.stderr or ""), log


def read_dumped_heads(dump_dir):
    pts = {p["name"]: p for p in load_points()}
    tensors = {}
    for i in range(3):
        for pat in HEADS:
            nm = pat % i
            buf = open(os.path.join(dump_dir, nm + ".bin"), "rb").read()
            tensors[nm] = tensor_from_dump(buf, pts[nm])
    return tensors


# ---------------------------------------------------------------- COCO 80 类名
COCO_NAMES = ("person,bicycle,car,motorcycle,airplane,bus,train,truck,boat,traffic light,"
              "fire hydrant,stop sign,parking meter,bench,bird,cat,dog,horse,sheep,cow,"
              "elephant,bear,zebra,giraffe,backpack,umbrella,handbag,tie,suitcase,frisbee,"
              "skis,snowboard,sports ball,kite,baseball bat,baseball glove,skateboard,"
              "surfboard,tennis racket,bottle,wine glass,cup,fork,knife,spoon,bowl,banana,"
              "apple,sandwich,orange,broccoli,carrot,hot dog,pizza,donut,cake,chair,couch,"
              "potted plant,bed,dining table,toilet,tv,laptop,mouse,remote,keyboard,"
              "cell phone,microwave,oven,toaster,sink,refrigerator,book,clock,vase,"
              "scissors,teddy bear,hair drier,toothbrush").split(",")
