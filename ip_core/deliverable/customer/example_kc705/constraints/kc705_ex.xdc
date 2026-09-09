# ============================================================================
# kc705_ex.xdc -- KC705 example build constraints (minimal real IO)
#
# Strategy: only the 200 MHz differential SYSCLK and the CPU reset button get
# real KC705 pin LOC/IOSTD constraints.  All other top-level ports (RGMII,
# UART, SD, TMDS, cam_pwr, video taps) are intentionally left unconstrained so
# the bitstream generates with UCIO-1/NSTD-1 downgraded to Warning -- the build
# is a compile/timing/resource validation vehicle, not a bitfile for hardware.
#
# 端口名大小写敏感：必须与 kc705_ex_top.v 完全一致（小写 sys_clk_p/n、rst_n）。
# ============================================================================

# ---- 200 MHz differential system clock (KC705 U28, Si570-default nets) ----
set_property PACKAGE_PIN AD12 [get_ports sys_clk_p]
set_property PACKAGE_PIN AD11 [get_ports sys_clk_n]
set_property IOSTANDARD LVDS [get_ports sys_clk_p]
set_property IOSTANDARD LVDS [get_ports sys_clk_n]
create_clock -period 5.000 -name sys_clk_pin [get_ports sys_clk_p]

# ---- CPU reset button (active low pushbutton) ----
set_property PACKAGE_PIN AB7 [get_ports rst_n]
set_property IOSTANDARD LVCMOS15 [get_ports rst_n]

# ---- virtual reference clock on the unplaced RGMII RX clock port ----
# (defines the 125 MHz PHY clock domain so rx-side logic is timed)
create_clock -period 8.000 -name eth1_rxc_virt [get_ports eth1_rxc]

# ---- KC705 DDR3 DCI 级联 ----
# KC705 实物上 VRN/VRP 参考电阻仅焊在 bank 33（Y13/AD13）；bank 32/34 的
# DDR3 DCI 必须经 DCI_CASCADE 从主 bank 33 取参考。MIG prj 维持 cascade=0
# （不生成级联约束），由本文件显式指定，避免 bank34 VR 脚 AB7 被 CPU_RESET
# 占用导致 [Place 30-110] IO placer 失败。
set_property DCI_CASCADE {32 34} [get_iobanks 33]

# ---- allow unconstrained pins / unspecified IOSTANDARD (validation build) ----
# 注意：这两条只对 report_drc 生效；write_bitstream 的 DRC 降级由
# pre_bitstream.tcl（STEPS.WRITE_BITSTREAM.TCL.PRE hook）负责。
set_property SEVERITY {Warning} [get_drc_checks UCIO-1]
set_property SEVERITY {Warning} [get_drc_checks NSTD-1]

# ============================================================================
# CDC 约束（逐条移植自 stage3_hdmi 最终生效约束：stage3_hdmi_pin.xdc +
# gige_eth1.xdc；时钟名已映射 KC705 范例命名：
#   sys_clk                              -> sys_clk_pin          （200M 输入口）
#   eth1_rxc                             -> eth1_rxc_virt        （125M 虚拟口钟）
#   clk_out1_tv3h_bd_clk_wiz_video_0     -> clk_out1_kc705_ex_bd_clk_wiz_video_0
#   clk_out1_tv3h_bd_clk_wiz_sys_0       -> clk_out1_kc705_ex_bd_clk_wiz_sys_0
#   clk_pll_i                            -> clk_pll_i            （MIG ui 200M，同名）
# 层次前缀已随 IP3 重构进 u_ip_core/，-hier -filter 扁平通配与原板一致。
# ============================================================================

# -- 视频时钟域异步于系统时钟（stage3_hdmi_pin.xdc:47-48） --
set_false_path -from [get_clocks sys_clk_pin] -to [get_clocks clk_out1_kc705_ex_bd_clk_wiz_video_0]
set_false_path -from [get_clocks clk_out1_kc705_ex_bd_clk_wiz_video_0] -to [get_clocks sys_clk_pin]

# -- pixel_clk → ui_clk 行/帧请求同步链首级豁免 + ASYNC_REG（:54-57） --
set_false_path -to [get_cells -hier -filter {NAME =~ */nlr_d1_reg}]
set_false_path -to [get_cells -hier -filter {NAME =~ */nfr_d1_reg}]
set_property ASYNC_REG TRUE [get_cells -hier -filter {NAME =~ */nlr_d?_reg}]
set_property ASYNC_REG TRUE [get_cells -hier -filter {NAME =~ */nfr_d?_reg}]

# -- fifo_flush（clk_wiz_sys 域）→ pixel_clk 域 ffpx 两级同步首级豁免（:63-64） --
set_false_path -to [get_cells -hier -filter {NAME =~ */ffpx_d1_reg}]
set_property ASYNC_REG TRUE [get_cells -hier -filter {NAME =~ */ffpx_d?_reg}]

# -- eth1_rxc(125M) ↔ clk_pll_i(MIG ui 200M) 异步时钟组（:89；置文件尾，
#    clk_pll_i 为 MIG 内部派生钟，须待其 XDC 读入后才存在） --
set_clock_groups -asynchronous \
    -group [get_clocks eth1_rxc_virt] \
    -group [get_clocks clk_pll_i]

# -- sys(75M clk_wiz_sys) ↔ eth1_rxc(125M)：仅准静态复位/AXIL 配置，切异步组（:100-102） --
set_clock_groups -asynchronous \
    -group [get_clocks eth1_rxc_virt] \
    -group [get_clocks clk_out1_kc705_ex_bd_clk_wiz_sys_0]

# -- u_axil/lost_s1：lost_frames（clk_pll_i 准静态计数）→ sys 域同步首级（:106） --
set_false_path -to [get_cells -hier -filter {NAME =~ *u_axil/lost_s1_reg[*]}]

# -- u_axil/dbg_s1：dbg_state（eth1_rxc 域）→ sys 域同步首级（gige_eth1.xdc:64） --
set_false_path -to [get_cells -hier -filter {NAME =~ *u_axil/dbg_s1_reg[*]}]

# -- cbnk_d1：capture_bank 帧边界准静态同步首级（:120-121） --
set_false_path -to [get_cells -hier -filter {NAME =~ */cbnk_d1_reg[*]}]
set_property ASYNC_REG TRUE [get_cells -hier -filter {NAME =~ */cbnk_d?_reg[*]}]

# -- u_axil/cfg_* → u_eng：帧配置寄存器准静态，2 拍 multicycle（:123-124） --
set_multicycle_path 2 -setup -from [get_cells -hier -filter {NAME =~ *u_axil/cfg_*}]
set_multicycle_path 1 -hold  -from [get_cells -hier -filter {NAME =~ *u_axil/cfg_*}]
