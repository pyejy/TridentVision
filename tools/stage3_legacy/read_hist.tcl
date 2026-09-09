# read_hist.tcl - dump engine state histogram (0x83F00400, 64+1 words) + status page
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
proc rd {a} {
    set s [mrd -force $a]
    if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { scan $h %x v; return $v }
    return -1
}
set frm [rd 0x83F00004]
set tot [rd 0x83F00008]
set mac [rd 0x83F0000C]
set fbk [rd 0x83F0001C]
puts [format "HIST: frm=%d cyc_tot=%d cyc_mac=%d fbk=%d" $frm $tot $mac $fbk]
for {set i 0} {$i < 65} {incr i} {
    set v [rd [expr {0x83F00400 + $i * 4}]]
    puts [format "HIST: st%02d %d" $i $v]
}
