connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "bank0 row0 头16字: [mrd -force 0x8C000000 16]"
puts "bank1 row0 头16字: [mrd -force 0x8C100000 16]"
puts "bank2 row0 头16字: [mrd -force 0x8C200000 16]"
puts "bank0 row1 头8字: [mrd -force 0x8C000500 8]"
puts "bank0 row479尾: [mrd -force 0x8C095F00 8]"
puts "SCRATCH: [mrd -force 0x8C300000 8]"
puts "DBG48: [mrd -force 0x44A00048]"
exit
