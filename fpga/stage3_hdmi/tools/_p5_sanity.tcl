connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "GUARD_DEF 0x80 = [mrd -force 0x44A00080 1]"
puts "LINEFIFO  0x84 = [mrd -force 0x44A00084 1]"
after 300
puts "LINEFIFO2 0x84 = [mrd -force 0x44A00084 1]"
puts "FRSTATE   0x88 = [mrd -force 0x44A00088 1]"
puts "LOST      0x10 = [mrd -force 0x44A00010 1]"
exit
