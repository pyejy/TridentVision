# _qread.tcl — 快读 SCRATCH/PC/DBG48
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 150
puts "Q PC: [catch {rrd pc} p] $p"
puts "Q SCRATCH: [catch {mrd -force 0x8C300000 4} r3] $r3"
puts "Q DBG48: [catch {mrd -force 0x44A00048 1} r5] $r5"
con
puts "Q done"
exit
