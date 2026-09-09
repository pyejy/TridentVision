connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "A0=[lrange [mrd -force 0x80000000 16] 1 end]"
puts "A1=[lrange [mrd -force 0x80040000 16] 1 end]"
after 2500
puts "B0=[lrange [mrd -force 0x80000000 16] 1 end]"
puts "B1=[lrange [mrd -force 0x80040000 16] 1 end]"
puts "infer=[lindex [mrd -force 0x8C300000 1] 1]"
exit
