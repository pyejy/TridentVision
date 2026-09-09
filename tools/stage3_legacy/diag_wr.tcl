connect -url tcp:127.0.0.1:3121
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
puts "DIAGWR: 写前读 = [mrd -force 0x44A00004 3]"
mwr -force 0x44A00004 0xA5A50001
mwr -force 0x44A00008 0xA5A50002
mwr -force 0x44A0000C 0xA5A50003
puts "DIAGWR: 写后读 = [mrd -force 0x44A00004 3]"
puts "DIAGWR: done"
exit
