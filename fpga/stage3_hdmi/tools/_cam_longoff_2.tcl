# _cam_longoff_2.tcl — 继电器回电 + 观察 150s（gvcp 状态迁移/行活动/幻影比终测）
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
proc gv {} {
    set d [lindex [mrd -force 0x44A00048 1] 1]
    scan $d "%x" dv
    return [list $dv [expr {($dv >> 5) & 0x1F}] [expr {($dv >> 17) & 0x1FF}]]
}
puts "LON2: relay ON at [clock format [clock seconds] -format {%H:%M:%S}]"
mwr -force 0x44A00044 3
set t0 [clock milliseconds]
set prev -1
set move 0
set saw_err 0
set g0 0
while {[expr {[clock milliseconds] - $t0}] < 150000} {
    lassign [gv] dv g lc
    if {$lc != 479} { incr move }
    if {$g == 11} { set saw_err 1 }
    set key [expr {$g * 1000 + ($lc != 479)}]
    if {$key != $prev} {
        puts [format "LON2 t=+%dms gvcp=%d line=%d %s" [expr {[clock milliseconds] - $t0}] $g $lc [expr {$lc != 479 ? "MOVING" : ""}]]
        set prev $key
    }
    after 150
}
puts "LON2: saw_err=$saw_err 行活动样本=$move"
mwr -force 0x44A0008C 3
puts "LON2: 复武装 timeout=3"
exit
