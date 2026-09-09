# _m4d_fixdump.tcl — M4D 134点回归·dump 段（在 _m4d_fixrun.tcl 之后跑）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set OUT   [file join $ROOT "dumps"]
file mkdir $OUT
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "DUMP: SCRATCH[4] = [mrd -force 0x8C300010 1]"
puts "DUMP: dump 输入区 -> input_dump.bin ..."
mrd -bin -file [file join $OUT "input_dump.bin"] 0x80000000 73728
puts "DUMP: dump 激活区 -> act_dump.bin（885744 字，约数分钟）..."
mrd -bin -file [file join $OUT "act_dump.bin"] 0x82000000 885744
con
after 200
puts "DUMP: 完成 -> $OUT"
exit
