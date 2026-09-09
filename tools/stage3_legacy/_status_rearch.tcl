connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "STATUS: [mrd -force 0x83F00000 8]"
