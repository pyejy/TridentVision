# diag_rearch8.tcl — manual START experiment (ASCII only)
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "D8: state=[state]"
# job0 cfg is still in regs from fw run; issue START manually
mwr -force 0x44A00000 0x00000001
after 100
puts "D8: t+100ms: dbg_state=[mrd -force 0x44A00054] CYCTOT=[mrd -force 0x44A00050] CTRL=[mrd -force 0x44A00000]"
after 2000
puts "D8: t+2.1s : dbg_state=[mrd -force 0x44A00054] CYCTOT=[mrd -force 0x44A00050] CTRL=[mrd -force 0x44A00000]"
con
