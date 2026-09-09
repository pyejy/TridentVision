# _gdets_raw10.tcl — 无握手裸抓 10 帧 g_dets（兼容无 0x6D17 握手协议的旧 fw）
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
set OUTD [file normalize [file join [file dirname [info script]] ".." "cap_debug" "gdets_seq_orig"]]
file mkdir $OUTD
for {set i 0} {$i < 10} {incr i} {
    stop
    after 100
    set s0 [lindex [mrd -force 0x8C300000 1] 1]
    set s2 [lindex [mrd -force 0x8C300008 1] 1]
    set s3 [lindex [mrd -force 0x8C30000C 1] 1]
    mrd -bin -file [file join $OUTD "f_[format %02d $i].bin"] 0x88000000 1801
    con
    puts "RAW: f$i infer=$s0 ndet=$s2 shown=$s3"
    after 700
}
puts "RAW_DONE"
exit
