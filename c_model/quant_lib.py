# -*- coding: utf-8 -*-
"""
quant_lib.py — int8/int16 定点量化评估公共库（阶段3）

方法学（与 FPGA 目标数据通路一致）：
- 权重：所有 Conv(conv+BN) 模块先折叠 BN（s=γ/√(var+1e-5)，W'=W·s，b'=β−mean·s，
  与 yolo26.c 相同），再对折叠后权重做 fake-quant（per-tensor 或 per-output-channel）。
  检测头末层裸 Conv2d（有 bias 无 BN）直接量化其权重。
- 激活：在 golden_np.py 的量化钩子点（每个卷积输出=激活后、残差相加结果、
  attention pe 相加点）做 fake-quant：q=round(x/scale)∈[-qmax,qmax]，dequant=x̂=q·scale。
- 激活尺度：用全部 7 张图标定（各点 absmax 或 p99.9 的最恶劣值），评估时固定，
  不按图自适应（模拟 FPGA 部署的固定尺度）。
- bias 保持 fp32（FPGA 上为 int32 累加器加载项，误差可忽略）；softmax/sigmoid 不量化
  （FPGA 上 LUT 实现，本评估只做线性量化）。
"""
import os, re, json
import numpy as np
import golden_np as G

HERE = os.path.dirname(os.path.abspath(__file__))
CAM = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\采集的图像"

# (短名, 路径, 是否有明确检测目标-用于定量指标)
IMAGES = [
    ("bus",      os.path.join(G.ASSETS, "bus.jpg"), True),
    ("zidane",   os.path.join(G.ASSETS, "zidane.jpg"), True),
    ("test_img", os.path.join(HERE, "test_img.jpeg"), False),
    ("cam_dark", os.path.join(CAM, "2026-07-19-02-06-camera-compressed.jpg"), False),
    ("cam_sqz",  os.path.join(CAM, "2026-07-18-23-24.jpg"), False),
    ("noise",    os.path.join(CAM, "2026-07-19-23-54-noise.png"), False),
    ("rb_swap",  os.path.join(CAM, "2026-07-19-22-56-rb_swap.jpg"), False),
]

QMAX = {8: 127, 16: 32767}

# ----------------------------------------------------------------------------
# BN 折叠
# ----------------------------------------------------------------------------

def build_folded(W):
    """对所有 Conv+BN 模块折叠 BN → {'p.w':(O,C,kh,kw), 'p.b':(O,)}（含检测头 conv+BN 部分）。"""
    FW = {}
    for k in list(W.keys()):
        if k.endswith(".conv.weight"):
            p = k[: -len(".conv.weight")]
            if p + ".bn.weight" in W:
                w = W[k]; g = W[p + ".bn.weight"]; be = W[p + ".bn.bias"]
                m = W[p + ".bn.running_mean"]; v = W[p + ".bn.running_var"]
                s = g / np.sqrt(v + 1e-5)
                FW[p + ".w"] = (w * s[:, None, None, None]).astype(np.float32)
                FW[p + ".b"] = (be - m * s).astype(np.float32)
    return FW

def plain_head_weight_keys(W):
    """检测头末层裸 Conv2d 的权重键（model.23.one2one_cv{2,3}.i.2.weight）。"""
    return [k for k in W.keys() if re.match(r"model\.23\.one2one_cv[23]\.\d\.2\.weight$", k)]

# ----------------------------------------------------------------------------
# fake-quant
# ----------------------------------------------------------------------------

def fq_tensor(x, scale, bits):
    q = QMAX[bits]
    return np.clip(np.round(x / scale), -q, q) * scale

def quantize_weight_arr(w, mode, bits=8):
    """mode: 'pt' per-tensor / 'pc' per-output-channel。w:(O,...)"""
    q = QMAX[bits]
    if mode == "pt":
        s = max(float(np.abs(w).max()) / q, 1e-30)
        return fq_tensor(w, s, bits).astype(np.float32), [float(s)]
    O = w.shape[0]
    amax = np.abs(w).reshape(O, -1).max(axis=1)
    s = np.maximum(amax / q, 1e-30)
    wq = np.clip(np.round(w / s[:, None, None, None]), -q, q) * s[:, None, None, None]
    return wq.astype(np.float32), s.tolist()

def layer_of(name):
    m = re.match(r"model\.(\d+)", name)
    return int(m.group(1)) if m else -1

def folded_convs(FW):
    """折叠权重字典中所有 conv 前缀 p（键为 p+'.w'/p+'.b'），按层号排序。"""
    ps = [k[:-2] for k in FW.keys() if k.endswith(".w")]
    return sorted(ps, key=lambda p: (layer_of(p), p))

# ----------------------------------------------------------------------------
# 折叠权重前向的安装（monkey-patch golden_np 的 conv_bn / dwconv_bn3）
# ----------------------------------------------------------------------------

def install_folded(FW):
    """用折叠权重替换 golden_np 的 conv+BN 路径；W 参数仅保留给结构探测/裸卷积。"""
    def conv_bn_fold(x, W, prefix, k=3, s=1, act=True):
        y = G.conv2d(x, FW[prefix + ".w"], bias=FW[prefix + ".b"], stride=s, pad=k // 2)
        if act:
            y = G.silu(y)
        return G._q(prefix, y)

    def dw_fold(x, W, prefix, act=True):
        w = FW[prefix + ".w"]; b = FW[prefix + ".b"]   # (C,1,3,3),(C,)
        C, H, Wd = x.shape
        xp = np.pad(x, ((0, 0), (1, 1), (1, 1)))
        out = np.zeros_like(x)
        for ky in range(3):
            for kx in range(3):
                out += w[:, 0, ky, kx][:, None, None] * xp[:, ky:ky + H, kx:kx + Wd]
        out = out + b[:, None, None]
        if act:
            out = G.silu(out)
        return G._q(prefix, out)

    G.conv_bn = conv_bn_fold
    G.dwconv_bn3 = dw_fold

# ----------------------------------------------------------------------------
# 前向 + 后处理（激活量化由 hook 注入；Wq 为量化后的原始权重 dict，仅裸卷积用）
# ----------------------------------------------------------------------------

def forward_quant(Wq, img_path, act_hook):
    x, meta, img = G.letterbox(img_path)
    G.QUANT_HOOK = act_hook
    try:
        boxes, scores = G.forward_all(x, Wq)
    finally:
        G.QUANT_HOOK = None
    dets640 = G.postprocess_topk(boxes, scores, 300)
    dets = G.unmap_boxes(dets640, meta)
    return dict(dets=dets, dets640=dets640, boxes640=boxes, scores=scores, meta=meta, img=img)

# ----------------------------------------------------------------------------
# 激活尺度标定（7 图最恶劣值）
# ----------------------------------------------------------------------------

class StatsHook:
    """统计钩子：记录每个量化点的 min/max/absmax/mean/std/p99.9/p99.99（每图一条）。"""
    def __init__(self):
        self.rows = []   # (point, image, min, max, absmax, mean, std, p999, p9999)
        self.cur_img = ""

    def __call__(self, name, arr):
        a = np.abs(arr)
        self.rows.append((name, self.cur_img, float(arr.min()), float(arr.max()),
                          float(a.max()), float(arr.mean()), float(arr.std()),
                          float(np.percentile(a, 99.9)), float(np.percentile(a, 99.99))))
        return arr

def load_scales(kind):
    """kind: 'absmax' 或 'p999' → {point: scale}（int8 尺度；int16 时按 32767/127 换算）。"""
    with open(os.path.join(HERE, "quant_act_scales.json")) as f:
        d = json.load(f)
    return d[kind]

def make_act_hook(scales8, bits_map, default_bits, qmax16_ratio=32767.0 / 127.0):
    """scales8 为 int8 尺度（=阈值/127）；16bit 点尺度 = scales8/ qmax16_ratio。
    bits_map: {point: 8/16/32}，未列出的用 default_bits；32=不量化。"""
    def hook(name, arr):
        b = bits_map.get(name, default_bits)
        if b == 32 or name not in scales8:
            return arr
        s = scales8[name] if b == 8 else scales8[name] / qmax16_ratio
        return fq_tensor(arr, s, b)
    return hook

# ----------------------------------------------------------------------------
# 检测级评估指标
# ----------------------------------------------------------------------------

def iou(a, b):
    xx1 = max(a[0], b[0]); yy1 = max(a[1], b[1])
    xx2 = min(a[2], b[2]); yy2 = min(a[3], b[3])
    iw = max(0.0, xx2 - xx1); ih = max(0.0, yy2 - yy1)
    inter = iw * ih
    if inter <= 0:
        return 0.0
    aa = max(0.0, a[2] - a[0]) * max(0.0, a[3] - a[1])
    bb = max(0.0, b[2] - b[0]) * max(0.0, b[3] - b[1])
    return inter / (aa + bb - inter)

def match_dets(ref, got, iou_th=0.5, conf=0.25):
    """贪心匹配（ref 按分降序，找同类未用 IoU 最大者）。
    返回 dict(n_ref, n_got, n_match, score_max/mean, box_max/mean)。"""
    ref = ref[ref[:, 4] >= conf]
    got = got[got[:, 4] >= conf]
    used = np.zeros(len(got), dtype=bool)
    sd, bd = [], []
    n_match = 0
    for r in ref:
        best, bi = 0.0, -1
        for j in range(len(got)):
            if used[j] or int(got[j, 5]) != int(r[5]):
                continue
            v = iou(r[:4], got[j, :4])
            if v > best:
                best, bi = v, j
        if best >= iou_th and bi >= 0:
            used[bi] = True
            n_match += 1
            sd.append(abs(float(r[4]) - float(got[bi, 4])))
            bd.append(max(abs(float(r[k]) - float(got[bi, k])) for k in range(4)))
    return dict(n_ref=len(ref), n_got=len(got), n_match=n_match,
                score_max=max(sd) if sd else 0.0, score_mean=float(np.mean(sd)) if sd else 0.0,
                box_max=max(bd) if bd else 0.0, box_mean=float(np.mean(bd)) if bd else 0.0)

def score_box_diff(base, cur):
    """张量级漂移：sigmoid scores 与解码框的 max abs diff（无需列表对齐）。"""
    ds = float(np.abs(base["scores"] - cur["scores"]).max())
    db = float(np.abs(base["boxes640"] - cur["boxes640"]).max())
    return ds, db
