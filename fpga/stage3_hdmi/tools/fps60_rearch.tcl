# fps60_rearch.tcl — 60s 长窗 fps + 稳定性读数
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
set a [mrd -force 0x8C300000 1]
scan [lindex $a 1] %x i0
set t0 [clock milliseconds]
con
after 60000
catch {stop}
after 200
set b [mrd -force 0x8C300000 1]
scan [lindex $b 1] %x i1
set t1 [clock milliseconds]
set dt [expr {($t1-$t0)/1000.0}]
puts [format "FPS60: infer %d->%d  dt=%.1fs  infer_fps=%.3f" $i0 $i1 $dt [expr {($i1-$i0)/$dt}]]
puts "FPS60: rdma_fbk=[lindex [mrd -force 0x8C300084 1] 1]  RDMA_GO=[lindex [mrd -force 0x44A0010C 1] 1]"
puts "FPS60: frame_cnt=[lindex [mrd -force 0x8C300004 1] 1]  ndet=[lindex [mrd -force 0x8C300008 1] 1]  shown=[lindex [mrd -force 0x8C30000C 1] 1]"
con
exit
