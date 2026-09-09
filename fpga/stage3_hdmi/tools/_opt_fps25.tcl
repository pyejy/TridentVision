# _opt_fps25.tcl — 25s fps 窗 + romdma 探针（修正：boot 等待必须在 MB 运行态）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
con
after 10000
catch {stop}
after 200
set i0  [lindex [mrd -force 0x8C300000 1] 1]
set r0  [lindex [mrd -force 0x8C300088 1] 1]
set t0 [clock milliseconds]
con
after 25000
catch {stop}
after 200
set i1  [lindex [mrd -force 0x8C300000 1] 1]
set r1  [lindex [mrd -force 0x8C300088 1] 1]
set t1 [clock milliseconds]
scan $i0 %x a0; scan $i1 %x a1
scan $r0 %x b0; scan $r1 %x b1
set dt [expr {($t1-$t0)/1000.0}]
puts [format "FPS25: infer %d->%d dt=%.1fs fps=%.3f rdma_wait_delta=%d fbk=%s" \
    $a0 $a1 $dt [expr {($a1-$a0)/$dt}] [expr {$b1-$b0}] [lindex [mrd -force 0x8C300084 1] 1]]
puts "FPS25: ndet=[lindex [mrd -force 0x8C300008 1] 1] shown=[lindex [mrd -force 0x8C30000C 1] 1]"
con
exit
