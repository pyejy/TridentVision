connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "LOST_FRAMES reg 0x44A00010 = [mrd -force 0x44A00010 1]"
exit
