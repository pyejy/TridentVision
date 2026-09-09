# ============================================================================
# build_stage3_hdmi.tcl — stage3_hdmi 全量构建（线 2）：
#   BD(source) → fifo_generator_0 → 顶层缝合 → synth → impl → bitstream → XSA
# 用法：D:\Xilinx\Vivado\2024.1\bin\vivado.bat -mode batch -source build_stage3_hdmi.tcl
# ============================================================================

set STAGE3_FULL_BUILD 1
source [file join [file dirname [file normalize [info script]]] build_tv3h_bd.tcl]
# 至此：工程 + BD + wrapper 就绪，cwd = stage3_hdmi/

# ---- 行缓冲 FIFO（M4D 修复：128→256 深——128 深时整行 80 拍缓冲+行内供应重叠峰值 ~150 顶满，
#      full 拒写把稳态水位压到 61，每行预支下一行 19 拍 → 整帧右移 488px）
# ---- P4-O1：256→2048 深（25.6 行 ≈ 800µs 欠载裕量）+ wr_data_count 供 frame_reader
#      顶部补水预取——推理爆发期 DDR 仲裁停闪 ~10-60µs 导致单帧错位闪（§23 P1 根因） ----
if {[llength [get_ips -quiet fifo_generator_0]] == 0} {
    create_ip -name fifo_generator -vendor xilinx.com -library ip -module_name fifo_generator_0
}
set_property -dict [list \
    CONFIG.Fifo_Implementation {Independent_Clocks_Block_RAM} \
    CONFIG.Performance_Options {First_Word_Fall_Through} \
    CONFIG.Input_Data_Width {128} CONFIG.Input_Depth {2048} \
    CONFIG.Output_Data_Width {128} \
    CONFIG.Reset_Type {Asynchronous_Reset} \
    CONFIG.Write_Data_Count {true} \
] [get_ips fifo_generator_0]
generate_target all [get_ips fifo_generator_0]
puts "ACCEL_STAGE3_STATUS: fifo_generator_0 generated"

# ---- M5b: udp_rx_top 内部 clk_wiz（75→200 IDELAY ref + 50 MDIO；P7 随 clk_50 域提升） ----
# PRIM_SOURCE No_buffer：clk_in1 由 BD clk_50(75MHz) 输出（已 BUFG）驱动，
# 避免在 sys_clk 端口上再造 IBUF（Place 30-602 教训）。
# 75→200+50 有唯一精确解（VCO600：M=8 ÷3/÷12），求解器无近似空间。
if {[llength [get_ips -quiet clk_wiz]] == 0} {
    create_ip -name clk_wiz -vendor xilinx.com -library ip -module_name clk_wiz
}
set_property -dict [list \
    CONFIG.PRIM_SOURCE {No_buffer} \
    CONFIG.PRIM_IN_FREQ {75.000} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {200.000} \
    CONFIG.CLKOUT2_USED {true} CONFIG.CLKOUT2_REQUESTED_OUT_FREQ {50.000} \
    CONFIG.RESET_TYPE {ACTIVE_LOW} \
    CONFIG.USE_LOCKED {false} CONFIG.USE_RESET {true} \
] [get_ips clk_wiz]
generate_target all [get_ips clk_wiz]
puts "ACCEL_STAGE3_STATUS: clk_wiz generated"

# ---- 2026-07-23 M4D 发布版：ila_display 已移除（取证完成，根因修复验证 dx=0/dy=0） ----

# ---- 顶层 ----
add_files -norecurse ./hdl/stage3_hdmi_top.v
set_property top stage3_hdmi_top [current_fileset]

update_compile_order -fileset sources_1

# ---- 综合 ----
if {[catch {
    reset_run synth_1
    launch_runs synth_1 -jobs 4
    wait_on_run synth_1
} msg]} {
    puts "ACCEL_STAGE3_STATUS: SYNTH_FAILED: $msg"
    puts "ACCEL_BUILD_ABORT"
    exit 1
}
set sprog [get_property PROGRESS [get_runs synth_1]]
set sstat [get_property STATUS [get_runs synth_1]]
puts "ACCEL_STAGE3_STATUS: synth_1 $sprog ($sstat)"
if {$sprog ne "100%"} {
    puts "ACCEL_STAGE3_STATUS: SYNTH_FAILED: $sstat"
    puts "ACCEL_BUILD_ABORT"
    exit 1
}

open_run synth_1
report_utilization -file reports/hdmi_utilization_synth.rpt
report_timing_summary -file reports/hdmi_timing_synth.rpt

# ---- 实现 + bitstream ----
# P7 R5：75MHz 收敛攻坚——place/phys_opt/route 全换 Explore 重抽签
# （R3→R4 同 RTL 布局方差 903→2446EP 证明方差 > 单点打拍收益；§27.5 候选②）
set_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE Default [get_runs impl_1]
set_property STEPS.PHYS_OPT_DESIGN.ARGS.DIRECTIVE Default [get_runs impl_1]
set_property STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE Default [get_runs impl_1]
if {[catch {
    launch_runs impl_1 -to_step write_bitstream -jobs 4
    wait_on_run impl_1
} msg]} {
    puts "ACCEL_STAGE3_STATUS: IMPL_FAILED: $msg"
    puts "ACCEL_BUILD_ABORT"
    exit 1
}
set iprog [get_property PROGRESS [get_runs impl_1]]
set istat [get_property STATUS [get_runs impl_1]]
puts "ACCEL_STAGE3_STATUS: impl_1 $iprog ($istat)"
if {$iprog ne "100%"} {
    puts "ACCEL_STAGE3_STATUS: IMPL_FAILED: $istat"
    puts "ACCEL_BUILD_ABORT"
    exit 1
}

open_run impl_1
report_utilization -file reports/hdmi_utilization_impl.rpt
report_timing_summary -file reports/hdmi_timing_impl.rpt
report_drc -file reports/hdmi_drc.rpt

set wns [get_property STATS.WNS [get_runs impl_1]]
set whs [get_property STATS.WHS [get_runs impl_1]]
puts "ACCEL_STAGE3_WNS: $wns ns (WHS $whs ns)"

set bit [glob -nocomplain ./vivado/tv3h.runs/impl_1/*.bit]
puts "ACCEL_STAGE3_BIT: $bit"

# ---- 导出 XSA ----
write_hw_platform -fixed -include_bit -force ./stage3_hdmi_top.xsa
puts "ACCEL_STAGE3_XSA: ./stage3_hdmi_top.xsa"

puts "ACCEL_BUILD_DONE"
exit 0
