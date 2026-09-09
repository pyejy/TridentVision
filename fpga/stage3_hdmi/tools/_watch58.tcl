connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "t0: CTRL=[lindex [mrd -force 0x44A00000 1] 1] DBG1=[lindex [mrd -force 0x44A00054 1] 1] DBG2=[lindex [mrd -force 0x44A00058 1] 1] CYCT=[lindex [mrd -force 0x44A00050 1] 1]"
after 3000
puts "t1: CTRL=[lindex [mrd -force 0x44A00000 1] 1] DBG1=[lindex [mrd -force 0x44A00054 1] 1] DBG2=[lindex [mrd -force 0x44A00058 1] 1] CYCT=[lindex [mrd -force 0x44A00050 1] 1]"
exit
