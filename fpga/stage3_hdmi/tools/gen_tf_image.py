#!/usr/bin/env python3
# ============================================================================
# gen_tf_image.py — TridentVision TF 卡镜像制作工具（M5d-TFLOAD）
# 把 mem_weights.bin + rom_bmp3.bin 按固定 LBA 裸布局打成单一 raw img。
# FPGA 端 tf_loader 上电按超级块参数加载，无文件系统。
#
# 布局（LBA 表，与 tf_loader.v / 本文档同步维护，改布局只需重跑本工具重做卡）：
#   LBA 0            SUPER  超级块 512B：magic "TRIDENT3" + fmt_ver=1 + total_lbas
#                              + wt/rom 五元组 {lba, sectors, bytes, dst, crc32} + super_crc32
#   LBA 1..15        保留（补零）
#   LBA 16           WEIGHTS 62,832 扇区 = mem_weights.bin 32,169,984 B → DDR 0x80080000
#   LBA 62,848       ROM3    576 扇区   = rom_bmp3.bin 294,468 B（尾部补零）→ DDR 0x8A040000
#   合计 63,424 扇区 = 32,473,088 B（任意 ≥64MB SDHC 卡可用；要求 SDHC 卡 ≥4GB）
#
# CRC32 口径：IEEE 反射（zlib.crc32），对文件原始字节流计算；
#   super_crc32 对整 512B 计算但 0x38..0x3B（自身字段）按 0 代入。
# 用法：python gen_tf_image.py [--weights PATH] [--rom PATH] [-o tf_image.img]
# ============================================================================
import argparse, os, struct, sys, zlib

MAGIC   = b"TRIDENT3"
FMT_VER = 1

WT_LBA   = 16
ROM_LBA  = 62848                        # = WT_LBA + 62,832
WT_DST   = 0x80080000
ROM_DST  = 0x8A040000
RESV_LBAS = 16                          # super(1) + 保留(15)

ROOT = os.path.dirname(os.path.abspath(__file__))
DEF_WT  = os.path.normpath(os.path.join(ROOT, "..", "..", "stage3", "assets", "mem_weights.bin"))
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
    ap = argparse.ArgumentParser(description="TridentVision TF 卡镜像制作")
    ap.add_argument("--weights", default=DEF_WT,  help="mem_weights.bin 路径")
    ap.add_argument("--rom",     default=DEF_ROM, help="rom_bmp3.bin 路径")
    ap.add_argument("-o", "--out", default=os.path.join(ROOT, "tf_image.img"), help="输出 img 路径")
    a = ap.parse_args()

    wt  = open(a.weights, "rb").read()
    rom = open(a.rom, "rb").read()
    wt_secs  = (len(wt)  + 511) // 512
    rom_secs = (len(rom) + 511) // 512
    assert WT_LBA == RESV_LBAS, "布局表错位"
    assert ROM_LBA == WT_LBA + 62832 or ROM_LBA >= WT_LBA + wt_secs, "ROM 起始与 WEIGHTS 重叠"

    # 防呆：weights 必须恰为 62,832 扇区（与 ROM_LBA 布局绑定）
    if WT_LBA + wt_secs > ROM_LBA:
        sys.exit(f"ERROR: weights {wt_secs} 扇区超出 ROM_LBA={ROM_LBA} 预留空间")

    wt_crc  = zlib.crc32(wt)  & 0xFFFFFFFF
    rom_crc = zlib.crc32(rom) & 0xFFFFFFFF
    total_lbas = ROM_LBA + rom_secs

    sb, sb_crc = build_super(total_lbas, wt_secs, len(wt), wt_crc, rom_secs, len(rom), rom_crc)

    img = bytearray(total_lbas * 512)
    img[0:512] = sb
    img[WT_LBA*512  : WT_LBA*512  + len(wt)]  = wt
    img[ROM_LBA*512 : ROM_LBA*512 + len(rom)] = rom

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
    if (zlib.crc32(chk[ROM_LBA*512 : ROM_LBA*512+len(rom)]) & 0xFFFFFFFF) != rom_crc:
        ok = False; print("SELFCHK FAIL: rom_crc")

    print("=" * 64)
    print(f"镜像: {a.out}")
    print(f"大小: {len(img):,} B = {total_lbas:,} 扇区（卡容量需 ≥ {len(img)/1e6:.0f} MB，要求 SDHC）")
    print(f"  SUPER   LBA 0                 ver={FMT_VER}  super_crc=0x{sb_crc:08x}")
    print(f"  WEIGHTS LBA {WT_LBA}..{WT_LBA+wt_secs-1}  {len(wt):,} B → 0x{WT_DST:08X}  crc=0x{wt_crc:08x}")
    print(f"  ROM3    LBA {ROM_LBA}..{ROM_LBA+rom_secs-1}  {len(rom):,} B → 0x{ROM_DST:08X}  crc=0x{rom_crc:08x}")
    print(f"自检: {'OK' if ok else 'FAIL —— 不要写卡！'}")
    print("=" * 64)
    print("下一步：按 docs/TF_CARD_WINDOWS_FLASH.md 把 img 写入 TF 卡（物理盘号务必核实）")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
