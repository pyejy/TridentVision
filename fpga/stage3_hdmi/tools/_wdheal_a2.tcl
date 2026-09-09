# _wdheal_a2.tcl — 场景(a)拔网线·纯观察版：零写操作，高频抓看门狗/gvcp 迁移
# 全速率(~120ms)记 dumps/wdheal_a2.log；stdout 打事件迁移
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set fp [open [file join $ROOT "dumps" "wdheal_a2.log"] w]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts $fp "# wdheal_a2: cable-unplug pure observe (read-only, no writes)"
set t0 [clock milliseconds]
proc rel {t0} { expr {[clock milliseconds] - $t0} }
set prev_g -1; set prev_sb -1; set prev_bc -1; set prev_fd -1; set prev_mv -1; set prev_cs -1
set t_end 420000
while {[rel $t0] < $t_end} {
    set t [rel $t0]
    set d [lindex [mrd -force 0x44A00048 1] 1]
    set w [lindex [mrd -force 0x44A0008C 1] 1]
    puts $fp "HB t=+$t D48=$d WD=$w"
    scan $d "%x" dv
    scan $w "%x" wv
    set g  [expr {($dv >> 5) & 0x1F}]
    set sb [expr {($wv >> 16) & 1}]
    set bc [expr {($wv >> 8) & 0xFF}]
    set cs [expr {($wv >> 17) & 0x7F}]
    set fd [expr {($dv >> 27) & 1}]
    set lc [expr {($dv >> 17) & 0x1FF}]
    set mv [expr {$lc != 479}]
    if {$g != $prev_g || $sb != $prev_sb || $bc != $prev_bc || $fd != $prev_fd || $mv != $prev_mv} {
        puts [format "HEAL t=+%dms gvcp=%d stream_bad=%d bad_cnt=%d cur_sec=%d fdone=%d line=%d moving=%d" $t $g $sb $bc $cs $fd $lc $mv]
        set prev_g $g; set prev_sb $sb; set prev_bc $bc; set prev_fd $fd; set prev_mv $mv
    }
    after 120
}
close $fp
puts "HEAL: done log=dumps/wdheal_a2.log"
exit
