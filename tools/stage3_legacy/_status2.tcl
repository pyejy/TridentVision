connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "STATUS2: [mrd -force 0x83F00010 4]"
