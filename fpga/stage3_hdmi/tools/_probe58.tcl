connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "=== engine regs (JTAG master) ==="
puts "CTRL    =[lindex [mrd -force 0x44A00000 1] 1]"
puts "CFG0    =[lindex [mrd -force 0x44A00004 1] 1]"
puts "CYC_MAC =[lindex [mrd -force 0x44A0004C 1] 1]"
puts "CYC_TOT =[lindex [mrd -force 0x44A00050 1] 1]"
puts "SCRATCH4(jid)=[lindex [mrd -force 0x8C300010 1] 1]"
puts "=== PC sample #1 ==="
stop
after 200
set r1 [rrd]
set pc1 [lsearch -inline -regexp $r1 {(?i)pc}]
puts "PC1: $pc1"
puts "=== resume 1s, sample #2 ==="
con
after 1000
stop
after 200
set r2 [rrd]
set pc2 [lsearch -inline -regexp $r2 {(?i)pc}]
puts "PC2: $pc2"
if {$pc1 eq $pc2} { puts "VERDICT: MB STALLED (PC fixed)" } else { puts "VERDICT: MB RUNNING (PC moved) -> software loop" }
con
exit
