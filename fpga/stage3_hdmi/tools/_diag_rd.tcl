connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "R48a [mrd -force 0x44A00048 1]"
after 200
puts "R48b [mrd -force 0x44A00048 1]"
after 200
puts "R48c [mrd -force 0x44A00048 1]"
puts "LOST [mrd -force 0x44A00010 1]"
exit
