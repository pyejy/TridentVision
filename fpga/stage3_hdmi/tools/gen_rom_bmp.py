# gen_rom_bmp.py — ROM blob 稀疏压缩生成器（Phase 1d-E v2 全量 + Phase 1d-I v3 差分）
# 输入: stage3/assets/rom_blob.bin + fw/generated/prog_table.h(.bak_prebmp 原表)
# 输出: stage3/assets/rom_bmp.bin   (v2 全量 RLE 流, boot 首帧用)
#       stage3/assets/rom_bmp3.bin  (v3 差分流, 稳态帧用: 只写与上帧同址不同的字)
#       fw/generated/prog_table.h   (rom_off=v2 偏移 + JOBS3_OFF=v3 偏移)
# v3 语义: 引擎 ROM 数组(3081 字)跨帧持留(无复位, 纯只读); 每 job 只写 dirty 字
#   chunk: [hdr][lit×L]  hdr=(L<<16)|Z → 先连续写 L 个字面值, 再跳过 Z 个地址
#   dirty 参照 = 全阵列状态仿真(处理区间 [n,3072) 持留前任写入的交叠形态)
#   job0 的前任 = 上一帧最后写入者(稳态仿真两遍收敛, 第三遍校验流一致)
# 校验: v2/v3 双路径逐 job 解码重建 == 原 blob, 一致才写盘
import re, struct, os

ROOT = os.path.dirname(os.path.abspath(__file__))
BLOB = os.path.join(ROOT, "..", "..", "stage3", "assets", "rom_blob.bin")
PTAB = os.path.join(ROOT, "..", "fw", "generated", "prog_table.h")
BAK  = PTAB + ".bak_prebmp"
OUT2 = os.path.join(ROOT, "..", "..", "stage3", "assets", "rom_bmp.bin")
OUT3 = os.path.join(ROOT, "..", "..", "stage3", "assets", "rom_bmp3.bin")

blob = struct.unpack("<%dI" % (os.path.getsize(BLOB) // 4), open(BLOB, "rb").read())
src = open(BAK, "rb").read().decode("gbk", errors="replace") if os.path.exists(BAK) \
      else open(PTAB, "rb").read().decode("gbk", errors="replace")
ents = re.findall(r"\{\s*\{[^}]*\}\s*,\s*(-?\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\}", src)
assert len(ents) == 139
jobs = [(int(a), int(b), int(c)) for a, b, c in ents]
assert sum(j[2] for j in jobs) == len(blob)

# ---------- v2 全量 RLE（与现网格式一致：先 Z 零后 L 字面值）----------
s2, off2 = [], []
for off, base, n in jobs:
    off2.append(len(s2))
    i = 0
    while i < n:
        z = 0
        while i + z < n and blob[off + i + z] == 0 and z < 65535: z += 1
        l = 0
        while i + z + l < n and blob[off + i + z + l] != 0 and l < 65535: l += 1
        assert z + l > 0
        s2.append((l << 16) | z)
        s2.extend(blob[off + i + z: off + i + z + l])
        i += z + l

# ---------- v3 差分（全阵列状态仿真，两遍收敛 + 第三遍校验）----------
def simulate(record):
    """过一遍 139 job；record=True 时产出 (chunks_per_job)。返回末态数组。"""
    arr = getattr(simulate, "arr", None)
    if arr is None:
        arr = [None] * 3081   # None=未知（boot 垃圾态）
    out = []
    for off, base, n in jobs:
        chunks = []
        if record:
            i = 0
            while i < n:
                # dirty 段（与参照不同才写）
                l = 0
                while i + l < n and arr[base + i + l] != blob[off + i + l] and l < 65535:
                    l += 1
                if l:
                    chunks.append(blob[off + i: off + i + l])
                i += l
                # clean 段（相同则跳）
                z = 0
                while i + z < n and arr[base + i + z] == blob[off + i + z] and z < 65535:
                    z += 1
                if z:
                    chunks.append(("SKIP", z))
                i += z
        # 应用本 job 写入
        for k in range(n):
            arr[base + k] = blob[off + k]
        out.append(chunks)
    simulate.arr = arr
    return out

simulate(False)          # 第一遍：建立稳态参照
pass2 = simulate(True)   # 第二遍：稳态差分流
arr_end2 = list(simulate.arr)
pass3 = simulate(True)   # 第三遍：校验流一致（周期性）
assert pass2 == pass3, "差分流未收敛（两遍不一致）"
simulate.arr = None

s3, off3 = [], []
for chunks in pass2:
    off3.append(len(s3))
    for c in chunks:
        if c[0] == "SKIP":
            s3.append(c[1])                    # hdr: L=0, Z=len
        else:
            s3.append((len(c) << 16) | 0)      # hdr: L=len, Z=0
            s3.extend(c)

# ---------- 统计与投影 ----------
ndirty = sum(len(c) for ch in pass2 for c in ch if c[0] != "SKIP")
nskip  = sum(c[1]  for ch in pass2 for c in ch if c[0] == "SKIP")
nchunk = sum(len(ch) for ch in pass2)
total  = sum(j[2] for j in jobs)
print("v3 差分: dirty=%d 字 (%.1f%%), skip=%d 字, chunks=%d/帧"
      % (ndirty, 100.0 * ndirty / total, nskip, nchunk))
print("流规模: v2=%d 字 (%.1f KB), v3=%d 字 (%.1f KB)"
      % (len(s2), len(s2) * 4 / 1024, len(s3), len(s3) * 4 / 1024))
cost = lambda rd, wr: rd * 0.78 + wr * 0.31
print("投影耗时/帧: v2=%.0f us(read %d + write %d), v3=%.0f us(read %d + write %d + 跳块 %d)"
      % (cost(len(s2), total), len(s2), total,
         cost(len(s3), ndirty) + nchunk * 0.6, len(s3), ndirty, nchunk))

# ---------- 双路径逐 job 校验 ----------
for idx, (off, base, n) in enumerate(jobs):   # v2 校验
    p, got = off2[idx], []
    while len(got) < n:
        hdr = s2[p]; p += 1
        z, l = hdr & 0xFFFF, hdr >> 16
        got.extend([0] * z); got.extend(s2[p: p + l]); p += l
    assert got == list(blob[off:off + n]), "v2 job %d 不一致" % idx

arr = [None] * 3081                            # v3 校验：先 v2 全帧（boot），再 v3 一帧
for idx, (off, base, n) in enumerate(jobs):
    for k in range(n): arr[base + k] = blob[off + k]
for idx, (off, base, n) in enumerate(jobs):
    p, prod = off3[idx], 0
    while prod < n:
        hdr = s3[p]; p += 1
        z, l = hdr & 0xFFFF, hdr >> 16
        for b in range(l):
            arr[base + prod + b] = s3[p]; p += 1
        prod += l + z
    assert prod == n, "v3 job %d 长度对不上" % idx
    for k in range(n):
        assert arr[base + k] == blob[off + k], "v3 job %d addr %d 不一致" % (idx, base + k)
print("校验通过: v2 全量 + v3 差分(boot后稳态) 双路径 139 job 逐位一致")

open(OUT2, "wb").write(struct.pack("<%dI" % len(s2), *s2))
# v3 文件 = [139 个流内字偏移][数据流]——偏移表随行携带，fw 直接 DDR 读（省 556B LMB，1d-I 链接溢出修复）
s3p = [x + len(off3) for x in off3] + s3
open(OUT3, "wb").write(struct.pack("<%dI" % len(s3p), *s3p))
print("v3 文件总规模（含偏移表）: %d 字" % len(s3p))

it2 = iter(off2)
out = re.sub(r"(\{\s*\{[^}]*\}\s*,\s*)-?\d+(\s*,\s*\d+\s*,\s*\d+\s*\})",
             lambda m: m.group(1) + str(next(it2)) + m.group(2), src)
out += "\n// Phase 1d-I：v3 差分流字偏移（boot 首帧用 rom_off 全量，稳态帧用本表）\n"
out += "#define ROM_BMP3_ADDR 0x8A040000u\n"
out += "static const uint32_t JOBS3_OFF[NJOBS] = {\n    "
out += ", ".join(str(x) for x in off3)
out += "\n};\n"
open(PTAB, "w", encoding="utf-8", newline="\n").write(out)
print("已写 rom_bmp.bin / rom_bmp3.bin / prog_table.h（v2 偏移 + JOBS3_OFF）")
