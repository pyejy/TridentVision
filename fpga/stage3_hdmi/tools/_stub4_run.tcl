# _stub4_run.tcl — 纯写桩(当前启动态直接跑, 不重烧)
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set STUB  [file join $ROOT "tools" "_stub4.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
mwr -force 0x44A00004 0x0
mwr -force 0x00007800 0x0
mwr -force 0x8C300020 0x0
dow $STUB
puts "S4: PC0 = [rrd pc]"
con
after 400
catch {stop}
after 200
puts "S4: PC = [rrd pc]"
puts "S4: CFG0(exp CAFE0042)    = [mrd -force 0x44A00004 1]"
puts "S4: LMB7800(exp 12345678) = [mrd -force 0x00007800 1]"
puts "S4: DDR(exp 5A5A0001)     = [mrd -force 0x8C300020 1]"
con
after 200
exit
