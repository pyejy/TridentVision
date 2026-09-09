# diag_rearch5.tcl — halt, real PC, verify LMB .text vs ELF (ASCII only)
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "D5: state=[state]"
puts "D5: PC=[rrd pc]"
puts "D5: LMB 0x20..0x2C: [mrd -force 0x20 4]"
puts "D5: LMB 0x00..0x0C: [mrd -force 0x00 4]"
con
