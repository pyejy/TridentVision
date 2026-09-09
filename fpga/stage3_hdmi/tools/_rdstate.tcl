connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "infer=[lindex [mrd -force 0x8C300000 1] 1] stage=[lindex [mrd -force 0x8C300010 1] 1]"
after 2000
puts "infer=[lindex [mrd -force 0x8C300000 1] 1] stage=[lindex [mrd -force 0x8C300010 1] 1]"
exit
