# -*- coding: utf-8 -*-
"""
dump_intermediates.py — run bus.jpg through golden_np and dump every layer's
input/output as .npy for C-port alignment, plus per-tensor stats.
"""
import os, json
import numpy as np
import golden_np as G

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "intermediates")
os.makedirs(OUT, exist_ok=True)

BUS = os.path.join(G.ASSETS, "bus.jpg")

def stats(a):
    return {"shape": list(a.shape), "mean": float(a.mean()), "std": float(a.std()),
            "min": float(a.min()), "max": float(a.max()),
            "absmax": float(np.abs(a).max())}

def main():
    W = G.load_weights()
    x, meta, img = G.letterbox(BUS)
    taps = {}
    boxes_xyxy, scores = G.forward_all(x, W, taps)
    dets640 = G.postprocess_topk(boxes_xyxy, scores, 300)
    dets = G.unmap_boxes(dets640, meta)

    extra = {
        "decode_boxes_xyxy_640": boxes_xyxy.astype(np.float32),   # (8400,4)
        "decode_scores_640": scores.astype(np.float32),           # (8400,80)
        "dets640_top300": dets640.astype(np.float32),             # (300,6)
        "dets_orig_coords": dets.astype(np.float32),              # (<=300,6)
    }
    all_t = dict(taps)
    all_t.update(extra)

    table = []
    total_bytes = 0
    for name, arr in all_t.items():
        a = np.ascontiguousarray(arr, dtype=np.float32)
        np.save(os.path.join(OUT, name + ".npy"), a)
        s = stats(a)
        s["name"] = name
        s["npy_bytes"] = a.nbytes
        total_bytes += a.nbytes
        table.append(s)

    with open(os.path.join(OUT, "meta.json"), "w") as f:
        json.dump({"letterbox": meta, "orig_size": [img.size[0], img.size[1]]}, f, indent=1)
    with open(os.path.join(OUT, "stats.json"), "w") as f:
        json.dump(table, f, indent=1)

    print(f"{'name':<24s} {'shape':<20s} {'mean':>10s} {'std':>10s} {'min':>10s} {'max':>10s}")
    for s in table:
        print(f"{s['name']:<24s} {str(s['shape']):<20s} {s['mean']:>10.4f} {s['std']:>10.4f} "
              f"{s['min']:>10.3f} {s['max']:>10.3f}")
    print(f"\nsaved {len(table)} npy files to intermediates/ ({total_bytes/1e6:.1f} MB)")

if __name__ == "__main__":
    main()
