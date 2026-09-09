# util_a200t_eval.tcl — 打开 impl_rrC routed dcp，输出层次化资源报告（只读分析，不动板）
file mkdir util_a200t_eval
open_checkpoint vivado/tv3h.runs/impl_rrC/stage3_hdmi_top_routed.dcp
report_utilization -file util_a200t_eval/rrC_flat.rpt
report_utilization -hierarchical -hierarchical_depth 4 -file util_a200t_eval/rrC_hier4.rpt
report_clocks -file util_a200t_eval/rrC_clocks.rpt
puts "UTIL_A200T_DONE"
exit
