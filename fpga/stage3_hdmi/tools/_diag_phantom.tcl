# _diag_phantom.tcl — 幻影帧复测：12s 窗内真实回卷数 vs g_frame_cnt 增量 vs 尾字/链路状态
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
proc rd32 {addr} {
    set r [mrd -force $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}
proc rd48 {} { return [rd32 0x44A00048] }
puts [format "TAIL: b0=%08X b1=%08X b2=%08X" [rd32 0x8C095EFC] [rd32 0x8C195EFC] [rd32 0x8C295EFC]]
set g0 [rd32 0x8C300004]
set wraps 0
set inpause 1
set t0 [clock milliseconds]
while {[expr {[clock milliseconds] - $t0}] < 12000} {
    set lc [expr {([rd48] >> 17) & 0x1FF}]
    if {$lc != 479} { if {$inpause} { incr wraps }; set inpause 0 } else { set inpause 1 }
    after 40
}
set g1 [rd32 0x8C300004]
set d48 [rd48]
puts [format "PHANTOM: 真实回卷=%d  g_frame_cnt 增量=%d  幻影比=%.2f" $wraps [expr {($g1 - $g0) & 0xFFFFFFFF}] [expr {$wraps > 0 ? double(($g1 - $g0) & 0xFFFFFFFF) / $wraps : -1}]]
puts [format "DBG48=%08X linkspeed=%d line=%d" $d48 [expr {$d48 & 3}] [expr {($d48 >> 17) & 0x1FF}]]
puts [format "TAIL2: b0=%08X b1=%08X b2=%08X" [rd32 0x8C095EFC] [rd32 0x8C195EFC] [rd32 0x8C295EFC]]
exit
