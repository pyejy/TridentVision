# _health.tcl — 演示固化全项健康采样（不停 MB 除 PC 快照外）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "H SCR0..3(infer/frame/ndet/shown): [mrd -force 0x8C300000 4]"
puts "H lost(0x44A00010):               [mrd -force 0x44A00010 1]"
puts "H R_CTRL(0x44A00000):             [mrd -force 0x44A00000 1]"
puts "H DBG48:                          [mrd -force 0x44A00048 1]"
puts "H WATCHDOG(0x44A0008C):           [mrd -force 0x44A0008C 1]"
puts "H TF_STAT:                        [mrd -force 0x44A00090 1]"
puts "H SCR4..7:                        [mrd -force 0x8C300010 4]"
puts "H done"
exit
