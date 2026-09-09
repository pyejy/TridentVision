connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "WD 0x8C = [mrd -force 0x44A0008C 1]"
after 3000
puts "WD 0x8C = [mrd -force 0x44A0008C 1] (3s later)"
puts "DBG48   = [mrd -force 0x44A00048 1]"
exit
