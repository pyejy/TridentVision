connect
targets -set -filter {name =~ "*MicroBlaze #*"}
mwr -force 0x44A00044 2
puts "WROTE_OFF(2)"
after 500
puts "OFF_a: [mrd -force 0x44A00048 1]"
after 2000
puts "OFF_b: [mrd -force 0x44A00048 1]"
after 2000
puts "OFF_c: [mrd -force 0x44A00048 1]"
mwr -force 0x44A00044 3
puts "WROTE_ON(3)"
after 500
puts "ON_a : [mrd -force 0x44A00048 1]"
after 2000
puts "ON_b : [mrd -force 0x44A00048 1]"
exit
