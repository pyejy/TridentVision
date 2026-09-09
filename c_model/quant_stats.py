# quant_stats.py — 任务1: 激活动态范围统计(7图) ; 任务2: 权重量化特性统计
import os, sys, json, csv
import numpy as np

D = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, D)
import golden_np as G
from quant_lib import (IMAGES, build_folded, plain_head_weight_keys, install_folded,
                       forward_quant, StatsHook, folded_convs, layer_of)

W = G.load_weights(os.path.join(D, "yolo26m_weights.npz"))
FW = build_folded(W)                       # BN 折叠权重 {'p.w','p.b'}
install_folded(FW)                         # monkey-patch conv_bn/dwconv_bn3（数学等价）
HEAD_KEYS = plain_head_weight_keys(W)

HEAD_INPUT_POINTS = {"model.16.cv2", "model.19.cv2", "model.22.cv2"}  # 检测头输入层输出点

def note_of(point):
    return "检测头输入" if point in HEAD_INPUT_POINTS else ""

# ---------- 0. 折叠路径等价性自检（bus.jpg vs 阶段1 intermediates） ----------
r0 = forward_quant(W, IMAGES[0][1], None)
ref = np.load(os.path.join(D, "intermediates", "dets640_top300.npy"))
_d = np.abs(ref - r0["dets640"])
s_diff, b_diff = float(_d[:, 4].max()), float(_d[:, :4].max())
print(f"[selfcheck] folded fp32 vs dets640_top300.npy: score maxdiff={s_diff:.3e}, box maxdiff={b_diff:.3e} px")
assert s_diff < 1e-5 and b_diff < 2e-3, "折叠路径与阶段1基准不一致!"

# ---------- 1. 激活统计 ----------
hook = StatsHook()
for short, path, _ in IMAGES:
    hook.cur_img = short
    forward_quant(W, path, hook)
    print(f"[stats] {short} done, hook calls so far={len(hook.rows)}")

# hook.rows: list of (point, image, min, max, absmax, mean, std, p999, p9999)
per = {}   # point -> {image: tuple}
for t in hook.rows:
    per.setdefault(t[0], {})[t[1]] = t
points = sorted(per.keys(), key=lambda p: (layer_of(p), p))
QMAX8 = 127
scales = {"absmax": {}, "p999": {}}

csv_path = os.path.join(D, "quant_act_stats.csv")
with open(csv_path, "w", newline="", encoding="utf-8-sig") as f:
    wr = csv.writer(f)
    wr.writerow(["point", "layer", "image", "min", "max", "absmax", "mean", "std",
                 "p99.9", "p99.99", "note"])
    for p in points:
        for short, _, _ in IMAGES:
            s = per[p].get(short)
            if s is None:
                continue
            wr.writerow([p, layer_of(p), short, f'{s[2]:.6g}', f'{s[3]:.6g}',
                         f'{s[4]:.6g}', f'{s[5]:.6g}', f'{s[6]:.6g}',
                         f'{s[7]:.6g}', f'{s[8]:.6g}', note_of(p)])
        # 跨图 worst-case 汇总行（absmax/p99.9/p99.99 取各图 max；min/max 取极值）
        ts = [per[p][sh] for sh, _, _ in IMAGES if sh in per[p]]
        worst = {"min": min(t[2] for t in ts), "max": max(t[3] for t in ts),
                 "absmax": max(t[4] for t in ts),
                 "p999": max(t[7] for t in ts), "p9999": max(t[8] for t in ts)}
        wr.writerow([p, layer_of(p), "WORST", f'{worst["min"]:.6g}', f'{worst["max"]:.6g}',
                     f'{worst["absmax"]:.6g}', "", "", f'{worst["p999"]:.6g}',
                     f'{worst["p9999"]:.6g}', note_of(p)])
        scales["absmax"][p] = max(worst["absmax"] / QMAX8, 1e-12)
        scales["p999"][p] = max(worst["p999"] / QMAX8, 1e-12)

with open(os.path.join(D, "quant_act_scales.json"), "w") as f:
    json.dump(scales, f, indent=1)
print(f"[stats] wrote {csv_path}, points={len(points)}")

# ---------- 2. 权重特性统计 ----------
rows = []
for p in folded_convs(FW):
    w = FW[p + ".w"]
    ch_abs = np.abs(w).reshape(w.shape[0], -1).max(axis=1) if w.shape[0] > 1 else np.array([np.abs(w).max()])
    cmin, cmax = float(ch_abs.min()), float(ch_abs.max())
    ratio = cmax / max(cmin, 1e-12)
    rows.append([p + ".w", layer_of(p), "folded", f'{np.abs(w).max():.6g}', f'{w.std():.6g}',
                 w.shape[0], f'{cmin:.6g}', f'{cmax:.6g}', f'{ratio:.3g}',
                 "需要per-channel" if ratio > 10 else ""])
for k in HEAD_KEYS:
    w = W[k]
    ch_abs = np.abs(w).reshape(w.shape[0], -1).max(axis=1)
    cmin, cmax = float(ch_abs.min()), float(ch_abs.max())
    ratio = cmax / max(cmin, 1e-12)
    rows.append([k, layer_of(k), "head-plain", f'{np.abs(w).max():.6g}', f'{w.std():.6g}',
                 w.shape[0], f'{cmin:.6g}', f'{cmax:.6g}', f'{ratio:.3g}',
                 "需要per-channel" if ratio > 10 else ""])

wcsv = os.path.join(D, "quant_weight_stats.csv")
with open(wcsv, "w", newline="", encoding="utf-8-sig") as f:
    wr = csv.writer(f)
    wr.writerow(["tensor", "layer", "kind", "absmax", "std", "out_ch",
                 "ch_absmax_min", "ch_absmax_max", "ch_ratio(max/min)", "flag"])
    wr.writerows(rows)
n_flag = sum(1 for r in rows if r[-1])
print(f"[wstats] wrote {wcsv}, tensors={len(rows)}, per-channel needed={n_flag}")

# 控制台摘要：激活范围最大的 TOP15 点
worst_rows = []
for p in points:
    wa = scales["absmax"][p] * QMAX8
    worst_rows.append((wa, p))
worst_rows.sort(reverse=True)
print("\n[stats] 激活 absmax TOP15 (跨图最恶劣):")
for wa, p in worst_rows[:15]:
    print(f"  {p:28s} layer={layer_of(p):2d} absmax={wa:10.3f} {note_of(p)}")
