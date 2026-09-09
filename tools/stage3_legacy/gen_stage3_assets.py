# -*- coding: utf-8 -*-
"""gen_stage3_assets.py — M4c 步骤 5：把 accel/sim/net 的 96×96 仿真资产
转换为 stage-3 上板资产：
  stage3/assets/mem_input.bin    288KB   -> XSCT 灌 DDR @0x8000_0000（字 0）
  stage3/assets/mem_weights.bin  32.2MB  -> XSCT 灌 DDR @0x8008_0000（字 0x4000）
  stage3/assets/rom_blob.bin     ~1.4MB  -> XSCT 灌 DDR @0x8400_0000（固件读它写 ROM 口）
  stage3/fw/generated/prog_table.h       -> 编译进固件（139×13 u32 + ROM 段偏移）
字节序：$readmemh 行文本最左=字 bit[255:248]；AXI 小端 ⇒ 256b 字按 32 字节整体逆序；
sc/attn 为 32b 字，按 little-endian 存。
"""
import os, struct

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
NET = os.path.join(ROOT, "accel", "sim", "net")
ASSETS = os.path.join(ROOT, "stage3", "assets")
FWGEN = os.path.join(ROOT, "stage3", "fw", "generated")
os.makedirs(ASSETS, exist_ok=True)
os.makedirs(FWGEN, exist_ok=True)

NJOBS = 139

# ------------------------------------------------ 256b hex -> bin（32B 逆序）
def hex256_to_bin(src, dst, expect_lines):
    n = 0
    with open(src) as f, open(dst, "wb") as g:
        first = None
        for line in f:
            line = line.strip()
            if not line:
                continue
            assert len(line) == 64, (src, n, len(line))
            b = bytes.fromhex(line)[::-1]          # 大端文本 -> 小端字节
            if first is None:
                first = b
            g.write(b)
            n += 1
    assert n == expect_lines, (src, n, expect_lines)
    print("[bin] %-24s %8d words (%8.1f KB)  first32B=%s" %
          (os.path.basename(dst), n, n * 32 / 1024, first.hex()))
    return first

# ------------------------------------------------ prog.hex -> 139×16 u32
jobs = []
with open(os.path.join(NET, "prog.hex")) as f:
    for line in f:
        line = line.strip()
        if not line:
            continue
        assert len(line) == 128, len(line)
        w = struct.unpack(">16I", bytes.fromhex(line))   # jw 大端取字
        jobs.append(w)
assert len(jobs) == NJOBS, len(jobs)
modes = {}
for w in jobs:
    modes[w[0] >> 24] = modes.get(w[0] >> 24, 0) + 1
print("[prog] %d jobs, mode 分布 %s" % (len(jobs), modes))

# ------------------------------------------------ sc/attn -> rom_blob（按 job 序）
# 每个 mode0 job：3072×u32（waddr 0..3071）；每个 mode4 job：9×u32（waddr 3072..3080）
blob = bytearray()
rom_seg = []          # (blob 内 u32 字偏移, 写入基址 waddr, 字数) 或 None
for jid in range(NJOBS):
    mode = jobs[jid][0] >> 24
    if mode == 0:
        fn = os.path.join(NET, "sc_%04d.hex" % jid)
        words = [int(x, 16) for x in open(fn) if x.strip()]
        assert len(words) == 3072, (fn, len(words))
        rom_seg.append((len(blob) // 4, 0, 3072))
        blob += struct.pack("<3072I", *words)
    elif mode == 4:
        fn = os.path.join(NET, "attn_%04d.hex" % jid)
        words = [int(x, 16) for x in open(fn) if x.strip()]
        assert len(words) == 9, (fn, len(words))
        rom_seg.append((len(blob) // 4, 3072, 9))
        blob += struct.pack("<9I", *words)
    else:
        rom_seg.append(None)
with open(os.path.join(ASSETS, "rom_blob.bin"), "wb") as g:
    g.write(blob)
print("[rom_blob] %.1f KB, %d 段（112×3072 + 2×9）" % (len(blob) / 1024,
      sum(1 for s in rom_seg if s)))

# ------------------------------------------------ mem 预载 -> bin
hex256_to_bin(os.path.join(NET, "mem_input.hex"),
              os.path.join(ASSETS, "mem_input.bin"), 9216)
hex256_to_bin(os.path.join(NET, "mem_weights.hex"),
              os.path.join(ASSETS, "mem_weights.bin"), 1005312)

# ------------------------------------------------ prog_table.h
with open(os.path.join(FWGEN, "prog_table.h"), "w") as f:
    f.write("// 自动生成（gen_stage3_assets.py）—— stage-3 固件 job 表（96x96 全网）\n")
    f.write("// 字段语义同 tb_net.v：w0..w12 原样；rom_off/rom_base/rom_n 为 ROM 段\n")
    f.write("#ifndef PROG_TABLE_H\n#define PROG_TABLE_H\n#include <stdint.h>\n")
    f.write("typedef struct { uint32_t w[13]; int32_t rom_off; uint16_t rom_base; uint16_t rom_n; } job_t;\n")
    f.write("#define NJOBS %d\n" % NJOBS)
    f.write("static const job_t JOBS[NJOBS] = {\n")
    for jid, w in enumerate(jobs):
        seg = rom_seg[jid]
        if seg:
            f.write("  { {%s}, %d, %d, %d },\n" %
                    (", ".join("0x%08x" % x for x in w[:13]), seg[0], seg[1], seg[2]))
        else:
            f.write("  { {%s}, -1, 0, 0 },\n" %
                    ", ".join("0x%08x" % x for x in w[:13]))
    f.write("};\n#endif\n")
print("[prog_table.h] %d jobs -> %s" % (NJOBS, os.path.join(FWGEN, "prog_table.h")))

# ------------------------------------------------ 自检：首字逆序一致性
line0 = open(os.path.join(NET, "mem_input.hex")).readline().strip()
want = bytes.fromhex(line0)[::-1]
got = open(os.path.join(ASSETS, "mem_input.bin"), "rb").read(32)
assert got == want, "字节序自检失败"
print("[selfcheck] mem_input.bin 首 32B 逆序一致 OK")
