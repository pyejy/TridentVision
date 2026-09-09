# _diag_rate.tcl — 行计数器速率测量：12s 窗内 479→非479 翻转次数 ≈ 相机帧率
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
proc rd48 {} {
    set r [mrd -force 0x44A00048 1]
    scan [lindex $r 1] %x v
    return $v
}
set frames 0
set inpause 1
set t0 [clock milliseconds]
while {[expr {[clock milliseconds] - $t0}] < 12000} {
    set d [rd48]
    set lc [expr {($d >> 17) & 0x1FF}]
    if {$lc != 479} { if {$inpause} { incr frames }; set inpause 0 } else { set inpause 1 }
    after 50
}
set dt [expr {([clock milliseconds] - $t0) / 1000.0}]
puts [format "RATE: frames=%d in %.1fs -> cam_fps=%.2f" $frames $dt [expr {$frames / $dt}]]
# 附带：fw 侧帧完成计数与推理计数
puts "RATE: g_frame_cnt(S1)=[lindex [mrd -force 0x8C300004 1] 1] infer(S0)=[lindex [mrd -force 0x8C300000 1] 1] ndet(S2)=[lindex [mrd -force 0x8C300008 1] 1] shown(S3)=[lindex [mrd -force 0x8C30000C 1] 1]"
exit
