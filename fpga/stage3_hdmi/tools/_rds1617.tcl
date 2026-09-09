connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "S16(in-win steps)=[lindex [mrd -force 0x8C300040 1] 1]  S17(total steps)=[lindex [mrd -force 0x8C300044 1] 1]  S22(jobs tick)=[lindex [mrd -force 0x8C300058 1] 1]  S24(frame tick)=[lindex [mrd -force 0x8C300060 1] 1]"
after 800
puts "again: S16=[lindex [mrd -force 0x8C300040 1] 1]  S17=[lindex [mrd -force 0x8C300044 1] 1]"
exit
