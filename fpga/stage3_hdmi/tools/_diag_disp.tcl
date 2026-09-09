# _diag_disp.tcl — 显示管线活性：fr_state(0x44A00088) + line_fifo(0x44A00084) 双读
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
proc rd32 {addr} {
    set r [mrd -force $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}
for {set i 0} {$i < 3} {incr i} {
    set fr [rd32 0x44A00088]
    set lf [rd32 0x44A00084]
    puts [format "DISP t%d: fr=0x%08X (state=%d kick=%d guard=%d) linefifo=0x%08X (cnt=%d full=%d)" \
        $i $fr [expr {$fr & 0xF}] [expr {($fr >> 4) & 0xFF}] [expr {($fr >> 12) & 0xFFF}] \
        $lf [expr {$lf & 0xFFFF}] [expr {($lf >> 16) & 0xFF}]]
    after 700
}
puts "DISP_DONE"
exit
