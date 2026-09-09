# _opt_jobloops.tcl — 读 JOB_LOOPS 表 + SCRATCH[5] 迭代率（5s 双采样）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
set s5a [lindex [mrd -force 0x8C300014 1] 1]
set i0  [lindex [mrd -force 0x8C300000 1] 1]
con
after 5000
catch {stop}
after 200
set s5b [lindex [mrd -force 0x8C300014 1] 1]
set i1  [lindex [mrd -force 0x8C300000 1] 1]
puts "JL: iters $s5a -> $s5b ; infer $i0 -> $i1"
puts "JL: JOB_LOOPS[0..84] @0x8C300100:"
puts [mrd -force 0x8C300100 85]
con
exit
