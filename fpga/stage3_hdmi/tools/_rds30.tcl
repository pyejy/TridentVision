connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "SCRATCH30(retry)=[lindex [mrd -force 0x8C300078 1] 1]  SCRATCH0(infer)=[lindex [mrd -force 0x8C300000 1] 1]"
exit
