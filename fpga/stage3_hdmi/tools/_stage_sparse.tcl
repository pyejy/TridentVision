connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set seed 777
set T0 [clock milliseconds]
for {set i 0} {$i < 200} {incr i} {
    set t [clock milliseconds]
    set v [mrd -force 0x8C300000 8]
    set flat {}
    foreach item $v {
        foreach w [split $item " \t\n:"] {
            if {[regexp {^[0-9A-Fa-f]{8}$} $w]} { lappend flat $w }
        }
    }
    set vals {}
    set j 0
    foreach w $flat {
        if {$j % 2 == 1} { lappend vals $w }
        incr j
    }
    puts "S $t [join $vals { }]"
    set seed [expr {($seed * 1103515245 + 12345) % 2147483648}]
    after [expr {120 + ($seed >> 16) % 61}]
}
puts "SPARSE_DONE span=[expr {[clock milliseconds]-$T0}]ms"
exit
