#!/usr/bin/env python3
# ============================================================================
# gen_tf_image2.py — TF 卡镜像 v2（§34 自启修复）：WEIGHTS + 合并 ROM 段
# 合并 ROM 段 = rom_bmp.bin(225,520B) + 零填充(36,624B) + rom_bmp3.bin(294,468B)
#   → dst 0x8A000000 连续写 556,612B：bmp 落 0x8A000000、bmp3 落 0x8A040000（原位）
# 动机：QSPI 自启无 JTAG 重灌，fw 首帧 rom 装载只认 v2 全量流（v3 差分流跳过位
#   真值非零，job58 kd=0 挂死实证）；loader FSM 两段式描述符不变，零 HDL 改动。
# 布局：LBA 0 SUPER（ROM 五元组改为合并段）/ LBA 16 WEIGHTS / LBA 62848 ROM(1088 扇区)
#   合计 63,936 扇区 = 32,735,232 B（SDHC ≥4GB 不变）
# 用法：python gen_tf_image2.py [--weights PATH] [--bmp PATH] [--rom PATH] [-o tf_image_v2.img]
# ============================================================================
import argparse, os, struct, sys, zlib

MAGIC   = b"TRIDENT3"
FMT_VER = 1

WT_LBA   = 16
ROM_LBA  = 62848                        # = WT_LBA + 62,832（与 v1 一致）
WT_DST   = 0x80080000
ROM_DST  = 0x8A000000                   # v2：合并段起点（bmp 原位）
BMP3_OFF = 0x00040000                   # bmp3 在合并段内偏移 = 0x8A040000-0x8A000000
RESV_LBAS = 16

ROOT = os.path.dirname(os.path.abspath(__file__))
DEF_WT  = os.path.normpath(os.path.join(ROOT, "..", "..", "stage3", "assets", "mem_weights.bin"))
DEF_BMP = os.path.normpath(os.path.join(ROOT, "..", "..", "stage3", "assets", "rom_bmp.bin"))
DEF_ROM = os.path.normpath(os.path.join(ROOT, "..", "..", "stage3", "assets", "rom_bmp3.bin"))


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
    ap = argparse.ArgumentParser(description="TridentVision TF 卡镜像 v2（合并 ROM 段）")
    ap.add_argument("--weights", default=DEF_WT,  help="mem_weights.bin 路径")
    ap.add_argument("--bmp",     default=DEF_BMP, help="rom_bmp.bin 路径（v2 全量流）")
    ap.add_argument("--rom",     default=DEF_ROM, help="rom_bmp3.bin 路径（v3 差分流）")
    ap.add_argument("-o", "--out", default=os.path.join(ROOT, "tf_image_v2.img"), help="输出 img 路径")
    a = ap.parse_args()

    wt  = open(a.weights, "rb").read()
    bmp = open(a.bmp, "rb").read()
    rom = open(a.rom, "rb").read()

    assert len(bmp) == 225520, f"rom_bmp 长度异常: {len(bmp)}（期望 225,520 = 56380 字）"
    assert len(rom) == 294468, f"rom_bmp3 长度异常: {len(rom)}（期望 294,468 = 73617 字）"
    assert len(bmp) <= BMP3_OFF, "bmp 超出 bmp3 偏移预留"

    merged = bmp + b"\x00" * (BMP3_OFF - len(bmp)) + rom   # 556,612 B
    assert len(merged) == BMP3_OFF + len(rom)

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
    # 关键落位：bmp 头 magic 与 bmp3 头字（RLE hdr 00400000 / bmp3 首字=偏移表[0]）
    import struct as st
    if st.unpack_from("<I", chk, ROM_LBA*512)[0] != 0x00400000:
        ok = False; print("SELFCHK FAIL: bmp 头 magic @0x8A000000 落位")
    bmp3_w0 = st.unpack_from("<I", open(a.rom, "rb").read(), 0)[0]
    if st.unpack_from("<I", chk, ROM_LBA*512 + BMP3_OFF)[0] != bmp3_w0:
        ok = False; print("SELFCHK FAIL: bmp3 @0x8A040000 落位")

    print("=" * 64)
    print(f"镜像: {a.out}")
    print(f"大小: {len(img):,} B = {total_lbas:,} 扇区（卡容量需 ≥ {len(img)/1e6:.0f} MB，要求 SDHC）")
    print(f"  SUPER   LBA 0                 ver={FMT_VER}  super_crc=0x{sb_crc:08x}")
    print(f"  WEIGHTS LBA {WT_LBA}..{WT_LBA+wt_secs-1}  {len(wt):,} B → 0x{WT_DST:08X}  crc=0x{wt_crc:08x}")
    print(f"  ROM合并 LBA {ROM_LBA}..{ROM_LBA+rom_secs-1}  {len(merged):,} B → 0x{ROM_DST:08X}  crc=0x{rom_crc:08x}")
    print(f"    其中 bmp  {len(bmp):,} B @段内 0（→DDR 0x8A000000）")
    print(f"    其中 bmp3 {len(rom):,} B @段内 {BMP3_OFF:,}（→DDR 0x8A040000，原位）")
    print(f"自检: {'OK' if ok else 'FAIL —— 不要写卡！'}")
    print("=" * 64)
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
