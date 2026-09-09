# ============================================================================
# build_tv3h_bd.tcl — stage3_hdmi 工程创建 + BD 生成（线 2，M4D）
# 相对 stage-3 的差异：
#   1) 工程/BD 名 tv3h / tv3h_bd
#   2) +clk_wiz_video（50→pixel 25.175MHz + serial 125.875MHz，stage-2 同参数；
#      P7：clk3 50→75MHz 后无法再从 clk_out3 级联（75 无法精确合成 25.175：需 M/D/O 含 19×53 因子，MMCM 不可达），
#      改为与 clk_wiz_0 共享 util_ds_buf 前置单 IBUF——直接各接 sys_clk 会双 IBUF 导致 Place 30-602）
#   3) axi_interconnect NUM_SI 3：S02_AXI(128b) 导出 S_AXI_DISP（显示帧读，75M 域，与顶层 clk_50 同步）
#   4) 引出 ui_clk / ui_rst_n（显示通路 ui_clk 200M 域用）
#   5) 显示 RTL（display/*.v + tmds_ip vhdl）挂工程
# 绝不动 stage3/ 与 TridentVision/（stage-2）。
# ============================================================================

set script_dir [file dirname [file normalize [info script]]]
cd $script_dir
set part xc7k325tffg676-2

puts "ACCEL_BD_START part=$part (hdmi)"

# ---------------------------------------------------------------- 工程
create_project tv3h ./vivado -part $part -force
set_property target_language Verilog [current_project]

add_files -norecurse [glob ./constraints/*.xdc]
add_files -norecurse [list ./lut_exp_y.mem ./lut_exp_dy.mem ./lut_silu_y.mem ./lut_silu_dy.mem]
set rtl_dir [file normalize "$script_dir/../accel/rtl"]
add_files -norecurse [list \
    $rtl_dir/silu_lut.v \
    $rtl_dir/requant_pipe.v \
    $rtl_dir/mac_array.v \
    $rtl_dir/maxpool5x5.v \
    $rtl_dir/engine.v \
    $rtl_dir/engine_axi_master.v \
    $rtl_dir/engine_axil_cfg.v \
    $rtl_dir/engine_rom_dma.v \
    $rtl_dir/pool_feed.v \
    $rtl_dir/snap_pp.v \
    $rtl_dir/topk_pp.v \
]
# 显示通路 RTL（stage-2 拷贝）
add_files -norecurse [glob ./hdl/display/*.v]
# M5b GigE 采集链路 RTL（阶段 2 只读移植：udp_rx_top/gvsp_parser/g2d/axi_master_write 等 17 个）
add_files -norecurse [glob ./gige/*.v]
# M5d-TFLOAD TF 卡自举加载 RTL（tf_loader + 34tf 参考工程 sd_card 四件套）
add_files -norecurse [glob ./tfload/*.v]
# rgb2dvi VHDL 源码（Digilent v1.2）
add_files -norecurse [glob ./tmds_ip/rgb2dvi_v1_2/src/*.vhd]

# ---------------------------------------------------------------- BD
create_bd_design tv3h_bd

# ---- P7: util_ds_buf（BUFG）：sys_clk 单 BUFG 共享给 clk_wiz_0 / clk_wiz_video（均 No_buffer） ----
#   注：util_ds_buf 单端模式无 IBUF（合法值 IBUFDS/BUFG/BUFH/BUFGCE/BUFHCE）；
#   G22 为 MRCC，时钟 capable 引脚直驱 BUFG 合法（CMT 专用走线，免 IBUF）。
create_bd_cell -type ip -vlnv xilinx.com:ip:util_ds_buf:2.2 util_ds_buf_0
set_property CONFIG.C_BUF_TYPE {BUFG} [get_bd_cells util_ds_buf_0]

# ---- clk_wiz_0：50 → 800(MIG sys) / 200(MIG ref) / 50(视频级联源)（P6 原解不动） ----
#   P7 注：800/200/75 同 VCO 唯一解 VCO=1200（800 走分数口÷1.5），但 clk_wiz 自动求解
#   模式下 MMCM_* 参数 disabled 不可显式锁（19-3374），求解器退化到 VCO800÷11=72.7MHz。
#   故 75MHz 改由独立 clk_wiz_sys 承担，本 wiz 保持 P6 原参数（VCO800:÷1/÷4/÷16）。
create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_0
set_property -dict [list \
    CONFIG.PRIM_SOURCE {No_buffer} \
    CONFIG.PRIM_IN_FREQ {50.000} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {800.000} \
    CONFIG.CLKOUT2_USED {true} CONFIG.CLKOUT2_REQUESTED_OUT_FREQ {200.000} \
    CONFIG.CLKOUT3_USED {true} CONFIG.CLKOUT3_REQUESTED_OUT_FREQ {50.000} \
    CONFIG.RESET_TYPE {ACTIVE_LOW} \
    CONFIG.USE_LOCKED {true} CONFIG.USE_RESET {true} \
] [get_bd_cells clk_wiz_0]

# ---- P7: clk_wiz_sys：系统主时钟 ----
#   2026-07-29 §33 定案恢复 75MHz：日间 75→50M 回退（v3-impl_1/rr1 WNS -1.337/-1.466）
#   系 50M 档 P9 优化前的旧账；P9 全量优化（guard=32、1888 阈值、TF 加载链）落地后
#   75M 重攻坚，时序三项必修（gvsp -2.985 / eth1_rxc CDC -3.078 / WPWS -2.236）随本档整改。
#   输入共享 util_ds_buf BUFG；75M=VCO600÷8 精确解（R11 已复现），无近似风险。
create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_sys
set_property -dict [list \
    CONFIG.PRIM_SOURCE {No_buffer} \
    CONFIG.PRIM_IN_FREQ {50.000} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {75.000} \
    CONFIG.RESET_TYPE {ACTIVE_LOW} \
    CONFIG.USE_LOCKED {true} CONFIG.USE_RESET {true} \
] [get_bd_cells clk_wiz_sys]

# ---- clk_wiz_video：50 → pixel 25.175 / serial 125.875（stage-2 同参数；P7 输入改共享 IBUF） ----
create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_video
set_property -dict [list \
    CONFIG.PRIM_SOURCE {No_buffer} \
    CONFIG.PRIM_IN_FREQ {50.000} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {25.175} \
    CONFIG.CLKOUT2_USED {true} CONFIG.CLKOUT2_REQUESTED_OUT_FREQ {125.875} \
    CONFIG.RESET_TYPE {ACTIVE_LOW} \
    CONFIG.USE_LOCKED {true} CONFIG.USE_RESET {true} \
] [get_bd_cells clk_wiz_video]

# ---- mig_7series_0：mig_a.prj（stage-2 验证版，单 AXI 口） ----
create_bd_cell -type ip -vlnv xilinx.com:ip:mig_7series:4.2 mig_7series_0
set_property -dict [list \
    CONFIG.XML_INPUT_FILE [file normalize "$script_dir/ip/mig_a.prj"] \
] [get_bd_cells mig_7series_0]

# ---- MicroBlaze（与 stage-3 同：无 cache，LMB 4KB 现状保留） ----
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

# ---- axi_interconnect：4S(MB DP / S_AXI_ENGINE / S_AXI_DISP / S_AXI_G2D)×3M(MIG / M_AXI_CFG / UART) ----
# ※ 2026-07-23：stage-3 实锤 SmartConnect S00 MMU 段路由硅上失效（全部事务
#   直通 M00/DDR），同源风险，换教程 40 已验证工作的 axi_interconnect 拓扑。
# 每通道独立时钟：S00/S01/S02/M01/M02=75M（§33），M00=MIG ui_clk 200M（跨钟转换互连内部完成）
# M5b：S03=S_AXI_G2D（128b，相机帧写，ui_clk 200M 域——与 axi_master_write/g2d 同域，
#   复位与 M00 同 proc_sys_reset_mig 域）
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_interconnect:2.1 axi_interconnect_0
set_property -dict [list \
    CONFIG.NUM_SI {10} CONFIG.NUM_MI {8} \
] [get_bd_cells axi_interconnect_0]
# P8-2：S08=S_AXI_ROMDMA（32b，engine_rom_dma RLE 流读数据主，clk_wiz_sys 域）
# M5d-TFLOAD：S09=S_AXI_TFLD（32b，tf_loader 单字写数据主，clk_wiz_sys 域）
# P3a：S05=S_AXI_POOL（64b，pool_feed 池化直灌数据主，75M 域）；M05=M_AXI_POOLCFG（pool_feed 配置从，75M 域）
# P3b：S06=S_AXI_SNAP（64b，snap_pp 快照数据主，75M 域）；M06=M_AXI_SNAPCFG（snap_pp 配置从，75M 域）
# P3c：S07=S_AXI_TOPK（64b，topk_pp 堆选择数据主，75M 域）；M07=M_AXI_TOPKCFG（topk_pp 配置从，75M 域）

# ---- P1-V2：AXI CDMA（crop 行搬运，简单模式 64b/突发16）+ AXI BRAM 暂存 64KB ----
# S04=CDMA 数据主；M03=暂存 BRAM（MB/相机区/引擎输入区皆经互连可达）；M04=CDMA 配置从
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

# ---- 外部端口 ----
create_bd_port -dir I -type clk -freq_hz 50000000 sys_clk
create_bd_port -dir I -type rst rst_n
set_property CONFIG.POLARITY ACTIVE_LOW [get_bd_ports rst_n]
create_bd_port -dir O locked
create_bd_port -dir O calib_done
create_bd_port -dir O -type clk clk_50
create_bd_port -dir O -type rst rst_50_n
set_property CONFIG.POLARITY ACTIVE_LOW [get_bd_ports rst_50_n]
# 显示时钟/复位
create_bd_port -dir O -type clk pixel_clk
create_bd_port -dir O -type clk serial_clk
create_bd_port -dir O video_locked
create_bd_port -dir O -type clk ui_clk
create_bd_port -dir O -type rst ui_rst_n
set_property CONFIG.POLARITY ACTIVE_LOW [get_bd_ports ui_rst_n]

# ---- 时钟/复位连接（P7：sys_clk 单 BUFG 共享拓扑）----
# 两个 50MHz 输入的 clk_wiz（clk_wiz_0 / clk_wiz_sys）均 No_buffer，共享 util_ds_buf 前置 BUFG
# （避免 sys_clk 双 IBUF → Place 30-602）；clk_wiz_video 恢复 P6 级联（clk_wiz_0/clk_out3 50M 驱动）。
connect_bd_net [get_bd_ports sys_clk] [get_bd_pins util_ds_buf_0/BUFG_I]
connect_bd_net [get_bd_pins util_ds_buf_0/BUFG_O] \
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

# ui_rst 取反（MIG ui_clk_sync_rst 高有效 → ui_rst_n 低有效）
create_bd_cell -type ip -vlnv xilinx.com:ip:util_vector_logic:2.0 util_inv_ui_rst
set_property -dict [list CONFIG.C_SIZE {1} CONFIG.C_OPERATION {not}] [get_bd_cells util_inv_ui_rst]
connect_bd_net [get_bd_pins mig_7series_0/ui_clk_sync_rst] [get_bd_pins util_inv_ui_rst/Op1]
connect_bd_net [get_bd_pins util_inv_ui_rst/Res] [get_bd_ports ui_rst_n]

# 系统主时钟分发（源=clk_wiz_sys/clk_out1；2026-07-29 §33 恢复 75M，互连核时钟 + S00/S01/S02/M01/M02 通道时钟同域）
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
# MIG ui_clk(200M) → 互连 M00 通道时钟 + M5b S03(G2D) 通道时钟
connect_bd_net [get_bd_pins mig_7series_0/ui_clk] [get_bd_pins axi_interconnect_0/M00_ACLK] \
    [get_bd_pins axi_interconnect_0/S03_ACLK]

# 复位
connect_bd_net [get_bd_ports rst_n] [get_bd_pins proc_sys_reset_0/ext_reset_in]
connect_bd_net [get_bd_pins clk_wiz_sys/locked] [get_bd_pins proc_sys_reset_0/dcm_locked]
# M5d-TFLOAD: MB 复位门控——mb_reset_gated = mb_reset | ~tf_ok
# tf 加载完成（或 JTAG bypass）前 MB 扣复位（引擎/推理不放行）；完成自动放行。
# tf_ok 与 mb_reset 同域（皆 clk_wiz_sys/clk_out1 75M），纯组合 OR 安全。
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
    [get_bd_pins axi_interconnect_0/S08_ARESETN]
# M5d-TFLOAD: S09 复位同 interconnect 域（主域 75M 同域；非 MIG ui_clk 域，无 P7 破案坑）
connect_bd_net [get_bd_pins proc_sys_reset_0/interconnect_aresetn] \
    [get_bd_pins axi_interconnect_0/S09_ARESETN]
# M00(ui_clk 200M)通道独立复位——2026-07-23 硅上破案：
# 75M 域复位早于 MIG ui_clk 起振释放 → CDC 指针错过复位窗 → DDR 首访挂死。
# 修法同 stage3：ui_clk 域 proc_sys_reset + mmcm_locked 门控（详见 stage3 同位置注释）。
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

# S01 = S_AXI_ENGINE（256b，与 stage-3 同）
set_property CONFIG.DATA_WIDTH {256} [get_bd_intf_pins axi_interconnect_0/S01_AXI]
make_bd_intf_pins_external -name S_AXI_ENGINE [get_bd_intf_pins axi_interconnect_0/S01_AXI]
set_property CONFIG.DATA_WIDTH {256} [get_bd_intf_ports S_AXI_ENGINE]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports S_AXI_ENGINE]

# S02 = S_AXI_DISP（128b，显示帧读 axi_master_read 接入）
# 2026-07-29 主域恢复 75M（§33）后 S02 与系统同域（clk_wiz_sys=75M），FREQ_HZ 如实声明 75M
# （不一致是 validate 硬错误）。
set_property CONFIG.DATA_WIDTH {128} [get_bd_intf_pins axi_interconnect_0/S02_AXI]
make_bd_intf_pins_external -name S_AXI_DISP [get_bd_intf_pins axi_interconnect_0/S02_AXI]
set_property CONFIG.DATA_WIDTH {128} [get_bd_intf_ports S_AXI_DISP]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports S_AXI_DISP]

# S03 = S_AXI_G2D（128b，M5b 相机帧写 axi_master_write 接入，ui_clk 200M 域）
# 通道时钟/复位已绑 mig ui_clk / proc_sys_reset_mig（与 M00 同域），FREQ_HZ 如实声明 200M。
set_property CONFIG.DATA_WIDTH {128} [get_bd_intf_pins axi_interconnect_0/S03_AXI]
make_bd_intf_pins_external -name S_AXI_G2D [get_bd_intf_pins axi_interconnect_0/S03_AXI]
set_property CONFIG.DATA_WIDTH {128} [get_bd_intf_ports S_AXI_G2D]
set_property CONFIG.FREQ_HZ 200000000 [get_bd_intf_ports S_AXI_G2D]

# M01 = M_AXI_CFG
make_bd_intf_pins_external -name M_AXI_CFG [get_bd_intf_pins axi_interconnect_0/M01_AXI]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports M_AXI_CFG]

# S05 = S_AXI_POOL（64b，P3a pool_feed 数据主：相机帧读 + 池化结果写，75M 域）
set_property CONFIG.DATA_WIDTH {64} [get_bd_intf_pins axi_interconnect_0/S05_AXI]
make_bd_intf_pins_external -name S_AXI_POOL [get_bd_intf_pins axi_interconnect_0/S05_AXI]
set_property CONFIG.DATA_WIDTH {64} [get_bd_intf_ports S_AXI_POOL]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports S_AXI_POOL]

# M05 = M_AXI_POOLCFG（pool_feed AXI-Lite 配置从，75M 域）
make_bd_intf_pins_external -name M_AXI_POOLCFG [get_bd_intf_pins axi_interconnect_0/M05_AXI]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports M_AXI_POOLCFG]

# S06 = S_AXI_SNAP（64b，P3b snap_pp 数据主：CLS/LUT 读 + g_zall/amax 写，75M 域）
set_property CONFIG.DATA_WIDTH {64} [get_bd_intf_pins axi_interconnect_0/S06_AXI]
make_bd_intf_pins_external -name S_AXI_SNAP [get_bd_intf_pins axi_interconnect_0/S06_AXI]
set_property CONFIG.DATA_WIDTH {64} [get_bd_intf_ports S_AXI_SNAP]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports S_AXI_SNAP]

# M06 = M_AXI_SNAPCFG（snap_pp AXI-Lite 配置从，75M 域）
make_bd_intf_pins_external -name M_AXI_SNAPCFG [get_bd_intf_pins axi_interconnect_0/M06_AXI]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports M_AXI_SNAPCFG]

# S07 = S_AXI_TOPK（64b，P3c topk_pp 数据主：gz/amseq 读 + s_top_ddr 写，75M 域）
set_property CONFIG.DATA_WIDTH {64} [get_bd_intf_pins axi_interconnect_0/S07_AXI]
make_bd_intf_pins_external -name S_AXI_TOPK [get_bd_intf_pins axi_interconnect_0/S07_AXI]
set_property CONFIG.DATA_WIDTH {64} [get_bd_intf_ports S_AXI_TOPK]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports S_AXI_TOPK]

# S08 = S_AXI_ROMDMA（32b，P8-2 engine_rom_dma RLE 流只读数据主，clk_wiz_sys 域）
set_property CONFIG.DATA_WIDTH {32} [get_bd_intf_pins axi_interconnect_0/S08_AXI]
make_bd_intf_pins_external -name S_AXI_ROMDMA [get_bd_intf_pins axi_interconnect_0/S08_AXI]
set_property CONFIG.DATA_WIDTH {32} [get_bd_intf_ports S_AXI_ROMDMA]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports S_AXI_ROMDMA]

# S09 = S_AXI_TFLD（32b，M5d-TFLOAD tf_loader 单字写数据主，clk_wiz_sys 域）
set_property CONFIG.DATA_WIDTH {32} [get_bd_intf_pins axi_interconnect_0/S09_AXI]
make_bd_intf_pins_external -name S_AXI_TFLD [get_bd_intf_pins axi_interconnect_0/S09_AXI]
set_property CONFIG.DATA_WIDTH {32} [get_bd_intf_ports S_AXI_TFLD]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports S_AXI_TFLD]

# M07 = M_AXI_TOPKCFG（topk_pp AXI-Lite 配置从，75M 域）
make_bd_intf_pins_external -name M_AXI_TOPKCFG [get_bd_intf_pins axi_interconnect_0/M07_AXI]
set_property CONFIG.FREQ_HZ 75000000 [get_bd_intf_ports M_AXI_TOPKCFG]

# DDR3 / UART 物理接口
make_bd_intf_pins_external -name DDR3 [get_bd_intf_pins mig_7series_0/DDR3]
make_bd_intf_pins_external -name uart [get_bd_intf_pins axi_uartlite_0/UART]

# ---- 地址编辑器（与 stage-3 同） ----
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs M_AXI_CFG/Reg] -offset 0x44A00000 -range 0x00010000 -force
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs axi_uartlite_0/S_AXI/Reg] -offset 0x40600000 -range 0x00010000 -force
# LMB 段分配（128KB BRAM → range 0x20000）——必须有！
# ※ 2026-07-23 第八轮破案：缺失 → lmb_v10 C_MASK=0 全局匹配，MB 全部
#   访问落 LMB 低位镜像，AXI 零流量（详见 stage3 同位置注释 / M4C_INTEGRATION.md）。
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs dlmb_cntlr/SLMB/Mem] -offset 0x00000000 -range 0x00020000 -force
assign_bd_address -target_address_space /microblaze_0/Instruction \
    [get_bd_addr_segs ilmb_cntlr/SLMB/Mem] -offset 0x00000000 -range 0x00020000 -force
# engine / 显示读视图：DDR 必须与 MB 同基址 @0x8000_0000！
# ※ 2026-07-23 第七轮破案：双地址空间（engine@0x0）迫使工具自动插入
#   s00_mmu（mod-2^30 翻译破坏，uartlite/CFG 基址 bit30 被抹 → 别名进 DDR）。
#   同基址后 MMU 不再插入；RTL 侧 BASE_ADDR/FRAME 基址同步改。
assign_bd_address -target_address_space /S_AXI_ENGINE \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /S_AXI_DISP \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
# M5b g2d 写视图：同基址铁律（防 s00_mmu 插入），与 MB/engine/显示读完全一致
assign_bd_address -target_address_space /S_AXI_G2D \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
# V2 crop DMA：暂存 BRAM @0x4000_0000（MB 侧 + CDMA 侧双视图），CDMA 寄存器 @0x44A1_0000
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs axi_bram_ctrl_0/S_AXI/Mem0] -offset 0x40000000 -range 0x00010000 -force
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs axi_cdma_0/S_AXI_LITE/Reg] -offset 0x44A10000 -range 0x00010000 -force
# CDMA 数据通路视图：DDR + 暂存 BRAM（同基址铁律，防 s00_mmu 插入）
assign_bd_address -target_address_space /axi_cdma_0/Data \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /axi_cdma_0/Data \
    [get_bd_addr_segs axi_bram_ctrl_0/S_AXI/Mem0] -offset 0x40000000 -range 0x00010000 -force
# P3a pool_feed：数据主视图 DDR 同基址铁律（相机帧/引擎输入区皆在 DDR）；配置从 @0x44A2_0000
assign_bd_address -target_address_space /S_AXI_POOL \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs M_AXI_POOLCFG/Reg] -offset 0x44A20000 -range 0x00008000 -force
# P3b snap_pp：数据主视图 DDR 同基址铁律（CLS/LUT 读、g_zall/amax 写皆在 DDR）；配置从 @0x44A2_8000（⑤ 组合口径）
assign_bd_address -target_address_space /S_AXI_SNAP \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs M_AXI_SNAPCFG/Reg] -offset 0x44A28000 -range 0x00008000 -force
# P3c topk_pp：数据主视图 DDR 同基址铁律（gz/amseq 读、s_top_ddr 写皆在 DDR）；配置从 @0x44A3_0000（交接预留）
assign_bd_address -target_address_space /S_AXI_TOPK \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
assign_bd_address -target_address_space /microblaze_0/Data \
    [get_bd_addr_segs M_AXI_TOPKCFG/Reg] -offset 0x44A30000 -range 0x00008000 -force
# P8-2 rom_dma：数据主视图 DDR 同基址铁律（RLE 流读，blob 区 0x8A04_0000 可达）
assign_bd_address -target_address_space /S_AXI_ROMDMA \
    [get_bd_addr_segs mig_7series_0/memmap/memaddr] -offset 0x80000000 -range 0x40000000 -force
# M5d-TFLOAD tf_loader：数据主视图 DDR 同基址铁律（weights 0x8008_0000 / rom3 0x8A04_0000 写可达）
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
    puts "ACCEL_BD_STATUS: VALIDATE_FAILED: $msg"
    exit 1
}
puts "ACCEL_BD_STATUS: Validate OK"
save_bd_design

make_wrapper -files [get_files tv3h_bd.bd] -top
set wwrap [glob ./vivado/tv3h.gen/sources_1/bd/tv3h_bd/hdl/tv3h_bd_wrapper.v]
add_files -norecurse $wwrap
puts "ACCEL_BD_WRAPPER: $wwrap"

generate_target all [get_files tv3h_bd.bd]
puts "ACCEL_BD_STATUS: Generate OK"
puts "ACCEL_BUILD_DONE"
if {![info exists STAGE3_FULL_BUILD]} { exit 0 }
