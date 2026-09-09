connect -url tcp:127.0.0.1:3121
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
puts "POLL: pc = [rrd pc]"
puts "POLL: STATUS = [mrd -force 0x44A00000 1]"
puts "POLL: ROM_ADDR = [mrd -force 0x44A0003C 1]"
puts "POLL: 0xEFC=停机成功点"
exit
