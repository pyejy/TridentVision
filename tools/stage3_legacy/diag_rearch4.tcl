# diag_rearch4.tcl — PC + MMU write-path test (ASCII only)
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "D4: state=[state]"
puts "D4: PC=[rrd pc]"
puts "D4: XSCT-side write/read test @0x83F00010:"
mwr -force 0x83F00010 0x12345678
puts "D4:   readback=[mrd -force 0x83F00010]"
puts "D4: MB-view of engine CFG0=[mrd -force 0x44A00004]"
