# -*- coding: utf-8 -*-
"""gen_stage3_assets_rearch.py — REARCH-v1 上板资产生成（对齐 gen_stage3_assets.py 语义）

输入：training/export/sim_net/（rearch_gen_net.py 产物，85 jobs：72 conv + 10 add + 2 ups + 1 pool）
输出：
  stage3/assets/mem_input.bin    288KB   -> XSCT 灌 DDR @0x8000_0000（字 0）
  stage3/assets/mem_weights.bin  10.19MB -> XSCT 灌 DDR @0x8008_0000（字 0x4000）
  stage3/assets/rom_blob.bin     ~885KB  -> XSCT 灌 DDR @0x8400_0000（固件读它写 ROM 口）
  stage3/fw/generated/prog_table.h       -> 编译进固件（85×13 u32 + ROM 段偏移）
  stage3/tools/rearch_head_words.json    -> run_board_rearch.tcl 回验用头 4 字

与 V1.0 差异：NJOBS 139→85；无 mode4(attn) 段；权重 1005312→318368 字。
字节序规则同 V1.0：256b hex 行最左=字 bit[255:248]；AXI 小端 ⇒ 32 字节整体逆序；
sc 为 32b 字 little-endian。旧 V1.0 资产先备份到 assets/v1_silu/（只备一次）。
"""
import os, json, struct, shutil

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
NET = os.path.join(ROOT, "training", "export", "sim_net")
ASSETS = os.path.join(ROOT, "stage3", "assets")
FWGEN = os.path.join(ROOT, "stage3", "fw", "generated")
V1BAK = os.path.join(ASSETS, "v1_silu")
os.makedirs(ASSETS, exist_ok=True)
os.makedirs(FWGEN, exist_ok=True)

NJOBS = 85
N_CONV = 72
EXP_WEIGHT_WORDS = 318368
EXP_INPUT_WORDS = 9216

# ------------------------------------------------ 备份 V1.0 资产（只备一次）
if not os.path.isdir(V1BAK):
    os.makedirs(V1BAK)
    for fn in ("mem_input.bin", "mem_weights.bin", "rom_blob.bin"):
        p = os.path.join(ASSETS, fn)
        if os.path.exists(p):
            shutil.copy2(p, os.path.join(V1BAK, fn))
    ph = os.path.join(FWGEN, "prog_table.h")
    if os.path.exists(ph):
        shutil.copy2(ph, os.path.join(V1BAK, "prog_table.h"))
    print("[backup] V1.0 资产 -> assets/v1_silu/")

# ------------------------------------------------ 256b hex -> bin（32B 逆序）
def hex256_to_bin(src, dst, expect_lines):
    n = 0
    with open(src) as f, open(dst, "wb") as g:
        for line in f:
            line = line.strip()
            if not line:
                continue
            assert len(line) == 64, (src, n, len(line))
            g.write(bytes.fromhex(line)[::-1])   # 大端文本 -> 小端字节
            n += 1
    assert n == expect_lines, (src, n, expect_lines)
    print("[bin] %-24s %8d words (%8.1f KB)" % (os.path.basename(dst), n, n * 32 / 1024))

def head_words(path, k=4):
    with open(path, "rb") as f:
        d = f.read(k * 4)
    return ["%08X" % w for w in struct.unpack("<%dI" % k, d)]

# ------------------------------------------------ prog.hex -> 85×16 u32
jobs = []
with open(os.path.join(NET, "prog.hex")) as f:
    for line in f:
        line = line.strip()
        if not line:
            continue
        assert len(line) == 128, len(line)
        jobs.append(struct.unpack(">16I", bytes.fromhex(line)))
assert len(jobs) == NJOBS, len(jobs)
modes = {}
for w in jobs:
    modes[w[0] >> 24] = modes.get(w[0] >> 24, 0) + 1
assert set(modes) <= {0, 1, 2, 3}, modes          # REARCH 无 attn(mode4)
assert modes.get(0, 0) == N_CONV, modes
print("[prog] %d jobs, mode 分布 %s" % (len(jobs), modes))

# ------------------------------------------------ sc -> rom_blob（按 job 序；仅 mode0 有段）
blob = bytearray()
rom_seg = []
for jid in range(NJOBS):
    mode = jobs[jid][0] >> 24
    if mode == 0:
        fn = os.path.join(NET, "sc_%04d.hex" % jid)
        words = [int(x, 16) for x in open(fn) if x.strip()]
        assert len(words) == 3072, (fn, len(words))
        rom_seg.append((len(blob) // 4, 0, 3072))
        blob += struct.pack("<3072I", *words)
    else:
        rom_seg.append(None)
with open(os.path.join(ASSETS, "rom_blob.bin"), "wb") as g:
    g.write(blob)
print("[rom_blob] %.1f KB, %d 段（%d×3072）" %
      (len(blob) / 1024, sum(1 for s in rom_seg if s), N_CONV))

# ------------------------------------------------ sc -> rom_rle.bin（杠杆 E：P8-2 engine_rom_dma 直灌流）
# 格式（与 engine_rom_dma.v 解码语义逐位一致）：chunk = [hdr=(L<<16)|Z][lit×L]，
#   Z=rom_addr 相对跳字，L=连续写字数；DMA_BASE=0；终止 produced(ΣZ+ΣL)>=RN。
# fw 杠杆 B 装载语义（main.c run_job 段1/段2）的两 chunk 编码：
#   段1：rom[0, n1) <- sc[0, n1)，n1=(split<cit?1024:0)+cot*16
#   段2：rom[2048, 2048+n2) <- sc[2048, 2048+n2)，n2=cot*16
#   => chunk1: Z=0, L1=min(n1,2048)；chunk2: Z=2048-L1, L=n2
#   （n1>2048 时段1越界区恒被段2覆盖：n1-2048 = cot*16-1024 < n2，截断安全）
# 布局：[0..85) u32 偏移表（非 mode0 = 0xFFFFFFFF）+ 流数据；offt 为全文件字偏移。
# fw 侧：SA=0x84100000+offt*4，NW=offt[j+1]-offt[j]（末 job 用总字数），RN=2048+cot*16。
rle_off = []
rle = bytearray()
for jid in range(NJOBS):
    if rom_seg[jid] is None:
        rle_off.append(0xFFFFFFFF)
        continue
    w = jobs[jid]
    cit = (w[1] >> 8) & 0x7F
    cot = w[1] & 0x7F
    split = (w[2] >> 24) & 0x7F
    n1 = (1024 if split < cit else 0) + cot * 16
    n2 = cot * 16
    L1 = min(n1, 2048)
    Z2 = 2048 - L1
    sc_words = struct.unpack_from("<3072I", blob, rom_seg[jid][0] * 4)
    rle_off.append(NJOBS + len(rle) // 4)
    rle += struct.pack("<I", (L1 << 16) | 0)
    rle += struct.pack("<%dI" % L1, *sc_words[:L1])
    rle += struct.pack("<I", (n2 << 16) | Z2)
    rle += struct.pack("<%dI" % n2, *sc_words[2048:2048 + n2])
rle_bin = struct.pack("<%dI" % NJOBS, *rle_off) + rle
with open(os.path.join(ASSETS, "rom_rle.bin"), "wb") as g:
    g.write(rle_bin)
print("[rom_rle] %.1f KB（表 %d 字 + 流 %d 字；杠杆 B 逐字 %d 字 -> DMA 流 %d 字/帧）" %
      (len(rle_bin) / 1024, NJOBS, len(rle) // 4,
       sum((1024 if (jobs[j][2] >> 24) & 0x7F < (jobs[j][1] >> 8) & 0x7F else 0) +
           2 * (jobs[j][1] & 0x7F) * 16 for j in range(NJOBS) if rom_seg[j]),
       len(rle) // 4))

# ------------------------------------------------ mem 预载 -> bin
hex256_to_bin(os.path.join(NET, "mem_input.hex"),
              os.path.join(ASSETS, "mem_input.bin"), EXP_INPUT_WORDS)
hex256_to_bin(os.path.join(NET, "mem_weights.hex"),
              os.path.join(ASSETS, "mem_weights.bin"), EXP_WEIGHT_WORDS)

# ------------------------------------------------ prog_table.h
with open(os.path.join(FWGEN, "prog_table.h"), "w") as f:
    f.write("// 自动生成（gen_stage3_assets_rearch.py）—— REARCH-v1 固件 job 表（96x96 全网，85 jobs）\n")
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

# ------------------------------------------------ 头字回验表（run_board_rearch.tcl 用）
hw = {
    "mem_input":  head_words(os.path.join(ASSETS, "mem_input.bin")),
    "mem_weights": head_words(os.path.join(ASSETS, "mem_weights.bin")),
    "rom_blob":   head_words(os.path.join(ASSETS, "rom_blob.bin")),
    "rom_rle":    head_words(os.path.join(ASSETS, "rom_rle.bin")),
}
with open(os.path.join(HERE, "rearch_head_words.json"), "w") as f:
    json.dump(hw, f, indent=1)
print("[head] mem_input=%s mem_weights=%s rom_blob=%s rom_rle=%s" %
      (hw["mem_input"][0], hw["mem_weights"][0], hw["rom_blob"][0], hw["rom_rle"][0]))

# ------------------------------------------------ 自检：首字逆序一致性
line0 = open(os.path.join(NET, "mem_input.hex")).readline().strip()
want = bytes.fromhex(line0)[::-1]
got = open(os.path.join(ASSETS, "mem_input.bin"), "rb").read(32)
assert got == want, "字节序自检失败"
print("[selfcheck] mem_input.bin 首 32B 逆序一致 OK")
