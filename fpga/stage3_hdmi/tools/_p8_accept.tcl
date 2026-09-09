# _p8_accept.tcl — P8 烧板验收快探：SCRATCH[0..34] + JOBTOT(139) + guard + 调试寄存器
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "P8A: guard(0x44A00080) = [mrd -force 0x44A00080 1] (exp 0x20=32)"
puts "P8A: DBG48=[mrd -force 0x44A00048 1] 84=[mrd -force 0x44A00084 1] 88=[mrd -force 0x44A00088 1]"
set vals [mrd -force 0x8C300000 36]
puts "SCRATCH_BEGIN"
set i 0
foreach v $vals { puts "S\[$i\]=$v"; incr i }
puts "SCRATCH_END"
set jt [mrd -force 0x8C300600 139]
puts "JOBTOT_BEGIN"
foreach v $jt { puts $v }
puts "JOBTOT_END"
exit
