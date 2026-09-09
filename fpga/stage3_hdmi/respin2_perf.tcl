# respin2_perf.tcl — 从 opt dcp 起全流程重掷：place/phys_opt/route 全部 Performance 系
# 目标：收敛 clk_out3 域 -0.789ns（u_eng qkv_ram→out_word ATTN 关键路径）
open_checkpoint vivado/tv3h.runs/impl_1/stage3_hdmi_top_opt.dcp

place_design -directive ExtraPostPlacementOpt
phys_opt_design -directive AggressiveExplore
route_design -directive AggressiveExplore

report_utilization -file reports/hdmi_utilization_perf.rpt
report_timing_summary -file reports/hdmi_timing_perf.rpt

write_checkpoint -force vivado/tv3h.runs/impl_1_perf/stage3_hdmi_top_routed.dcp
write_bitstream -force vivado/tv3h.runs/impl_1_perf/stage3_hdmi_top_perf.bit
puts "ACCEL_RESPIN2_DONE"
exit 0
