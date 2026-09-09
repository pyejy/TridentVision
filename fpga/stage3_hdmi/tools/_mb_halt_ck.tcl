# _mb_halt_ck.tcl — 停机有效性+LMB 可写性诊断
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "HC: PC#1 = [rrd pc]"
after 1000
puts "HC: PC#2 = [rrd pc]（stopped 期间应不变）"
puts "HC: LMB 0x0000[4] = [mrd -force 0x00000000 4]"
puts "HC: LMB 0x7000[4] = [mrd -force 0x00007000 4]"
puts "HC: 试写 LMB 0x7000..."
mwr -force 0x00007000 0xDEADBEEF
puts "HC: 回读 0x7000 = [mrd -force 0x00007000 4]"
puts "HC: rst -processor..."
rst -processor
puts "HC: rst 后立即 PC = [rrd pc]"
after 500
catch {stop}
puts "HC: 500ms 后 PC = [rrd pc]"
puts "HC: TF_STAT = [mrd -force 0x44A00090 1]"
con
after 200
exit
