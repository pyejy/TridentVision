# ============================================================================
# tv3_ip_core_cdc_template.xdc -- TV3 IP 核客户集成 CDC 约束模板
#
# 用法：复制本文件进系统工程的约束集，把“时钟名占位”替换为本工程实际时钟名
#   （KC705 范例工程中的已验证对应关系见下注释）。 -hier 扁平单元名约束
#   无需改动（DCP 内部层次名保留）。
#
# 时钟名对照（KC705 范例工程 build_kc705_ex.tcl 实测收敛 WNS=+0.088）：
#   TV3 clk_50     <- BD clk_wiz_sys/clk_out1（75MHz）：时钟约束名 clk_out1_<bd>_clk_wiz_sys_0
#   TV3 ui_clk     <- MIG ui_clk（200MHz）：派生名 clk_pll_i
#   TV3 pixel_clk  <- clk_wiz_video/clk_out1（25.175MHz）：clk_out1_<bd>_clk_wiz_video_0
#   TV3 eth1_rxc   <- RGMII 125M 输入口 create_clock
#   TV3 系统输入钟  <- BD 输入口钟（KC705 范例为 sys_clk_pin 200M）
# ============================================================================

# ---- eth1_rxc(125M) 异步于 ui_clk(MIG 200M) 与系统域(75M) ----------------
# KC705 范例：
#   set_clock_groups -asynchronous -group [get_clocks eth1_rxc_virt] -group [get_clocks clk_pll_i]
#   set_clock_groups -asynchronous -group [get_clocks eth1_rxc_virt] -group [get_clocks clk_out1_kc705_ex_bd_clk_wiz_sys_0]
# TODO: 替换为本工程实际时钟名后启用：
# set_clock_groups -asynchronous -group [get_clocks <RGMII_RX_CLK>] -group [get_clocks <MIG_UI_CLK>]
# set_clock_groups -asynchronous -group [get_clocks <RGMII_RX_CLK>] -group [get_clocks <SYS_75M_CLK>]

# ---- 系统域 ↔ 视频像素域（nlr/nfr 行帧请求链、ffpx FIFO 冲刷链） ----------
# KC705 范例：
#   set_false_path -from [get_clocks sys_clk_pin] -to [get_clocks clk_out1_kc705_ex_bd_clk_wiz_video_0]
#   set_false_path -from [get_clocks clk_out1_kc705_ex_bd_clk_wiz_video_0] -to [get_clocks sys_clk_pin]
# TODO: 替换后启用：
# set_false_path -from [get_clocks <SYS_CLK>] -to [get_clocks <PIXEL_CLK>]
# set_false_path -from [get_clocks <PIXEL_CLK>] -to [get_clocks <SYS_CLK>]

# ---- 以下 -hier 约束原样生效，无需修改 ------------------------------------
# pixel_clk → ui_clk 行/帧请求同步链首级
set_false_path -to [get_cells -hier -filter {NAME =~ */nlr_d1_reg}]
set_false_path -to [get_cells -hier -filter {NAME =~ */nfr_d1_reg}]
set_property ASYNC_REG TRUE [get_cells -hier -filter {NAME =~ */nlr_d?_reg}]
set_property ASYNC_REG TRUE [get_cells -hier -filter {NAME =~ */nfr_d?_reg}]

# fifo_flush（sys 域）→ pixel_clk 域两级同步首级
set_false_path -to [get_cells -hier -filter {NAME =~ */ffpx_d1_reg}]
set_property ASYNC_REG TRUE [get_cells -hier -filter {NAME =~ */ffpx_d?_reg}]

# lost_frames / dbg_state 准静态计数 → sys 域同步首级
set_false_path -to [get_cells -hier -filter {NAME =~ *u_axil/lost_s1_reg[*]}]
set_false_path -to [get_cells -hier -filter {NAME =~ *u_axil/dbg_s1_reg[*]}]

# capture_bank 帧边界准静态同步首级
set_false_path -to [get_cells -hier -filter {NAME =~ */cbnk_d1_reg[*]}]
set_property ASYNC_REG TRUE [get_cells -hier -filter {NAME =~ */cbnk_d?_reg[*]}]

# 帧配置寄存器（cfg_*）准静态 2 拍 multicycle
set_multicycle_path 2 -setup -from [get_cells -hier -filter {NAME =~ *u_axil/cfg_*}]
set_multicycle_path 1 -hold  -from [get_cells -hier -filter {NAME =~ *u_axil/cfg_*}]
