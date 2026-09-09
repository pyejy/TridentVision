connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "SCRATCH7=[lindex [mrd -force 0x8C30001C 1] 1] infer=[lindex [mrd -force 0x8C300000 1] 1] stage=[lindex [mrd -force 0x8C300010 1] 1]"
after 2000
puts "infer=[lindex [mrd -force 0x8C300000 1] 1] stage=[lindex [mrd -force 0x8C300010 1] 1]"
exit
