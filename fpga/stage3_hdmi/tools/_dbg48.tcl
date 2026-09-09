# _dbg48.tcl - sample engine_axil_cfg dbg_bus @0x44A00048 (~50ms x 240) + infer counter
# bit26=g2d_fifo_full bit27=frame_done [25:17]=line_cnt [16:13]=g2d_state
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
for {set i 0} {$i < 240} {incr i} {
    set d [mrd -force 0x44A00048 1]
    set f [mrd -force 0x8C300000 1]
    puts "SMP $i dbg=[lindex $d 1] infer=[lindex $f 1]"
    after 40
}
exit
