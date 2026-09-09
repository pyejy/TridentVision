# quant_schemes.py — 任务3: 量化方案对比 S1/S2/S3/S3m/S4 × absmax/p999 × 7图
import os, sys, json, csv
import numpy as np

D = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, D)
import golden_np as G
from quant_lib import (IMAGES, build_folded, plain_head_weight_keys, install_folded,
                       forward_quant, folded_convs, layer_of, load_scales,
                       make_act_hook, quantize_weight_arr, score_box_diff, match_dets)

W = G.load_weights(os.path.join(D, "yolo26m_weights.npz"))
FW = build_folded(W)
HEAD_KEYS = plain_head_weight_keys(W)
FCONV = folded_convs(FW)

# 敏感层（quant_sens.py 结果，score 张量 maxdiff≥0.1）
SENS_FULL = [0, 1, 2, 4, 9, 13, 16, 19, 23]
SENS_MIN = [0, 1, 19, 23]

SCHEMES = [  # (名字, 权重量化模式, 激活默认bit, A16层集合)
    ("S1_W8A8_pt",   "pt", 8,  []),
    ("S2_W8pcA8",    "pc", 8,  []),
    ("S3_S2+A16sens","pc", 8,  SENS_FULL),
    ("S3m_A16min",   "pc", 8,  SENS_MIN),
    ("S4_W8pcA16",   "pc", 16, []),
]

def build_wq(wmode):
    """量化全部折叠权重+bias保持fp32；返回 (FWq, Wq)。"""
    FWq = {}
    for p in FCONV:
        FWq[p + ".w"], _ = quantize_weight_arr(FW[p + ".w"], wmode, 8)
        FWq[p + ".b"] = FW[p + ".b"]
    Wq = dict(W)
    for k in HEAD_KEYS:
        Wq[k], _ = quantize_weight_arr(W[k], wmode, 8)
    return FWq, Wq

# ---------- fp32 基准（7 图） ----------
install_folded(FW)
base = {}
fp32_dump = {}
for short, path, _ in IMAGES:
    base[short] = forward_quant(W, path, None)
    d = base[short]["dets"]
    d = d[d[:, 4] >= 0.25]
    fp32_dump[short] = [[int(c), round(float(s), 4), [round(float(v), 1) for v in b]]
                        for b, s, c in zip(d[:, :4], d[:, 4], d[:, 5])]
    print(f"[base] {short:9s}: {len(base[short]['dets'])} raw, {len(d)} dets(conf>=0.25)")
with open(os.path.join(D, "quant_fp32_baseline.json"), "w", encoding="utf-8") as f:
    json.dump(fp32_dump, f, ensure_ascii=False, indent=1)

# ---------- 方案扫描 ----------
rows = []
for sname, wmode, abits, sens_layers in SCHEMES:
    FWq, Wq = build_wq(wmode)
    install_folded(FWq)
    for skind in ("absmax", "p999"):
        scales = load_scales(skind)
        bits_map = {}
        for li in sens_layers:
            for p in [pt for pt in scales if layer_of(pt) == li]:
                bits_map[p] = 16
        hook = make_act_hook(scales, bits_map, default_bits=abits)
        for short, path, _ in IMAGES:
            r = forward_quant(Wq, path, hook)
            s_t, b_t = score_box_diff(base[short], r)
            mt = match_dets(base[short]["dets"], r["dets"])
            d = r["dets"][r["dets"][:, 4] >= 0.25]
            top3 = ";".join(f'{int(c)}:{sc:.3f}' for c, sc in
                            zip(d[:3, 5], d[:3, 4]))
            mr = mt["n_match"] / mt["n_ref"] if mt["n_ref"] else 1.0
            rows.append([sname, skind, short, mt["n_ref"], mt["n_got"], mt["n_match"],
                         f'{mr:.4f}', f'{mt["score_max"]:.6g}', f'{mt["score_mean"]:.6g}',
                         f'{mt["box_max"]:.6g}', f'{mt["box_mean"]:.6g}',
                         f'{s_t:.6g}', f'{b_t:.6g}', top3])
        print(f"[scheme] {sname:15s} {skind:6s} done")
install_folded(FW)

csv_path = os.path.join(D, "quant_schemes.csv")
with open(csv_path, "w", newline="", encoding="utf-8-sig") as f:
    wr = csv.writer(f)
    wr.writerow(["scheme", "act_scale", "image", "n_ref", "n_got", "n_match", "match_rate",
                 "det_score_maxdiff", "det_score_meandiff", "det_box_maxdiff_px", "det_box_meandiff_px",
                 "tensor_score_maxdiff", "tensor_box_maxdiff", "top3(cls:score)"])
    wr.writerows(rows)
print(f"[schemes] wrote {csv_path}, rows={len(rows)}")

# 控制台摘要：bus+zidane 定量表
print("\n=== bus / zidane 定量摘要（match=IoU≥0.5 同类匹配） ===")
print(f'{"scheme":16s} {"scale":7s} {"img":7s} {"m/ref":6s} {"score_max":>10s} {"box_max_px":>11s} {"tensor_s":>10s}')
for r in rows:
    if r[2] in ("bus", "zidane"):
        print(f'{r[0]:16s} {r[1]:7s} {r[2]:7s} {r[5]}/{r[3]:<4d} {r[7]:>10s} {r[9]:>11s} {r[11]:>10s}')
