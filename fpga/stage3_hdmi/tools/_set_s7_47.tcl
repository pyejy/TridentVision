connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "S7(before)=[lindex [mrd -force 0x8C30001C 1] 1]"
mwr -force 0x8C30001C 0x47
puts "S7(after)=[lindex [mrd -force 0x8C30001C 1] 1]"
exit
