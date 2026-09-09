# diag_rearch7.tcl — engine FSM debug regs (ASCII only)
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "D7: CTRL    = [mrd -force 0x44A00000]"
puts "D7: dbg1 54 = [mrd -force 0x44A00054]"
puts "D7: dbg2 58 = [mrd -force 0x44A00058]"
puts "D7: rom_addr(3C) = [mrd -force 0x44A0003C]"
