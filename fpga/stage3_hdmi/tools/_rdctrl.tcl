connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "R_CTRL=[lindex [mrd -force 0x44A00000 1] 1]"
puts "R_IN0=[lindex [mrd -force 0x44A00034 1] 1]"
puts "R_OUT=[lindex [mrd -force 0x44A00040 1] 1]"
exit
