connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "SCR16: [mrd -force 0x8C300000 16]"
puts "DBG48: [mrd -force 0x44A00048 1]"
puts "WD8C : [mrd -force 0x44A0008C 1]"
puts "RCTRL: [mrd -force 0x44A00000 1]"
exit
