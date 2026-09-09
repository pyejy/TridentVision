set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set STUB  [file join $ROOT "tools" "_stub5.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
mwr -force 0x00001000 0x0
mwr -force 0x44A00004 0x0
dow $STUB
puts "S5: PC0 = [rrd pc]"
con
after 300
catch {stop}
after 200
puts "S5: PC = [rrd pc]"
puts "S5: LMB1000(exp 000055AA) = [mrd -force 0x00001000 1]"
puts "S5: CFG0(exp 00001234)    = [mrd -force 0x44A00004 1]"
con
after 200
exit
