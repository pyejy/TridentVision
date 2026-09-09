connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "LOST: [mrd -force 0x44A00010 1]"
puts "B0a : [mrd -force 0x8C000000 4]"
puts "B1a : [mrd -force 0x8C100000 4]"
after 3000
puts "B0b : [mrd -force 0x8C000000 4]"
puts "B1b : [mrd -force 0x8C100000 4]"
puts "DBG48: [mrd -force 0x44A00048 1]"
exit
