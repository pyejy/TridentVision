# live_dump_act.tcl — 实况全激活区 dump（bisect 引擎分叉层用，只读）
set OUT  [file normalize [file join [file dirname [info script]] ".." "dumps"]]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "LVACT: SCRATCH 前 = [mrd -force 0x8C300000 5]"
puts "LVACT: dump act 全量（3.5MB）..."
mrd -bin -file [file join $OUT "live_act2.bin"] 0x82000000 886000
puts "LVACT: SCRATCH 后 = [mrd -force 0x8C300000 5]"
puts "LVACT: 完成"
exit
