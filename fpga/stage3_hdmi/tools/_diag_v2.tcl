connect
targets -set -filter {name =~ "*MicroBlaze #*"}
stop
after 300
puts "=== REGS ==="
rrd
puts "=== SCRATCH 0..29 ==="
set vals [mrd -force 0x8C300000 30]
set i 0
foreach v $vals { puts "S$i=$v"; incr i }
puts "=== CDMA SR/SA/DA/BTT ==="
puts "CDMA_SR=[lindex [mrd -force 0x44A10004 1] 1]"
puts "CDMA_SA=[lindex [mrd -force 0x44A10018 1] 1]"
puts "CDMA_DA=[lindex [mrd -force 0x44A10020 1] 1]"
puts "CDMA_BTT=[lindex [mrd -force 0x44A10028 1] 1]"
puts "=== STG 头 8 字 ==="
mrd -force 0x40000000 8
exit
