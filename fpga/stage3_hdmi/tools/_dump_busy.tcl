connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "S0(t0) = [mrd -force 0x8C300000 1]"
mrd -bin -file busy_jobmac.bin 0x8C300400 139
mrd -bin -file busy_jobtot.bin 0x8C300600 139
mrd -bin -file busy_scratch.bin 0x8C300000 8
after 10000
puts "S0(t0+10s) = [mrd -force 0x8C300000 1]"
exit
