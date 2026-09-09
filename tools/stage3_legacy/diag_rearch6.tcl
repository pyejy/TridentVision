# diag_rearch6.tcl — dump full status page, no grep filtering needed (ASCII only)
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set vals [mrd -force 0x83F00000 8]
puts "D6_RAW_BEGIN"
puts $vals
puts "D6_RAW_END"
