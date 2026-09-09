# diag_esr.tcl — 读异常状态寄存器定位异常类型
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "DIAGESR: state=[state]"
foreach r {esr ear r17 btr fsr} {
    if {[catch {rrd $r} v]} { puts "DIAGESR: $r = <不可读>" } else { puts "DIAGESR: $r = $v" }
}
puts "DIAGESR: PC = [rrd pc]"
puts "DIAGESR: done"
exit
