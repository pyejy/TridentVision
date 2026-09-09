# dump_board_rearch.tcl — REARCH-v1 上板对拍 dump（固件跑完帧后）
# 输出：dumps_rearch/input_dump.bin（288KB）+ dumps_rearch/act_dump.bin（1.81MB）
# REARCH 口径：ACT_BASE=0x100000 字（0x8200_0000）；MEM_WORDS=1105276
#   → 激活区 = 1105276-1048576 = 56700 个 256b 字 = 453600 个 32b 字
# 用法：cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat dump_board_rearch.tcl'（经 run_xsct.py）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set OUT   [file join $ROOT "dumps_rearch"]
file mkdir $OUT

connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 500

puts "DUMPBD: dump 输入区（288KB）..."
mrd -bin -file [file join $OUT "input_dump.bin"] 0x80000000 73728

puts "DUMPBD: dump 激活区（1.81MB）..."
mrd -bin -file [file join $OUT "act_dump.bin"] 0x82000000 453600

puts "DUMPBD: 完成 -> $OUT （PC 侧跑 check_stage3_rearch.py 对拍 82 点）"
con
