connect
targets -set -filter {name =~ "*MicroBlaze #*"}
stop
after 200
puts "PC=[lindex [rrd pc] 1]"
puts "R_CTRL=[lindex [mrd -force 0x44A00000 1] 1]"
puts "ROM_ADDR=[lindex [mrd -force 0x44A0003C 1] 1]"
con
exit
