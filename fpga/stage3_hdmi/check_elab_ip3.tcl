# ============================================================================
# check_elab_ip3.tcl — IP3 重构后综合前 elaboration 检查（非工程模式，绝不动 ./vivado 工程）
# 用法：D:\Xilinx\Vivado\2024.1\bin\vivado.bat -mode batch -source check_elab_ip3.tcl
# 目的：全量构建（build_tv3h_bd.tcl 会 create_project -force 清掉 ./vivado，含 tv3h.gen
#       的 BD wrapper）启动之前，先用既有 tv3h.gen 产物对新 RTL 全集做 -rtl elab，
#       抓语法错误 / 端口不匹配 / 缺失模块。
# 注：tv3h_bd（BD 本体）以端口精确的黑盒桩代替（microblaze/mdm 等加密 IP 读不了）；
#     要查的边界是 stage3_hdmi_top → tv3h_bd_wrapper 的端口连接（bd_i 449 连接）。
# ============================================================================
set script_dir [file dirname [file normalize [info script]]]
cd $script_dir
set part xc7k325tffg676-2

puts "ACCEL_ELAB_IP3_START part=$part"

# ---- 加速器 RTL（显式清单与 build_tv3h_bd.tcl 第 27-39 行一致） ----
set rtl_dir [file normalize "$script_dir/../accel/rtl"]
read_verilog [list \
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

# ---- 显示 / GigE / TFLOAD（glob 与构建流一致；.bak_* / .pre_* 后缀不匹配） ----
read_verilog [glob ./hdl/display/*.v]
read_verilog [glob ./gige/*.v]
read_verilog [glob ./tfload/*.v]

# ---- rgb2dvi VHDL（Digilent v1.2，7 个真实源码；非工程模式按依赖序显式列出：
#      direct entity instantiation 要求被引用实体先分析） ----
set vhd_dir ./tmds_ip/rgb2dvi_v1_2/src
read_vhdl [list \
    $vhd_dir/DVI_Constants.vhd \
    $vhd_dir/SyncAsync.vhd \
    $vhd_dir/SyncAsyncReset.vhd \
    $vhd_dir/TMDS_Encoder.vhd \
    $vhd_dir/OutputSERDES.vhd \
    $vhd_dir/ClockGen.vhd \
    $vhd_dir/rgb2dvi.vhd \
]

# ---- IP3 新登记：加密 IP 内核 + DNA license（tv3_ip_core 引用 dna_license） ----
set ipcore_rtl [file normalize "$script_dir/../../TridentVision_ip/ip_core/rtl"]
read_verilog [list $ipcore_rtl/dna_license.v $ipcore_rtl/tv3_ip_core.v]

# ---- 真实 BD wrapper（tv3h.gen 既有产物）+ tv3h_bd 黑盒桩 ----
# 注：-rtl elab 对 unbound module 报 ERROR 8-439（非 warning），而 BD 本体含
#     microblaze/mdm 等加密 IP 无法读入，故用 gen_bd_blackbox.py 从 synth/tv3h_bd.v
#     截取端口声明生成空壳桩（466 端口与 BD 生成物逐字一致）。
read_verilog ./vivado/tv3h.gen/sources_1/bd/tv3h_bd/hdl/tv3h_bd_wrapper.v
read_verilog ./vivado_tv3h_bd_bb.v

# ---- 最小桩：fifo_generator_0 / clk_wiz ----
read_verilog ./vivado_elab_stubs.v

# ---- 瘦顶层（IP3 重构后） ----
read_verilog ./hdl/stage3_hdmi_top.v

# ---- elaboration（-rtl：RTL 级语法/层次/端口检查，黑盒仅 warning） ----
synth_design -rtl -top stage3_hdmi_top -part $part
puts "ACCEL_ELAB_IP3_DONE"
exit 0
