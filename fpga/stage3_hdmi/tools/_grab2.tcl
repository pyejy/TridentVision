# _grab2.tcl — dump 输入区 + 激活区（134 判据输入）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set OUT   [file join $ROOT "dumps"]
file mkdir $OUT
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "G2: SCRATCH[4] = [mrd -force 0x8C300010 1]"
puts "G2: dump 输入区 -> input_dump.bin"
mrd -bin -file [file join $OUT "input_dump.bin"] 0x80000000 73728
puts "G2: dump 激活区 -> act_dump.bin（885744 字）..."
set t0 [clock seconds]
mrd -bin -file [file join $OUT "act_dump.bin"] 0x82000000 885744
puts "G2: act dump 耗时 [expr {[clock seconds]-$t0}]s"
con
after 200
puts "G2: done"
exit
