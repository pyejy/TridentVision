set proj "C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/TridentVision/TridentVision.xpr"
open_project $proj
puts "PROJECT_OPEN_OK top=[get_property top [current_fileset]]"

# 加入 ETH1 RGMII 引脚约束（幂等）
if {[llength [get_files -quiet -of_objects [get_filesets constrs_1] gige_eth1.xdc]] == 0} {
    add_files -fileset constrs_1 -norecurse "C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/TridentVision/gige_eth1.xdc"
    puts "ETH1_XDC_ADDED"
}

# 无条件确保 clk_wiz 输出产物最新（缓存已清，升级幂等）
set locked [get_ips -filter {IS_LOCKED == 1}]
if {[llength $locked]} {
    puts "UPGRADING: $locked"
    upgrade_ip $locked
}
# clk_wiz 改为全局综合模式：其 .v wrapper 直接编入 synth_1，绕过 stub/DCP 机制
set_property generate_synth_checkpoint 0 [get_files clk_wiz.xci]
generate_target all [get_ips clk_wiz]
puts "CLKWIZ_GENERATED"

# ILA 扩探针 19→32（GVCP 诊断 + 包级统计 + 包来历捕获），并重跑其 OOC 综合
set_property -dict [list \
    CONFIG.C_NUM_OF_PROBES {32} \
    CONFIG.C_PROBE19_WIDTH {5} \
    CONFIG.C_PROBE20_WIDTH {3} \
    CONFIG.C_PROBE21_WIDTH {2} \
    CONFIG.C_PROBE22_WIDTH {1} \
    CONFIG.C_PROBE23_WIDTH {1} \
    CONFIG.C_PROBE24_WIDTH {16} \
    CONFIG.C_PROBE25_WIDTH {8} \
    CONFIG.C_PROBE26_WIDTH {8} \
    CONFIG.C_PROBE27_WIDTH {8} \
    CONFIG.C_PROBE28_WIDTH {1} \
    CONFIG.C_PROBE29_WIDTH {32} \
    CONFIG.C_PROBE30_WIDTH {16} \
    CONFIG.C_PROBE31_WIDTH {32} \
] [get_ips ila_GigEtoHDMI]
generate_target all [get_ips ila_GigEtoHDMI]
if {[llength [get_runs -quiet ila_GigEtoHDMI_synth_1]]} {
    reset_run ila_GigEtoHDMI_synth_1
    launch_runs ila_GigEtoHDMI_synth_1 -jobs 8
    wait_on_run ila_GigEtoHDMI_synth_1
    puts "ILA_OOC_STATUS: [get_property STATUS [get_runs ila_GigEtoHDMI_synth_1]]"
}

# 禁用增量综合残留
set_property incremental_checkpoint {} [get_runs synth_1]

reset_run synth_1
launch_runs synth_1 -jobs 8
wait_on_run synth_1
set s [get_property STATUS [get_runs synth_1]]
puts "SYNTH_STATUS: $s"
if {![string match "*Complete*" $s]} {
    puts "BUILD_ABORT: synth failed"
    close_project
    exit 1
}

launch_runs impl_1 -jobs 8
wait_on_run impl_1
set i [get_property STATUS [get_runs impl_1]]
puts "IMPL_STATUS: $i"
if {![string match "*Complete*" $i]} {
    puts "BUILD_ABORT: impl failed"
    close_project
    exit 1
}

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
puts "BIT_STATUS: [get_property STATUS [get_runs impl_1]]"

# 报告摘要（需先打开实现结果）
open_run impl_1
report_utilization -file "C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/sim_gvsp/final_utilization.rpt"
report_timing_summary -file "C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/sim_gvsp/final_timing.rpt"
close_project
puts "BUILD_DONE"
