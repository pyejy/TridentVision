# _deepcycle.tcl — 深度复活：继电器断电 60s（向物理拔插 60s 看齐）→ 上电 → 采样 50s
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set fp [open [file join $ROOT "dumps" "deepcycle.log"] w]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
mwr -force 0x44A0008C 0    ;# 确保看门狗禁用（防复活后活锁）
puts "DC: relay OFF 60s..."
mwr -force 0x44A00044 2
after 60000
mwr -force 0x44A00044 3
puts "DC: relay ON -> t0, 采样 50s"
set t0 [clock milliseconds]
set prev -1
while {[expr {[clock milliseconds] - $t0}] < 50000} {
    set t [expr {[clock milliseconds] - $t0}]
    set d [lindex [mrd -force 0x44A00048 1] 1]
    puts $fp "DC t=+$t D48=$d"
    scan $d "%x" dv
    set g [expr {($dv >> 5) & 0x1F}]
    set lc [expr {($dv >> 17) & 0x1FF}]
    set key [expr {$g * 1000 + ($lc != 479)}]
    if {$key != $prev} {
        puts [format "DC t=+%dms gvcp=%d line=%d %s" $t $g $lc [expr {$lc != 479 ? "MOVING" : ""}]]
        set prev $key
    }
    after 120
}
close $fp
puts "DC: done log=dumps/deepcycle.log"
exit
