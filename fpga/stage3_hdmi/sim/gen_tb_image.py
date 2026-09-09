#!/usr/bin/env python3
# gen_tb_image.py — 生成 tb 用迷你 TF 卡镜像（hex 字节流, $readmemh 格式）
# 布局（与 tb_tf_loader.v / sd_spi_card_model.v 参数严格同源）：
#   LBA0       super: magic "TRIDENT3" + fmt_ver=1 + total=26
#                    wt  {lba=16, secs=8, bytes=4096, dst=0x80080000, crc32}
#                    rom {lba=24, secs=2, bytes=1000, dst=0x8A040000, crc32}（末扇区截断测试）
#                    super_crc32（0x38..0x3B 置零口径）
#   LBA16..23  wt 数据 4096B（确定性伪随机）
#   LBA24..25  rom 数据 1024B（前 1000B 有效, 尾部补零）
# 输出：sim/tb_tf_image.hex（每行一字节）；同时打印各 CRC 供 tb 注释参考。
import zlib, struct, os

WT_LBA, WT_SECS, WT_BYTES, WT_DST = 16, 8, 4096, 0x80080000
ROM_LBA, ROM_SECS, ROM_BYTES, ROM_DST = 24, 2, 1000, 0x8A040000
TOTAL_LBAS = 26

wt_data  = bytes(((i * 7 + (i >> 4) * 3 + 0x11) & 0xFF) for i in range(WT_BYTES))
rom_data = bytes(((i * 5 + (i >> 3) * 7 + 0x42) & 0xFF) for i in range(ROM_BYTES))

wt_crc  = zlib.crc32(wt_data)  & 0xFFFFFFFF
rom_crc = zlib.crc32(rom_data) & 0xFFFFFFFF

# ---- 超级块（512B） ----
sb = bytearray(512)
sb[0:8] = b"TRIDENT3"
struct.pack_into("<I", sb, 0x08, 1)                    # fmt_ver
struct.pack_into("<I", sb, 0x0C, TOTAL_LBAS)
struct.pack_into("<IIIII", sb, 0x10, WT_LBA, WT_SECS, WT_BYTES, WT_DST, wt_crc)
struct.pack_into("<IIIII", sb, 0x24, ROM_LBA, ROM_SECS, ROM_BYTES, ROM_DST, rom_crc)
sb_crc = zlib.crc32(bytes(sb[:0x38]) + b"\x00\x00\x00\x00" + bytes(sb[0x3C:])) & 0xFFFFFFFF
struct.pack_into("<I", sb, 0x38, sb_crc)

# ---- 组镜像 ----
img = bytearray(TOTAL_LBAS * 512)
img[0:512] = sb
img[WT_LBA*512 : WT_LBA*512+WT_BYTES] = wt_data
img[ROM_LBA*512 : ROM_LBA*512+ROM_BYTES] = rom_data
# rom 末扇区尾部保持 0

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "tb_tf_image.hex")
with open(out, "w") as f:
    for b in img:
        f.write(f"{b:02x}\n")

print(f"OK: {out}  {len(img)} B ({TOTAL_LBAS} LBA)")
print(f"wt_crc  = 0x{wt_crc:08x}")
print(f"rom_crc = 0x{rom_crc:08x}")
print(f"sb_crc  = 0x{sb_crc:08x}")
print(f"wt[0:16]  = {wt_data[:16].hex(' ')}")
print(f"rom[0:16] = {rom_data[:16].hex(' ')}")
