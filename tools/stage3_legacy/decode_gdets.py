# -*- coding: utf-8 -*-
"""decode_gdets.py — 解码板端 g_dets dump（Det{float x1,y1,x2,y2,score; int cls}×300，头 1 字 ndet）
用法：python decode_gdets.py [gdets.bin]   （默认 stage3_hdmi/dumps/inj_gdets.bin）
输出 top6 与 person_best（96 模型空间坐标）。
"""
import os, struct, sys

HERE = os.path.dirname(os.path.abspath(__file__))
DFT = os.path.join(HERE, "..", "stage3_hdmi", "dumps", "inj_gdets.bin")

def main():
    path = sys.argv[1] if len(sys.argv) > 1 else DFT
    d = open(path, "rb").read()
    ndet = struct.unpack_from("<I", d, 0)[0]
    dets = []
    for i in range(min(ndet, 300)):
        x1, y1, x2, y2, score, cls = struct.unpack_from("<5fi", d, 4 + i * 24)
        dets.append((score, cls, x1, y1, x2, y2))
    dets.sort(reverse=True)
    print("ndet=%d  file=%s" % (ndet, path))
    for s, c, x1, y1, x2, y2 in dets[:6]:
        print("  cls=%-3d score=%.4f box=[%.1f,%.1f,%.1f,%.1f]" % (c, s, x1, y1, x2, y2))
    p = [x for x in dets if x[1] == 0]
    if p:
        s, c, x1, y1, x2, y2 = p[0]
        print("person_best: score=%.4f box=[%.1f,%.1f,%.1f,%.1f]" % (s, x1, y1, x2, y2))
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
