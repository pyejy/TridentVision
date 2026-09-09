# diag_rearch9.tcl — dump model.0 key words (ASCII only)
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "D9 w0:    [mrd -force 0x82000000 8]"
puts "D9 mid:   [mrd -force 0x82009300 8]"
puts "D9 t1fst: [mrd -force 0x82012000 8]"
puts "D9 last:  [mrd -force 0x820232E0 8]"
