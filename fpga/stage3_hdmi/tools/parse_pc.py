# parse_pc.py — PC 样本 → 函数归属统计 → 帧段占比
import re
from collections import Counter

# 符号表: (start, size, name) 取自 mb-objdump -t
syms = []
for ln in open("../fw/build/elf_syms.txt", encoding="ascii", errors="replace"):
    m = re.match(r"([0-9a-f]{8}) [lgw]     F \.text\s+([0-9a-f]{8}) (\S+)", ln)
    if m:
        syms.append((int(m.group(1), 16), int(m.group(2), 16), m.group(3)))
syms.sort()

def fn_of(pc):
    for s, z, n in syms:
        if s <= pc < s + z:
            return n
    return f"?{pc:08x}"

pcs = []
for ln in open("pc_sample_out.txt", encoding="ascii", errors="replace"):
    m = re.match(r"PC \d+ ([0-9a-f]{8})", ln)
    if m:
        pcs.append(int(m.group(1), 16))
print(f"PC 样本 n={len(pcs)}")

c = Counter(fn_of(p) for p in pcs)
N = len(pcs)
FRAME_MS = 417.0   # fps 三采样 2.4 → 416.7
print(f"{'函数':34s} {'n':>4s} {'占比':>7s} {'≈ms/帧':>8s}")
for name, n in c.most_common(20):
    print(f"{name:34s} {n:4d} {n/N*100:6.1f}% {n/N*FRAME_MS:8.1f}")

# main 内 PC 分布（jobs 等待环 vs 内联 snapshot 等）—— 打印 main 内 PC 直方图(256B bin)
main_pcs = sorted(p for p in pcs if 0x4d50 <= p < 0x7f9c)
print(f"\nmain 内样本 {len(main_pcs)}:")
bins = Counter(p // 256 * 256 for p in main_pcs)
for b, n in sorted(bins.items()):
    print(f"  0x{b:04x}-{b+255:04x}: {'#' * n} {n}")
