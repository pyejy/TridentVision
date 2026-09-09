connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "tick/infer 双采样 5s:"
set a [mrd -force 0x8C300000 1]; set c [mrd -force 0x8C300020 1]
after 5000
set b [mrd -force 0x8C300000 1]; set d [mrd -force 0x8C300020 1]
puts "  infer: $a -> $b"
puts "  line : $c -> $d"
puts "lost 0x44A00010: [mrd -force 0x44A00010 1]"
puts "cfg_guard 0x80 : [mrd -force 0x44A00080 1]"
puts "waterline 0x84 : [mrd -force 0x44A00084 1]"
puts "fr_state 0x88  : [mrd -force 0x44A00088 1]"
exit
