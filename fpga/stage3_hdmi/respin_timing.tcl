# respin_timing.tcl — 从已布局 dcp 出发，AggressiveExplore physopt + Explore 布线重掷
# 目标：收敛 clk_out3 域 -0.789ns（u_eng qkv_ram→out_word ATTN 关键路径）
open_checkpoint vivado/tv3h.runs/impl_1/stage3_hdmi_top_placed.dcp

phys_opt_design -directive AggressiveExplore
route_design -directive Explore

report_utilization -file reports/hdmi_utilization_explore.rpt
report_timing_summary -file reports/hdmi_timing_explore.rpt

write_checkpoint -force vivado/tv3h.runs/impl_1_explore/stage3_hdmi_top_routed.dcp
write_bitstream -force vivado/tv3h.runs/impl_1_explore/stage3_hdmi_top_explore.bit
puts "ACCEL_RESPIN_DONE"
exit 0
