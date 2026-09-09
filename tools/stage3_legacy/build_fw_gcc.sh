#!/bin/bash
# build_fw_gcc.sh — stage-3 固件命令行编译（mb-gcc 直编，绕开 Vitis app 框架）
# 依赖：stage3_vitis BSP 已 generate（build_fw.tcl/_bsp_build.tcl 已跑）
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BSP="$ROOT/stage3_vitis/stage3_plat/microblaze_0/standalone_domain/bsp/microblaze_0"
MBGCC="/d/Xilinx/Vitis/2024.1/gnu/microblaze/nt/bin/mb-gcc.exe"
OUT="$ROOT/fw/build"
mkdir -p "$OUT"

# 2026-07-23 硅上破案：本 BD MicroBlaze 为极简配置（C_USE_BARREL=0 / C_USE_PCMP_INSTR=0 /
# C_USE_HW_MUL=0），桶移与模式比较指令在硅上归零（目的寄存器得 0/垃圾），job 描述符字段
# 提取全灭 → CFG 写 0 → 引擎挂死 → job0 超时 FAILED。故移除 -mxl-barrel-shift /
# -mxl-pattern-compare，改用软件移位（与 libgcc 无桶移 multilib 匹配）。
"$MBGCC" -O2 -g -mlittle-endian -mcpu=v11.0 -mno-xl-barrel-shift -mno-xl-pattern-compare \
    -ffunction-sections -fdata-sections -fno-builtin \
    -I"$BSP/include" -I"$ROOT/fw/generated" \
    -c "$ROOT/fw/src/main.c" -o "$OUT/main.o"

"$MBGCC" -O2 -mlittle-endian -mcpu=v11.0 -mno-xl-barrel-shift -mno-xl-pattern-compare \
    -Wl,-T,"$ROOT/fw/lscript.ld" -Wl,--no-relax -Wl,--gc-sections \
    -L"$BSP/lib" \
    -o "$OUT/stage3_fw.elf" "$OUT/main.o" \
    -Wl,--start-group,-lxil,-lgcc,-lc,--end-group

ls -la "$OUT/stage3_fw.elf"
echo "[build_fw_gcc] OK: $OUT/stage3_fw.elf"
