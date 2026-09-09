connect
targets -set -filter {name =~ "*MicroBlaze #*"}
for {set i 1} {$i <= 12} {incr i} {
    set v [lindex [mrd -force 0x44A00048 1] 1]
    scan $v %x n
    set lc [expr ($n >> 17) & 0x1FF]
    set st [expr ($n >> 13) & 0xF]
    set idle [expr ($n >> 28) & 1]
    puts "s$i: DBG48=$v linecnt=$lc g2d_state=$st axi_wr_idle=$idle"
    after 100
}
set t1 [lindex [mrd -force 0x8C300020 1] 1]
after 2000
set t2 [lindex [mrd -force 0x8C300020 1] 1]
puts "tick_acc: $t1 -> $t2"
exit
