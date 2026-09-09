# dump_board_hdmi.tcl — M4D 线 2：固件跑完后 dump 激活区，供 PC 对拍（对齐线 1 dump_board.tcl）
# 输出：stage3_hdmi/dumps/input_dump.bin（288KB，字 0 起） + act_dump.bin（字 0x100000 起，3.54MB）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set OUT   [file join $ROOT "dumps"]
file mkdir $OUT

connect
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
after 500

puts "DUMPBD: dump 输入区（288KB）..."
mrd -bin -file [file join $OUT "input_dump.bin"] 0x80000000 73728

puts "DUMPBD: dump 激活区（3.54MB）..."
# ACT_BASE=0x100000 字 -> 0x8000_0000+0x100000*32 = 0x8200_0000
mrd -bin -file [file join $OUT "act_dump.bin"] 0x82000000 885744

puts "DUMPBD: 完成 -> $OUT （PC 侧 CHECK_DUMPS=... check_stage3.py 对拍 134 点）"
con
exit
