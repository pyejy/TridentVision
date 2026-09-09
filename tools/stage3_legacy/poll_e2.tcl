# poll_e2.tcl - lever E: fps poll + DMA fallback counter (STAT_PAGE[7] @0x83F0001C)
connect
targets -set -filter {name =~ "*MicroBlaze #*"}

proc rd {a} {
    set s [mrd -force $a]
    if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { scan $h %x v; return $v }
    return -1
}

set MAGIC 0x26EA2C01
set prev_f -1
set prev_t 0
set fps_list {}
puts "POLL: t_s        frm   cyc_tot     util%   eng_ms  fps_interval  rdma_fbk"

for {set i 0} {$i < 10} {incr i} {
    set magic [rd 0x83F00000]
    if {$magic != $MAGIC} {
        puts [format "POLL: magic=%08X unexpected, wait 6s" $magic]
        after 6000
        continue
    }
    set frm [rd 0x83F00004]
    set tot [rd 0x83F00008]
    set mac [rd 0x83F0000C]
    set fbk [rd 0x83F0001C]
    set t [clock milliseconds]
    set eng_ms [expr {$tot / 72727.272}]
    set util [expr {$tot > 0 ? 100.0 * $mac / $tot : 0}]
    set fps "-"
    if {$prev_f >= 0 && $frm > $prev_f} {
        set fps [format "%.3f" [expr {1000.0 * ($frm - $prev_f) / ($t - $prev_t)}]]
        lappend fps_list $fps
    }
    puts [format "POLL: %7.1f  %5d  %9d  %5.1f  %7.1f  %7s  fbk=%d" \
          [expr {$t / 1000.0}] $frm $tot $util $eng_ms $fps $fbk]
    set prev_f $frm
    set prev_t $t
    after 6000
}
if {[llength $fps_list] > 0} {
    set sum 0; set mn 1e9; set mx 0
    foreach v $fps_list { set sum [expr {$sum + $v}]; if {$v < $mn} {set mn $v}; if {$v > $mx} {set mx $v} }
    puts [format "POLL_SUMMARY: n=%d fps mean=%.3f min=%.3f max=%.3f" \
          [llength $fps_list] [expr {$sum / [llength $fps_list]}] $mn $mx]
}
