# read_jobstat.tcl - dump per-job cyc_tot/cyc_mac (85x2 words @0x83F00100)
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
proc rd {a} {
    set s [mrd -force $a]
    if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { scan $h %x v; return $v }
    return -1
}
puts [format "JOBSTAT: frm=%d" [rd 0x83F00004]]
for {set i 0} {$i < 85} {incr i} {
    set t [rd [expr {0x83F00100 + $i * 8}]]
    set m [rd [expr {0x83F00104 + $i * 8}]]
    puts [format "JOBSTAT: %d %d %d" $i $t $m]
}
