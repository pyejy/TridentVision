# -*- coding: utf-8 -*-
"""
golden_np.py — YOLO26m pure-numpy golden reference inference.

No DL framework. All math hand-written with numpy:
  conv (im2col + matmul), BN, SiLU, depthwise conv, maxpool, nearest upsample,
  C3k2 / C3k / Bottleneck / SPPF / C2PSA / PSABlock / Attention, Detect head
  (one2one branch, reg_max=1, end2end NMS-free top-k).

Weights: yolo26m_weights.npz produced by export_weights.py.
Images : decoded with PIL (only used for jpg IO + bilinear resize).
"""
import os, sys, time
import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
NPZ = os.path.join(HERE, "yolo26m_weights.npz")
ASSETS = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\yolov26\ultralytics-main\ultralytics\assets"

COCO80 = ["person","bicycle","car","motorcycle","airplane","bus","train","truck","boat",
 "traffic light","fire hydrant","stop sign","parking meter","bench","bird","cat","dog","horse",
 "sheep","cow","elephant","bear","zebra","giraffe","backpack","umbrella","handbag","tie",
 "suitcase","frisbee","skis","snowboard","sports ball","kite","baseball bat","baseball glove",
 "skateboard","surfboard","tennis racket","bottle","wine glass","cup","fork","knife","spoon",
 "bowl","banana","apple","sandwich","orange","broccoli","carrot","hot dog","pizza","donut",
 "cake","chair","couch","potted plant","bed","dining table","toilet","tv","laptop","mouse",
 "remote","keyboard","cell phone","microwave","oven","toaster","sink","refrigerator","book",
 "clock","vase","scissors","teddy bear","hair drier","toothbrush"]

# ----------------------------------------------------------------------------
# primitives
# ----------------------------------------------------------------------------

# 量化注入钩子（阶段3）：quant_eval.py 设置 QUANT_HOOK = fn(name, arr)->arr。
# None 时为零开销透传，不影响黄金参考原行为。
QUANT_HOOK = None

def _q(name, arr):
    """量化点：卷积输出（激活后）、残差相加结果等存储到内存的张量。"""
    if QUANT_HOOK is not None:
        return QUANT_HOOK(name, arr)
    return arr

def sigmoid(x):
    """float32-stable sigmoid; clip at ±80 (exp(±80) finite, error < 1e-34)."""
    return 1.0 / (1.0 + np.exp(-np.clip(x, -80.0, 80.0)))

def silu(x):
    return x * sigmoid(x)

def im2col(x, kh, kw, s):
    """x: (C,H,W) -> (C*kh*kw, OH*OW), column order (c,ky,kx) matching torch weight flatten."""
    C, H, W = x.shape
    OH, OW = (H - kh) // s + 1, (W - kw) // s + 1
    sc, sh, sw = x.strides
    col = np.lib.stride_tricks.as_strided(
        x, (C, kh, kw, OH, OW), (sc, sh, sw, sh * s, sw * s))
    return np.ascontiguousarray(col).reshape(C * kh * kw, OH * OW), OH, OW

def conv2d(x, w, bias=None, stride=1, pad=0):
    """x: (C,H,W); w: (O,C,kh,kw) torch layout; returns (O,OH,OW)."""
    O, C, kh, kw = w.shape
    if pad:
        x = np.pad(x, ((0, 0), (pad, pad), (pad, pad)))
    col, OH, OW = im2col(x, kh, kw, stride)
    out = w.reshape(O, C * kh * kw) @ col
    if bias is not None:
        out = out + bias[:, None]
    return out.reshape(O, OH, OW)

def bn(x, W, prefix):
    """BatchNorm2d eps=1e-5, x: (C,H,W)."""
    g = W[prefix + ".bn.weight"]; b = W[prefix + ".bn.bias"]
    m = W[prefix + ".bn.running_mean"]; v = W[prefix + ".bn.running_var"]
    inv_std = 1.0 / np.sqrt(v + 1e-5)
    return (x - m[:, None, None]) * inv_std[:, None, None] * g[:, None, None] + b[:, None, None]

def conv_bn(x, W, prefix, k=3, s=1, act=True):
    y = conv2d(x, W[prefix + ".conv.weight"], stride=s, pad=k // 2)
    y = bn(y, W, prefix)
    y = silu(y) if act else y
    return _q(prefix, y)

def dwconv_bn3(x, W, prefix, act=True):
    """Depthwise 3x3 s1 p1 + BN (+SiLU). x: (C,H,W); weight (C,1,3,3)."""
    w = W[prefix + ".conv.weight"]  # (C,1,3,3)
    C, H, Wd = x.shape
    xp = np.pad(x, ((0, 0), (1, 1), (1, 1)))
    out = np.zeros_like(x)
    for ky in range(3):
        for kx in range(3):
            out += w[:, 0, ky, kx][:, None, None] * xp[:, ky:ky + H, kx:kx + Wd]
    y = bn(out, W, prefix)
    y = silu(y) if act else y
    return _q(prefix, y)

def maxpool5(x):
    """5x5 maxpool s1 p2, x: (C,H,W)."""
    C, H, Wd = x.shape
    xp = np.pad(x, ((0, 0), (2, 2), (2, 2)), mode="constant", constant_values=-np.inf)
    out = np.full_like(x, -np.inf)
    for ky in range(5):
        for kx in range(5):
            np.maximum(out, xp[:, ky:ky + H, kx:kx + Wd], out=out)
    return out

def upsample2x(x):
    return np.repeat(np.repeat(x, 2, axis=1), 2, axis=2)

def softmax(a, axis=-1):
    a = a - a.max(axis=axis, keepdims=True)
    e = np.exp(a)
    return e / e.sum(axis=axis, keepdims=True)

# ----------------------------------------------------------------------------
# modules (W = weight dict)
# ----------------------------------------------------------------------------

def bottleneck(x, W, p, shortcut=True):
    y = conv_bn(x, W, p + ".cv1", k=3, s=1)
    y = conv_bn(y, W, p + ".cv2", k=3, s=1)
    return _q(p + ".add", x + y) if shortcut else y

def c3k(x, W, p):
    """C3k: cv3(cat(m(cv1(x)), cv2(x))); m = 2 bottlenecks (shortcut=True)."""
    a = conv_bn(x, W, p + ".cv1", k=1, s=1)
    a = bottleneck(a, W, p + ".m.0", shortcut=True)
    a = bottleneck(a, W, p + ".m.1", shortcut=True)
    b = conv_bn(x, W, p + ".cv2", k=1, s=1)
    return conv_bn(np.concatenate([a, b], axis=0), W, p + ".cv3", k=1, s=1)

def attention(x, W, p, num_heads):
    C, H, Wd = x.shape
    N = H * Wd
    head_dim = C // num_heads
    key_dim = int(head_dim * 0.5)
    scale = key_dim ** -0.5
    qkv = conv_bn(x, W, p + ".attn.qkv", k=1, s=1, act=False)          # (h,H,W)
    t = qkv.reshape(num_heads, key_dim * 2 + head_dim, N)
    q = t[:, :key_dim, :]; k = t[:, key_dim:key_dim * 2, :]; v = t[:, key_dim * 2:, :]
    attn = np.matmul((q * scale).transpose(0, 2, 1), k)                 # (heads,N,N)
    attn = softmax(attn, axis=-1)
    out = np.matmul(v, attn.transpose(0, 2, 1)).reshape(C, H, Wd)       # v @ attn^T
    out = out + dwconv_bn3(v.reshape(C, H, Wd), W, p + ".attn.pe", act=False)
    out = _q(p + ".attn.peadd", out)
    return conv_bn(out, W, p + ".attn.proj", k=1, s=1, act=False)

def psablock(x, W, p, num_heads):
    x = _q(p + ".add_attn", x + attention(x, W, p, num_heads))
    y = conv_bn(x, W, p + ".ffn.0", k=1, s=1, act=True)
    y = conv_bn(y, W, p + ".ffn.1", k=1, s=1, act=False)
    return _q(p + ".add_ffn", x + y)

def c3k2(x, W, li):
    """C3k2 at layer index li; inner-module kind auto-detected from weight keys."""
    p = f"model.{li}"
    y = conv_bn(x, W, p + ".cv1", k=1, s=1)
    c = y.shape[0] // 2
    ys = [y[:c], y[c:]]
    mp = p + ".m.0"
    z = ys[-1]
    if mp + ".cv3.conv.weight" in W:            # C3k
        z = c3k(z, W, mp)
    elif mp + ".1.attn.qkv.conv.weight" in W:   # Sequential(Bottleneck, PSABlock)
        z = bottleneck(z, W, mp + ".0", shortcut=True)
        c_psa = z.shape[0]
        heads = max(c_psa // 64, 1)
        z = psablock(z, W, mp + ".1", heads)
    else:                                        # plain Bottleneck
        z = bottleneck(z, W, mp, shortcut=True)
    ys.append(z)
    return conv_bn(np.concatenate(ys, axis=0), W, p + ".cv2", k=1, s=1)

def sppf(x, W, li):
    p = f"model.{li}"
    y0 = conv_bn(x, W, p + ".cv1", k=1, s=1, act=False)
    y1 = maxpool5(y0); y2 = maxpool5(y1); y3 = maxpool5(y2)
    y = conv_bn(np.concatenate([y0, y1, y2, y3], axis=0), W, p + ".cv2", k=1, s=1, act=True)
    return _q(p + ".add", y + x)

def c2psa(x, W, li):
    p = f"model.{li}"
    y = conv_bn(x, W, p + ".cv1", k=1, s=1)
    c = y.shape[0] // 2
    a, b = y[:c], y[c:]
    b = psablock(b, W, p + ".m.0", max(c // 64, 1))
    return conv_bn(np.concatenate([a, b], axis=0), W, p + ".cv2", k=1, s=1)

# ----------------------------------------------------------------------------
# Detect head
# ----------------------------------------------------------------------------

def make_anchors(feat_sizes=(80, 40, 20), strides=(8, 16, 32)):
    anchors, stride_v = [], []
    for fs, st in zip(feat_sizes, strides):
        gy, gx = np.meshgrid(np.arange(fs) + 0.5, np.arange(fs) + 0.5, indexing="ij")
        anchors.append(np.stack([gx, gy], -1).reshape(-1, 2))
        stride_v.append(np.full((fs * fs,), st, dtype=np.float32))
    return np.concatenate(anchors), np.concatenate(stride_v)

def detect_head(feats, W, taps=None):
    boxes_raw, scores_raw = [], []
    for i, f in enumerate(feats):
        bp = f"model.23.one2one_cv2.{i}"
        y = conv_bn(f, W, bp + ".0", k=3, s=1)
        y = conv_bn(y, W, bp + ".1", k=3, s=1)
        y = conv2d(y, W[bp + ".2.weight"], bias=W[bp + ".2.bias"], stride=1, pad=0)  # (4,H,W)
        y = _q(bp + ".2", y)
        boxes_raw.append(y.reshape(4, -1))
        cp = f"model.23.one2one_cv3.{i}"
        z = dwconv_bn3(f, W, cp + ".0.0", act=True)
        z = conv_bn(z, W, cp + ".0.1", k=1, s=1, act=True)
        z = dwconv_bn3(z, W, cp + ".1.0", act=True)
        z = conv_bn(z, W, cp + ".1.1", k=1, s=1, act=True)
        z = conv2d(z, W[cp + ".2.weight"], bias=W[cp + ".2.bias"], stride=1, pad=0)  # (80,H,W)
        z = _q(cp + ".2", z)
        scores_raw.append(z.reshape(80, -1))
        if taps is not None:
            taps[f"L23_box_{i}"] = y; taps[f"L23_cls_{i}"] = z
    boxes = np.concatenate(boxes_raw, axis=1)   # (4, 8400) l,t,r,b
    logits = np.concatenate(scores_raw, axis=1)  # (80, 8400)
    anchors, strides = make_anchors()
    l, t, r, b = boxes[0], boxes[1], boxes[2], boxes[3]
    ax, ay = anchors[:, 0], anchors[:, 1]
    x1 = (ax - l) * strides; y1 = (ay - t) * strides
    x2 = (ax + r) * strides; y2 = (ay + b) * strides
    boxes_xyxy = np.stack([x1, y1, x2, y2], axis=1)  # (8400,4) in 640 space
    scores = sigmoid(logits).T                        # (8400,80)
    return boxes_xyxy, scores

def postprocess_topk(boxes_xyxy, scores, max_det=300):
    """end2end NMS-free: per-anchor max -> top-k anchors -> flatten -> top-k."""
    na, nc = scores.shape
    k = min(max_det, na)
    amax = scores.max(axis=1)
    sel = np.argpartition(-amax, k - 1)[:k]
    sel = sel[np.argsort(-amax[sel])]                # top-k anchor indices (sorted)
    sub = scores[sel].reshape(-1)                    # (k*nc,)
    k2 = min(max_det, sub.size)
    flat = np.argpartition(-sub, k2 - 1)[:k2]
    flat = flat[np.argsort(-sub[flat])]
    aidx = sel[flat // nc]
    cidx = flat % nc
    out = np.concatenate([boxes_xyxy[aidx], sub[flat][:, None], cidx[:, None].astype(np.float32)], axis=1)
    return out  # (k2, 6): x1,y1,x2,y2,score,cls  in 640 letterbox space

# ----------------------------------------------------------------------------
# preprocessing
# ----------------------------------------------------------------------------

def letterbox(path, imgsz=640):
    img = Image.open(path).convert("RGB")
    w0, h0 = img.size
    r = min(imgsz / h0, imgsz / w0)
    nw, nh = round(w0 * r), round(h0 * r)
    dw, dh = (imgsz - nw) / 2.0, (imgsz - nh) / 2.0
    left, right = round(dw - 0.1), round(dw + 0.1)
    top, bottom = round(dh - 0.1), round(dh + 0.1)
    img_r = img.resize((nw, nh), Image.BILINEAR)
    canvas = Image.new("RGB", (imgsz, imgsz), (114, 114, 114))
    canvas.paste(img_r, (left, top))
    x = np.asarray(canvas, dtype=np.float32) / 255.0
    x = x.transpose(2, 0, 1).copy()          # CHW
    meta = dict(r=r, left=left, top=top, w0=w0, h0=h0)
    return x, meta, img

def unmap_boxes(dets, meta):
    """(N,6) in 640 letterbox space -> original image coords, clipped."""
    out = dets.copy()
    out[:, 0] = (out[:, 0] - meta["left"]) / meta["r"]
    out[:, 2] = (out[:, 2] - meta["left"]) / meta["r"]
    out[:, 1] = (out[:, 1] - meta["top"]) / meta["r"]
    out[:, 3] = (out[:, 3] - meta["top"]) / meta["r"]
    out[:, [0, 2]] = np.clip(out[:, [0, 2]], 0, meta["w0"] - 1)
    out[:, [1, 3]] = np.clip(out[:, [1, 3]], 0, meta["h0"] - 1)
    return out

# ----------------------------------------------------------------------------
# whole-model predict
# ----------------------------------------------------------------------------

def load_weights(path=NPZ):
    z = np.load(path)
    return {k: z[k] for k in z.files}

def forward_all(x, W, taps=None):
    """Full model; x: (3,640,640). Returns (boxes_xyxy, scores) in 640 space."""
    def tap(name, arr):
        if taps is not None:
            taps[name] = arr
    if taps is not None:
        taps["input"] = x
    def T(i, inp, outp):
        tap(f"L{i}_in", inp); tap(f"L{i}_out", outp)
    y = conv_bn(x, W, "model.0", k=3, s=2);  T(0, x, y);  x = y
    y = conv_bn(x, W, "model.1", k=3, s=2);  T(1, x, y);  x = y
    y = c3k2(x, W, 2);                       T(2, x, y);  x = y
    y = conv_bn(x, W, "model.3", k=3, s=2);  T(3, x, y);  x = y
    x4 = c3k2(x, W, 4);                      T(4, x, x4)
    y = conv_bn(x4, W, "model.5", k=3, s=2); T(5, x4, y); x = y
    x6 = c3k2(x, W, 6);                      T(6, x, x6)
    y = conv_bn(x6, W, "model.7", k=3, s=2); T(7, x6, y); x = y
    y = c3k2(x, W, 8);                       T(8, x, y);  x = y
    x9 = sppf(x, W, 9);                      T(9, x, x9)
    x10 = c2psa(x9, W, 10);                  T(10, x9, x10)
    i13 = np.concatenate([upsample2x(x10), x6], axis=0)
    x13 = c3k2(i13, W, 13);                  T(13, i13, x13)
    i16 = np.concatenate([upsample2x(x13), x4], axis=0)
    x16 = c3k2(i16, W, 16);                  T(16, i16, x16)
    x17 = conv_bn(x16, W, "model.17", k=3, s=2)
    i19 = np.concatenate([x17, x13], axis=0)
    x19 = c3k2(i19, W, 19);                  T(19, i19, x19)
    x20 = conv_bn(x19, W, "model.20", k=3, s=2)
    i22 = np.concatenate([x20, x10], axis=0)
    x22 = c3k2(i22, W, 22);                  T(22, i22, x22)
    if taps is not None:
        taps["L23_in_0"], taps["L23_in_1"], taps["L23_in_2"] = x16, x19, x22
    return detect_head([x16, x19, x22], W, taps)

def predict(img_path, W, conf_thres=0.25, taps=None):
    x, meta, img = letterbox(img_path)
    boxes, scores = forward_all(x, W, taps)
    dets640 = postprocess_topk(boxes, scores, 300)
    dets = unmap_boxes(dets640, meta)
    dets = dets[dets[:, 4] >= conf_thres]
    return dets, img

def annotate(img, dets, out_path):
    im = img.copy()
    dr = ImageDraw.Draw(im)
    colors = {"bus": (255, 56, 56), "person": (56, 168, 255)}
    for x1, y1, x2, y2, sc, ci in dets:
        name = COCO80[int(ci)]
        col = colors.get(name, (255, 200, 40))
        dr.rectangle([x1, y1, x2, y2], outline=col, width=3)
        dr.text((x1 + 2, max(y1 - 12, 0)), f"{name} {sc:.2f}", fill=col)
    im.save(out_path, quality=92)

def main():
    t0 = time.time()
    W = load_weights()
    print(f"weights loaded: {len(W)} tensors, {time.time()-t0:.1f}s")
    for name in ("bus.jpg", "zidane.jpg"):
        path = os.path.join(ASSETS, name)
        t1 = time.time()
        dets, img = predict(path, W)
        dt = time.time() - t1
        print(f"\n=== {name} ({img.size[0]}x{img.size[1]}) — {len(dets)} dets conf>=0.25, {dt:.1f}s ===")
        print(f"{'cls':>4s} {'name':<14s} {'conf':>6s}  x1     y1     x2     y2")
        for x1, y1, x2, y2, sc, ci in dets:
            print(f"{int(ci):>4d} {COCO80[int(ci)]:<14s} {sc:6.3f}  {x1:6.1f} {y1:6.1f} {x2:6.1f} {y2:6.1f}")
        annotate(img, dets, os.path.join(HERE, name.replace(".jpg", "_pred.jpg")))
    print("\nannotated saved: bus_pred.jpg, zidane_pred.jpg")

if __name__ == "__main__":
    main()
