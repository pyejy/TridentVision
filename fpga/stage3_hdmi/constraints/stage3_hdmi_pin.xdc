# stage3_hdmi_pin.xdc — 基础引脚（同 stage-3）+ HDMI1 TMDS（stage-2 pin.xdc HDMI 段）
# 系统时钟与复位
create_clock -period 20.000 -name sys_clk [get_ports sys_clk]
set_property IOSTANDARD LVCMOS33 [get_ports sys_clk]
set_property PACKAGE_PIN G22 [get_ports sys_clk]

set_property IOSTANDARD LVCMOS33 [get_ports rst_n]
set_property PACKAGE_PIN D26 [get_ports rst_n]

# 状态 LED
set_property IOSTANDARD LVCMOS33 [get_ports calib_done]
set_property PACKAGE_PIN A24 [get_ports calib_done]
set_property IOSTANDARD LVCMOS33 [get_ports locked]
set_property PACKAGE_PIN A23 [get_ports locked]

# UART
set_property IOSTANDARD LVCMOS33 [get_ports uart_rxd]
set_property PACKAGE_PIN B20 [get_ports uart_rxd]
set_property IOSTANDARD LVCMOS33 [get_ports uart_txd]
set_property PACKAGE_PIN C22 [get_ports uart_txd]

# HDMI1 输出（TMDS 差分对，stage-2 验证引脚）
set_property IOSTANDARD LVCMOS33 [get_ports HDMI_OUT_EN1]
set_property PACKAGE_PIN E22 [get_ports HDMI_OUT_EN1]

set_property IOSTANDARD TMDS_33 [get_ports TMDS_CLK_P1]
set_property IOSTANDARD TMDS_33 [get_ports TMDS_CLK_N1]
set_property PACKAGE_PIN F17 [get_ports TMDS_CLK_P1]
set_property PACKAGE_PIN E17 [get_ports TMDS_CLK_N1]

set_property IOSTANDARD TMDS_33 [get_ports {TMDS_DATA_P1[0]}]
set_property IOSTANDARD TMDS_33 [get_ports {TMDS_DATA_N1[0]}]
set_property PACKAGE_PIN J15 [get_ports {TMDS_DATA_P1[0]}]
set_property PACKAGE_PIN J16 [get_ports {TMDS_DATA_N1[0]}]

set_property IOSTANDARD TMDS_33 [get_ports {TMDS_DATA_P1[1]}]
set_property IOSTANDARD TMDS_33 [get_ports {TMDS_DATA_N1[1]}]
set_property PACKAGE_PIN E15 [get_ports {TMDS_DATA_P1[1]}]
set_property PACKAGE_PIN E16 [get_ports {TMDS_DATA_N1[1]}]

set_property IOSTANDARD TMDS_33 [get_ports {TMDS_DATA_P1[2]}]
set_property IOSTANDARD TMDS_33 [get_ports {TMDS_DATA_N1[2]}]
set_property PACKAGE_PIN G17 [get_ports {TMDS_DATA_P1[2]}]
set_property PACKAGE_PIN F18 [get_ports {TMDS_DATA_N1[2]}]

# 视频时钟域异步于系统时钟（clk_wiz 输出，工具已知约束；CDC 由设计保证）
set_false_path -from [get_clocks sys_clk] -to [get_clocks clk_out1_tv3h_bd_clk_wiz_video_0]
set_false_path -from [get_clocks clk_out1_tv3h_bd_clk_wiz_video_0] -to [get_clocks sys_clk]

# pixel_clk → ui_clk 行/帧请求同步链（stage3_hdmi_top.v 内 nlr_d1..d3 / nfr_d1..d4 多级同步+边沿检测）
# 首级触发器不按常规时序检查；ASYNC_REG 约束布局靠拢，降低亚稳态 MTBF
set_false_path -to [get_cells nlr_d1_reg]
set_false_path -to [get_cells nfr_d1_reg]
set_property ASYNC_REG TRUE [get_cells {nlr_d1_reg nlr_d2_reg nlr_d3_reg}]
set_property ASYNC_REG TRUE [get_cells {nfr_d1_reg nfr_d2_reg nfr_d3_reg nfr_d4_reg}]

# §33：fifo_flush（clk_wiz_sys 域）→ pixel_clk 域 ffpx_d1/d2 两级同步（M4D 帧消隐 FIFO 冲刷）。
# 与 nlr/nfr 同款首级豁免——impl_1 实测 fifo_flush_reg→ffpx_d1_reg 被计时 WNS -1.996，
# 属同步器首级准静态路径，false_path + ASYNC_REG 靠拢布局。
set_false_path -to [get_cells ffpx_d1_reg]
set_property ASYNC_REG TRUE [get_cells {ffpx_d1_reg ffpx_d2_reg}]

# M5c: 相机电源开关（用户继电器，B14，BANK16=BT_HIGH_RANGE 已核，VCCO 3.3V 由板级供电）
set_property IOSTANDARD LVCMOS33 [get_ports cam_pwr]
set_property PACKAGE_PIN B14 [get_ports cam_pwr]

# M5d-TFLOAD: TF 卡槽（SPI 模式，引脚与 34tf_card_read_write 参考工程一致，同板已验证）
# sd_clk/sd_cs/sd_mosi 为 75M 域寄存器直出的低速信号（SCK=18.75MHz）；sd_miso 采样在
# spi_master 内由 sys_clk 域同步，参考工程未加 input delay 约束，照搬其约束形态。
set_property IOSTANDARD LVCMOS33 [get_ports sd_clk]
set_property PACKAGE_PIN G24 [get_ports sd_clk]
set_property IOSTANDARD LVCMOS33 [get_ports sd_cs]
set_property PACKAGE_PIN F24 [get_ports sd_cs]
set_property IOSTANDARD LVCMOS33 [get_ports sd_miso]
set_property PACKAGE_PIN F23 [get_ports sd_miso]
set_property IOSTANDARD LVCMOS33 [get_ports sd_mosi]
set_property PACKAGE_PIN G25 [get_ports sd_mosi]

# =============================================================================
# §33 修订③（自 gige_eth1.xdc 迁入）：eth1_rxc(125M) ↔ clk_pll_i(MIG ui 200M)
# 异步时钟组。必须放本文件末尾——clk_pll_i 为 MIG 内部 PLL 自动派生时钟，
# 派生于上方 :47 行触发（Timing 38-2）后才存在；放 gige_eth1.xdc 解析必败
# （rr1/rr2 日志 12-627/12-4739/12-5201 实证）。无匹配会发显式 CRITICAL
# WARNING，不做静默兜底；改动 MIG 结构后须复查 rr 日志该告警未复发。
# =============================================================================
set_clock_groups -asynchronous     -group [get_clocks eth1_rxc]     -group [get_clocks clk_pll_i]

# =============================================================================
# REARCH（2026-08-05）：REARCH-v1 全量构建时序清理（impl_1 WNS -1.616/1898EP 分解后）。
# sys(75M clk_wiz_sys) ↔ eth1_rxc(125M) 之间无逐拍数据通路：相机像素经
# gvsp_to_ddr_adapter 内 async_fifo 走 rxc↔clk_pll_i（上方:86 已切），sys 侧仅注入
# gige_por_n / proc_sys_reset PER 等准静态复位与 AXIL 配置。impl_1 实测
# sys→rxc 135EP(-0.848，gige_por_n→byte_buf CE) + async_default 1454EP（复位 CLR
# recovery/removal 为主，-0.736），全部准静态，切异步时钟组。V1.0 硅片（rr3，
# WNS -1.475 同款构成）已长期验证该拓扑可用。
# =============================================================================
set_clock_groups -asynchronous \
    -group [get_clocks eth1_rxc] \
    -group [get_clocks clk_out1_tv3h_bd_clk_wiz_sys_0]

# u_axil/lost_s1：lost_frames（clk_pll_i 200M 准静态计数）→ sys 域两级同步首级，
# 与 gige_eth1.xdc:64 dbg_s1 同款豁免。impl_1 实测 pll_i→sys 10EP(-1.616，全局 WNS)。
set_false_path -to [get_cells -hier -filter {NAME =~ *u_axil/lost_s1_reg[*]}]

# =============================================================================
# REARCH 第二轮（2026-08-05，rrA 376EP 分解后追加）：
# (1) cbnk_d1：capture_bank 准静态（仅帧边界翻转）1 级同步首级，RTL 注释自述
#     "ui_clk 域准静态"，cbnk_d2 仅在 next_frame_sync 装载，首级豁免+ASYNC_REG。
#     rrA 实测 -1.433/-1.410 恰为全局 WNS。
# (2) u_axil/cfg_* → u_eng：帧配置寄存器（cfg_s/W/H/multA…含布局复制体），固件
#     写后 µs 级引擎才 GO，准静态；rrA 实测 198EP ∈ [-0.497,-0.34]。给 2 拍
#     multicycle（保留 26.7ns 检查，不做无检查 false_path）。
# 真实路径 state_reg→mac_act(-0.466) 与 axim→mac_act(-0.056) 刻意不豁免。
# =============================================================================
set_false_path -to [get_cells {cbnk_d1_reg[*]}]
set_property ASYNC_REG TRUE [get_cells {cbnk_d1_reg[*] cbnk_d2_reg[*]}]

set_multicycle_path 2 -setup -from [get_cells -hier -filter {NAME =~ *u_axil/cfg_*}]
set_multicycle_path 1 -hold  -from [get_cells -hier -filter {NAME =~ *u_axil/cfg_*}]
