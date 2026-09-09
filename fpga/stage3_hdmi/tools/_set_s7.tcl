connect
targets -set -filter {name =~ "*MicroBlaze #*"}
mwr -force 0x8C30001C 0x44
puts "S7=[lindex [mrd -force 0x8C30001C 1] 1]"
exit
