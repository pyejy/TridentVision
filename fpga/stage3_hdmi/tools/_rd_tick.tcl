connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts [mrd -force 0x8C300000 24]
after 1500
puts [mrd -force 0x8C300000 24]
exit
