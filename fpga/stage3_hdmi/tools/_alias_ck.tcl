connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "AL: LMB 0x0000[8] = [mrd -force 0x00000000 8]"
puts "AL: LMB 0x7000[4] = [mrd -force 0x00007000 4]"
con
after 200
exit
