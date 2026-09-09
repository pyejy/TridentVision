proc rd32 {addr} {
    set r [mrd -force $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
for {set i 0} {$i < 2} {incr i} {
    set d [rd32 0x44A00048]
    puts [format "DBG48=0x%08X linkspeed=%d rx_seen=%d cam_valid=%d gvcp_ready=%d gvcp_state=%d wr_step=%d g2d_st=%d line=%d fifo_full=%d frm_done=%d axi_idle=%d tx_seen=%d pwr_seq=%d cam_pwr=%d" \
        $d [expr {$d&3}] [expr {($d>>2)&1}] [expr {($d>>3)&1}] [expr {($d>>4)&1}] \
        [expr {($d>>5)&0x1F}] [expr {($d>>10)&7}] [expr {($d>>13)&0xF}] [expr {($d>>17)&0x1FF}] \
        [expr {($d>>26)&1}] [expr {($d>>27)&1}] [expr {($d>>28)&1}] [expr {($d>>29)&1}] [expr {($d>>30)&1}] [expr {($d>>31)&1}]]
    after 800
}
set wd [rd32 0x44A0008C]
puts [format "WD(0x8C)=0x%08X" $wd]
puts "D48_DONE"
exit
