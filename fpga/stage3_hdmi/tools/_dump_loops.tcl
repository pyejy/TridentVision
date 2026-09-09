connect
targets -set -filter {name =~ "*MicroBlaze #*"}
mrd -bin -file busy_jobloops.bin 0x8C300100 139
set s4a [mrd -force 0x8C300010 1]
after 1500
set s4b [mrd -force 0x8C300010 1]
after 1500
set s4c [mrd -force 0x8C300010 1]
puts "stage采样: $s4a | $s4b | $s4c"
exit
