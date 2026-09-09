proc rd32 {addr} {
    set r [mrd -force $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
set prev -1
set t0 [clock milliseconds]
set n0 0; set n1 0; set n2 0; set n3 0
while {[expr {[clock milliseconds] - $t0}] < 10000} {
    set d [rd32 0x44A00048]
    set ls [expr {$d & 3}]
    set gv [expr {($d >> 5) & 0x1F}]
    set lc [expr {($d >> 17) & 0x1FF}]
    incr n$ls
    set key [expr {$ls * 1000 + $gv}]
    if {$key != $prev} {
        puts [format "LW t=+%dms linkspeed=%d gvcp=%d line=%d" [expr {[clock milliseconds]-$t0}] $ls $gv $lc]
        set prev $key
    }
    after 100
}
puts [format "LW 10s 分布: ls0(linkerr)=%d ls1(10M)=%d ls2(100M)=%d ls3(1000M)=%d" $n0 $n1 $n2 $n3]
puts "LW_DONE"
exit
