connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set a [mrd -force 0x44A00048 1]
after 5000
set b [mrd -force 0x44A00048 1]
puts "DBG48 a=$a b=$b"
exit
