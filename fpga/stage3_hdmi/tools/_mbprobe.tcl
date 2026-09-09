# _mbprobe.tcl — v2 自启 MB 状态深查：先 stop 再读全部，最后 con 恢复
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
proc rd {a n} {
    if {[catch {mrd -force $a $n} r]} { return "ERR:$r" }
    return $r
}
if {[catch {stop} e]} { puts "PROBE stop fail: $e" }
after 200
puts "PROBE PC: [rrd pc]"
puts "PROBE MSR: [catch {rrd msr} m] $m"
puts "PROBE infer_raw: [rd 0x8C300000 1]"
puts "PROBE TF90: [rd 0x44A00090 1]"
puts "PROBE DBG48: [rd 0x44A00048 1]"
puts "PROBE LMB 0x0-0x1C: [rd 0x00000000 8]"
puts "PROBE LMB 0x7a00: [rd 0x00007a00 4]"
puts "PROBE WT 0x80080000: [rd 0x80080000 4]"
con
puts "PROBE done"
exit
