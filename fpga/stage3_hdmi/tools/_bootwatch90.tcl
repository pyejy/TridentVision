# _bootwatch.tcl — §34 自启全程监测：~500ms 轮询 DBG48/TF_BOOT(0x94)/lost(0x10)
# 打印状态迁移（gvcp/moving/tf_stat/lost），全量记 dumps/bootwatch90.log
# 用法：xsct _bootwatch.tcl [秒数]（默认 200s）
set DUR 200
if {$argc >= 1} { set DUR [lindex $argv 0] }
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set fp [open [file join $ROOT "dumps" "bootwatch90.log"] a]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts $fp "# bootwatch start [clock format [clock seconds]]"
set t0 [clock milliseconds]
proc rel {t0} { expr {[clock milliseconds] - $t0} }
set prev_g -1; set prev_mv -1; set prev_tf -1; set prev_lost -1; set prev_ok -1
set t_end [expr {$DUR * 1000}]
while {[rel $t0] < $t_end} {
    set t [rel $t0]
    if {[catch {
        set d [lindex [mrd -force 0x44A00048 1] 1]
        set tf [lindex [mrd -force 0x44A00090 1] 1]
        set lo [lindex [mrd -force 0x44A00010 1] 1]
    } err]} {
        puts "BW t=+${t}ms READ_FAIL ($err) -- MB held/reset?"
        puts $fp "HB t=+$t READ_FAIL"
        after 500
        continue
    }
    puts $fp "HB t=+$t D48=$d TF94=$tf LOST=$lo"
    scan $d "%x" dv
    scan $tf "%x" tv
    scan $lo "%x" lv
    set g  [expr {($dv >> 5) & 0x1F}]
    set lc [expr {($dv >> 17) & 0x1FF}]
    set mv [expr {$lc != 479}]
    if {$g != $prev_g || $mv != $prev_mv || $tv != $prev_tf || $lv != $prev_lost} {
        puts [format "BW t=+%dms gvcp=%d moving=%d line=%d TF90=0x%08x lost=%d" $t $g $mv $lc $tv $lv]
        set prev_g $g; set prev_mv $mv; set prev_tf $tv; set prev_lost $lv
    }
    after 500
}
close $fp
puts "BW: done"
exit
