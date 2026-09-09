# -*- coding: utf-8 -*-
"""check_live.py — "实况对拍"检查点（M5c 根因 #2/#3 修复后固化，验收③）
板端注入同一真实照片帧（stage3_hdmi/dumps/live_input2.bin，经 tools/inject_catch.tcl
在 postprocess 期停核覆写输入区、捕获下一周期），dump 全激活 inj_act.bin，
与 C-fixed golden（yolo26_c/live_pts/*.hex，silu off clamp 与 RTL 对齐）逐位对拍 134 点。

用法：
  python check_live.py                        # 默认读 ../stage3_hdmi/dumps/{inj_act.bin,live_input2.bin}
  CHECK_DUMPS=<dir> python check_live.py      # 指定 dump 目录
判定：PASS=134 FAIL=0 才算过；任一 FAIL 打印前 4 个失配坐标。
依赖：accel/sim/net/{points.hex,points_names.txt,vmap_*.hex}（与 check_stage3.py 同源）。
"""
import os, struct

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
NET = os.path.join(ROOT, "accel", "sim", "net")
FID = os.environ.get("CHECK_FID", "2")                    # 帧 id（默认 2）
GOLD = os.environ.get("CHECK_GOLD", os.path.join(ROOT, "yolo26_c", "live_pts" if FID == "2" else "live_pts" + FID))
DUMPS = os.environ.get("CHECK_DUMPS", os.path.join(ROOT, "stage3_hdmi", "dumps"))
ACT_NAME = os.environ.get("CHECK_ACT", "inj_act%s.bin" % FID)
IN_NAME = os.environ.get("CHECK_IN", "live_input%s.bin" % FID)
ACT_BASE = 0x100000          # 激活区起始 256b 字地址（字节 0x82000000）
NPTS = 134
ACT_WORDS32 = 886000         # inject_catch.tcl 的 mrd 字数（32bit 计）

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
    return pts

def main():
    pts = load_points()
    act_path = os.path.join(DUMPS, ACT_NAME)
    in_path = os.path.join(DUMPS, IN_NAME)
    seg_act = open(act_path, "rb").read()
    seg_in = open(in_path, "rb").read() if os.path.exists(in_path) else b""
    need = max((p["base"] - ACT_BASE) * 8 + 8 for p in pts if p["base"] >= ACT_BASE)
    assert len(seg_act) >= need * 4, ("inj_act.bin 太短", len(seg_act), need * 4)

    def read_word16(base, lane16_off):
        if base < ACT_BASE:                      # 输入区（本点集实际不触发）
            off = base * 32 + lane16_off
            return struct.unpack_from("<H", seg_in, off)[0]
        off = (base - ACT_BASE) * 32 + lane16_off
        return struct.unpack_from("<H", seg_act, off)[0]

    n_pass = n_fail = 0
    for p in pts:
        gold = [int(x, 16) for x in open(os.path.join(GOLD, "%s.hex" % p["name"])) if x.strip()]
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
                            first.append((c, y, x, exp, got))
        if bad == 0:
            n_pass += 1
        else:
            n_fail += 1
            print("FAIL %-34s bad=%d/%d %s" % (p["name"], bad, p["C"] * p["H"] * p["W"], first))
    print("LIVE-CHECK golden=%s dumps=%s" % (GOLD, DUMPS))
    print("PASS=%d FAIL=%d" % (n_pass, n_fail))
    return 1 if n_fail else 0

if __name__ == "__main__":
    raise SystemExit(main())
