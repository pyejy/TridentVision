# _cam_reinit60.tcl — 强制 GVCP 全量重初始化（含曝光 60ms/增益 8.0 重写）
# 手法：先武装看门狗 timeout=1s → 继电器断电 60s（无 frame_start → stream_bad 必然置位，
#       wd_kick 电平挂起；相机回电链路恢复瞬间 gvcp 在 RUNNING/HB 宽限外见 kick → S_ERROR
#       → S_IDLE → Discovery → WRITEREG 全序列）→ 观察 120s 至 RUNNING+行活动。
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
proc gv {} {
    set d [lindex [mrd -force 0x44A00048 1] 1]
    scan $d "%x" dv
    return [list $dv [expr {($dv >> 5) & 0x1F}] [expr {($dv >> 17) & 0x1FF}]]
}
puts "RI: 武装看门狗 timeout=1s"
mwr -force 0x44A0008C 1
after 300
puts "RI: 继电器 OFF 60s..."
mwr -force 0x44A00044 2
after 60000
puts "RI: 继电器 ON，观察 gvcp 状态迁移 + 行活动 120s"
mwr -force 0x44A00044 3
set t0 [clock milliseconds]
set prev -1
set move 0
set saw_err 0
set saw_run -1
while {[expr {[clock milliseconds] - $t0}] < 120000} {
    lassign [gv] dv g lc
    if {$lc != 479} { incr move }
    if {$g == 11} { set saw_err 1 }
    if {$g == 8 && $saw_run < 0} { set saw_run [expr {[clock milliseconds] - $t0}] }
    set key [expr {$g * 1000 + ($lc != 479)}]
    if {$key != $prev} {
        puts [format "RI t=+%dms gvcp=%d line=%d D48=%08X %s" [expr {[clock milliseconds] - $t0}] $g $lc $dv [expr {$lc != 479 ? "MOVING" : ""}]]
        set prev $key
    }
    after 150
}
puts "RI: saw_err=$saw_err first_running=+${saw_run}ms 行活动样本=$move"
puts "RI: 复武装 timeout=3"
mwr -force 0x44A0008C 3
after 2000
lassign [gv] dv g lc
puts [format "RI: 终态 gvcp=%d line=%d D48=%08X" $g $lc $dv]
exit
