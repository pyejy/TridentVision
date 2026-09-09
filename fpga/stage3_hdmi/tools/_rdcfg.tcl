connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "CTRL=[lindex [mrd -force 0x44A00000 1] 1]"
puts "CFG0=[lindex [mrd -force 0x44A00004 1] 1]"
puts "HW  =[lindex [mrd -force 0x44A00008 1] 1]"
puts "HWO =[lindex [mrd -force 0x44A0000C 1] 1]"
puts "ROM_ADDR=[lindex [mrd -force 0x44A0003C 1] 1]"
exit
