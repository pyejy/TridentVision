# _guard_watch.tcl — 40s 观测 GUARD 状态迁移（病态相机上期望 ENTER）
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
proc rd {a} { set r [mrd -force $a 1]; scan [lindex $r 1] %x v; return $v }
for {set i 0} {$i < 20} {incr i} {
    set g [rd 0x8C300080]; set ema [rd 0x8C30008C]; set en [rd 0x8C300090]
    set inf [rd 0x8C300000]; set sh [rd 0x8C30000C]
    puts [format "GW t=+%2ds guard=%u ema=%4u enters=%u infer=%u shown=%u" [expr {$i*2}] $g $ema $en $inf $sh]
    after 2000
}
puts "GW_DONE"
exit
