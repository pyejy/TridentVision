# reroll_rearch.tcl — REARCH-v1 时序收敛重掷（2026-08-05）
# 前提：pin.xdc 已加 sys↔eth1_rxc 异步组 + lost_s1 false_path（切掉 1602 个准静态
#       违规端点），剩余真实违规：75M 域 283EP(-1.439，引擎地址数据通路) +
#       pll_i 200M 13EP(-0.171，pixel_fifo→line_buf)。
# 历史：V1.0 rr1(Performance_Explore) -1.173 / rr2(SpreadLogic_high) -1.242 /
#       R12 默认 -1.211——当时带约束污染；本轮约束已净，抽签重来。
# rrA = Performance_Explore / rrB = Congestion_SpreadLogic_high，两连掷取优。
open_project vivado/tv3h.xpr

create_run impl_rrA -parent_run synth_1 -flow {Vivado Implementation 2024} -strategy Performance_Explore
launch_runs impl_rrA -to_step write_bitstream -jobs 4
wait_on_run impl_rrA
puts "REROLL_RRA status=[get_property STATUS [get_runs impl_rrA]] WNS=[get_property STATS.WNS [get_runs impl_rrA]] WHS=[get_property STATS.WHS [get_runs impl_rrA]]"
catch {
    open_run impl_rrA
    report_timing_summary -file reports/hdmi_timing_rrA.rpt
    puts "REROLL_RRA_RPT_WRITTEN"
}

create_run impl_rrB -parent_run synth_1 -flow {Vivado Implementation 2024} -strategy Congestion_SpreadLogic_high
launch_runs impl_rrB -to_step write_bitstream -jobs 4
wait_on_run impl_rrB
puts "REROLL_RRB status=[get_property STATUS [get_runs impl_rrB]] WNS=[get_property STATS.WNS [get_runs impl_rrB]] WHS=[get_property STATS.WHS [get_runs impl_rrB]]"
catch {
    open_run impl_rrB
    report_timing_summary -file reports/hdmi_timing_rrB.rpt
    puts "REROLL_RRB_RPT_WRITTEN"
}
puts "REROLL_REARCH_ALL_DONE"
exit 0
