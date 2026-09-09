# diag_rearch3.tcl — read progress markers (ASCII only)
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "D3: state=[state]"
puts "D3: magic/jid/phase/failsig:"
puts "D3:   [mrd -force 0x83F00000 8]"
puts "D3: CTRL=[mrd -force 0x44A00000]"
puts "D3: CYCTOT=[mrd -force 0x44A00050]"
