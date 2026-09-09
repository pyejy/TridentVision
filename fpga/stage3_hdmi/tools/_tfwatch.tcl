connect
targets -set -filter {name =~ "*MicroBlaze #*"}
for {set i 0} {$i < 8} {incr i} {
    if {[catch {stop} m]} { puts "TFW $i: MB扣死(loader运行中门控)" } else { after 100 }
    if {![catch {mrd -force 0x44A00090 1} ts]} {
        scan [lindex $ts 1] "%x" v
        puts [format "TFW %d t=%d done=%d err=%d ecode=%d state=%d retry=%d prog_sec=%d" $i [clock seconds] [expr {($v>>31)&1}] [expr {($v>>30)&1}] [expr {($v>>26)&15}] [expr {($v>>22)&15}] [expr {($v>>18)&15}] [expr {$v&0x3FFFF}]]
    } else {
        puts "TFW $i: TF_STAT读拒"
    }
    after 12000
}
exit
