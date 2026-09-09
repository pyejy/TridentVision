# quant_lut.py — 阶段3b: sigmoid / SiLU / exp LUT 定点标定（分阶段运行）
# 用法: python quant_lut.py scan1 | scan2 | final
#   scan1: 输入域实测(7图) + fp32/S3基线 + sigmoid/exp 独立扫描
#   scan2: SiLU 扫描（单表宽域 / 两档域）——逐点 LUT 注入，较慢
#   final: 叠加选定配置端到端验证(7图) + 阈值边界分析 + 生成 .mem 表文件
import os, sys, json, csv, math
import numpy as np

D = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, D)
import golden_np as G
from quant_lib import (IMAGES, build_folded, plain_head_weight_keys, install_folded,
                       forward_quant, folded_convs, layer_of, load_scales,
                       make_act_hook, quantize_weight_arr, match_dets, iou)

STAGE = sys.argv[1] if len(sys.argv) > 1 else "scan1"
SENS = {0, 1, 2, 4, 9, 13, 16, 19, 23}   # S3 敏感层（A16）

ORIG_SIGMOID = G.sigmoid
ORIG_SILU = G.silu
ORIG_SOFTMAX = G.softmax

def exact_sigmoid(x):
    return 1.0 / (1.0 + np.exp(-np.clip(x, -80.0, 80.0)))
def exact_silu(x):
    return x * exact_sigmoid(x)

# ----------------------------------------------------------------------------
# LUT 模型
#  pwlin: 精确模型（表项 y 定点舍入 + 增量 dy 定点舍入），用于独立误差扫描
#  fast_lut: np.interp 快速模型（表项 y 定点舍入；dy 舍入误差 ≤dy_q/2，单独给解析上界）
# ----------------------------------------------------------------------------
def pwlin(func, x_min, x_max, n_seg, y_q, dy_q):
    xs = np.linspace(x_min, x_max, n_seg + 1)
    ys = np.round(func(xs) / y_q) * y_q
    dys = np.round((ys[1:] - ys[:-1]) / dy_q) * dy_q
    def f(x):
        xc = np.clip(x, x_min, x_max)
        t = (xc - x_min) / (x_max - x_min) * n_seg
        i = np.minimum(t.astype(np.int64), n_seg - 1)
        return ys[i] + (t - i) * dys[i]
    f.tab = (xs, ys, dys)
    return f

def fast_lut(func, x_min, x_max, n_seg, y_q):
    xs = np.linspace(x_min, x_max, n_seg + 1)
    ys = np.round(func(xs) / y_q) * y_q
    def f(x):
        return np.interp(np.asarray(x, dtype=np.float64), xs, ys)
    f.tab = (xs, ys, None)
    return f

def maxerr(func, f, x_min, x_max, n=200001):
    g = np.linspace(x_min, x_max, n)
    return float(np.abs(func(g) - f(g)).max())

# ----------------------------------------------------------------------------
# 权重与 S3 激活钩子
# ----------------------------------------------------------------------------
W = G.load_weights(os.path.join(D, "yolo26m_weights.npz"))
FW = build_folded(W)
HEAD_KEYS = plain_head_weight_keys(W)
FCONV = folded_convs(FW)

def build_s3():
    FWq = {}
    for p in FCONV:
        FWq[p + ".w"], _ = quantize_weight_arr(FW[p + ".w"], "pc", 8)
        FWq[p + ".b"] = FW[p + ".b"]
    Wq = dict(W)
    for k in HEAD_KEYS:
        Wq[k], _ = quantize_weight_arr(W[k], "pc", 8)
    return FWq, Wq

FWq, Wq = build_s3()
SCALES8 = load_scales("absmax")
S3_HOOK = make_act_hook(SCALES8, {p: 16 for p in SCALES8 if layer_of(p) in SENS}, 8)
PENDING = None

def silu_wrap(x):
    global PENDING
    PENDING = x
    return exact_silu(x)

def run_e2e(sig_lut=None, silu_w=None, silu_o=None, exp_lut=None, imgs=("bus", "zidane")):
    """在 S3 量化方案上叠加 LUT；None = 该函数保持精确。"""
    global PENDING
    G.sigmoid = sig_lut if sig_lut else ORIG_SIGMOID
    G.silu = silu_wrap
    if exp_lut:
        def sm(a, axis=-1):
            a = a - a.max(axis=axis, keepdims=True)
            e = exp_lut(a)
            return e / e.sum(axis=axis, keepdims=True)
        G.softmax = sm
    def hook(name, arr):
        global PENDING
        if PENDING is not None:
            f = silu_w if layer_of(name) in SENS else (silu_o if silu_o else silu_w)
            if f is not None:
                arr = f(PENDING)
            PENDING = None
        return S3_HOOK(name, arr)
    out = {}
    for short, path, _ in IMAGES:
        if short in imgs:
            out[short] = forward_quant(Wq, path, hook)
    G.sigmoid = ORIG_SIGMOID; G.silu = ORIG_SILU; G.softmax = ORIG_SOFTMAX
    return out

def get_ref():
    """fp32 参考（bus/zidane）。"""
    install_folded(FW)
    r = {}
    for short, path, _ in IMAGES[:2]:
        r[short] = forward_quant(W, path, None)
    install_folded(FWq)
    return r

def find_unmatched(rd, gd, iou_th=0.5, conf=0.25):
    rd = rd[rd[:, 4] >= conf]; gd = gd[gd[:, 4] >= conf]
    used = np.zeros(len(gd), bool); out = []
    for r in rd:
        best, bi = 0.0, -1
        for j in range(len(gd)):
            if used[j] or int(gd[j, 5]) != int(r[5]):
                continue
            v = iou(r[:4], gd[j, :4])
            if v > best:
                best, bi = v, j
        if best >= iou_th and bi >= 0:
            used[bi] = True
        else:
            out.append([int(r[5]), round(float(r[4]), 4), [round(float(v), 1) for v in r[:4]]])
    return out

def eval_cfg(ref, base, name, **kw):
    cur = run_e2e(**kw)
    row = {"cfg": name}
    for s in ("bus", "zidane"):
        m = match_dets(ref[s]["dets"], cur[s]["dets"])
        g = match_dets(base[s]["dets"], cur[s]["dets"])
        row[s] = dict(match=f'{m["n_match"]}/{m["n_ref"]}', score_vs_fp32=m["score_max"],
                      box_vs_fp32=m["box_max"], score_inc=g["score_max"], box_inc=g["box_max"],
                      unmatched=find_unmatched(ref[s]["dets"], cur[s]["dets"]))
    print(f"[scan] {name:22s} bus {row['bus']['match']} inc_s={row['bus']['score_inc']:.4f} "
          f"inc_b={row['bus']['box_inc']:.3f} | zidane {row['zidane']['match']} "
          f"inc_s={row['zidane']['score_inc']:.4f} inc_b={row['zidane']['box_inc']:.3f}", flush=True)
    return row

def append_scan(rows):
    path = os.path.join(D, "quant_lut_scan.csv")
    new = not os.path.exists(path)
    with open(path, "a", newline="", encoding="utf-8-sig") as f:
        wr = csv.writer(f)
        if new:
            wr.writerow(["func", "segments", "domain", "standalone_maxerr", "dy_round_bound",
                         "bus_match", "bus_score_inc", "bus_box_inc",
                         "zidane_match", "zidane_score_inc", "zidane_box_inc",
                         "bus_score_vs_fp32", "zidane_score_vs_fp32", "unmatched_detail"])
        for func, n, dom, e, dyb, r in rows:
            un = r["bus"]["unmatched"] + r["zidane"]["unmatched"]
            wr.writerow([func, n, dom, f"{e:.3e}", f"{dyb:.2e}",
                         r["bus"]["match"], f'{r["bus"]["score_inc"]:.4f}', f'{r["bus"]["box_inc"]:.3f}',
                         r["zidane"]["match"], f'{r["zidane"]["score_inc"]:.4f}', f'{r["zidane"]["box_inc"]:.3f}',
                         f'{r["bus"]["score_vs_fp32"]:.4f}', f'{r["zidane"]["score_vs_fp32"]:.4f}',
                         json.dumps(un, ensure_ascii=False) if un else ""])
    print(f"[scan] appended {len(rows)} rows -> quant_lut_scan.csv", flush=True)

def load_ranges():
    with open(os.path.join(D, "quant_lut_ranges.json")) as f:
        return json.load(f)

SEGS = [16, 32, 64, 128, 256]

# ============================================================================
if STAGE == "scan1":
    # ---------- 输入域实测（7 图 fp32） ----------
    meas = {"silu": {}, "logit": {}, "exp_min": 0.0}
    def silu_rec(x):
        global PENDING
        PENDING = x
        return exact_silu(x)
    def softmax_rec(a, axis=-1):
        a = a - a.max(axis=axis, keepdims=True)
        meas["exp_min"] = min(meas["exp_min"], float(a.min()))
        e = np.exp(a)
        return e / e.sum(axis=axis, keepdims=True)
    def act_rec(name, arr):
        global PENDING
        li = layer_of(name)
        if PENDING is not None:
            d = meas["silu"].setdefault(li, [1e30, -1e30])
            d[0] = min(d[0], float(PENDING.min())); d[1] = max(d[1], float(PENDING.max()))
            PENDING = None
        if "one2one_cv3" in name and name.endswith(".2"):
            d = meas["logit"].setdefault(name, [1e30, -1e30])
            d[0] = min(d[0], float(arr.min())); d[1] = max(d[1], float(arr.max()))
        return arr

    install_folded(FW)
    G.silu = silu_rec; G.softmax = softmax_rec
    for short, path, _ in IMAGES:
        forward_quant(W, path, act_rec)
        print(f"[range] {short} done", flush=True)
    G.silu = ORIG_SILU; G.softmax = ORIG_SOFTMAX

    sens_max = max(v[1] for li, v in meas["silu"].items() if li in SENS)
    sens_min = min(v[0] for li, v in meas["silu"].items() if li in SENS)
    ord_max = max(v[1] for li, v in meas["silu"].items() if li not in SENS)
    ord_min = min(v[0] for li, v in meas["silu"].items() if li not in SENS)
    logit_abs = max(max(abs(v[0]), abs(v[1])) for v in meas["logit"].values())
    exp_min = meas["exp_min"]
    print(f"[range] SiLU 输入: 敏感层 [{sens_min:.2f},{sens_max:.2f}]  普通层 [{ord_min:.2f},{ord_max:.2f}]")
    print(f"[range] cls logits absmax={logit_abs:.2f};  softmax exp 输入下界={exp_min:.2f}")

    def pow2_width(v):
        return 2 ** math.ceil(math.log2(v))
    SIG_DOM = (-8.0, 8.0)
    SILU_W_DOM = (-8.0, -8.0 + pow2_width(sens_max + 8.0))
    SILU_O_DOM = (-8.0, -8.0 + pow2_width(ord_max + 8.0))
    EXP_DOM = (-pow2_width(abs(exp_min)), 0.0)
    print(f"[range] LUT 域: sigmoid {SIG_DOM}; silu_wide {SILU_W_DOM}; silu_ord {SILU_O_DOM}; exp {EXP_DOM}")
    with open(os.path.join(D, "quant_lut_ranges.json"), "w") as f:
        json.dump(dict(silu_sens=[sens_min, sens_max], silu_ord=[ord_min, ord_max],
                       logit_absmax=logit_abs, exp_min=exp_min,
                       sig_dom=SIG_DOM, silu_w_dom=SILU_W_DOM, silu_o_dom=SILU_O_DOM,
                       exp_dom=EXP_DOM), f, indent=1)

    # ---------- 基线 ----------
    ref = get_ref()
    base = run_e2e()
    for s in ("bus", "zidane"):
        m = match_dets(ref[s]["dets"], base[s]["dets"])
        print(f"[base] S3 无 LUT {s}: {m['n_match']}/{m['n_ref']} score_max={m['score_max']:.4f} box_max={m['box_max']:.3f}")

    # ---------- sigmoid 扫描 ----------
    rows = []
    print("--- sigmoid 扫描 (域 ±8, y Q0.16, dy Q1.15) ---")
    for n in SEGS:
        lut = pwlin(exact_sigmoid, *SIG_DOM, n, 2**-16, 2**-15)
        e = maxerr(exact_sigmoid, lut, *SIG_DOM)
        fl = fast_lut(exact_sigmoid, *SIG_DOM, n, 2**-16)
        r = eval_cfg(ref, base, f"sigmoid_{n}seg", sig_lut=fl)
        rows.append(["sigmoid", n, "[-8,8]", e, 2**-16, r])
    # ---------- exp 扫描 ----------
    print("--- exp 扫描 (softmax, y Q0.16, dy Q1.15) ---")
    for n in SEGS:
        lut = pwlin(np.exp, *EXP_DOM, n, 2**-16, 2**-15)
        e = maxerr(np.exp, lut, *EXP_DOM)
        fl = fast_lut(np.exp, *EXP_DOM, n, 2**-16)
        r = eval_cfg(ref, base, f"exp_{n}seg", exp_lut=fl)
        rows.append(["exp", n, str(EXP_DOM), e, 2**-16, r])
    append_scan(rows)

# ============================================================================
elif STAGE == "scan2":
    # （历史保留：宽域均匀表方案，已被 scan2b 的 [-8,8]+延拓方案取代；
    #   结果见 quant_lut_scan.csv —— 宽域表 Δ≥1 时插值系统偏差逐层累积导致崩溃）
    R = load_ranges()
    SILU_W_DOM = tuple(R["silu_w_dom"]); SILU_O_DOM = tuple(R["silu_o_dom"])
    ref = get_ref()
    base = run_e2e()
    rows = []
    print(f"--- SiLU 单表宽域扫描 域={SILU_W_DOM} (y Q9.7, dy Q9.7) ---")
    for n in SEGS:
        lut = pwlin(exact_silu, *SILU_W_DOM, n, 2**-7, 2**-7)
        e = maxerr(exact_silu, lut, *SILU_W_DOM)
        fl = fast_lut(exact_silu, *SILU_W_DOM, n, 2**-7)
        r = eval_cfg(ref, base, f"silu_wide_{n}seg", silu_w=fl)
        rows.append(["silu_wide", n, str(SILU_W_DOM), e, 2**-8, r])
    print(f"--- SiLU 两档域扫描: 宽域128段固定 + 普通域={SILU_O_DOM} (y Q8.8, dy Q8.8) ---")
    silu_w128 = fast_lut(exact_silu, *SILU_W_DOM, 128, 2**-7)
    for n in SEGS:
        lut = pwlin(exact_silu, *SILU_O_DOM, n, 2**-8, 2**-8)
        e = maxerr(exact_silu, lut, *SILU_O_DOM)
        fl = fast_lut(exact_silu, *SILU_O_DOM, n, 2**-8)
        r = eval_cfg(ref, base, f"silu_2tier_o{n}", silu_w=silu_w128, silu_o=fl)
        rows.append(["silu_2tier", n, str(SILU_O_DOM), e, 2**-9, r])
    append_scan(rows)

# ============================================================================
elif STAGE == "scan2b":
    # SiLU 重设计：LUT 域 [-8,8] + 恒等/钳零延拓（x>8→x, x<-8→0，延拓误差≤0.0027）
    # 一张表服务全部层（敏感/普通同域）；表项 signed Q5.11。
    def silu_ext_lut(n_seg, y_q=2**-11):
        xs = np.linspace(-8.0, 8.0, n_seg + 1)
        ys = np.round(exact_silu(xs) / y_q) * y_q
        def f(x):
            xi = np.asarray(x, dtype=np.float64)
            return np.where(xi > 8.0, xi, np.where(xi < -8.0, 0.0, np.interp(xi, xs, ys)))
        f.tab = (xs, ys, None)
        return f
    def silu_ext_maxerr(n_seg, y_q=2**-11):
        xs = np.linspace(-8.0, 8.0, n_seg + 1)
        ys = np.round(exact_silu(xs) / y_q) * y_q
        dys = np.round((ys[1:] - ys[:-1]) / y_q) * y_q
        g = np.concatenate([np.linspace(-300, -8, 20001), np.linspace(-8, 8, 200001),
                            np.linspace(8, 250, 20001)])
        t = np.clip((g + 8.0) / 16.0 * n_seg, 0, n_seg - 1e-12)
        i = t.astype(np.int64)
        lut = np.where(g > 8.0, g, np.where(g < -8.0, 0.0, ys[i] + (t - i) * dys[i]))
        return float(np.abs(exact_silu(g) - lut).max())

    ref = get_ref()
    base = run_e2e()
    rows = []
    print("--- SiLU [-8,8]+延拓 扫描 (y/dy signed Q5.11) ---")
    for n in SEGS:
        e = silu_ext_maxerr(n)
        fl = silu_ext_lut(n)
        r = eval_cfg(ref, base, f"silu_ext_{n}seg", silu_w=fl, silu_o=fl)
        rows.append(["silu_ext", n, "[-8,8]+ext", e, 2**-12, r])
    append_scan(rows)

# ============================================================================
elif STAGE == "scan2c":
    # SiLU 18-bit 表项（Q6.13）最小化扫描：域 [-8,x_hi] + 恒等/钳零延拓
    def silu_ext_lut(n_seg, x_hi, y_q=2**-13):
        xs = np.linspace(-8.0, x_hi, n_seg + 1)
        ys = np.round(exact_silu(xs) / y_q) * y_q
        def f(x):
            xi = np.asarray(x, dtype=np.float64)
            return np.where(xi > x_hi, xi, np.where(xi < -8.0, 0.0, np.interp(xi, xs, ys)))
        return f
    def silu_ext_maxerr(n_seg, x_hi, y_q=2**-13):
        xs = np.linspace(-8.0, x_hi, n_seg + 1)
        ys = np.round(exact_silu(xs) / y_q) * y_q
        dys = np.round((ys[1:] - ys[:-1]) / y_q) * y_q
        g = np.concatenate([np.linspace(-300, -8, 20001), np.linspace(-8, x_hi, 200001),
                            np.linspace(x_hi, 250, 20001)])
        t = np.clip((g + 8.0) / (x_hi + 8.0) * n_seg, 0, n_seg - 1e-12)
        i = t.astype(np.int64)
        lut = np.where(g > x_hi, g, np.where(g < -8.0, 0.0, ys[i] + (t - i) * dys[i]))
        return float(np.abs(exact_silu(g) - lut).max())

    ref = get_ref()
    base = run_e2e()
    rows = []
    print("--- SiLU [-8,x_hi]+延拓 Q6.13(18bit) 扫描 ---")
    for x_hi, n in [(24.0, 64), (24.0, 128), (24.0, 256), (8.0, 128), (8.0, 256)]:
        e = silu_ext_maxerr(n, x_hi)
        fl = silu_ext_lut(n, x_hi)
        r = eval_cfg(ref, base, f"siluQ13_{x_hi:g}_{n}seg", silu_w=fl, silu_o=fl)
        rows.append(["silu_ext_Q13", n, f"[-8,{x_hi:g}]+ext", e, 2**-14, r])
    append_scan(rows)

# ============================================================================
elif STAGE == "final":
    # 选定配置（依据 quant_lut_scan.csv + Q13 最小化实验）：
    #   sigmoid: [-8,8]   32 段, y Q0.16, dy Q1.15
    #   silu   : [-8,24] 256 段, y/dy signed Q6.13 (18bit, BRAM 原生), x>24 恒等, x<-8 钳零
    #   exp    : [-64,0] 128 段, y Q0.16, dy Q1.15
    SIG_N, SIL_N, SIL_HI, EXP_N, EXP_LO = 32, 256, 24.0, 128, -64.0

    def sig_lut_f():
        xs = np.linspace(-8.0, 8.0, SIG_N + 1)
        ys = np.round(exact_sigmoid(xs) / 2**-16) * 2**-16
        return lambda x: np.interp(np.asarray(x, np.float64), xs, ys)
    def silu_lut_f():
        xs = np.linspace(-8.0, SIL_HI, SIL_N + 1)
        ys = np.round(exact_silu(xs) / 2**-13) * 2**-13
        def f(x):
            xi = np.asarray(x, np.float64)
            return np.where(xi > SIL_HI, xi, np.where(xi < -8.0, 0.0, np.interp(xi, xs, ys)))
        return f
    def exp_lut_f():
        xs = np.linspace(EXP_LO, 0.0, EXP_N + 1)
        ys = np.round(np.exp(xs) / 2**-16) * 2**-16
        return lambda x: np.interp(np.asarray(x, np.float64), xs, ys)

    SIG_LUT, SIL_LUT, EXP_LUT = sig_lut_f(), silu_lut_f(), exp_lut_f()

    ref = get_ref()
    base = run_e2e()
    # 选定 silu 配置的独立误差（含延拓区，实测）
    def silu_chosen_maxerr():
        xs = np.linspace(-8.0, SIL_HI, SIL_N + 1)
        ys = np.round(exact_silu(xs) / 2**-13) * 2**-13
        dys = np.round((ys[1:] - ys[:-1]) / 2**-13) * 2**-13
        g = np.concatenate([np.linspace(-300, -8, 20001), np.linspace(-8, SIL_HI, 200001),
                            np.linspace(SIL_HI, 250, 20001)])
        t = np.clip((g + 8.0) / (SIL_HI + 8.0) * SIL_N, 0, SIL_N - 1e-12)
        i = t.astype(np.int64)
        lut = np.where(g > SIL_HI, g, np.where(g < -8.0, 0.0, ys[i] + (t - i) * dys[i]))
        return float(np.abs(exact_silu(g) - lut).max())
    silu_maxerr = silu_chosen_maxerr()
    print(f"[final] silu 选定配置 standalone maxerr = {silu_maxerr:.3e}")
    print("--- 组合配置端到端验证 (sig32 + silu[-8,24]x256Q13 + exp128) ---")
    cur = run_e2e(sig_lut=SIG_LUT, silu_w=SIL_LUT, silu_o=SIL_LUT, exp_lut=EXP_LUT,
                  imgs=[s for s, _, _ in IMAGES])
    final = {}
    for s in ("bus", "zidane"):
        m = match_dets(ref[s]["dets"], cur[s]["dets"])
        g = match_dets(base[s]["dets"], cur[s]["dets"])
        final[s] = dict(m=m, g=g)
        print(f"[final] {s}: {m['n_match']}/{m['n_ref']} vs_fp32 score_max={m['score_max']:.4f} "
              f"box_max={m['box_max']:.3f} | inc score={g['score_max']:.4f} box={g['box_max']:.3f}")

    print("--- 7 图 sanity（检出数 conf>=0.25 + top3） ---")
    sanity = {}
    for s, _, _ in IMAGES:
        d = cur[s]["dets"]; d = d[d[:, 4] >= 0.25]
        top3 = ";".join(f'{int(c)}:{v:.3f}' for c, v in zip(d[:3, 5], d[:3, 4]))
        sanity[s] = dict(n=len(d), top3=top3)
        print(f"[final] {s:9s} n={len(d)} top3={top3}")

    print("--- 阈值边界检出分析（fp32 score 0.25~0.46） ---")
    band_rows = []
    for s in ("bus", "zidane"):
        rd = ref[s]["dets"]; cd = cur[s]["dets"]
        for r in rd[rd[:, 4] >= 0.25]:
            if not (0.25 <= r[4] <= 0.46):
                continue
            best, bv = 0.0, None
            for c in cd:
                if int(c[5]) != int(r[5]):
                    continue
                v = iou(r[:4], c[:4])
                if v > best:
                    best, bv = v, c
            status = "保持" if (bv is not None and best >= 0.5 and bv[4] >= 0.25) else "翻转!"
            band_rows.append([s, int(r[5]), round(float(r[4]), 4),
                              round(float(bv[4]), 4) if bv is not None else None,
                              round(best, 3), status])
            print(f"[band] {s} cls={int(r[5])} fp32={r[4]:.4f} -> lut={float(bv[4]):.4f} (IoU={best:.2f}) {status}")

    # ---------- 生成 .mem 表文件 ----------
    def write_mem(path, vals, total_bits, frac_bits):
        q = np.round(np.asarray(vals) * 2.0**frac_bits).astype(np.int64)
        mask = (1 << total_bits) - 1
        with open(path, "w") as f:
            for v in q:
                f.write(f"{v & mask:0{(total_bits + 3) // 4}X}\n")

    # sigmoid: y Q0.16 (unsigned16), dy signed 16bit ×2^-16 (|dy|≤0.125)
    xs = np.linspace(-8.0, 8.0, SIG_N + 1)
    ys = np.round(exact_sigmoid(xs) / 2**-16) * 2**-16
    write_mem(os.path.join(D, "lut_sigmoid_y.mem"), ys[:-1], 16, 16)
    write_mem(os.path.join(D, "lut_sigmoid_dy.mem"), np.round((ys[1:] - ys[:-1]) / 2**-16) * 2**-16, 16, 16)
    # silu: y/dy signed Q6.13 (18bit)
    xs = np.linspace(-8.0, SIL_HI, SIL_N + 1)
    ys = np.round(exact_silu(xs) / 2**-13) * 2**-13
    write_mem(os.path.join(D, "lut_silu_y.mem"), ys[:-1], 18, 13)
    write_mem(os.path.join(D, "lut_silu_dy.mem"), np.round((ys[1:] - ys[:-1]) / 2**-13) * 2**-13, 18, 13)
    # exp: y Q0.16, dy signed 16bit ×2^-16 (|dy|≤0.394)
    xs = np.linspace(EXP_LO, 0.0, EXP_N + 1)
    ys = np.round(np.exp(xs) / 2**-16) * 2**-16
    write_mem(os.path.join(D, "lut_exp_y.mem"), ys[:-1], 16, 16)
    write_mem(os.path.join(D, "lut_exp_dy.mem"), np.round((ys[1:] - ys[:-1]) / 2**-16) * 2**-16, 16, 16)
    print("[mem] wrote lut_{sigmoid,silu,exp}_{y,dy}.mem")

    # ---------- 记录选定配置与指标 ----------
    chosen = dict(
        sigmoid=dict(domain=[-8, 8], segments=SIG_N, y_fmt="Q0.16 u16", dy_fmt="s16 x2^-16",
                     delta=16.0 / SIG_N),
        silu=dict(domain=[-8, SIL_HI], segments=SIL_N, y_fmt="Q6.13 s18", dy_fmt="Q6.13 s18",
                  delta=(SIL_HI + 8.0) / SIL_N, ext="x>24 passthrough, x<-8 clamp0",
                  standalone_maxerr=silu_maxerr),
        exp=dict(domain=[EXP_LO, 0], segments=EXP_N, y_fmt="Q0.16 u16", dy_fmt="s16 x2^-16",
                 delta=64.0 / EXP_N),
        metrics={s: dict(match=final[s]["m"]["n_match"], n_ref=final[s]["m"]["n_ref"],
                         score_vs_fp32=final[s]["m"]["score_max"], box_vs_fp32=final[s]["m"]["box_max"],
                         score_inc=final[s]["g"]["score_max"], box_inc=final[s]["g"]["box_max"])
                 for s in final},
        sanity=sanity, band=band_rows)
    with open(os.path.join(D, "quant_lut_chosen.json"), "w", encoding="utf-8") as f:
        json.dump(chosen, f, ensure_ascii=False, indent=1)
    print("[final] wrote quant_lut_chosen.json")
