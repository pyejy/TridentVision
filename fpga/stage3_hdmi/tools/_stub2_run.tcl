# _stub2_run.tcl — 三路分离桩运行 + 结果回读
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set STUB  [file join $ROOT "tools" "_stub2.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
mwr -force 0x8C300020 0x0
mwr -force 0x8C300024 0x0
mwr -force 0x8C300028 0x0
mwr -force 0x8C30002C 0x0
mwr -force 0x00007800 0x0
rst -processor
after 300
dow $STUB
puts "S2R: PC0 = [rrd pc]"
con
after 400
catch {stop}
after 200
puts "S2R: PC = [rrd pc]"
puts "S2R: SCRATCH[8..11] = [mrd -force 0x8C300020 4]"
puts "S2R: LMB 0x7800(MDM 视角) = [mrd -force 0x00007800 1]"
con
after 200
exit
