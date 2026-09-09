# _live_probe.tcl — 烧后验活：SCRATCH[1] 双采样（相机帧计数）+ SCRATCH[0]（推理环）+ DBG48
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set a1 [mrd -force 0x8C300004 1]
set a0 [mrd -force 0x8C300000 1]
after 5000
set b1 [mrd -force 0x8C300004 1]
set b0 [mrd -force 0x8C300000 1]
set d48 [mrd -force 0x44A00048 1]
puts "S1_a=[lindex $a1 1] S1_b=[lindex $b1 1] (相机帧计数，5s 双采样，~82 增量=16.5fps)"
puts "S0_a=[lindex $a0 1] S0_b=[lindex $b0 1] (推理环计数)"
puts "DBG48=[lindex $d48 1]"
exit
