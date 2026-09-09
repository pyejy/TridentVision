# quant_sens.py — 任务4: 逐层敏感度分析（每次只量化一层 W8A8 per-tensor）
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
SCALES = load_scales("absmax")
POINTS_BY_LAYER = {}
for p in SCALES:
    POINTS_BY_LAYER.setdefault(layer_of(p), []).append(p)
CONVS_BY_LAYER = {}
for p in folded_convs(FW):
    CONVS_BY_LAYER.setdefault(layer_of(p), []).append(p)

IMG_PAIR = [IMAGES[0], IMAGES[1]]   # bus, zidane

# fp32 基准
install_folded(FW)
base = {}
for short, path, _ in IMG_PAIR:
    base[short] = forward_quant(W, path, None)
    print(f"[base] {short}: {len(base[short]['dets'])} dets")

rows = []
LAYERS = sorted(set(list(CONVS_BY_LAYER.keys()) + [23]))
for li in LAYERS:
    # 权重：只量化第 li 层（per-tensor int8），bias 保持 fp32
    FWq = dict(FW)
    for p in CONVS_BY_LAYER.get(li, []):
        FWq[p + ".w"], _ = quantize_weight_arr(FW[p + ".w"], "pt", 8)
    Wq = dict(W)
    if li == 23:
        for k in HEAD_KEYS:
            Wq[k], _ = quantize_weight_arr(W[k], "pt", 8)
    install_folded(FWq)
    # 激活：只量化第 li 层的点
    bits_map = {p: 8 for p in POINTS_BY_LAYER.get(li, [])}
    hook = make_act_hook(SCALES, bits_map, default_bits=32)

    rec = {"layer": li}
    for short, path, _ in IMG_PAIR:
        r = forward_quant(Wq, path, hook)
        s_t, b_t = score_box_diff(base[short], r)
        mt = match_dets(base[short]["dets"], r["dets"])
        rec[short] = dict(score_t=s_t, box_t=b_t,
                          n_ref=mt["n_ref"], n_got=mt["n_got"], n_match=mt["n_match"],
                          det_score_max=mt["score_max"], det_box_max=mt["box_max"])
    smax = max(rec[s]["score_t"] for s, _, _ in IMG_PAIR)
    bmax = max(rec[s]["box_t"] for s, _, _ in IMG_PAIR)
    rows.append([li, f'{smax:.6g}', f'{bmax:.6g}',
                 rec["bus"]["n_ref"], rec["bus"]["n_got"], rec["bus"]["n_match"],
                 f'{rec["bus"]["det_score_max"]:.6g}', f'{rec["bus"]["det_box_max"]:.6g}',
                 rec["zidane"]["n_ref"], rec["zidane"]["n_got"], rec["zidane"]["n_match"],
                 f'{rec["zidane"]["det_score_max"]:.6g}', f'{rec["zidane"]["det_box_max"]:.6g}'])
    print(f"[sens] layer {li:2d}: score_t_maxdiff={smax:.4g} box_t_maxdiff={bmax:.4g} "
          f"bus {rec['bus']['n_match']}/{rec['bus']['n_ref']} zidane {rec['zidane']['n_match']}/{rec['zidane']['n_ref']}")

install_folded(FW)   # 恢复 fp32
# 按 score 张量最大偏差降序写 CSV
rows.sort(key=lambda r: -float(r[1]))
csv_path = os.path.join(D, "quant_sensitivity.csv")
with open(csv_path, "w", newline="", encoding="utf-8-sig") as f:
    wr = csv.writer(f)
    wr.writerow(["layer", "score_tensor_maxdiff", "box_tensor_maxdiff",
                 "bus_n_ref", "bus_n_got", "bus_n_match", "bus_det_score_maxdiff", "bus_det_box_maxdiff",
                 "zidane_n_ref", "zidane_n_got", "zidane_n_match", "zidane_det_score_maxdiff", "zidane_det_box_maxdiff"])
    wr.writerows(rows)
print(f"[sens] wrote {csv_path}")
print("\nTOP10 敏感层（按 score 张量偏差）:")
for r in rows[:10]:
    print(f"  layer {r[0]:2d}  score_maxdiff={r[1]:>10s}  box_maxdiff={r[2]:>10s}")
