# _opt_fps25b.tcl — fps25 扩展版：加采 SCRATCH[5]（全程 job 等待环迭代累计）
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
set j0  [lindex [mrd -force 0x8C300014 1] 1]
set t0 [clock milliseconds]
con
after 25000
catch {stop}
after 200
set i1  [lindex [mrd -force 0x8C300000 1] 1]
set r1  [lindex [mrd -force 0x8C300088 1] 1]
set j1  [lindex [mrd -force 0x8C300014 1] 1]
set t1 [clock milliseconds]
scan $i0 %x a0; scan $i1 %x a1
scan $r0 %x b0; scan $r1 %x b1
scan $j0 %x c0; scan $j1 %x c1
set dt [expr {($t1-$t0)/1000.0}]
set frames [expr {$a1-$a0}]
puts [format "FPS25B: infer %d->%d dt=%.1fs fps=%.3f rdma_iter/frame=%d jobwait_iter/frame=%d fbk=%s" \
    $a0 $a1 $dt [expr {$frames/$dt}] [expr {($b1-$b0)/($frames>0?$frames:1)}] [expr {($c1-$c0)/($frames>0?$frames:1)}] [lindex [mrd -force 0x8C300084 1] 1]]
puts "FPS25B: ndet=[lindex [mrd -force 0x8C300008 1] 1] shown=[lindex [mrd -force 0x8C30000C 1] 1]"
con
exit
