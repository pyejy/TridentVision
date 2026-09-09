# reroll_impl1.tcl — v3 零 RTL 改动拥塞重掷
# 动机：v3 impl_1 WNS -4.045；clk_pll_i(gvsp_to_ddr_adapter pixel_fifo 读路径) -3.231
#       路线占 86%；wiz_sys(u_eng) -1.337 路线占 97.7% —— 纯布线拥塞抽签恶化。
#       本脚本从 synth_1 dcp 以 Congestion_SpreadLogic_high 策略重掷 impl_rr1（不动 impl_1 的 v3 bit）。
open_project vivado/tv3h.xpr
create_run impl_rr1 -parent_run synth_1 -flow {Vivado Implementation 2024} -strategy Congestion_SpreadLogic_high
launch_runs impl_rr1 -to_step write_bitstream -jobs 8
wait_on_run impl_rr1
set st  [get_property STATUS [get_runs impl_rr1]]
set wns [get_property STATS.WNS [get_runs impl_rr1]]
set whs [get_property STATS.WHS [get_runs impl_rr1]]
puts "REROLL_DONE status=$st WNS=$wns WHS=$whs"
catch {
    open_run impl_rr1
    report_timing_summary -max_paths 10 -report_unconstrained -file vivado/tv3h.runs/impl_rr1/reroll_timing.rpt -warn_on_violation
    puts "REROLL_RPT_WRITTEN"
}
exit
