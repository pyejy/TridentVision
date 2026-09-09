connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set a [lindex [mrd -force 0x8C300000 1] 1]
set w1 [lindex [mrd -force 0x44A00084 1] 1]
after 3000
set b [lindex [mrd -force 0x8C300000 1] 1]
set w2 [lindex [mrd -force 0x44A00084 1] 1]
puts "infer: $a -> $b"
puts "water: $w1 -> $w2"
puts "lost: [mrd -force 0x44A00010 1]"
puts "cfg_guard: [mrd -force 0x44A00080 1]"
exit
