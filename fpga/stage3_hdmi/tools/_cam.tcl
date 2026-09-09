connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "DBG48=[lindex [mrd -force 0x44A00048 1] 1]"
puts "R_CTRL=[lindex [mrd -force 0x44A00000 1] 1]"
after 500
puts "DBG48=[lindex [mrd -force 0x44A00048 1] 1]"
puts "TAIL0=[lindex [mrd -force 0x8C0ED77C 1] 1]"
after 500
puts "TAIL0=[lindex [mrd -force 0x8C0ED77C 1] 1]"
exit
