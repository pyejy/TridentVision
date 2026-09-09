# _ttl_probe.tcl — 相机"活几秒→死机"活体时间线采样器（纯观测，不改任何功能状态）
# 用法: xsct _ttl_probe.tcl <tag> <dur_s> [cycle]
#   tag    : 日志 dumps/ttl_<tag>.log
#   dur_s  : 采样时长（缺省 120）
#   cycle  : 可选，先继电器断电 10s 再上电（t0=上电时刻，精确开机时间线）
# 全速率（~120ms）写文件；stdout 只打状态键变化（掩掉行计数/帧完成高频位）或 ~1s 心跳行
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set tag  [lindex $argv 0]
if {$tag eq ""} { set tag "r0" }
set dur  120
if {[llength $argv] >= 2} { set dur [expr {int([lindex $argv 1])}] }
set docycle 0
if {[llength $argv] >= 3 && [lindex $argv 2] eq "cycle"} { set docycle 1 }
set fp [open [file join $ROOT "dumps" "ttl_${tag}.log"] w]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts $fp "# ttl_probe tag=$tag dur=$dur cycle=$docycle wall=[clock format [clock seconds]]"
puts $fp "# D48=[31]cam_pwr [30]pwr_seq [29]tx_seen [28]wr_idle [27]frm_done [26]fifo_full [25:17]line [16:13]g2d [12:10]wr_step [9:5]gvcp [4]ready [3]valid [2]rx_seen [1:0]linkspeed"
puts $fp "# WD readback=[24:17]cur_sec [16]stream_bad [15:8]bad_count [7:0]timeout"
if {$docycle} {
    puts "TL: relay OFF 10s..."
    mwr -force 0x44A00044 2
    after 10000
    mwr -force 0x44A00044 3
    puts "TL: relay ON -> t0"
    puts $fp "# relay cycled: off 10s -> on = t0"
}
set t0 [clock milliseconds]
set tend [expr {$t0 + $dur * 1000}]
set prevk -1
set prevw -1
set lasthb 0
set n 0
while {[clock milliseconds] < $tend} {
    set t [expr {[clock milliseconds] - $t0}]
    set d [lindex [mrd -force 0x44A00048 1] 1]
    set w [lindex [mrd -force 0x44A0008C 1] 1]
    puts $fp [format "TL t=+%dms D48=%s WD=%s" $t $d $w]
    flush $fp
    scan $d "%x" dv
    scan $w "%x" wv
    set k [expr {$dv & 0x8C01FFFF}]
    if {$k != $prevk || $wv != $prevw || ($t - $lasthb) >= 1000} {
        puts [format "TL t=+%dms D48=%s WD=%s" $t $d $w]
        set prevk $k
        set prevw $wv
        set lasthb $t
    }
    incr n
}
close $fp
puts "TL: done samples=$n log=dumps/ttl_${tag}.log"
exit
