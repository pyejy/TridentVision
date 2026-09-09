connect
targets -set -filter {name =~ "*MicroBlaze #*"}
mwr -force 0x44A00080 32
after 50
puts "GUARD_RB [mrd -force 0x44A00080 1]"
exit
