#!/bin/bash
# build_fw_hdmi.sh — stage3_hdmi (tv3h) 固件命令行编译（mb-gcc 直编）
# 默认用本工程 BSP（stage3_vitis/tv3h_plat ... generate 之后）；
# 在此之前可用 stage-3 的 BSP 做语法/链接预验证（外设集合相同）：
#   BSP_OVERRIDE=../stage3/stage3_vitis/stage3_plat/microblaze_0/standalone_domain/bsp/microblaze_0 \
#       bash tools/build_fw_hdmi.sh
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BSP="$ROOT/stage3_vitis/tv3h_plat/microblaze_0/standalone_domain/bsp/microblaze_0"
if [ -n "$BSP_OVERRIDE" ]; then BSP="$BSP_OVERRIDE"; fi
MBGCC="/d/Xilinx/Vitis/2024.1/gnu/microblaze/nt/bin/mb-gcc.exe"
OUT="$ROOT/fw/build"
mkdir -p "$OUT"

echo "[build_fw_hdmi] BSP = $BSP"
ls "$BSP/lib/libxil.a" > /dev/null

# 2026-07-23 bug#4 修复（同 stage-3）：本 BD MicroBlaze 为极简配置
# （XCI 实证 C_USE_BARREL=0 / C_USE_PCMP_INSTR=0），不得使用
# -mxl-barrel-shift / -mxl-pattern-compare，否则桶移/模式比较指令硅上归零。
"$MBGCC" -O2 -g -mlittle-endian -mcpu=v11.0 \
    -ffunction-sections -fdata-sections -fno-builtin \
    $EXTRA_CFLAGS \
    -I"$BSP/include" -I"$ROOT/fw/generated" \
    -c "$ROOT/fw/src/main.c" -o "$OUT/main.o"

"$MBGCC" -O2 -mlittle-endian -mcpu=v11.0 \
    -Wl,-T,"$ROOT/fw/lscript.ld" -Wl,--no-relax -Wl,--gc-sections \
    -L"$BSP/lib" \
    -o "$OUT/tv3h_fw.elf" "$OUT/main.o" \
    -Wl,--start-group,-lxil,-lgcc,-lc,--end-group

ls -la "$OUT/tv3h_fw.elf"
echo "[build_fw_hdmi] OK: $OUT/tv3h_fw.elf"
