# -*- coding: utf-8 -*-
"""
M1 定点导出脚本 —— numpy 整数黄金参考 + RTL 资产生成
=========================================================
本脚本就是定点数据通路的"可执行规范"：全部计算为整数（int64 中间、int16 张量），
C 模型与 RTL 必须与其 bit 一致（允许 ±1 LSB 的舍入实现差，见 FIXED_VALIDATION.md）。

产出：
  golden_int/<tag>/<point>.npy   int16 黄金张量（含 input）
  golden_int/<tag>_dets.json     整数管线检出（原图坐标）
  yolo26m_int8.bin               定点权重 + 全部 mult/shift 常量（C/RTL 共用）
  layer_descriptors.h            层描述表（23 个引擎层 + 其余卷积）
  tb_vectors/input.hex           tb96 合成输入（CHW，地址=(c*H+y)*W+x）
  tb_vectors/manifest.json
  fixed_export_report.json       溢出 / 常量 / 点清单
运行：python export_fixed.py
"""
import os, json, math, struct
import numpy as np
import golden_np, quant_lib

HERE = os.path.dirname(os.path.abspath(__file__))
SENSITIVE = {0, 1, 2, 4, 9, 13, 16, 19, 23}   # int16 敏感层（S3 标定结论）
QMAX = {8: 127, 16: 32767}
MAXM = (1 << 27) - 1                          # mult 上限（acc≤2^35 时 int64 不溢出）
RHU = True   # 全局舍入开关：False=算术右移 floor（硬件自然），True=round-half-up

# ---------------------------------------------------------------- LUT 表（直接读 LUT_EVAL 标定的 .mem，与 RTL 同源）
def _load_mem(name, bits, signed):
    vals = [int(l.strip(), 16) for l in open(os.path.join(HERE, name)) if l.strip()]
    a = np.array(vals, dtype=np.int64)
    if signed:
        a = np.where(a >= (1 << (bits - 1)), a - (1 << bits), a)
    return a

def _load_silu_y(name):
    """SiLU Y 表：18bit Q6.13 模存储。silu 值域 (-1,24] 超出 s18(±16)，
    [16,24] 段回绕为负值；按值域 [-1,24] 连续窗口解绕：v < -1*8192 时 +2^18。"""
    a = _load_mem(name, 18, True)
    return np.where(a < -8192, a + (1 << 18), a)

SILU_Y  = _load_silu_y("lut_silu_y.mem")           # 256 段, 域[-8,24], Q6.13
SILU_DY = _load_mem("lut_silu_dy.mem", 18, True)
SIG_Y   = _load_mem("lut_sigmoid_y.mem", 16, False)  # 32 段, 域[-8,8], Q0.16 u16
SIG_DY  = _load_mem("lut_sigmoid_dy.mem", 16, True)
EXP_Y   = _load_mem("lut_exp_y.mem", 16, False)    # 128 段, 域[-64,0], Q0.16 u16
EXP_DY  = _load_mem("lut_exp_dy.mem", 16, True)

# ---------------------------------------------------------------- 整数原语
def shr(a, sh):
    """全局右移：默认算术右移（floor）；RHU 时加 1<<(sh-1) 再移。int64。"""
    a = np.asarray(a, np.int64)
    if sh <= 0:
        return a << (-sh)
    if RHU:
        return (a + (1 << (sh - 1))) >> sh
    return a >> sh

def synth(r):
    """标量比率 r>0 → (mult, shift)：mult=round(r*2^shift) ≤ MAXM，shift 取最大非负。"""
    sh = max(0, int(math.floor(math.log2(MAXM / r))))
    m = int(round(r * (1 << sh)))
    while m > MAXM:
        sh -= 1
        m = int(round(r * (1 << sh)))
    return m, sh

def synth_vec(r):
    """逐通道比率 (O,) → 共享 shift 的 (mult[O], shift)。"""
    r = np.asarray(r, np.float64)
    sh = max(0, int(math.floor(math.log2(MAXM / r.max()))))
    m = np.round(r * (1 << sh)).astype(np.int64)
    while m.max() > MAXM:
        sh -= 1
        m = np.round(r * (1 << sh)).astype(np.int64)
    return m, sh

def silu_q13(x):
    """SiLU LUT：输入 int32 Q6.13（中间寄存器域，±268），输出 Q6.13。
    域 [-8,24] × 256 段 → 每段 1024 个 Q13 码；域外：x > 24*8192 直通，x < -8*8192 钳 0。"""
    x = np.asarray(x, np.int64)
    off = np.clip(x + 65536, 0, 262143)  # +8*8192 → [0, 32*8192)
    idx = off >> 10
    frac = off & 1023
    y = SILU_Y[idx] + ((frac * SILU_DY[idx]) >> 10)   # 插值内部保持 floor
    return np.where(x > 196608, x, np.where(x < -65536, 0, y))

def sigmoid_off(x412):
    """sigmoid LUT：输入 Q4.12 → OFF=x+32768 钳 [0,65535] → Q0.16。"""
    off = np.clip(np.asarray(x412, np.int64) + 32768, 0, 65535)
    idx = off >> 11
    frac = off & 2047
    return SIG_Y[idx] + ((frac * SIG_DY[idx]) >> 11)

def exp_q88(d):
    """exp LUT：输入 Q8.8（≤0，钳到 -64*256=-16384）→ Q0.16。
    域 [-64,0] × 128 段 → 每段 128 个 Q8.8 码。"""
    off = np.clip(np.asarray(d, np.int64), -16384, 0) + 16384
    off = np.minimum(off, 16383)
    idx = off >> 7
    frac = off & 127
    return EXP_Y[idx] + ((frac * EXP_DY[idx]) >> 7)

# ---------------------------------------------------------------- 尺度 / 位宽
SC8 = quant_lib.load_scales("absmax")            # {point: int8 量化步长}（= absmax/127，标定时已除）
def bits_of(p):  return 16 if quant_lib.layer_of(p) in SENSITIVE else 8
def scale_of(p):
    # int8：步长即 json 值；int16：同 absmax 映射到 ±32767 → s8×127/32767
    return SC8[p] * (127.0 / 32767.0) if bits_of(p) == 16 else SC8[p]

# ---------------------------------------------------------------- 注册表（首轮注册，后续轮跳过）
CONVS, ADDS, ATTNS, SIGS = [], [], [], []
POINTS = {}          # name -> (bits, scale)
DUMPS = {}           # 当前轮 name -> int16 (C,H,W)
OVERFLOW = {}        # name -> max|acc|（跨轮累计）
REGISTER = True

def _reg_point(p):
    POINTS[p] = (bits_of(p), scale_of(p))
    SCALE2BITS[round(scale_of(p), 20)] = bits_of(p)

def _dump(p, arr):
    DUMPS[p] = arr.astype(np.int16)

# ---------------------------------------------------------------- 卷积引擎
def conv2d_acc(xq, wq, stride, pad):
    """xq (C,H,W) int、wq (O,C,kh,kw) int8 → acc (O,Ho,Wo) int64（模拟 DSP48 int48 域）。"""
    C, H, Wd = xq.shape
    O, _, kh, kw = wq.shape
    xp = np.pad(xq.astype(np.int64), ((0, 0), (pad, pad), (pad, pad))) if pad else xq.astype(np.int64)
    Ho = (H + 2 * pad - kh) // stride + 1
    Wo = (Wd + 2 * pad - kw) // stride + 1
    acc = np.zeros((O, Ho, Wo), np.int64)
    for ky in range(kh):
        for kx in range(kw):
            patch = xp[:, ky:ky + stride * (Ho - 1) + 1:stride, kx:kx + stride * (Wo - 1) + 1:stride]
            acc += np.einsum("oc,chw->ohw", wq[:, :, ky, kx].astype(np.int64), patch)
    return acc

def dw_acc(xq, wq):
    """depthwise 3x3 s1 p1：wq (C,1,3,3) int8 → (C,H,W) int64。"""
    C, H, Wd = xq.shape
    xp = np.pad(xq.astype(np.int64), ((0, 0), (1, 1), (1, 1)))
    acc = np.zeros((C, H, Wd), np.int64)
    for ky in range(3):
        for kx in range(3):
            acc += wq[:, 0, ky, kx][:, None, None].astype(np.int64) * xp[:, ky:ky + H, kx:kx + Wd]
    return acc

def conv_layer(xq, groups, wname, act=True, k=3, s=1, dw=False, plain=False):
    """整数卷积层：分组累加 → Q6.13 中间域（+bias_q13）→ SiLU LUT → 反量化到 out bits。
    groups: [(ch0, ch1, sx), ...] 输入通道分组（concat 多尺度，各组独立 multM/shiftM 后相加，精确无额外误差）。
    wname == 量化点名（conv_bn/dwconv_bn3 的 prefix）；plain=True 用裸 Conv2d 权重（检测头末层）。"""
    point = wname
    wq8, ws, b = WQ[wname]
    pad = 0 if plain else k // 2
    # ---- 分组累加（dw 强制单组）
    y13 = None
    greg = []
    for (c0, c1, sx) in groups:
        if dw:
            acc = dw_acc(xq, wq8)
        else:
            acc = conv2d_acc(xq[c0:c1], wq8[:, c0:c1], s, pad)
        OVERFLOW[point] = max(OVERFLOW.get(point, 0), int(np.abs(acc).max()))
        multM, shiftM = synth_vec(ws * sx * 8192.0)     # multM = s_w[o]*s_x*2^13
        yg = shr(acc * multM[:, None, None], shiftM)
        y13 = yg if y13 is None else y13 + yg
        greg.append({"ch0": c0, "ch1": c1, "sx": sx, "shiftM": int(shiftM),
                     "multM": multM.tolist()})
    # ---- bias 在 Q13 域加（设计变更：不进累加器，解耦多尺度组）
    y13 = y13 + np.round(b * 8192.0).astype(np.int64)[:, None, None]
    # ---- 激活 LUT（Q6.13 域）
    if act:
        y13 = silu_q13(y13)
    # ---- 反量化到输出位宽
    so, bo = scale_of(point), bits_of(point)
    multY, shiftY = synth(1.0 / (8192.0 * so))
    out = np.clip(shr(y13 * multY, shiftY), -QMAX[bo], QMAX[bo]).astype(np.int16)
    if REGISTER:
        O = wq8.shape[0]
        CONVS.append({"name": point, "kind": ("dw" if dw else ("plain" if plain else "conv")),
                      "act": int(act), "O": int(O), "C": int(xq.shape[0]), "k": k, "s": s,
                      "pad": pad, "groups": greg, "bias_q13": np.round(b * 8192.0).astype(np.int64).tolist(),
                      "multY": multY, "shiftY": shiftY, "out_bits": bo, "out_scale": so,
                      "H": int(xq.shape[1]), "W": int(xq.shape[2]), "w": wq8})
        _reg_point(point)
    _dump(point, out)
    return out

def add_point(aq, sa, bq, sb, point):
    """add 点：out_q = (a_q*multA>>shA) + (b_q*multB>>shB)，mult 为尺度比。"""
    so, bo = scale_of(point), bits_of(point)
    multA, shA = synth(sa / so)
    multB, shB = synth(sb / so)
    out = np.clip(shr(aq.astype(np.int64) * multA, shA) + shr(bq.astype(np.int64) * multB, shB),
                  -QMAX[bo], QMAX[bo]).astype(np.int16)
    if REGISTER:
        ADDS.append({"name": point, "bits": bo, "scale": so,
                     "multA": multA, "shiftA": shA, "multB": multB, "shiftB": shB})
        _reg_point(point)
    _dump(point, out)
    return out

def maxpool5(y):
    """5x5 maxpool s1 p2，常量 -32768 填充（对齐 PyTorch -inf；张量值域 ±32767 故安全）。"""
    C, H, Wd = y.shape
    xp = np.pad(y.astype(np.int32), ((0, 0), (2, 2), (2, 2)), mode="constant", constant_values=-32768)
    out = np.full((C, H, Wd), -32768, np.int32)
    for ky in range(5):
        for kx in range(5):
            np.maximum(out, xp[:, ky:ky + H, kx:kx + Wd], out=out)
    return out.astype(np.int16)

def upsample2x(y):
    return np.repeat(np.repeat(y, 2, axis=1), 2, axis=2)

# ---------------------------------------------------------------- 模块级整数前向（结构镜像 golden_np）
def bottleneck_int(x, sx, p, shortcut=True):
    y = conv_layer(x, [(0, x.shape[0], sx)], p + ".cv1", k=3)
    y = conv_layer(y, [(0, y.shape[0], scale_of(p + ".cv1"))], p + ".cv2", k=3)
    if shortcut:
        return add_point(x, sx, y, scale_of(p + ".cv2"), p + ".add")
    return y

def c3k_int(x, sx, p):
    a = conv_layer(x, [(0, x.shape[0], sx)], p + ".cv1", k=1)
    a = bottleneck_int(a, scale_of(p + ".cv1"), p + ".m.0")
    a = bottleneck_int(a, scale_of(p + ".m.0.add"), p + ".m.1")
    b = conv_layer(x, [(0, x.shape[0], sx)], p + ".cv2", k=1)
    ca = a.shape[0]
    cat = np.concatenate([a, b], axis=0)
    return conv_layer(cat, [(0, ca, scale_of(p + ".m.1.add")),
                            (ca, cat.shape[0], scale_of(p + ".cv2"))], p + ".cv3", k=1)

def attention_int(x, sx, p, heads):
    """C2PSA 注意力整数数据通路：
    QK^T acc(int64) → A_q88 = acc*multQK>>shQK（Q8.8）→ 行 max 相减 → exp LUT(Q0.16)
    → sum_q16=Σe → inv_row=floor(2^32/sum_q16)（RTL 规范：倒数乘，floor 语义）
    → attn_q16=(e*inv)>>16 = 65536×e/Σe（Q0.16）→ PV acc(int64)
    → peadd = pv*multPV>>shPV + pe*multPE>>shPE"""
    C, H, Wd = x.shape
    N = H * Wd
    hd = C // heads
    kd = hd // 2
    qkv = conv_layer(x, [(0, C, sx)], p + ".attn.qkv", act=False, k=1)
    s_qkv = scale_of(p + ".attn.qkv")
    t = qkv.reshape(heads, kd * 2 + hd, N).astype(np.int64)
    q, k, v = t[:, :kd], t[:, kd:2 * kd], t[:, 2 * kd:]
    A = np.matmul(q.transpose(0, 2, 1), k)                     # (h,N,N) int64
    OVERFLOW[p + ".attn.qk"] = max(OVERFLOW.get(p + ".attn.qk", 0), int(np.abs(A).max()))
    multQK, shQK = synth(s_qkv * s_qkv * (kd ** -0.5) * 256.0)  # A_q88 = s²·kd^-0.5·2^8
    Aq = shr(A * multQK, shQK)
    Aq = Aq - Aq.max(axis=-1, keepdims=True)                    # Q8.8 域行 max
    e = exp_q88(Aq)                                             # Q0.16
    sume = e.sum(axis=-1)                                       # (h,N) int64
    inv = (1 << 32) // sume                                     # 倒数乘，floor
    attn = (e * inv[:, :, None]) >> 16                          # Q0.16: (e×2^32/Σe)>>16 = 65536×e/Σe
    pv = np.matmul(attn, v.transpose(0, 2, 1))                  # (h,N,hd) int64, 域 s_qkv·2^-16
    OVERFLOW[p + ".attn.pv"] = max(OVERFLOW.get(p + ".attn.pv", 0), int(np.abs(pv).max()))
    # pe: dw 卷积（输入 v，尺度 s_qkv，act=False）
    v16 = v.reshape(C, H, Wd).astype(np.int16)
    pe = conv_layer(v16, [(0, C, s_qkv)], p + ".attn.pe", act=False, k=3, dw=True)
    # peadd 特殊点
    s_pe, s_peadd = scale_of(p + ".attn.pe"), scale_of(p + ".attn.peadd")
    bo = bits_of(p + ".attn.peadd")
    multPV, shPV = synth(s_qkv / (65536.0 * s_peadd))
    multPE, shPE = synth(s_pe / s_peadd)
    pv_hw = pv.transpose(0, 2, 1).reshape(C, H, Wd)
    peadd = np.clip(shr(pv_hw * multPV, shPV) + shr(pe.astype(np.int64) * multPE, shPE),
                    -QMAX[bo], QMAX[bo]).astype(np.int16)
    if REGISTER:
        ATTNS.append({"name": p + ".attn", "heads": heads, "hd": hd, "kd": kd,
                      "multQK": multQK, "shiftQK": shQK, "multPV": multPV, "shiftPV": shPV,
                      "multPE": multPE, "shiftPE": shPE,
                      "s_qkv": s_qkv, "s_pe": s_pe, "s_peadd": s_peadd})
        _reg_point(p + ".attn.peadd")
    _dump(p + ".attn.peadd", peadd)
    return conv_layer(peadd, [(0, C, s_peadd)], p + ".attn.proj", act=False, k=1)

def psablock_int(x, sx, p, heads):
    a = attention_int(x, sx, p, heads)
    x2 = add_point(x, sx, a, scale_of(p + ".attn.proj"), p + ".add_attn")
    y = conv_layer(x2, [(0, x2.shape[0], scale_of(p + ".add_attn"))], p + ".ffn.0", k=1)
    y = conv_layer(y, [(0, y.shape[0], scale_of(p + ".ffn.0"))], p + ".ffn.1", act=False, k=1)
    return add_point(x2, scale_of(p + ".add_attn"), y, scale_of(p + ".ffn.1"), p + ".add_ffn")

# c3k2 内部模块类型（由权重键静态判定）
C3K_SET = {"model.2.m.0", "model.4.m.0", "model.6.m.0", "model.8.m.0",
           "model.13.m.0", "model.16.m.0", "model.19.m.0"}
PSA_SET = {"model.22.m.0"}          # Sequential(Bottleneck, PSABlock)

def c3k2_int(x, sx, li):
    p = f"model.{li}"
    y = conv_layer(x, [(0, x.shape[0], sx)], p + ".cv1", k=1)
    sy = scale_of(p + ".cv1")
    c = y.shape[0] // 2
    a, b = y[:c], y[c:]
    mp = p + ".m.0"
    if mp in C3K_SET:
        z, zpoint = c3k_int(b, sy, mp), mp + ".cv3"
    elif mp in PSA_SET:
        z = bottleneck_int(b, sy, mp + ".0")
        z = psablock_int(z, scale_of(mp + ".0.add"), mp + ".1", max(z.shape[0] // 64, 1))
        zpoint = mp + ".1.add_ffn"
    else:
        z, zpoint = bottleneck_int(b, sy, mp), mp + ".add"
    cat = np.concatenate([a, b, z], axis=0)
    return conv_layer(cat, [(0, 2 * c, sy), (2 * c, cat.shape[0], scale_of(zpoint))],
                      p + ".cv2", k=1)

def c2psa_int(x, sx, li):
    p = f"model.{li}"
    y = conv_layer(x, [(0, x.shape[0], sx)], p + ".cv1", k=1)
    sy = scale_of(p + ".cv1")
    c = y.shape[0] // 2
    a, b = y[:c], y[c:]
    b = psablock_int(b, sy, p + ".m.0", max(c // 64, 1))
    cat = np.concatenate([a, b], axis=0)
    return conv_layer(cat, [(0, c, sy), (c, cat.shape[0], scale_of(p + ".m.0.add_ffn"))],
                      p + ".cv2", k=1)

def sppf_int(x, sx, li=9):
    p = f"model.{li}"
    y0 = conv_layer(x, [(0, x.shape[0], sx)], p + ".cv1", act=False, k=1)
    s0 = scale_of(p + ".cv1")
    y1 = maxpool5(y0); y2 = maxpool5(y1); y3 = maxpool5(y2)
    cat = np.concatenate([y0, y1, y2, y3], axis=0)   # maxpool 保尺度 → 单组
    y = conv_layer(cat, [(0, cat.shape[0], s0)], p + ".cv2", act=True, k=1)
    return add_point(x, sx, y, scale_of(p + ".cv2"), p + ".add")

# ---------------------------------------------------------------- 检测头 + 整数后处理
def make_anchors_rect(feat_hw, strides=(8, 16, 32)):
    """矩形特征图 anchor：feat_hw=[(h,w),...] → (M,2) 中心点、stride 向量。"""
    anchors, sv = [], []
    for (h, w), st in zip(feat_hw, strides):
        gy, gx = np.meshgrid(np.arange(h) + 0.5, np.arange(w) + 0.5, indexing="ij")
        anchors.append(np.stack([gx, gy], -1).reshape(-1, 2))
        sv.append(np.full((h * w,), st, dtype=np.float64))
    return np.concatenate(anchors), np.concatenate(sv)

def detect_int(feats, H, W):
    """feats: [x16, x19, x22]（int16）。返回 boxes_xyxy(float, 输入图空间)、z 整数 Q0.16 (M,80)。"""
    boxes_f, z_int = [], []
    for i, f in enumerate(feats):
        sf = scale_of(f"model.{16 + 3 * i}.cv2")
        bp = f"model.23.one2one_cv2.{i}"
        y = conv_layer(f, [(0, f.shape[0], sf)], bp + ".0", k=3)
        y = conv_layer(y, [(0, y.shape[0], scale_of(bp + ".0"))], bp + ".1", k=3)
        y = conv_layer(y, [(0, y.shape[0], scale_of(bp + ".1"))], bp + ".2",
                       act=False, k=1, plain=True)          # (4,h,w) int16
        s_box = scale_of(bp + ".2")
        boxes_f.append((y.astype(np.float64) * s_box).reshape(4, -1))
        cp = f"model.23.one2one_cv3.{i}"
        z = conv_layer(f, [(0, f.shape[0], sf)], cp + ".0.0", k=3, dw=True)
        z = conv_layer(z, [(0, z.shape[0], scale_of(cp + ".0.0"))], cp + ".0.1", k=1)
        z = conv_layer(z, [(0, z.shape[0], scale_of(cp + ".0.1"))], cp + ".1.0", k=3, dw=True)
        z = conv_layer(z, [(0, z.shape[0], scale_of(cp + ".1.0"))], cp + ".1.1", k=1)
        z = conv_layer(z, [(0, z.shape[0], scale_of(cp + ".1.1"))], cp + ".2",
                       act=False, k=1, plain=True)          # (80,h,w) int16
        s_cls = scale_of(cp + ".2")
        multL, shL = synth(s_cls * 4096.0)                   # logit → Q4.12
        X = shr(z.astype(np.int64) * multL, shL)
        zi = sigmoid_off(X).reshape(80, -1)                  # Q0.16
        z_int.append(zi)
        if REGISTER:
            SIGS.append({"head": i, "box_point": bp + ".2", "cls_point": cp + ".2",
                         "multL": multL, "shiftL": shL, "s_box": s_box, "s_cls": s_cls})
    boxes = np.concatenate(boxes_f, axis=1)                  # (4,M) l,t,r,b
    zcat = np.concatenate(z_int, axis=1)                     # (80,M)
    anchors, strides = make_anchors_rect([(H // 8, W // 8), (H // 16, W // 16), (H // 32, W // 32)])
    l, t, r, b = boxes[0], boxes[1], boxes[2], boxes[3]
    ax, ay = anchors[:, 0], anchors[:, 1]
    x1 = (ax - l) * strides; y1 = (ay - t) * strides
    x2 = (ax + r) * strides; y2 = (ay + b) * strides
    return np.stack([x1, y1, x2, y2], axis=1), zcat.T        # (M,4), (M,80) Q0.16

def postprocess_int(boxes_xyxy, zmat, max_det=300):
    """top-k 纯整数比较（Q0.16 单调保序，stable 排序保证与 C 一致）。"""
    na, nc = zmat.shape
    k = min(max_det, na)
    amax = zmat.max(axis=1)                                  # (M,) int
    sel = np.argsort(-amax, kind="stable")[:k]
    sub = zmat[sel].reshape(-1)                              # anchor-major
    k2 = min(max_det, sub.size)
    flat = np.argsort(-sub, kind="stable")[:k2]
    aidx = sel[flat // nc]
    cidx = flat % nc
    score = sub[flat].astype(np.float64) / 65536.0
    out = np.concatenate([boxes_xyxy[aidx], score[:, None],
                          cidx[:, None].astype(np.float64)], axis=1)
    return out                                               # (k2,6) x1y1x2y2,score,cls

# ---------------------------------------------------------------- 完整前向
def forward_int(xq, H, W):
    """xq: (3,H,W) int16（uint8 像素值，尺度 1/255 精确）。返回 (dets, taps)。"""
    DUMPS.clear()
    _dump("input", xq)
    if REGISTER:
        POINTS["input"] = (8, 1.0 / 255.0)
    y = conv_layer(xq, [(0, 3, 1.0 / 255.0)], "model.0", k=3, s=2)
    y = conv_layer(y, [(0, y.shape[0], scale_of("model.0"))], "model.1", k=3, s=2)
    x = c3k2_int(y, scale_of("model.1"), 2)
    y = conv_layer(x, [(0, x.shape[0], scale_of("model.2.cv2"))], "model.3", k=3, s=2)
    x4 = c3k2_int(y, scale_of("model.3"), 4)
    y = conv_layer(x4, [(0, x4.shape[0], scale_of("model.4.cv2"))], "model.5", k=3, s=2)
    x6 = c3k2_int(y, scale_of("model.5"), 6)
    y = conv_layer(x6, [(0, x6.shape[0], scale_of("model.6.cv2"))], "model.7", k=3, s=2)
    x8 = c3k2_int(y, scale_of("model.7"), 8)
    x9 = sppf_int(x8, scale_of("model.8.cv2"))
    x10 = c2psa_int(x9, scale_of("model.9.add"), 10)
    i13 = np.concatenate([upsample2x(x10), x6], axis=0)
    x13 = _c3k2_x(i13, [(0, x10.shape[0], scale_of("model.10.cv2")),
                        (x10.shape[0], i13.shape[0], scale_of("model.6.cv2"))], 13)
    i16 = np.concatenate([upsample2x(x13), x4], axis=0)
    x16 = _c3k2_x(i16, [(0, x13.shape[0], scale_of("model.13.cv2")),
                        (x13.shape[0], i16.shape[0], scale_of("model.4.cv2"))], 16)
    x17 = conv_layer(x16, [(0, x16.shape[0], scale_of("model.16.cv2"))], "model.17", k=3, s=2)
    i19 = np.concatenate([x17, x13], axis=0)
    x19 = _c3k2_x(i19, [(0, x17.shape[0], scale_of("model.17")),
                        (x17.shape[0], i19.shape[0], scale_of("model.13.cv2"))], 19)
    x20 = conv_layer(x19, [(0, x19.shape[0], scale_of("model.19.cv2"))], "model.20", k=3, s=2)
    i22 = np.concatenate([x20, x10], axis=0)
    x22 = _c3k2_x(i22, [(0, x20.shape[0], scale_of("model.20")),
                        (x20.shape[0], i22.shape[0], scale_of("model.10.cv2"))], 22)
    boxes, zmat = detect_int([x16, x19, x22], H, W)
    return postprocess_int(boxes, zmat), boxes, zmat

def _c3k2_x(cat, groups, li):
    """c3k2 的跨层 concat 版本：首卷积按分组尺度输入，内部与 c3k2_int 相同。"""
    p = f"model.{li}"
    y = conv_layer(cat, groups, p + ".cv1", k=1)
    sy = scale_of(p + ".cv1")
    c = y.shape[0] // 2
    a, b = y[:c], y[c:]
    mp = p + ".m.0"
    if mp in C3K_SET:
        z, zpoint = c3k_int(b, sy, mp), mp + ".cv3"
    elif mp in PSA_SET:
        z = bottleneck_int(b, sy, mp + ".0")
        z = psablock_int(z, scale_of(mp + ".0.add"), mp + ".1", max(z.shape[0] // 64, 1))
        zpoint = mp + ".1.add_ffn"
    else:
        z, zpoint = bottleneck_int(b, sy, mp), mp + ".add"
    cat2 = np.concatenate([a, b, z], axis=0)
    return conv_layer(cat2, [(0, 2 * c, sy), (2 * c, cat2.shape[0], scale_of(zpoint))],
                      p + ".cv2", k=1)

# ---------------------------------------------------------------- 权重准备
WQ = {}          # name -> (w_int8 (O,C,kh,kw), ws (O,) float64, bias float64 (O,))
SCALE2BITS = {round(1.0 / 255.0, 20): 8}

def build_wq():
    W = golden_np.load_weights()
    FOLDED = quant_lib.build_folded(W)
    for k in list(FOLDED.keys()):
        if not k.endswith(".w"):
            continue
        p = k[:-2]
        w, b = FOLDED[p + ".w"], FOLDED[p + ".b"]
        _, ws = quant_lib.quantize_weight_arr(w, "pc")
        ws = np.asarray(ws, np.float64)
        w_int = np.clip(np.round(w / ws[:, None, None, None]), -127, 127).astype(np.int8)
        WQ[p] = (w_int, ws, b.astype(np.float64))
    for k in quant_lib.plain_head_weight_keys(W):
        p = k[: -len(".weight")]
        w, b = W[k], W[p + ".bias"]
        _, ws = quant_lib.quantize_weight_arr(w, "pc")
        ws = np.asarray(ws, np.float64)
        w_int = np.clip(np.round(w / ws[:, None, None, None]), -127, 127).astype(np.int8)
        WQ[p] = (w_int, ws, b.astype(np.float64))

# ---------------------------------------------------------------- yolo26m_int8.bin
def _name48(s):
    b = s.encode("ascii")
    assert len(b) < 48
    return b + b"\0" * (48 - len(b))

def write_bin(path):
    kind_id = {"conv": 0, "dw": 1, "plain": 2}
    with open(path, "wb") as f:
        f.write(struct.pack("<4s7I", b"Y26F", 1, len(CONVS), len(POINTS), len(ADDS),
                            len(ATTNS), len(SIGS), 0))
        for c in CONVS:
            wq8 = c["w"]
            O, C, kh, kw = wq8.shape
            f.write(_name48(c["name"]))
            f.write(struct.pack("<4B", kind_id[c["kind"]], c["act"], len(c["groups"]), c["out_bits"]))
            f.write(struct.pack("<7I", O, C, kh, kw, c["s"], c["s"], c["pad"]))
            f.write(struct.pack("<f2i", c["out_scale"], c["multY"], c["shiftY"]))
            for g in c["groups"]:
                f.write(struct.pack("<2Iif", g["ch0"], g["ch1"], g["shiftM"], g["sx"]))
            for g in c["groups"]:
                f.write(np.asarray(g["multM"], np.int32).tobytes())
            f.write(np.asarray(c["bias_q13"], np.int32).tobytes())
            f.write(wq8.tobytes())
        for name, (bits, scale) in POINTS.items():
            f.write(_name48(name))
            f.write(struct.pack("<B3xf", bits, scale))
        for a in ADDS:
            f.write(_name48(a["name"]))
            f.write(struct.pack("<B3xf4i", a["bits"], a["scale"],
                                a["multA"], a["shiftA"], a["multB"], a["shiftB"]))
        for t in ATTNS:
            f.write(_name48(t["name"]))
            f.write(struct.pack("<3I6i3f", t["heads"], t["hd"], t["kd"],
                                t["multQK"], t["shiftQK"], t["multPV"], t["shiftPV"],
                                t["multPE"], t["shiftPE"], t["s_qkv"], t["s_pe"], t["s_peadd"]))
        for g in SIGS:
            f.write(struct.pack("<I", g["head"]))
            f.write(_name48(g["box_point"]))
            f.write(_name48(g["cls_point"]))
            f.write(struct.pack("<2i2f", g["multL"], g["shiftL"], g["s_box"], g["s_cls"]))

# ---------------------------------------------------------------- layer_descriptors.h
ENGINE23 = ["model.0", "model.1", "model.2.cv2", "model.3", "model.4.cv2", "model.5",
            "model.6.cv2", "model.7", "model.8.cv2", "model.9.cv2", "model.10.cv2",
            "model.13.cv2", "model.16.cv2", "model.17", "model.19.cv2", "model.20",
            "model.22.cv2", "model.23.one2one_cv2.0.0", "model.23.one2one_cv2.0.1",
            "model.23.one2one_cv2.1.0", "model.23.one2one_cv2.1.1",
            "model.23.one2one_cv2.2.0", "model.23.one2one_cv2.2.1"]

def write_descriptors(path):
    lines = []
    lines.append("// 自动生成（export_fixed.py）—— TridentVision M1 层描述表")
    lines.append("// 23 个引擎层 = 17 个主干/颈部卷积 + 6 个检测头 box 分支 3x3 卷积；engine_id=-1 为非引擎层")
    lines.append("// H/W/Cin 为 640x640 基准输入下的形状；n_groups>1 为 concat 多尺度输入（分组 multM/shiftM）")
    lines.append("#ifndef LAYER_DESCRIPTORS_H")
    lines.append("#define LAYER_DESCRIPTORS_H")
    lines.append("")
    lines.append("typedef struct {")
    lines.append("    const char* name;  // 量化点名 = yolo26m_int8.bin conv 记录名")
    lines.append("    int engine_id;     // 0..22；-1 = 非引擎层（c3k 内部 / dw / 1x1 / 检测头其余）")
    lines.append("    int kind;          // 0 conv / 1 dw / 2 plain（裸卷积无 BN 无激活）")
    lines.append("    int act;           // 1 = SiLU LUT")
    lines.append("    int bits_in, bits_out;")
    lines.append("    int H, W, Cin, Cout, K, stride, pad, n_groups;")
    lines.append("} layer_desc_t;")
    lines.append("")
    lines.append(f"#define N_LAYERS {len(CONVS)}")
    lines.append("static const layer_desc_t LAYERS[N_LAYERS] = {")
    kind_id = {"conv": 0, "dw": 1, "plain": 2}
    for c in CONVS:
        eid = ENGINE23.index(c["name"]) if c["name"] in ENGINE23 else -1
        bits_in = SCALE2BITS.get(round(c["groups"][0]["sx"], 20), 8)
        lines.append('    {"%s", %d, %d, %d, %d, %d, %d, %d, %d, %d, %d, %d, %d, %d},' % (
            c["name"], eid, kind_id[c["kind"]], c["act"], bits_in, c["out_bits"],
            c["H"], c["W"], c["C"], c["O"], c["k"], c["s"], c["pad"], len(c["groups"])))
    lines.append("};")
    lines.append("")
    lines.append("#endif")
    open(path, "w", encoding="utf-8").write("\n".join(lines) + "\n")

# ---------------------------------------------------------------- 运行与导出
def run_tag(tag, xq, H, W, dump=True):
    dets, boxes, zmat = forward_int(xq, H, W)
    if dump:
        d = os.path.join(HERE, "golden_int", tag)
        os.makedirs(d, exist_ok=True)
        for name, arr in DUMPS.items():
            np.save(os.path.join(d, name + ".npy"), arr)
        meta = {name: {"bits": POINTS.get(name, (8, 1 / 255))[0],
                       "scale": POINTS.get(name, (8, 1 / 255))[1],
                       "shape": list(arr.shape)} for name, arr in DUMPS.items()}
        json.dump(meta, open(os.path.join(d, "meta.json"), "w"), indent=1)
        json.dump([[round(float(v), 4) for v in row] for row in dets],
                  open(os.path.join(HERE, "golden_int", tag + "_dets.json"), "w"))
    return dets

def to_n6(ref_list):
    return np.array([[b[2][0], b[2][1], b[2][2], b[2][3], b[1], b[0]] for b in ref_list], float)

def main():
    global REGISTER
    build_wq()
    print(f"权重: {len(WQ)} 个卷积")
    baseline = json.load(open(os.path.join(HERE, "quant_fp32_baseline.json")))

    # ---- bus 640（注册轮）
    x, meta_lb, _ = golden_np.letterbox(os.path.join(golden_np.ASSETS, "bus.jpg"))
    xq = np.round(x * 255.0).astype(np.int16)
    dets = run_tag("bus", xq, 640, 640)
    REGISTER = False
    dets_o = dets.copy()
    dets_o[:, 0] = (dets_o[:, 0] - meta_lb["left"]) / meta_lb["r"]
    dets_o[:, 2] = (dets_o[:, 2] - meta_lb["left"]) / meta_lb["r"]
    dets_o[:, 1] = (dets_o[:, 1] - meta_lb["top"]) / meta_lb["r"]
    dets_o[:, 3] = (dets_o[:, 3] - meta_lb["top"]) / meta_lb["r"]
    m = quant_lib.match_dets(to_n6(baseline["bus"]), dets_o)
    print(f"bus: {len(dets)} dets, vs fp32 基线 {m}")

    # ---- zidane 640
    x, meta_z, _ = golden_np.letterbox(os.path.join(golden_np.ASSETS, "zidane.jpg"))
    xq = np.round(x * 255.0).astype(np.int16)
    dets = run_tag("zidane", xq, 640, 640)
    dets_o = dets.copy()
    dets_o[:, 0] = (dets_o[:, 0] - meta_z["left"]) / meta_z["r"]
    dets_o[:, 2] = (dets_o[:, 2] - meta_z["left"]) / meta_z["r"]
    dets_o[:, 1] = (dets_o[:, 1] - meta_z["top"]) / meta_z["r"]
    dets_o[:, 3] = (dets_o[:, 3] - meta_z["top"]) / meta_z["r"]
    m = quant_lib.match_dets(to_n6(baseline["zidane"]), dets_o)
    print(f"zidane: {len(dets)} dets, vs fp32 基线 {m}")

    # ---- tb96 合成输入
    yy, xx = np.meshgrid(np.arange(96), np.arange(96), indexing="ij")
    tb = np.stack([(xx + yy + c * 37) % 256 for c in range(3)]).astype(np.int16)
    dets = run_tag("tb96", tb, 96, 96)
    print(f"tb96: {len(dets)} dets")
    os.makedirs(os.path.join(HERE, "tb_vectors"), exist_ok=True)
    with open(os.path.join(HERE, "tb_vectors", "input.hex"), "w") as f:
        for v in tb.reshape(-1):
            f.write("%02X\n" % int(v))
    json.dump({"layout": "CHW, addr=(c*H+y)*W+x", "H": 96, "W": 96, "C": 3,
               "format": "每行一个 2 位十六进制字节（uint8 像素值）",
               "pattern": "(x+y+c*37)%256", "note": "C 模型 --dump 生成的各层 hex 同序(int16, 4位hex)"},
              open(os.path.join(HERE, "tb_vectors", "manifest.json"), "w"), indent=1)

    # ---- bus 640x480（无 letterbox，直接拉伸；验证非方形 H/W 通路）
    from PIL import Image
    img = Image.open(os.path.join(golden_np.ASSETS, "bus.jpg")).convert("RGB").resize((640, 480), Image.BILINEAR)
    xq = np.asarray(img, dtype=np.uint8).transpose(2, 0, 1).astype(np.int16)
    dets = run_tag("bus_640x480", xq, 480, 640)
    print(f"bus_640x480: {len(dets)} dets")

    # ---- 资产写出
    write_bin(os.path.join(HERE, "yolo26m_int8.bin"))
    write_descriptors(os.path.join(HERE, "layer_descriptors.h"))
    rep = {
        "n_convs": len(CONVS), "n_points": len(POINTS), "n_adds": len(ADDS),
        "n_attn": len(ATTNS), "n_sig": len(SIGS),
        "overflow": {k: {"max_abs_acc": v, "int48_ok": bool(v < (1 << 47))}
                     for k, v in sorted(OVERFLOW.items())},
        "worst_acc": max(OVERFLOW.items(), key=lambda kv: kv[1])[0],
        "worst_acc_val": max(OVERFLOW.values()),
        "attn": ATTNS, "sig": SIGS,
        "rounding": "floor(算术右移)" if not RHU else "round-half-up",
    }
    json.dump(rep, open(os.path.join(HERE, "fixed_export_report.json"), "w"),
              indent=1, default=str)
    n_bad = sum(1 for v in OVERFLOW.values() if v >= (1 << 47))
    print(f"bin/descriptors/report 已写出；卷积 {len(CONVS)} 点 {len(POINTS)} add {len(ADDS)} "
          f"attn {len(ATTNS)}；max|acc|={max(OVERFLOW.values())} (2^{int(math.log2(max(OVERFLOW.values())))})，"
          f"超 int48: {n_bad}")

if __name__ == "__main__":
    main()
