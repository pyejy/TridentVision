# poll_fps_rearch.tcl - REARCH-v1 fps poll via DDR status page (no UART; 57.14MHz clk domain)
# Firmware writes per frame @0x83F00000: [0]=magic 0x26EA2C01 [1]=frm [2]=cyc_tot [3]=cyc_mac
# Samples 12 x 6s, prints per-interval fps + summary.
# Usage: python run_xsct.py poll_fps_rearch.tcl poll_fps_out.txt
# NOTE: keep messages pure ASCII (xsct parses file in system codepage; UTF-8 CJK breaks it)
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
puts "POLL: t_s        frm   cyc_tot     util%   eng_ms  fps_interval"

for {set i 0} {$i < 12} {incr i} {
    set magic [rd 0x83F00000]
    if {$magic != $MAGIC} {
        puts [format "POLL: magic=%08X unexpected (fw not up yet?), wait 6s" $magic]
        after 6000
        continue
    }
    set frm [rd 0x83F00004]
    set tot [rd 0x83F00008]
    set mac [rd 0x83F0000C]
    set t [clock milliseconds]
    set eng_ms [expr {$tot / 72727.272}]
    set util [expr {$tot > 0 ? 100.0 * $mac / $tot : 0}]
    set fps "-"
    if {$prev_f >= 0 && $frm > $prev_f} {
        set fps [format "%.3f" [expr {1000.0 * ($frm - $prev_f) / ($t - $prev_t)}]]
        lappend fps_list $fps
    }
    puts [format "POLL: %7.1f  %5d  %9d  %5.1f  %7.1f  %s" \
          [expr {$t / 1000.0}] $frm $tot $util $eng_ms $fps]
    set prev_f $frm
    set prev_t $t
    after 6000
}

if {[llength $fps_list] > 0} {
    set sum 0
    foreach v $fps_list { set sum [expr {$sum + $v}] }
    set mean [expr {$sum / [llength $fps_list]}]
    set mn [tcl::mathfunc::min {*}$fps_list]
    set mx [tcl::mathfunc::max {*}$fps_list]
    puts [format "POLL_SUMMARY: n=%d fps mean=%.3f min=%.3f max=%.3f" \
          [llength $fps_list] $mean $mn $mx]
} else {
    puts "POLL_SUMMARY: no valid interval (check fw running)"
}
