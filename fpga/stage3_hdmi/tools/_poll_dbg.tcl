connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "DBG48: [mrd -force 0x44A00048 1]"
puts "WD8C : [mrd -force 0x44A0008C 1]"
puts "SCR04: [mrd -force 0x8C300000 5]"
exit
