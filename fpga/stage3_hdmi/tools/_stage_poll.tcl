# _stage_poll.tcl — 高频轮询 SCRATCH[0..15]+host时戳，测帧尾各段与jobs段墙钟
# 用法: xsct _stage_poll.tcl <毫秒>
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set DUR [lindex $argv 0]
if {$DUR eq ""} {set DUR 20000}
set T0 [clock milliseconds]
set n 0
while {[clock milliseconds] - $T0 < $DUR} {
    set t [clock milliseconds]
    set v [mrd -force 0x8C300000 16]
    # 拍平为一行: P <t> v0 v1 ... v15
    set flat {}
    foreach item $v {
        foreach w [split $item " \t\n:"] {
            if {[regexp {^[0-9A-Fa-f]{8}$} $w]} { lappend flat $w }
        }
    }
    # flat 交替 地址 值; 只保留值（奇位）
    set vals {}
    set i 0
    foreach w $flat {
        if {$i % 2 == 1} { lappend vals $w }
        incr i
    }
    puts "P $t [join $vals { }]"
    incr n
}
set T1 [clock milliseconds]
puts "POLL_DONE n=$n span=[expr {$T1-$T0}]ms period=[expr {($T1-$T0)*1.0/$n}]ms"
exit
