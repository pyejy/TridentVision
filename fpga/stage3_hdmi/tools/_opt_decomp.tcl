# _opt_decomp.tcl — 帧分解采样：SCRATCH 页 + 逐 job 周期表（85 job）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "DC: SCRATCH[0..39]:"
puts [mrd -force 0x8C300000 40]
puts "DC: RDMA fbk[33]=[lindex [mrd -force 0x8C300084 1] 1]"
puts "DC: JOB_TOT[0..84] @0x8C300600:"
puts [mrd -force 0x8C300600 85]
puts "DC: JOB_MAC[0..84] @0x8C300400:"
puts [mrd -force 0x8C300400 85]
puts "DC: PF_CYC(SCRATCH31 已含) RDMA_GO=[lindex [mrd -force 0x44A0010C 1] 1]"
con
exit
