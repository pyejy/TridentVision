# _cam_restart.tcl — 远程重启相机一轮：断电10s→上电→40s验流→无流则踢一脚重初始化→再验25s
# 看门狗全程保持 timeout=0（踢一脚仅为瞬时强制重初始化，终态回 0=disarmed）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set off_s 60
if {[llength $argv] >= 1} { set off_s [expr {int([lindex $argv 0])}] }
mwr -force 0x44A0008C 0
puts "CR: relay OFF ${off_s}s..."
mwr -force 0x44A00044 2
after [expr {$off_s * 1000}]
mwr -force 0x44A00044 3
puts "CR: relay ON -> t0"
set t0 [clock milliseconds]
proc rel {t0} { expr {[clock milliseconds] - $t0} }
set prev -1
set mv1 0
# 阶段1：自然恢复观察 40s
while {[rel $t0] < 40000} {
    set d [lindex [mrd -force 0x44A00048 1] 1]
    scan $d "%x" dv
    set g [expr {($dv >> 5) & 0x1F}]
    set lc [expr {($dv >> 17) & 0x1FF}]
    if {$lc != 479} { incr mv1 }
    set key [expr {$g * 1000 + ($lc != 479)}]
    if {$key != $prev} {
        puts [format "CR t=+%dms gvcp=%d line=%d %s" [rel $t0] $g $lc [expr {$lc != 479 ? "MOVING" : ""}]]
        set prev $key
    }
    after 120
}
puts "CR: 阶段1 行活动样本=$mv1"
set mv2 0
if {$mv1 < 20} {
    puts "CR: 无流/涓流 → 踢一脚强制重初始化"
    mwr -force 0x44A0008C 1
    set seen 0
    for {set i 0} {$i < 40} {incr i} {
        after 200
        set d [lindex [mrd -force 0x44A00048 1] 1]
        scan $d "%x" dv
        if {(($dv >> 5) & 0x1F) == 11} { set seen 1; break }
    }
    puts "CR: seen ERROR=$seen → timeout=0"
    mwr -force 0x44A0008C 0
    set t1 [clock milliseconds]
    set prev -1
    while {[expr {[clock milliseconds] - $t1}] < 25000} {
        set d [lindex [mrd -force 0x44A00048 1] 1]
        scan $d "%x" dv
        set g [expr {($dv >> 5) & 0x1F}]
        set lc [expr {($dv >> 17) & 0x1FF}]
        if {$lc != 479} { incr mv2 }
        set key [expr {$g * 1000 + ($lc != 479)}]
        if {$key != $prev} {
            puts [format "CR k+%dms gvcp=%d line=%d %s" [expr {[clock milliseconds] - $t1}] $g $lc [expr {$lc != 479 ? "MOVING" : ""}]]
            set prev $key
        }
        after 120
    }
    puts "CR: 阶段2(踢后) 行活动样本=$mv2"
}
puts "CR: RESULT mv1=$mv1 mv2=$mv2 （>200=健康16fps流, <20=无流）"
exit
