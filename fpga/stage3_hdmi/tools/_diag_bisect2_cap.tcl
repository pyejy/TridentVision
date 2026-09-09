# 置 bit2 禁 crop（输入冻结）→ 连抓 15 帧 → 恢复 0
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set OUTD [file join $ROOT "cap_debug" "gdets_seq_nocrop"]
file mkdir $OUTD
proc rd32 {addr} {
    set r [mrd -force $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
mwr -force 0x8C30001C 4
puts "NC: SCRATCH7=4 (crop 禁)"
after 1000
for {set i 0} {$i < 15} {incr i} {
    mwr -force 0x8C3000F8 0x6D17
    set t0 [clock milliseconds]
    set ack 0
    while {1} {
        if {[rd32 0x8C3000FC] == 0x6D17} { set ack 1; break }
        if {[clock milliseconds] - $t0 > 8000} break
        after 30
    }
    if {!$ack} { puts "NC: f$i 超时"; mwr -force 0x8C3000F8 0; continue }
    set inf [rd32 0x8C300000]
    set sh  [rd32 0x8C30000C]
    mrd -bin -file [file join $OUTD "f_[format %02d $i].bin"] 0x88000000 1801
    puts "NC: f$i infer=$inf shown=$sh"
    mwr -force 0x8C3000F8 0
    set t1 [clock milliseconds]
    while {[rd32 0x8C3000FC] == 0x6D17 && [clock milliseconds] - $t1 < 3000} { after 30 }
}
mwr -force 0x8C30001C 0
puts "NC: SCRATCH7=0 恢复"
puts "NC_DONE"
exit
