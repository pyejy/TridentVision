# _watch.tcl — 插卡/相机恢复自动监视：每 5s 读 0x90 + DBG48 + S1
# 插卡信号：0x90 state 从 8/9/2 err 循环 → 3/5(RD_SUPER/RD_SEG) → done=1
# 相机信号：DBG48 linkspeed[1:0]≠0、S1 滚动
fconfigure stdout -buffering line
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
puts "WATCH: t TF_STAT done err ecode state retry | DBG48 linkspeed | S1"
for {set i 0} {$i < 720} {incr i} {
    catch {
        set raw [lindex [mrd -force 0x44A00090 1] 1]
        scan $raw "%x" v
        set done [expr {($v>>31)&1}]; set err [expr {($v>>30)&1}]
        set ec [expr {($v>>26)&15}]; set st [expr {($v>>22)&15}]; set rt [expr {($v>>18)&15}]
        set dbg [lindex [mrd -force 0x44A00048 1] 1]
        scan $dbg "%x" d
        set ls [expr {$d&3}]
        set s1 [lindex [mrd -force 0x8C300004 1] 1]
        puts "WATCH: [clock seconds] $raw d$done e$err c$ec s$st r$rt | $dbg ls$ls | $s1"
    } emsg
    if {$emsg ne ""} { puts "WATCH: [clock seconds] ERR $emsg" }
    after 5000
}
exit
