connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts [mrd -force 0x8C300050 8]
after 1000
puts [mrd -force 0x8C300050 8]
exit
