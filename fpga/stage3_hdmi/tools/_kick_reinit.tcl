# _kick_reinit.tcl — 确定性 gvcp 重初始化：timeout=1 踢一脚 → 见 ERROR 立即 timeout=0
# → 等 RUNNING + 验帧流 25s → 复武装 timeout=3 → 再验 10s
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "KR: 前 DBG48=[lindex [mrd -force 0x44A00048 1] 1] WD=[lindex [mrd -force 0x44A0008C 1] 1]"
mwr -force 0x44A0008C 1
puts "KR: timeout=1 已写，等 stream_bad/kick..."
set seen_err 0
for {set i 0} {$i < 40} {incr i} {
    after 200
    set d [lindex [mrd -force 0x44A00048 1] 1]
    scan $d "%x" dv
    set g [expr {($dv >> 5) & 0x1F}]
    if {$g == 11} { set seen_err 1; puts "KR: 见 ERROR @loop$i"; break }
}
puts "KR: seen_err=$seen_err，写 timeout=0 清 stream_bad"
mwr -force 0x44A0008C 0
after 300
# 等 RUNNING + 帧活动
set run_t -1
set move_cnt 0
for {set i 0} {$i < 125} {incr i} {
    after 200
    set d [lindex [mrd -force 0x44A00048 1] 1]
    scan $d "%x" dv
    set g [expr {($dv >> 5) & 0x1F}]
    set lc [expr {($dv >> 17) & 0x1FF}]
    if {$lc != 479} { incr move_cnt }
    if {$g == 8 && $run_t < 0} { set run_t [expr {$i * 200}]; puts "KR: RUNNING @+${run_t}ms(相对)" }
}
puts "KR: 25s 内行活动样本=$move_cnt"
puts "KR: 复武装 timeout=3"
mwr -force 0x44A0008C 3
after 10000
set d [lindex [mrd -force 0x44A00048 1] 1]
set w [lindex [mrd -force 0x44A0008C 1] 1]
scan $d "%x" dv
set g [expr {($dv >> 5) & 0x1F}]
set lc [expr {($dv >> 17) & 0x1FF}]
puts "KR: 终态 gvcp=$g line=$lc D48=$d WD=$w"
exit
