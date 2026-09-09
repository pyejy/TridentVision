# reroll_r12.tcl — §33 R12 零 RTL 改动策略重掷（impl_1 保档不动）
# 动机：R12 impl_1 75M 主域 WNS -1.211/463EP（pool_valid_in→w_reg CE 纯路线 98%），
#       历史方差>单点修复（§27.5），两策略抽签取优。
# rr1 = Performance_Explore（默认向性能探索）/ rr2 = Congestion_SpreadLogic_high（散点治长线）
open_project vivado/tv3h.xpr

create_run impl_rr1 -parent_run synth_1 -flow {Vivado Implementation 2024} -strategy Performance_Explore
launch_runs impl_rr1 -to_step write_bitstream -jobs 8
wait_on_run impl_rr1
puts "REROLL_RR1 status=[get_property STATUS [get_runs impl_rr1]] WNS=[get_property STATS.WNS [get_runs impl_rr1]] WHS=[get_property STATS.WHS [get_runs impl_rr1]]"
catch {
    open_run impl_rr1
    report_timing_summary -file vivado/tv3h.runs/impl_rr1/reroll_timing.rpt
    puts "REROLL_RR1_RPT_WRITTEN"
}

create_run impl_rr2 -parent_run synth_1 -flow {Vivado Implementation 2024} -strategy Congestion_SpreadLogic_high
launch_runs impl_rr2 -to_step write_bitstream -jobs 8
wait_on_run impl_rr2
puts "REROLL_RR2 status=[get_property STATUS [get_runs impl_rr2]] WNS=[get_property STATS.WNS [get_runs impl_rr2]] WHS=[get_property STATS.WHS [get_runs impl_rr2]]"
catch {
    open_run impl_rr2
    report_timing_summary -file vivado/tv3h.runs/impl_rr2/reroll_timing.rpt
    puts "REROLL_RR2_RPT_WRITTEN"
}
puts "REROLL_ALL_DONE"
exit 0
