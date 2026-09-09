# diag_pc.tcl — 读 MB PC/寄存器，定位固件卡死位置
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "DIAGPC: state=[state]"
puts "DIAGPC: PC = [rrd pc]"
puts "DIAGPC: R1(sp) = [rrd r1]"
puts "DIAGPC: R15(ret) = [rrd r15]"
puts "DIAGPC: MSR = [rrd msr]"
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }
set pc [lindex [rrd pc] end]
puts "DIAGPC: PC 附近指令 = [mrd -force $pc 2]"
puts "DIAGPC: done"
exit
