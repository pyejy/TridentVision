# _wdheal_a.tcl — 看门狗自愈定量·场景(a)：拔相机网线（需用户配合）
# 协议：开跑后 0-10s 基线；请用户在 t≈10s 拔相机网线，t≈25s 插回（屏上会打提示）
# 自动：t=90s 写 timeout=0 解锁（活锁预期内）→ t=130s 复武装 3 → 145s 结束
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set fp [open [file join $ROOT "dumps" "wdheal_a.log"] w]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts $fp "# wdheal_a: user unplug@~10s replug@~25s; unlock@90s rearm@130s"
set t0 [clock milliseconds]
proc rel {t0} { expr {[clock milliseconds] - $t0} }
set prev_g -1; set prev_sb -1; set prev_bc -1; set prev_mv -1
set unlocked 0; set rearmed 0; set said1 0; set said2 0
while {[rel $t0] < 145000} {
    set t [rel $t0]
    if {!$said1 && $t >= 10000} { puts "HEAL-A >>> 请用户现在【拔】相机网线 <<<"; set said1 1 }
    if {!$said2 && $t >= 25000} { puts "HEAL-A >>> 请用户现在【插回】相机网线 <<<"; set said2 1 }
    if {!$unlocked && $t >= 90000} {
        mwr -force 0x44A0008C 0
        puts "HEAL-A t=+${t}ms EVENT unlock timeout=0"; puts $fp "# t=+${t}ms unlock"
        set unlocked 1
    }
    if {$unlocked && !$rearmed && $t >= 130000} {
        mwr -force 0x44A0008C 3
        puts "HEAL-A t=+${t}ms EVENT rearm timeout=3"; puts $fp "# t=+${t}ms rearm"
        set rearmed 1
    }
    set d [lindex [mrd -force 0x44A00048 1] 1]
    set w [lindex [mrd -force 0x44A0008C 1] 1]
    puts $fp "HB t=+$t D48=$d WD=$w"
    scan $d "%x" dv
    scan $w "%x" wv
    set g [expr {($dv >> 5) & 0x1F}]
    set sb [expr {($wv >> 16) & 1}]
    set bc [expr {($wv >> 8) & 0xFF}]
    set lc [expr {($dv >> 17) & 0x1FF}]
    set mv [expr {$lc != 479}]
    if {$g != $prev_g || $sb != $prev_sb || $bc != $prev_bc || $mv != $prev_mv} {
        puts [format "HEAL-A t=+%dms gvcp=%d stream_bad=%d bad_cnt=%d line=%d moving=%d" $t $g $sb $bc $lc $mv]
        set prev_g $g; set prev_sb $sb; set prev_bc $bc; set prev_mv $mv
    }
    after 120
}
close $fp
puts "HEAL-A: done log=dumps/wdheal_a.log"
exit
