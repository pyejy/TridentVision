connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
set d [lindex [mrd -force 0x44A00048 1] 1]
scan $d "%x" dv
puts [format "ORIG: DBG48=%08X gvcp=%d wr_step=%d line=%d linkspeed=%d" $dv [expr {($dv>>5)&0x1F}] [expr {($dv>>10)&0x7}] [expr {($dv>>17)&0x1FF}] [expr {$dv&3}]]
puts [format "ORIG: WD=%s" [lindex [mrd -force 0x44A0008C 1] 1]]
after 8000
set d2 [lindex [mrd -force 0x44A00048 1] 1]
scan $d2 "%x" dv2
puts [format "ORIG+8s: DBG48=%08X gvcp=%d line=%d" $dv2 [expr {($dv2>>5)&0x1F}] [expr {($dv2>>17)&0x1FF}]]
exit
