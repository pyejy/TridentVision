# _wdheal.tcl — 看门狗自愈定量·场景(b)：相机断电 10s（继电器）全程时间线
# 流程：基线 3s → 断电(t_off) → 10s → 上电(t_on) → 纯自愈观察到 t_end
#       （b2 版：砍掉 unlock@95s/rearm@138s 两段人为写狗，timeout 全程=3 不动）
# 全速率(~120ms)记 dumps/wdheal_b2.log；stdout 只打事件迁移
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set fp [open [file join $ROOT "dumps" "wdheal_b2.log"] w]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts $fp "# wdheal_b2: off10s -> on -> PURE self-heal observe (timeout stays 3, no manual unlock/rearm)"
set t0 [clock milliseconds]
proc rel {t0} { expr {[clock milliseconds] - $t0} }
# 事件状态
set prev_g -1; set prev_sb -1; set prev_bc -1; set prev_fd -1; set prev_mv -1
set phase BASE
mwr -force 0x44A00044 3   ;# 确保上电起点
after 3000
puts "HEAL t=+[rel $t0]ms EVENT relay_off"
mwr -force 0x44A00044 2
puts $fp "# t=+[rel $t0]ms relay OFF"
set t_next_on 10000
set t_end     180000
set onfired 0
while {[rel $t0] < $t_end} {
    set t [rel $t0]
    if {!$onfired && $t >= $t_next_on} {
        mwr -force 0x44A00044 3
        puts "HEAL t=+${t}ms EVENT relay_on"
        puts $fp "# t=+${t}ms relay ON"
        set onfired 1
    }
    set d [lindex [mrd -force 0x44A00048 1] 1]
    set w [lindex [mrd -force 0x44A0008C 1] 1]
    puts $fp "HB t=+$t D48=$d WD=$w"
    scan $d "%x" dv
    scan $w "%x" wv
    set g [expr {($dv >> 5) & 0x1F}]
    set sb [expr {($wv >> 16) & 1}]
    set bc [expr {($wv >> 8) & 0xFF}]
    set fd [expr {($dv >> 27) & 1}]
    set lc [expr {($dv >> 17) & 0x1FF}]
    set mv [expr {$lc != 479}]
    if {$g != $prev_g || $sb != $prev_sb || $bc != $prev_bc || $fd != $prev_fd || $mv != $prev_mv} {
        puts [format "HEAL t=+%dms gvcp=%d stream_bad=%d bad_cnt=%d fdone=%d line=%d moving=%d" $t $g $sb $bc $fd $lc $mv]
        set prev_g $g; set prev_sb $sb; set prev_bc $bc; set prev_fd $fd; set prev_mv $mv
    }
    after 120
}
close $fp
puts "HEAL: done log=dumps/wdheal_b2.log"
exit
