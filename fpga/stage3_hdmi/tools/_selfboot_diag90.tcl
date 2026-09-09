# _selfboot_diag.tcl — §34 自启诊断：TF_STAT 解码 + MB PC 两次采样判活
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set v [lindex [mrd -force 0x44A00090 1] 1]
scan $v "%x" vv
puts [format "DIAG TF_STAT done=%d err=%d ecode=%d state=%d retry=%d prog_sec=%d" [expr {($vv>>31)&1}] [expr {($vv>>30)&1}] [expr {($vv>>26)&15}] [expr {($vv>>22)&15}] [expr {($vv>>18)&15}] [expr {$vv&0x3FFFF}]]
set d [lindex [mrd -force 0x44A00048 1] 1]
puts "DIAG DBG48=$d"
if {[catch {stop} e]} { puts "DIAG stop fail: $e" }
after 200
set r1 [rrd pc]
puts "DIAG PC1: $r1"
con
after 800
if {[catch {stop} e]} { puts "DIAG stop2 fail: $e" }
after 200
set r2 [rrd pc]
puts "DIAG PC2: $r2"
con
puts "DIAG done"
exit
