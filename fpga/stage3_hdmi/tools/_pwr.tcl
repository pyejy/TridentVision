connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "pwr 前: reg44=[lindex [mrd -force 0x44A00044 1] 1] DBG48=[lindex [mrd -force 0x44A00048 1] 1]"
mwr -force 0x44A00044 3
after 1500
puts "pwr 后: reg44=[lindex [mrd -force 0x44A00044 1] 1] DBG48=[lindex [mrd -force 0x44A00048 1] 1]"
after 1500
puts "DBG48=[lindex [mrd -force 0x44A00048 1] 1] infer=[lindex [mrd -force 0x8C300000 1] 1]"
exit
