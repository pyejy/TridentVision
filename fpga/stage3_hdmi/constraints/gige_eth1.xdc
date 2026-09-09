# =============================================================================
# gige_eth1.xdc — stage3_hdmi 线 2（M5b）
# ETH1 (RTL8211E-VL) RGMII 引脚约束：引脚/电平与阶段 2 gige_eth1.xdc 逐字一致
# （BANK34 LVCMOS18，与 stage3_hdmi_pin.xdc 已核零冲突）。
# CDC 段按线 2 时钟结构重写：
#   - 阶段 2 的 clk_pll_i 是裸 MIG 内部时钟名；线 2 MIG 在 BD 内，
#     用 get_pins -hier *mig_7series_0/ui_clk 反查时钟对象。
#   - 阶段 2 的 clk_wiz_video→eth1_txd false_path 是显示调试残留，线 2 不需要。
#   - pixel_clk ↔ clk_50 的 CDC 约束已在 stage3_hdmi_pin.xdc（nlr/nfr 链）。
# =============================================================================

# ETH1 RGMII 时钟 (125MHz, 由 PHY 提供)
create_clock -period 8.000 -name eth1_rxc [get_ports eth1_rxc]

# RGMII 接口电平: LVCMOS18
set_property IOSTANDARD LVCMOS18 [get_ports eth1_rxc]
set_property IOSTANDARD LVCMOS18 [get_ports eth1_rx_ctrl]
set_property IOSTANDARD LVCMOS18 [get_ports {eth1_rxd[*]}]
set_property IOSTANDARD LVCMOS18 [get_ports eth1_txc]
set_property IOSTANDARD LVCMOS18 [get_ports eth1_tx_ctrl]
set_property IOSTANDARD LVCMOS18 [get_ports {eth1_txd[*]}]
set_property IOSTANDARD LVCMOS18 [get_ports eth1_rstn]
set_property IOSTANDARD LVCMOS18 [get_ports eth1_mdc]
set_property IOSTANDARD LVCMOS18 [get_ports eth1_mdio]

# 引脚映射 (BANK 34)
set_property PACKAGE_PIN AB2 [get_ports eth1_rxc]       ; # PHY1_RX_CLK
set_property PACKAGE_PIN AF4 [get_ports eth1_rx_ctrl]   ; # PHY1_RXCTL
set_property PACKAGE_PIN AF3 [get_ports {eth1_rxd[0]}]  ; # PHY1_RXD0
set_property PACKAGE_PIN AC3 [get_ports {eth1_rxd[1]}]  ; # PHY1_RXD1
set_property PACKAGE_PIN AE2 [get_ports {eth1_rxd[2]}]  ; # PHY1_RXD2
set_property PACKAGE_PIN AE1 [get_ports {eth1_rxd[3]}]  ; # PHY1_RXD3
set_property PACKAGE_PIN AC2 [get_ports eth1_txc]       ; # PHY1_TX_CLK
set_property PACKAGE_PIN Y1  [get_ports eth1_tx_ctrl]   ; # PHY1_TXCTL
set_property PACKAGE_PIN AC1 [get_ports {eth1_txd[0]}]  ; # PHY1_TXD0
set_property PACKAGE_PIN AB1 [get_ports {eth1_txd[1]}]  ; # PHY1_TXD1
set_property PACKAGE_PIN AB4 [get_ports {eth1_txd[2]}]  ; # PHY1_TXD2
set_property PACKAGE_PIN Y3  [get_ports {eth1_txd[3]}]  ; # PHY1_TXD3
set_property PACKAGE_PIN Y2  [get_ports eth1_rstn]      ; # PHY1_nRST
set_property PACKAGE_PIN W1  [get_ports eth1_mdc]       ; # PHY1_MDC
set_property PACKAGE_PIN AF5 [get_ports eth1_mdio]      ; # PHY1_MDIO

# 注意: 与厂商 eth_loopback.xdc 一致, RGMII RX/TX 不加 input/output delay 约束
# (RTL8211E 工作在 RGMII-ID 模式, PHY 内部已加 2ns 延迟; IDELAY_VALUE=0 为
#  厂商验证过的配置。自加 delay 约束会引发 IDDR 输入 hold 违规)

# =============================================================================
# CDC 约束（线 2）
# GMII RX 域(eth1_rxc 125M) ↔ MIG ui_clk 域(200M, 时钟名 clk_pll_i)：
#   g2d 内 async_fifo Gray 指针双拍同步 + frame_start/done toggle 同步 +
#   BRAM 双钟像素存储，全部按异步设计，切异步时钟组。
# §33 修订③（R12 重掷实证）：约束本体已移至 stage3_hdmi_pin.xdc 末尾——
#   clk_pll_i 是 MIG 内部 PLL 的自动派生时钟，派生（Timing 38-2）在本文件
#   解析之后的 stage3_hdmi_pin.xdc:47 才触发；放此处 get_clocks 必失败
#   （12-627/12-4739/12-5201 三连告警，rr1/rr2 两轮日志实证），详见
#   M4C_INTEGRATION.md §33.4。此处只留指路碑，不要再把约束写回本文件。
# =============================================================================

# =============================================================================
# §17.1（2026-07-25）：dbg_bus（GVCP/GigE 调试，eth1_rxc 域）→ u_axil dbg_s1（clk_50 域）。
# 准静态调试总线，engine_axil_cfg 内 dbg_s1/dbg_s2 两级同步；首级允许亚稳，
# false_path 豁免（仅影响 0x48 调试读回值，与作业流无关）。
# =============================================================================
set_false_path -to [get_cells -hier -filter {NAME =~ *u_axil/dbg_s1_reg[*]}]
