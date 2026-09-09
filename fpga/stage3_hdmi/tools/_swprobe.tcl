connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set sw [lindex $argv 0]
mwr -force 0x8C30001C $sw
puts "SW=$sw set"
exit
