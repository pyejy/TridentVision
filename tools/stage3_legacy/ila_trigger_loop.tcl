# ila_trigger_loop.tcl — 密集发事务：200 次 STATUS 读 + 20 次 TX 写
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
stop
after 200
puts "TRIG: state=[state]"
for {set i 0} {$i < 200} {incr i} { mrd -force 0x40600008 }
for {set i 0} {$i < 20} {incr i} { mwr -force 0x40600004 0x55 }
for {set i 0} {$i < 50} {incr i} { mrd -force 0x44A00010 }
puts "TRIG: 200读+20写+50CFG读 已发完"
exit
