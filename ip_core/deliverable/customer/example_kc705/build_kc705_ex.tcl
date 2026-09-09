# ============================================================================
# build_kc705_ex.tcl -- TridentVision TV3 IP 核 KC705 范例工程一键构建
# 用法：vivado -mode batch -source build_kc705_ex.tcl
#   （Windows：D:/Xilinx/Vivado/2024.1/bin/vivado.bat；cmd 先执行 set PROCESSOR_ARCHITECTURE=AMD64）
# 结构：BD（MicroBlaze+LMB 128KB+MDM+uartlite+MIG(SODIMM)+axi_interconnect
#       10S8M+CDMA+64KB stage BRAM）+ tv3_ip_core（DCP 网表）+ 胶合顶层。
# 交付形态：本工程以 DCP 例化 tv3_ip_core（客户集成形态），
#   DCP 路径 = ../tv3_ip_core_v1_0/synth/tv3_ip_core.dcp（包内相对引用）。
# KC705 差异点：
#   1) MIG 用 ip/mig_kc705.prj（SODIMM MT8JXF12864HX-1G6，引脚=rdf0150 官方 XDC，
#      可由 gen_mig_prj.py 重新生成）
#   2) 板载 200M 差分 SYSCLK 经顶层 IBUFDS+BUFG 供 BD
#   3) XDC 只锁 SYSCLK(AD12/AD11)/CPU_RESET(AB7)；RGMII/SD/TMDS/UART 等 IO 留虚
#      （UCIO-1/NSTD-1 经 pre_bitstream.tcl 降级 Warning 放行 bitstream）——
#      本工程为编译/时序/资源验证载体，bit 不可直接烧录实物板
#   4) constraints/kc705_ex.xdc 内含 IP 集成必需的全套 CDC 约束（已验证）
# ============================================================================

set script_dir [file dirname [file normalize [info script]]]
cd $script_dir
set part xc7k325tffg900-2
set ref  [file normalize "$script_dir/../../../TridentVision_auto_work/stage3_hdmi"]

puts "KC705_EX_START part=$part"

# ---------------------------------------------------------------- 工程
create_project kc705_ex ./vivado -part $part -force
set_property target_language Verilog [current_project]

add_files -norecurse [glob ./constraints/*.xdc]
# ---- P6 验证：RTL 闭包整体替换为加密交付形态（OOC DCP 网表）----
# 被替换：accel/rtl 11 + display5 + gige18 + tfload5 + rgb2dvi7 + ip_core2 + mem4
#         + 工程 IP fifo_generator_0/clk_wiz（已 global 并入 DCP）
set tv3_dcp [file normalize "$script_dir/../tv3_ip_core_v1_0/synth/tv3_ip_core.dcp"]
if {![file exists $tv3_dcp]} {
    puts "KC705_EX_STATUS: DCP_MISSING: $tv3_dcp"
    puts "KC705_EX_ABORT"
    exit 1
}
add_files -norecurse $tv3_dcp
puts "KC705_EX_STATUS: using DCP $tv3_dcp"

# ---------------------------------------------------------------- BD
create_bd_design kc705_ex_bd

# ---- clk_wiz_0：200 → 800(MIG sys) / 200(MIG ref) / 50(视频级联源) ----
create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_0
set_property -dict [list \
    CONFIG.PRIM_SOURCE {No_buffer} \
    CONFIG.PRIM_IN_FREQ {200.000} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {800.000} \
    CONFIG.CLKOUT2_USED {true} CONFIG.CLKOUT2_REQUESTED_OUT_FREQ {200.000} \
    CONFIG.CLKOUT3_USED {true} CONFIG.CLKOUT3_REQUESTED_OUT_FREQ {50.000} \
    CONFIG.RESET_TYPE {ACTIVE_LOW} \
    CONFIG.USE_LOCKED {true} CONFIG.USE_RESET {true} \
] [get_bd_cells clk_wiz_0]

# ---- clk_wiz_sys：系统主时钟 75M（VCO600÷8 精确解） ----
create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_sys
set_property -dict [list \
    CONFIG.PRIM_SOURCE {No_buffer} \
    CONFIG.PRIM_IN_FREQ {200.000} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {75.000} \
    CONFIG.RESET_TYPE {ACTIVE_LOW} \
    CONFIG.USE_LOCKED {true} CONFIG.USE_RESET {true} \
] [get_bd_cells clk_wiz_sys]

# ---- clk_wiz_video：50(级联) → pixel 25.175 / serial 125.875（与原工程同参数） ----
create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_video
set_property -dict [list \
    CONFIG.PRIM_SOURCE {No_buffer} \
    CONFIG.PRIM_IN_FREQ {50.000} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {25.175} \
    CONFIG.CLKOUT2_USED {true} CONFIG.CLKOUT2_REQUESTED_OUT_FREQ {125.875} \
    CONFIG.RESET_TYPE {ACTIVE_LOW} \
    CONFIG.USE_LOCKED {true} CONFIG.USE_RESET {true} \
] [get_bd_cells clk_wiz_video]

# ---- mig_7series_0：KC705 SODIMM prj（gen_mig_prj.py 生成） ----
create_bd_cell -type ip -vlnv xilinx.com:ip:mig_7series:4.2 mig_7series_0
set_property -dict [list \
    CONFIG.XML_INPUT_FILE [file normalize "$script_dir/ip/mig_kc705.prj"] \
] [get_bd_cells mig_7series_0]

# ---- MicroBlaze（无 cache，LMB 128KB） ----
create_bd_cell -type ip -vlnv xilinx.com:ip:microblaze:11.0 microblaze_0
set_property -dict [list \
    CONFIG.C_D_AXI {1} \
    CONFIG.C_ADDR_SIZE {32} \
] [get_bd_cells microblaze_0]
create_bd_cell -type ip -vlnv xilinx.com:ip:lmb_v10:3.0 dlmb_v10
create_bd_cell -type ip -vlnv xilinx.com:ip:lmb_v10:3.0 ilmb_v10
create_bd_cell -type ip -vlnv xilinx.com:ip:lmb_bram_if_cntlr:4.0 dlmb_cntlr
create_bd_cell -type ip -vlnv xilinx.com:ip:lmb_bram_if_cntlr:4.0 ilmb_cntlr
create_bd_cell -type ip -vlnv xilinx.com:ip:blk_mem_gen:8.4 lmb_bram
set_property -dict [list \
    CONFIG.Memory_Type {True_Dual_Port_RAM} \
    CONFIG.Write_Width_A {32} CONFIG.Write_Depth_A {32768} \
    CONFIG.Enable_32bit_Address {true} CONFIG.Use_Byte_Write_Enable {true} \
] [get_bd_cells lmb_bram]

connect_bd_intf_net [get_bd_intf_pins microblaze_0/DLMB] [get_bd_intf_pins dlmb_v10/LMB_M]
connect_bd_intf_net [get_bd_intf_pins dlmb_v10/LMB_Sl_0] [get_bd_intf_pins dlmb_cntlr/SLMB]
connect_bd_intf_net [get_bd_intf_pins dlmb_cntlr/BRAM_PORT] [get_bd_intf_pins lmb_bram/BRAM_PORTA]
connect_bd_intf_net [get_bd_intf_pins microblaze_0/ILMB] [get_bd_intf_pins ilmb_v10/LMB_M]
connect_bd_intf_net [get_bd_intf_pins ilmb_v10/LMB_Sl_0] [get_bd_intf_pins ilmb_cntlr/SLMB]
connect_bd_intf_net [get_bd_intf_pins ilmb_cntlr/BRAM_PORT] [get_bd_intf_pins lmb_bram/BRAM_PORTB]

# ---- MDM ----
create_bd_cell -type ip -vlnv xilinx.com:ip:mdm:3.2 mdm_0
set_property -dict [list CONFIG.C_USE_UART {0}] [get_bd_cells mdm_0]
connect_bd_intf_net [get_bd_intf_pins mdm_0/MBDEBUG_0] [get_bd_intf_pins microblaze_0/DEBUG]

# ---- UART lite ----
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_uartlite:2.0 axi_uartlite_0
set_property -dict [list CONFIG.C_BAUDRATE {115200}] [get_bd_cells axi_uartlite_0]

# ---- proc_sys_reset ----
create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_0

# ---- axi_interconnect：10S×8M（拓扑与参考工程逐位一致） ----
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_interconnect:2.1 axi_interconnect_0
set_property -dict [list \
    CONFIG.NUM_SI {10} CONFIG.NUM_MI {8} \
] [get_bd_cells axi_interconnect_0]

# ---- AXI CDMA + 暂存 BRAM 64KB ----
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_cdma:4.1 axi_cdma_0
set_property -dict [list \
    CONFIG.C_INCLUDE_SG {0} \
    CONFIG.C_M_AXI_DATA_WIDTH {64} \
    CONFIG.C_M_AXI_MAX_BURST_LEN {16} \
] [get_bd_cells axi_cdma_0]
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_bram_ctrl:4.1 axi_bram_ctrl_0
set_property -dict [list \
    CONFIG.SINGLE_PORT_BRAM {1} \
    CONFIG.DATA_WIDTH {32} \
    CONFIG.ECC {0} \
] [get_bd_cells axi_bram_ctrl_0]
create_bd_cell -type ip -vlnv xilinx.com:ip:blk_mem_gen:8.4 stage_bram
set_property -dict [list \
    CONFIG.Memory_Type {True_Dual_Port_RAM} \
    CONFIG.Write_Width_A {32} CONFIG.Write_Depth_A {16384} \
    CONFIG.Enable_32bit_Address {true} CONFIG.Use_Byte_Write_Enable {true} \
] [get_bd_cells stage_bram]
connect_bd_intf_net [get_bd_intf_pins axi_bram_ctrl_0/BRAM_PORTA] [get_bd_intf_pins stage_bram/BRAM_PORTA]
connect_bd_intf_net [get_bd_intf_pins axi_cdma_0/M_AXI] [get_bd_intf_pins axi_interconnect_0/S04_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_interconnect_0/M03_AXI] [get_bd_intf_pins axi_bram_ctrl_0/S_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_interconnect_0/M04_AXI] [get_bd_intf_pins axi_cdma_0/S_AXI_LITE]

# ---- 外部端口（与参考 BD 同名；sys_clk 为顶层 IBUFDS+BUFG 后的 200M 单端） ----
create_bd_port -dir I -type clk -freq_hz 200000000 sys_clk
create_bd_port -dir I -type rst rst_n
set_property CONFIG.POLARITY ACTIVE_LOW [get_bd_ports rst_n]
create_bd_port -dir O locked
create_bd_port -dir O calib_done
create_bd_port -dir O -type clk clk_50
create_bd_port -dir O -type rst rst_50_n
set_property CONFIG.POLARITY ACTIVE_LOW [get_bd_ports rst_50_n]
create_bd_port -dir O -type clk pixel_clk
create_bd_port -dir O -type clk serial_clk
create_bd_port -dir O video_locked
create_bd_port -dir O -type clk ui_clk
create_bd_port -dir O -type rst ui_rst_n
set_property CONFIG.POLARITY ACTIVE_LOW [get_bd_ports ui_rst_n]

# ---- 时钟连接：sys_clk(200M, 顶层已 BUFG) 直驱 clk_wiz_0/clk_wiz_sys ----
connect_bd_net [get_bd_ports sys_clk] \
    [get_bd_pins clk_wiz_0/clk_in1] \
    [get_bd_pins clk_wiz_sys/clk_in1]
connect_bd_net [get_bd_ports rst_n] [get_bd_pins clk_wiz_0/resetn]
connect_bd_net [get_bd_pins clk_wiz_0/clk_out3] [get_bd_pins clk_wiz_video/clk_in1]
connect_bd_net [get_bd_ports rst_n] [get_bd_pins clk_wiz_video/resetn]
connect_bd_net [get_bd_ports rst_n] [get_bd_pins clk_wiz_sys/resetn]
connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] [get_bd_pins mig_7series_0/sys_clk_i]
connect_bd_net [get_bd_pins clk_wiz_0/clk_out2] [get_bd_pins mig_7series_0/clk_ref_i]
connect_bd_net [get_bd_ports rst_n] [get_bd_pins mig_7series_0/sys_rst]
connect_bd_net [get_bd_ports rst_n] [get_bd_pins mig_7series_0/aresetn]
connect_bd_net [get_bd_ports locked] [get_bd_pins clk_wiz_sys/locked]
connect_bd_net [get_bd_ports calib_done] [get_bd_pins mig_7series_0/init_calib_complete]
connect_bd_net [get_bd_pins clk_wiz_video/clk_out1] [get_bd_ports pixel_clk]
connect_bd_net [get_bd_pins clk_wiz_video/clk_out2] [get_bd_ports serial_clk]
connect_bd_net [get_bd_pins clk_wiz_video/locked] [get_bd_ports video_locked]
connect_bd_net [get_bd_pins mig_7series_0/ui_clk] [get_bd_ports ui_clk]

# ui_rst 取反
create_bd_cell -type ip -vlnv xilinx.com:ip:util_vector_logic:2.0 util_inv_ui_rst
set_property -dict [list CONFIG.C_SIZE {1} CONFIG.C_OPERATION {not}] [get_bd_cells util_inv_ui_rst]
connect_bd_net [get_bd_pins mig_7series_0/ui_clk_sync_rst] [get_bd_pins util_inv_ui_rst/Op1]
connect_bd_net [get_bd_pins util_inv_ui_rst/Res] [get_bd_ports ui_rst_n]

# 系统主时钟分发
connect_bd_net [get_bd_pins clk_wiz_sys/clk_out1] [get_bd_ports clk_50] \
    [get_bd_pins microblaze_0/Clk] \
    [get_bd_pins dlmb_v10/LMB_Clk] [get_bd_pins ilmb_v10/LMB_Clk] \
    [get_bd_pins dlmb_cntlr/LMB_Clk] [get_bd_pins ilmb_cntlr/LMB_Clk] \
    [get_bd_pins axi_uartlite_0/s_axi_aclk] \
    [get_bd_pins axi_interconnect_0/ACLK] \
    [get_bd_pins axi_interconnect_0/S00_ACLK] \
    [get_bd_pins axi_interconnect_0/S01_ACLK] \
    [get_bd_pins axi_interconnect_0/S02_ACLK] \
    [get_bd_pins axi_interconnect_0/M01_ACLK] \
    [get_bd_pins axi_interconnect_0/M02_ACLK] \
    [get_bd_pins axi_interconnect_0/S04_ACLK] \
    [get_bd_pins axi_interconnect_0/M03_ACLK] \
    [get_bd_pins axi_interconnect_0/M04_ACLK] \
    [get_bd_pins axi_interconnect_0/S05_ACLK] \
    [get_bd_pins axi_interconnect_0/M05_ACLK] \
    [get_bd_pins axi_interconnect_0/S06_ACLK] \
    [get_bd_pins axi_interconnect_0/M06_ACLK] \
    [get_bd_pins axi_interconnect_0/S07_ACLK] \
    [get_bd_pins axi_interconnect_0/M07_ACLK] \
    [get_bd_pins axi_interconnect_0/S08_ACLK] \
    [get_bd_pins axi_interconnect_0/S09_ACLK] \
    [get_bd_pins axi_cdma_0/s_axi_lite_aclk] [get_bd_pins axi_cdma_0/m_axi_aclk] \
    [get_bd_pins axi_bram_ctrl_0/s_axi_aclk] \
    [get_bd_pins proc_sys_reset_0/slowest_sync_clk]
connect_bd_net [get_bd_pins mig_7series_0/ui_clk] [get_bd_pins axi_interconnect_0/M00_ACLK] \
    [get_bd_pins axi_interconnect_0/S03_ACLK]

# 复位
connect_bd_net [get_bd_ports rst_n] [get_bd_pins proc_sys_reset_0/ext_reset_in]
connect_bd_net [get_bd_pins clk_wiz_sys/locked] [get_bd_pins proc_sys_reset_0/dcm_locked]
# MB 复位门控：mb_reset | ~tf_ok
create_bd_port -dir I tf_ok
create_bd_cell -type ip -vlnv xilinx.com:ip:util_vector_logic:2.0 util_inv_tf_ok
set_property -dict [list CONFIG.C_SIZE {1} CONFIG.C_OPERATION {not}] [get_bd_cells util_inv_tf_ok]
connect_bd_net [get_bd_ports tf_ok] [get_bd_pins util_inv_tf_ok/Op1]
create_bd_cell -type ip -vlnv xilinx.com:ip:util_vector_logic:2.0 util_or_mb_rst
set_property -dict [list CONFIG.C_SIZE {1} CONFIG.C_OPERATION {or}] [get_bd_cells util_or_mb_rst]
connect_bd_net [get_bd_pins proc_sys_reset_0/mb_reset] [get_bd_pins util_or_mb_rst/Op1]
connect_bd_net [get_bd_pins util_inv_tf_ok/Res] [get_bd_pins util_or_mb_rst/Op2]
connect_bd_net [get_bd_pins util_or_mb_rst/Res] [get_bd_pins microblaze_0/Reset]
connect_bd_net [get_bd_pins proc_sys_reset_0/bus_struct_reset] \
    [get_bd_pins dlmb_v10/SYS_Rst] [get_bd_pins ilmb_v10/SYS_Rst] \
    [get_bd_pins dlmb_cntlr/LMB_Rst] [get_bd_pins ilmb_cntlr/LMB_Rst]
connect_bd_net [get_bd_pins proc_sys_reset_0/peripheral_aresetn] \
    [get_bd_ports rst_50_n] \
    [get_bd_pins axi_uartlite_0/s_axi_aresetn] \
    [get_bd_pins axi_cdma_0/s_axi_lite_aresetn] [get_bd_pins axi_cdma_0/m_axi_aresetn] \
    [get_bd_pins axi_bram_ctrl_0/s_axi_aresetn]
connect_bd_net [get_bd_pins proc_sys_reset_0/interconnect_aresetn] \
    [get_bd_pins axi_interconnect_0/ARESETN] \
    [get_bd_pins axi_interconnect_0/S00_ARESETN] \
    [get_bd_pins axi_interconnect_0/S01_ARESETN] \
    [get_bd_pins axi_interconnect_0/S02_ARESETN] \
    [get_bd_pins axi_interconnect_0/M01_ARESETN] \
    [get_bd_pins axi_interconnect_0/M02_ARESETN] \
    [get_bd_pins axi_interconnect_0/S04_ARESETN] \
    [get_bd_pins axi_interconnect_0/M03_ARESETN] \
    [get_bd_pins axi_interconnect_0/M04_ARESETN] \
    [get_bd_pins axi_interconnect_0/S05_ARESETN] \
    [get_bd_pins axi_interconnect_0/M05_ARESETN] \
    [get_bd_pins axi_interconnect_0/S06_ARESETN] \
    [get_bd_pins axi_interconnect_0/M06_ARESETN] \
    [get_bd_pins axi_interconnect_0/S07_ARESETN] \
    [get_bd_pins axi_interconnect_0/M07_ARESETN] \
    [get_bd_pins axi_interconnect_0/S08_ARESETN] \
    [get_bd_pins axi_interconnect_0/S09_ARESETN]
# M00(ui_clk) 通道独立复位（硅上破案教训，照参考工程）
create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_mig
connect_bd_net [get_bd_pins mig_7series_0/ui_clk] [get_bd_pins proc_sys_reset_mig/slowest_sync_clk]
connect_bd_net [get_bd_ports rst_n] [get_bd_pins proc_sys_reset_mig/ext_reset_in]
connect_bd_net [get_bd_pins mig_7series_0/mmcm_locked] [get_bd_pins proc_sys_reset_mig/dcm_locked]
connect_bd_net [get_bd_pins proc_sys_reset_mig/interconnect_aresetn] \
    [get_bd_pins axi_interconnect_0/M00_ARESETN] \
    [get_bd_pins axi_interconnect_0/S03_ARESETN]
connect_bd_net [get_bd_pins mdm_0/Debug_SYS_Rst] [get_bd_pins proc_sys_reset_0/mb_debug_sys_rst]

# ---- AXI 连接 ----
connect_bd_intf_net [get_bd_intf_pins microblaze_0/M_AXI_DP] [get_bd_intf_pins axi_interconnect_0/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_interconnect_0/M00_AXI] [get_bd_intf_pins mig_7series_0/S_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_interconnect_0/M02_AXI] [get_bd_intf_pins axi_uartlite_0/S_AXI]

# S01 = S_AXI_ENGINE（256b）
set_property CONFIG.DATA_WIDTH {256} [get_bd_intf_pins axi_interconnect_0/S01_AXI]
make_bd_intf_pins_external -name S_AXI_ENGINE [get_bd_intf_pins axi_interconnect_0/S01_AXI]
set_property CONFIG.DATA_WIDTH {256} [get_bd_intf_ports S_AXI_ENGINE]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports S_AXI_ENGINE]

# S02 = S_AXI_DISP（128b）
set_property CONFIG.DATA_WIDTH {128} [get_bd_intf_pins axi_interconnect_0/S02_AXI]
make_bd_intf_pins_external -name S_AXI_DISP [get_bd_intf_pins axi_interconnect_0/S02_AXI]
set_property CONFIG.DATA_WIDTH {128} [get_bd_intf_ports S_AXI_DISP]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports S_AXI_DISP]

# S03 = S_AXI_G2D（128b，ui_clk 200M 域）
set_property CONFIG.DATA_WIDTH {128} [get_bd_intf_pins axi_interconnect_0/S03_AXI]
make_bd_intf_pins_external -name S_AXI_G2D [get_bd_intf_pins axi_interconnect_0/S03_AXI]
set_property CONFIG.DATA_WIDTH {128} [get_bd_intf_ports S_AXI_G2D]
set_property CONFIG.FREQ_HZ 200000000 [get_bd_intf_ports S_AXI_G2D]

# M01 = M_AXI_CFG
make_bd_intf_pins_external -name M_AXI_CFG [get_bd_intf_pins axi_interconnect_0/M01_AXI]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports M_AXI_CFG]

# S05 = S_AXI_POOL（64b）
set_property CONFIG.DATA_WIDTH {64} [get_bd_intf_pins axi_interconnect_0/S05_AXI]
make_bd_intf_pins_external -name S_AXI_POOL [get_bd_intf_pins axi_interconnect_0/S05_AXI]
set_property CONFIG.DATA_WIDTH {64} [get_bd_intf_ports S_AXI_POOL]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports S_AXI_POOL]

# M05 = M_AXI_POOLCFG
make_bd_intf_pins_external -name M_AXI_POOLCFG [get_bd_intf_pins axi_interconnect_0/M05_AXI]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports M_AXI_POOLCFG]

# S06 = S_AXI_SNAP（64b）
set_property CONFIG.DATA_WIDTH {64} [get_bd_intf_pins axi_interconnect_0/S06_AXI]
make_bd_intf_pins_external -name S_AXI_SNAP [get_bd_intf_pins axi_interconnect_0/S06_AXI]
set_property CONFIG.DATA_WIDTH {64} [get_bd_intf_ports S_AXI_SNAP]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports S_AXI_SNAP]

# M06 = M_AXI_SNAPCFG
make_bd_intf_pins_external -name M_AXI_SNAPCFG [get_bd_intf_pins axi_interconnect_0/M06_AXI]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports M_AXI_SNAPCFG]

# S07 = S_AXI_TOPK（64b）
set_property CONFIG.DATA_WIDTH {64} [get_bd_intf_pins axi_interconnect_0/S07_AXI]
make_bd_intf_pins_external -name S_AXI_TOPK [get_bd_intf_pins axi_interconnect_0/S07_AXI]
set_property CONFIG.DATA_WIDTH {64} [get_bd_intf_ports S_AXI_TOPK]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports S_AXI_TOPK]

# S08 = S_AXI_ROMDMA（32b）
set_property CONFIG.DATA_WIDTH {32} [get_bd_intf_pins axi_interconnect_0/S08_AXI]
make_bd_intf_pins_external -name S_AXI_ROMDMA [get_bd_intf_pins axi_interconnect_0/S08_AXI]
set_property CONFIG.DATA_WIDTH {32} [get_bd_intf_ports S_AXI_ROMDMA]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports S_AXI_ROMDMA]

# S09 = S_AXI_TFLD（32b）
set_property CONFIG.DATA_WIDTH {32} [get_bd_intf_pins axi_interconnect_0/S09_AXI]
make_bd_intf_pins_external -name S_AXI_TFLD [get_bd_intf_pins axi_interconnect_0/S09_AXI]
set_property CONFIG.DATA_WIDTH {32} [get_bd_intf_ports S_AXI_TFLD]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports S_AXI_TFLD]

# M07 = M_AXI_TOPKCFG
make_bd_intf_pins_external -name M_AXI_TOPKCFG [get_bd_intf_pins axi_interconnect_0/M07_AXI]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports M_AXI_TOPKCFG]

# DDR3 / UART 物理接口
make_bd_intf_pins_external -name DDR3 [get_bd_intf_pins mig_7series_0/DDR3]
make_bd_intf_pins_external -name uart [get_bd_intf_pins axi_uartlite_0/UART]

# ---- 地址编辑器（与参考工程逐位一致） ----
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs M_AXI_CFG/Reg] -offset 0x44A00000 -range 0x00010000 -force
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs axi_uartlite_0/S_AXI/Reg] -offset 0x40600000 -range 0x00010000 -force
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs dlmb_cntlr/SLMB/Mem] -offset 0x00000000 -range 0x00020000 -force
assign_bd_address -target_address_space /microblaze_0/Instruction \
    [get_bd_addr_segs ilmb_cntlr/SLMB/Mem] -offset 0x00000000 -range 0x00020000 -force
assign_bd_address -target_address_space /S_AXI_ENGINE \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /S_AXI_DISP \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /S_AXI_G2D \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs axi_bram_ctrl_0/S_AXI/Mem0] -offset 0x40000000 -range 0x00010000 -force
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs axi_cdma_0/S_AXI_LITE/Reg] -offset 0x44A10000 -range 0x00010000 -force
assign_bd_address -target_address_space /axi_cdma_0/Data \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /axi_cdma_0/Data \
    [get_bd_addr_segs axi_bram_ctrl_0/S_AXI/Mem0] -offset 0x40000000 -range 0x00010000 -force
assign_bd_address -target_address_space /S_AXI_POOL \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs M_AXI_POOLCFG/Reg] -offset 0x44A20000 -range 0x00008000 -force
assign_bd_address -target_address_space /S_AXI_SNAP \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs M_AXI_SNAPCFG/Reg] -offset 0x44A28000 -range 0x00008000 -force
assign_bd_address -target_address_space /S_AXI_TOPK \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs M_AXI_TOPKCFG/Reg] -offset 0x44A30000 -range 0x00008000 -force
assign_bd_address -target_address_space /S_AXI_ROMDMA \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /S_AXI_TFLD \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force

# MIG 辅助脚 tie 0
set const0 [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 xlconst0]
foreach p {app_sr_req app_ref_req app_zq_req} {
    set pin [get_bd_pins -quiet mig_7series_0/$p]
    if {[llength $pin]} { connect_bd_net [get_bd_pins xlconst0/dout] $pin }
}

# ---------------------------------------------------------------- 验证 + wrapper
if {[catch { validate_bd_design } msg]} {
    puts "KC705_EX_STATUS: VALIDATE_FAILED: $msg"
    exit 1
}
puts "KC705_EX_STATUS: Validate OK"
save_bd_design

make_wrapper -files [get_files kc705_ex_bd.bd] -top
set wwrap [glob ./vivado/kc705_ex.gen/sources_1/bd/kc705_ex_bd/hdl/kc705_ex_bd_wrapper.v]
add_files -norecurse $wwrap
puts "KC705_EX_WRAPPER: $wwrap"

generate_target all [get_files kc705_ex_bd.bd]
puts "KC705_EX_STATUS: BD Generate OK"

# ---- 顶层 ----
add_files -norecurse ./hdl/kc705_ex_top.v
set_property top kc705_ex_top [current_fileset]
update_compile_order -fileset sources_1

# ---- 综合 ----
if {[catch {
    reset_run synth_1
    launch_runs synth_1 -jobs 4
    wait_on_run synth_1
} msg]} {
    puts "KC705_EX_STATUS: SYNTH_FAILED: $msg"
    puts "KC705_EX_ABORT"
    exit 1
}
set sprog [get_property PROGRESS [get_runs synth_1]]
set sstat [get_property STATUS [get_runs synth_1]]
puts "KC705_EX_STATUS: synth_1 $sprog ($sstat)"
if {$sprog ne "100%"} {
    puts "KC705_EX_STATUS: SYNTH_FAILED: $sstat"
    puts "KC705_EX_ABORT"
    exit 1
}

open_run synth_1
file mkdir reports
report_utilization -file reports/kc705ipdcp_utilization_synth.rpt
report_timing_summary -file reports/kc705ipdcp_timing_synth.rpt

# ---- 实现 + bitstream ----
# write_bitstream 前置 hook：UCIO-1/NSTD-1 降级（runs 模式下 XDC 降级不生效，见 pre_bitstream.tcl）
set_property STEPS.WRITE_BITSTREAM.TCL.PRE [file normalize "$script_dir/pre_bitstream.tcl"] [get_runs impl_1]
# 与 P5 最终收敛构建同一实现策略（phys_opt AggressiveExplore + route Explore 封装）
set_property strategy Performance_ExplorePostRoutePhysOpt [get_runs impl_1]
if {[catch {
    launch_runs impl_1 -to_step write_bitstream -jobs 4
    wait_on_run impl_1
} msg]} {
    puts "KC705_EX_STATUS: IMPL_FAILED: $msg"
    puts "KC705_EX_ABORT"
    exit 1
}
set iprog [get_property PROGRESS [get_runs impl_1]]
set istat [get_property STATUS [get_runs impl_1]]
puts "KC705_EX_STATUS: impl_1 $iprog ($istat)"
if {$iprog ne "100%"} {
    puts "KC705_EX_STATUS: IMPL_FAILED: $istat"
    puts "KC705_EX_ABORT"
    exit 1
}

open_run impl_1
report_utilization -file reports/kc705ipdcp_utilization_impl.rpt
report_timing_summary -file reports/kc705ipdcp_timing_impl.rpt
report_drc -file reports/kc705ipdcp_drc.rpt

set wns [get_property STATS.WNS [get_runs impl_1]]
set whs [get_property STATS.WHS [get_runs impl_1]]
puts "KC705_EX_WNS: $wns ns (WHS $whs ns)"

set bit [glob -nocomplain ./vivado/kc705_ex.runs/impl_1/*.bit]
puts "KC705_EX_BIT: $bit"

puts "KC705_EX_DONE"
exit 0
