connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "S0 = [mrd -force 0x8C300000 1]"
after 3000
puts "S0+3s = [mrd -force 0x8C300000 1]"
after 3000
puts "S0+6s = [mrd -force 0x8C300000 1]"
puts "S2(ndet) = [mrd -force 0x8C300008 1]"
puts "S4(stage) = [mrd -force 0x8C300010 1]"
exit
