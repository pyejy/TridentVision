# reroll_rr3.tcl — §33 rr3：默认策略 + 修订③约束（pin.xdc 末尾 clock_groups）首轮带约束构建
# 动机：rr1(Explore)/rr2(SpreadLogic_high) 75M intra 均无改善（-1.173/-1.242 vs R12 -1.211），
#       且两轮 pll↔eth 切断因解析时序问题未生效；rr3 复刻 R12 默认策略种子档，
#       目标=正式把 eth1_rxc↔clk_pll_i 异步组带进 bit，intra 不劣化即收。
open_project vivado/tv3h.xpr

create_run impl_rr3 -parent_run synth_1 -flow {Vivado Implementation 2024} -strategy {Vivado Implementation Defaults}
launch_runs impl_rr3 -to_step write_bitstream -jobs 8
wait_on_run impl_rr3
puts "REROLL_RR3 status=[get_property STATUS [get_runs impl_rr3]] WNS=[get_property STATS.WNS [get_runs impl_rr3]] WHS=[get_property STATS.WHS [get_runs impl_rr3]]"
catch {
    open_run impl_rr3
    report_timing_summary -file vivado/tv3h.runs/impl_rr3/reroll_timing.rpt
    puts "REROLL_RR3_RPT_WRITTEN"
}
catch {
    report_timing -from [get_clocks clk_pll_i] -to [get_clocks eth1_rxc] -max_paths 3 -file vivado/tv3h.runs/impl_rr3/rr3_cdc_pll2eth.rpt
    report_timing -from [get_clocks eth1_rxc] -to [get_clocks clk_pll_i] -max_paths 3 -file vivado/tv3h.runs/impl_rr3/rr3_cdc_eth2pll.rpt
    puts "REROLL_RR3_CDC_CHECK_WRITTEN"
}
puts "REROLL_ALL_DONE"
exit 0
