connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "ROM 首4字 = [mrd -force 0x8A000000 4]"
puts "ROM 8字 = [mrd -force 0x8A000008 4]"
exit
