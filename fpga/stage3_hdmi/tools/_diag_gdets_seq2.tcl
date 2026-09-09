# _diag_gdets_seq_rearch.tcl — 连抓 25 个推理帧的 g_dets 快照（握手式，单会话）
# 产物：cap_debug/gdets_seq_rearch/f_XX.bin（1801 字：ndet + 300×Det）+ meta.tsv
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set OUTD [file join $ROOT "cap_debug" "gdets_seq_rearch"]
file mkdir $OUTD
set META [open [file join $OUTD "meta.tsv"] w]
puts $META "idx\tinfer\tgframe\tndet\tshown\ts16\ts17\tstage"
proc rd32 {addr} {
    set r [mrd -force $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
puts "SEQ: start [clock format [clock seconds] -format {%H:%M:%S}]"
for {set i 0} {$i < 25} {incr i} {
    # 握手：请求捕获 → fw 帧尾自旋（finish 保险已收尾，g_dets=终值）
    mwr -force 0x8C3000F8 0x6D17
    set t0 [clock milliseconds]
    set ack 0
    while {1} {
        if {[rd32 0x8C3000FC] == 0x6D17} { set ack 1; break }
        if {[clock milliseconds] - $t0 > 8000} break
        after 30
    }
    if {!$ack} { puts "SEQ: f$i 握手超时，跳过"; mwr -force 0x8C3000F8 0; continue }
    set inf [rd32 0x8C300000]
    set gf  [rd32 0x8C300004]
    set nd  [rd32 0x8C300008]
    set sh  [rd32 0x8C30000C]
    set stg [rd32 0x8C300010]
    set s16 [rd32 0x8C300040]
    set s17 [rd32 0x8C300044]
    mrd -bin -file [file join $OUTD "f_[format %02d $i].bin"] 0x88000000 1801
    puts $META "$i\t$inf\t$gf\t$nd\t$sh\t$s16\t$s17\t$stg"
    mwr -force 0x8C3000F8 0
    set t1 [clock milliseconds]
    while {[rd32 0x8C3000FC] == 0x6D17 && [clock milliseconds] - $t1 < 3000} { after 30 }
    puts "SEQ: f$i infer=$inf ndet=$nd shown=$sh done"
}
close $META
puts "SEQ_DONE"
exit
