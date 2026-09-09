# reroll_rearch_c.tcl — 第三轮：cbnk_d1 豁免 + cfg_* multicycle 后重掷
open_project vivado/tv3h.xpr

create_run impl_rrC -parent_run synth_1 -flow {Vivado Implementation 2024} -strategy Performance_Explore
launch_runs impl_rrC -to_step write_bitstream -jobs 4
wait_on_run impl_rrC
puts "REROLL_RRC status=[get_property STATUS [get_runs impl_rrC]] WNS=[get_property STATS.WNS [get_runs impl_rrC]] WHS=[get_property STATS.WHS [get_runs impl_rrC]]"
catch {
    open_run impl_rrC
    report_timing_summary -file reports/hdmi_timing_rrC.rpt
    report_timing -max_paths 50 -nworst 1 -path_type summary -slack_lesser_than 0 -sort_by slack -file reports/rrC_viol_summary.rpt
    puts "REROLL_RRC_RPT_WRITTEN"
}
puts "REROLL_RRC_DONE"
exit 0
