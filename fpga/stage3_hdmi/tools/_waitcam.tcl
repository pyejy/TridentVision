connect
targets -set -filter {name =~ "*MicroBlaze #*"}
after 30000
puts "DBG48 t+30 = [lindex [mrd -force 0x44A00048 1] 1]"
after 15000
puts "DBG48 t+45 = [lindex [mrd -force 0x44A00048 1] 1] infer=[lindex [mrd -force 0x8C300000 1] 1]"
after 15000
puts "DBG48 t+60 = [lindex [mrd -force 0x44A00048 1] 1] infer=[lindex [mrd -force 0x8C300000 1] 1]"
exit
