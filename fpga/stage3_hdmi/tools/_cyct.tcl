connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "TOT1=[lindex [mrd -force 0x44A00050 1] 1] MAC1=[lindex [mrd -force 0x44A0004C 1] 1]"
after 2000
puts "TOT2=[lindex [mrd -force 0x44A00050 1] 1] MAC2=[lindex [mrd -force 0x44A0004C 1] 1]"
exit
