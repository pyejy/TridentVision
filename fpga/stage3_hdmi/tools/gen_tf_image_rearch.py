#!/usr/bin/env python3
# ============================================================================
# gen_tf_image_rearch.py — TF 卡镜像 v3（REARCH-v1 移植）：WEIGHTS + 合并 ROM 段
# 合并 ROM 段 = rom_blob.bin(884,736B 原始 sc 段) + 零填充 + rom_rle.bin(157,076B)
#   → dst 0x8A200000 连续写：blob 落 0x8A200000、rle 落 0x8A300000（与 fw main.c 契约一致）
# loader FSM 两段式描述符不变，零 HDL 改动（同 v2 哲学）。
# 布局：LBA 0 SUPER / LBA 16 WEIGHTS(10,187,776B=19,898 扇区) / LBA 20000 ROM(2,048 扇区)
# 用法：python gen_tf_image_rearch.py [--weights P] [--blob P] [--rle P] [-o tf_image_v3.img]
# ============================================================================
import argparse, os, struct, sys, zlib

MAGIC   = b"TRIDENT3"
FMT_VER = 1

WT_LBA   = 16
ROM_LBA  = 20000                        # > 16 + 19,898（REARCH 权重 10.19MB 只占 19,898 扇区）
WT_DST   = 0x80080000
ROM_DST  = 0x8A200000                   # v3：合并段起点（blob 原位）
RLE_OFF  = 0x00100000                   # rle 在合并段内偏移 = 0x8A300000-0x8A200000
RESV_LBAS = 16

ROOT = os.path.dirname(os.path.abspath(__file__))
DEF_WT  = os.path.normpath(os.path.join(ROOT, "..", "..", "stage3", "assets", "mem_weights.bin"))
DEF_BLOB= os.path.normpath(os.path.join(ROOT, "..", "..", "stage3", "assets", "rom_blob.bin"))
DEF_RLE = os.path.normpath(os.path.join(ROOT, "..", "..", "stage3", "assets", "rom_rle.bin"))

EXP_WT_BYTES  = 10187776                # 318,368 × 32B（REARCH-v1 权重）
EXP_BLOB_BYTES= 884736                  # 72 × 3072 × 4B（原始 sc 段）
# rom_rle 字节数不硬编码（再生成时长度随 RLE 率变），但偏移表首字必须 = 85


def build_super(total_lbas, wt_secs, wt_bytes, wt_crc, rom_secs, rom_bytes, rom_crc):
    sb = bytearray(512)
    sb[0:8] = MAGIC
    struct.pack_into("<I", sb, 0x08, FMT_VER)
    struct.pack_into("<I", sb, 0x0C, total_lbas)
    struct.pack_into("<IIIII", sb, 0x10, WT_LBA,  wt_secs,  wt_bytes,  WT_DST,  wt_crc)
    struct.pack_into("<IIIII", sb, 0x24, ROM_LBA, rom_secs, rom_bytes, ROM_DST, rom_crc)
    crc = zlib.crc32(bytes(sb[:0x38]) + b"\x00\x00\x00\x00" + bytes(sb[0x3C:])) & 0xFFFFFFFF
    struct.pack_into("<I", sb, 0x38, crc)
    return sb, crc


def main():
    ap = argparse.ArgumentParser(description="TridentVision TF 卡镜像 v3（REARCH 合并 ROM 段）")
    ap.add_argument("--weights", default=DEF_WT,   help="mem_weights.bin 路径（REARCH）")
    ap.add_argument("--blob",    default=DEF_BLOB, help="rom_blob.bin 路径（原始 sc 段，DMA 回退用）")
    ap.add_argument("--rle",     default=DEF_RLE,  help="rom_rle.bin 路径（杠杆 E 直灌流）")
    ap.add_argument("-o", "--out", default=os.path.join(ROOT, "tf_image_v3.img"), help="输出 img 路径")
    a = ap.parse_args()

    wt   = open(a.weights, "rb").read()
    blob = open(a.blob, "rb").read()
    rle  = open(a.rle, "rb").read()

    assert len(wt)   == EXP_WT_BYTES,   f"mem_weights 长度异常: {len(wt)}（期望 {EXP_WT_BYTES:,}）"
    assert len(blob) == EXP_BLOB_BYTES, f"rom_blob 长度异常: {len(blob)}（期望 {EXP_BLOB_BYTES:,}）"
    assert len(blob) <= RLE_OFF, "blob 超出 rle 偏移预留"
    assert struct.unpack_from("<I", rle, 0)[0] == 85, "rom_rle 偏移表首字 != 85（NJOBS）"

    merged = blob + b"\x00" * (RLE_OFF - len(blob)) + rle

    wt_secs  = (len(wt)     + 511) // 512
    rom_secs = (len(merged) + 511) // 512
    assert WT_LBA == RESV_LBAS, "布局表错位"
    if WT_LBA + wt_secs > ROM_LBA:
        sys.exit(f"ERROR: weights {wt_secs} 扇区超出 ROM_LBA={ROM_LBA} 预留空间")

    wt_crc  = zlib.crc32(wt)     & 0xFFFFFFFF
    rom_crc = zlib.crc32(merged) & 0xFFFFFFFF
    total_lbas = ROM_LBA + rom_secs

    sb, sb_crc = build_super(total_lbas, wt_secs, len(wt), wt_crc, rom_secs, len(merged), rom_crc)

    img = bytearray(total_lbas * 512)
    img[0:512] = sb
    img[WT_LBA*512  : WT_LBA*512  + len(wt)]     = wt
    img[ROM_LBA*512 : ROM_LBA*512 + len(merged)] = merged

    with open(a.out, "wb") as f:
        f.write(img)

    # ---- 自检：重读 img 逐项回验 ----
    chk = open(a.out, "rb").read()
    ok = True
    if chk[0:8] != MAGIC:                                ok = False; print("SELFCHK FAIL: magic")
    if (zlib.crc32(chk[:0x38] + b"\x00"*4 + chk[0x3C:512]) & 0xFFFFFFFF) != sb_crc:
        ok = False; print("SELFCHK FAIL: super_crc")
    if (zlib.crc32(chk[WT_LBA*512 : WT_LBA*512+len(wt)]) & 0xFFFFFFFF) != wt_crc:
        ok = False; print("SELFCHK FAIL: wt_crc")
    if (zlib.crc32(chk[ROM_LBA*512 : ROM_LBA*512+len(merged)]) & 0xFFFFFFFF) != rom_crc:
        ok = False; print("SELFCHK FAIL: rom_crc(merged)")
    # 关键落位：blob 首字 @0x8A200000 与 rle 偏移表首字(=85) @0x8A300000
    if struct.unpack_from("<I", chk, ROM_LBA*512 + RLE_OFF)[0] != 85:
        ok = False; print("SELFCHK FAIL: rle 表 @0x8A300000 落位")

    print("=" * 64)
    print(f"镜像: {a.out}")
    print(f"大小: {len(img):,} B = {total_lbas:,} 扇区（卡容量需 ≥ {len(img)/1e6:.0f} MB，要求 SDHC）")
    print(f"  SUPER   LBA 0                 ver={FMT_VER}  super_crc=0x{sb_crc:08x}")
    print(f"  WEIGHTS LBA {WT_LBA}..{WT_LBA+wt_secs-1}  {len(wt):,} B → 0x{WT_DST:08X}  crc=0x{wt_crc:08x}")
    print(f"  ROM合并 LBA {ROM_LBA}..{ROM_LBA+rom_secs-1}  {len(merged):,} B → 0x{ROM_DST:08X}  crc=0x{rom_crc:08x}")
    print(f"    其中 blob {len(blob):,} B @段内 0（→DDR 0x8A200000，DMA 回退源）")
    print(f"    其中 rle  {len(rle):,} B @段内 {RLE_OFF:,}（→DDR 0x8A300000，杠杆 E 直灌流）")
    print(f"自检: {'OK' if ok else 'FAIL —— 不要写卡！'}")
    print("=" * 64)
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
