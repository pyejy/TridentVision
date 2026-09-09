# -*- coding: utf-8 -*-
"""check_stage3_rearch.py — REARCH-v1 上板对拍：dump bin vs training/export tb_vectors golden
（镜像 check_stage3.py / tb_net.v check_point 语义；golden 来自 rearch_fixed.exe --dump，
  该 C 与 numpy 整数黄金 83/83 点 bit-exact，故本对拍 = 硅上 vs golden C 直通比对）

用法：python check_stage3_rearch.py
输入：../dumps_rearch/{input_dump,act_dump}.bin
     ../../training/export/sim_net/{points.hex,points_names.txt}
     ../../training/export/tb_vectors/*.hex
"""
import os, struct

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
NET = os.path.join(ROOT, "training", "export", "sim_net")
TBV = os.path.join(ROOT, "training", "export", "tb_vectors")
DUMPS = os.environ.get("CHECK_DUMPS", os.path.join(ROOT, "stage3", "dumps_rearch"))
ACT_BASE = 0x100000          # 激活区起始 256b 字地址
NPTS = 82

def load_points():
    pts = []
    names = [l.strip() for l in open(os.path.join(NET, "points_names.txt")) if l.strip()]
    for line in open(os.path.join(NET, "points.hex")):
        line = line.strip()
        if not line:
            continue
        v = int(line, 16)
        pts.append(dict(idx=len(pts),
                        base=(v >> 464) & 0xFFFFFFFF, flags=(v >> 456) & 0xFF,
                        H=(v >> 432) & 0xFFFF, W=(v >> 416) & 0xFFFF,
                        C=(v >> 400) & 0xFFFF, job=(v >> 384) & 0xFFFF,
                        name=names[len(pts)]))
    assert len(pts) == NPTS, len(pts)
    assert all(p["flags"] == 0 for p in pts), "REARCH 应无 vmap 点"
    return pts

def main():
    pts = load_points()
    seg_in = open(os.path.join(DUMPS, "input_dump.bin"), "rb").read()
    seg_act = open(os.path.join(DUMPS, "act_dump.bin"), "rb").read()

    def read_word16(base, lane16_off):
        if base < ACT_BASE:
            return struct.unpack_from("<H", seg_in, base * 32 + lane16_off)[0]
        return struct.unpack_from("<H", seg_act, (base - ACT_BASE) * 32 + lane16_off)[0]

    n_pass = n_fail = 0
    fails = []
    max_lsb = 0
    for p in pts:
        gold = [int(x, 16) for x in open(os.path.join(TBV, "%s.hex" % p["name"])) if x.strip()]
        assert len(gold) >= p["C"] * p["H"] * p["W"], (p["name"], len(gold))
        bad = 0
        first = []
        for c in range(p["C"]):
            for y in range(p["H"]):
                row_word = p["base"] + (c >> 4) * p["H"] * p["W"] + y * p["W"]
                lane_off = (c & 15) * 2
                for x in range(p["W"]):
                    got = read_word16(row_word + x, lane_off)
                    exp = gold[(c * p["H"] + y) * p["W"] + x]
                    if got != exp:
                        d = abs((got ^ 0x8000) - (exp ^ 0x8000))   # 有符号幅值差（偏移码技巧）
                        if d > max_lsb:
                            max_lsb = d
                        bad += 1
                        if len(first) < 4:
                            first.append("c=%d y=%d x=%d exp=%04x got=%04x" % (c, y, x, exp, got))
        if bad == 0:
            n_pass += 1
        else:
            n_fail += 1
            fails.append((p["name"], bad, p["C"] * p["H"] * p["W"], first, p["job"]))
        print("[POINT] %-36s %s%s" % (p["name"], "PASS" if bad == 0 else
              "FAIL bad=%d/%d" % (bad, p["C"] * p["H"] * p["W"]),
              "" if bad == 0 else " (job %d)" % p["job"]))
    print("=" * 60)
    print("PASS=%d FAIL=%d / %d  (max|Δ|=%d LSB)" % (n_pass, n_fail, NPTS, max_lsb))
    for name, bad, tot, first, job in fails[:6]:
        print("  ---- %s (job %d) bad=%d/%d" % (name, job, bad, tot))
        for s in first:
            print("      " + s)
    if n_fail == 0:
        print("ALL PASS —— REARCH-v1 硅上 96x96 全网（ReLU LUT 版）与 golden C bit 一致")

if __name__ == "__main__":
    main()
