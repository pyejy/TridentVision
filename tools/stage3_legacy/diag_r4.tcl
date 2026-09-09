connect -url tcp:127.0.0.1:3121
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
puts "DIAGR4: r4 = [rrd r4]"
puts "DIAGR4: r3 = [rrd r3]"
puts "DIAGR4: STATUS = [mrd -force 0x44A00000 16]"
puts "DIAGR4: done"
exit
