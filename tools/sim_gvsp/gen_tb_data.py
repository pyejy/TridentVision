# -*- coding: utf-8 -*-
"""从 gvsp_raw.bin 生成 Icarus TB 激励与参考数据"""
import struct
import os

SRC = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\gvsp_raw.bin"
OUT = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\sim_gvsp"
os.makedirs(OUT, exist_ok=True)

pkts = []
with open(SRC, "rb") as f:
    while True:
        h = f.read(4)
        if len(h) < 4:
            break
        (n,) = struct.unpack(">I", h)
        p = f.read(n)
        if len(p) < n:
            break
        pkts.append(p)

assert all(len(p) % 4 == 0 for p in pkts), "存在非4字节对齐的包!"

words = []
pkt_words = []
ref_frames = {}   # block_id -> bytearray
ref_order = []
for p in pkts:
    bid = struct.unpack_from(">H", p, 2)[0]
    ptype = p[4]
    for i in range(0, len(p), 4):
        words.append(struct.unpack_from(">I", p, i)[0])
    pkt_words.append(len(p) // 4)
    if ptype == 3:
        if bid not in ref_frames:
            ref_frames[bid] = bytearray()
            ref_order.append(bid)
        ref_frames[bid].extend(p[8:])

with open(OUT + r"\tb_words.mem", "w") as f:
    for w in words:
        f.write(f"{w:08x}\n")
with open(OUT + r"\tb_pkts.mem", "w") as f:
    for n in pkt_words:
        f.write(f"{n:x}\n")

# 参考帧: 仅完整帧 (307200 字节)
meta = []
ref_bin = bytearray()
for bid in ref_order:
    d = ref_frames[bid]
    complete = len(d) == 307200
    meta.append(f"{bid} {len(d)} {'complete' if complete else 'partial'}")
    if complete:
        ref_bin.extend(d)
with open(OUT + r"\reference_frames.bin", "wb") as f:
    f.write(bytes(ref_bin))
with open(OUT + r"\reference_meta.txt", "w") as f:
    f.write("\n".join(meta) + "\n")

print(f"包数={len(pkts)} 总字数={len(words)} 完整参考帧={sum(1 for m in meta if 'complete' in m)}")
print("\n".join(meta[:5]) + "\n...")
