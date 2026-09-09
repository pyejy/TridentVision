# -*- coding: utf-8 -*-
"""check_stage3.py — stage-3 上板对拍：dump bin vs tb_vectors golden（镜像 tb_net.v check_point）
用法：python check_stage3.py
输入：../dumps/{input_dump,act_dump}.bin、../../accel/sim/net/{points.hex,points_names.txt,vmap_*.hex}
     ../../yolo26_c/tb_vectors/*.hex
"""
import os, struct

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
NET = os.path.join(ROOT, "accel", "sim", "net")
TBV = os.path.join(ROOT, "yolo26_c", "tb_vectors")
# 线 2 对拍：CHECK_DUMPS=../stage3_hdmi/dumps python check_stage3.py
DUMPS = os.environ.get("CHECK_DUMPS", os.path.join(ROOT, "stage3", "dumps"))
ACT_BASE = 0x100000          # 激活区起始 256b 字地址
NPTS = 134

def load_points():
    pts = []
    names = [l.strip() for l in open(os.path.join(NET, "points_names.txt")) if l.strip()]
    for i, line in enumerate(open(os.path.join(NET, "points.hex"))):
        line = line.strip()
        if not line:
            continue
        v = int(line, 16)
        base  = (v >> 464) & 0xFFFFFFFF
        flags = (v >> 456) & 0xFF
        H     = (v >> 432) & 0xFFFF
        W     = (v >> 416) & 0xFFFF
        C     = (v >> 400) & 0xFFFF
        job   = (v >> 384) & 0xFFFF
        pts.append(dict(idx=len(pts), base=base, flags=flags, H=H, W=W, C=C,
                        job=job, name=names[len(pts)]))
    assert len(pts) == NPTS, len(pts)
    return pts

def main():
    pts = load_points()
    seg_in = open(os.path.join(DUMPS, "input_dump.bin"), "rb").read()
    seg_act = open(os.path.join(DUMPS, "act_dump.bin"), "rb").read()

    def read_word16(base, lane16_off):
        """base: 256b 字地址；lane16_off: lane*16bit 内的 16b 值（小端）"""
        if base < ACT_BASE:
            off = base * 32 + lane16_off
            return struct.unpack_from("<H", seg_in, off)[0]
        off = (base - ACT_BASE) * 32 + lane16_off
        return struct.unpack_from("<H", seg_act, off)[0]

    n_pass = n_fail = 0
    fails = []
    for p in pts:
        gold = [int(x, 16) for x in open(os.path.join(TBV, "%s.hex" % p["name"])) if x.strip()]
        assert len(gold) >= p["C"] * p["H"] * p["W"], (p["name"], len(gold))
        vmap = None
        if p["flags"] & 1:
            vmap = [int(x, 16) for x in open(os.path.join(NET, "vmap_%04d.hex" % p["idx"])) if x.strip()]
        bad = 0
        first = []
        for c in range(p["C"]):
            rc = vmap[c] if vmap else c
            for y in range(p["H"]):
                row_word = p["base"] + (rc >> 4) * p["H"] * p["W"] + y * p["W"]
                lane_off = (rc & 15) * 2
                for x in range(p["W"]):
                    got = read_word16(row_word + x, lane_off)
                    exp = gold[(c * p["H"] + y) * p["W"] + x]
                    if got != exp:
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
    print("PASS=%d FAIL=%d / %d" % (n_pass, n_fail, NPTS))
    for name, bad, tot, first, job in fails[:6]:
        print("  ---- %s (job %d) bad=%d/%d" % (name, job, bad, tot))
        for s in first:
            print("      " + s)
    if n_fail == 0:
        print("ALL PASS —— stage-3 上板 96x96 全网与 RTL golden bit 一致")

if __name__ == "__main__":
    main()
