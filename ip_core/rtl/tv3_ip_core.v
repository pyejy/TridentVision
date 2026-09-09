// ============================================================================
// tv3_ip_core.v — TridentVision 加密 IP 内核（IP3 顶层重构）
// = 原 stage3_hdmi_top.v 中除 bd_i（MIG+MicroBlaze+SmartConnect+clk_wiz）
//   与视频时钟/复位生成之外的全部逻辑：
//   引擎栈（engine+axim+axil_cfg+romdma）+ TF loader + 显示链
//   （axi_master_read+frame_reader+FIFO+hdmi_display）+ GigE 采集链
//   （udp_rx_top+gvsp_parser+gvsp_to_ddr_adapter+axi_master_write+watchdog）
//   + P3a/b/c 协处理（pool_feed/snap_pp/topk_pp）+ dna_license 门控。
// 端口规则：凡原顶层内部连到 bd_i 的信号、凡原顶层 PAD 级外设引脚（除 DDR3/
//   sys_clk/uart/locked/calib_done——它们只与 bd_i 交互，留胶合层）全部成为
//   IP 端口；并行视频 taps（vid_rgb/de/hsync/vsync）为 IP3 新增（供 KC705
//   ADV7511 等并行口，现板 TMDS 路径逐位不变）。
// license 集成（dna_license u_license，M_AXI_CFG demux 第三路 0x44A00200）：
//   门控1：u_eng 复位 rst_50_n & lic_eng_allow
//   门控2：romdma→engine cfg 写腿 rdma_we & lic_rdm_allow（cfg_we_f mux 内）
//   门控3：u_topk_pp 写通道 awvalid/wvalid 出口侧 & lic_topk_allow
//   frame_done：topk_pp done_pulse（busy 下降沿单拍）
// ============================================================================
module tv3_ip_core (
    // ---- 时钟/复位（全部由胶合层供；源自 bd_i，pixel_rst_n 由胶合同步器生成） ----
    input  wire        clk_50,          // 系统/引擎时钟
    input  wire        rst_50_n,        // clk_50 域复位
    input  wire        rst_n,           // 板级异步复位 pad 直通（gige_por/pwr_seq 原样依赖）
    input  wire        pixel_clk,       // 视频像素时钟（bd_i clk_wiz_video）
    input  wire        pixel_rst_n,     // 像素域复位（胶合层 vid_rst 同步器 & video_locked）
    input  wire        serial_clk,      // TMDS 串行时钟（hdmi_display 内 rgb2dvi 用）
    input  wire        ui_clk,          // MIG UI 时钟 200M（G2D 写链域）
    input  wire        ui_rst_n,        // ui_clk 域复位
    // ---- S_AXI_ENGINE（256b，引擎访存主口 → bd_i 从口） ----
    output wire [31:0]  sxe_araddr,
    output wire [7:0]   sxe_arlen,
    output wire [2:0]   sxe_arsize,
    output wire [1:0]   sxe_arburst,
    output wire         sxe_arvalid,
    input  wire         sxe_arready,
    input  wire [255:0] sxe_rdata,
    input  wire [1:0]   sxe_rresp,
    input  wire         sxe_rlast,
    input  wire         sxe_rvalid,
    output wire [31:0]  sxe_awaddr,
    output wire [7:0]   sxe_awlen,
    output wire [2:0]   sxe_awsize,
    output wire [1:0]   sxe_awburst,
    output wire         sxe_awvalid,
    input  wire         sxe_awready,
    output wire [255:0] sxe_wdata,
    output wire [31:0]  sxe_wstrb,
    output wire         sxe_wlast,
    output wire         sxe_wvalid,
    input  wire         sxe_wready,
    input  wire [1:0]   sxe_bresp,
    input  wire         sxe_bvalid,
    // ---- M_AXI_CFG（32b AXI-Lite 从口，MB/SmartConnect 主，基址 0x44A00000） ----
    input  wire [31:0]  mxc_araddr,
    input  wire         mxc_arvalid,
    output wire         mxc_arready,
    output wire [31:0]  mxc_rdata,
    output wire [1:0]   mxc_rresp,
    output wire         mxc_rvalid,
    input  wire         mxc_rready,
    input  wire [31:0]  mxc_awaddr,
    input  wire         mxc_awvalid,
    output wire         mxc_awready,
    input  wire [31:0]  mxc_wdata,
    input  wire [3:0]   mxc_wstrb,
    input  wire         mxc_wvalid,
    output wire         mxc_wready,
    output wire [1:0]   mxc_bresp,
    output wire         mxc_bvalid,
    input  wire         mxc_bready,
    // ---- S_AXI_DISP（128b 显示读主口，只用读通道） ----
    output wire [31:0]  sxd_araddr,
    output wire [7:0]   sxd_arlen,
    output wire [2:0]   sxd_arsize,
    output wire [1:0]   sxd_arburst,
    output wire         sxd_arvalid,
    input  wire         sxd_arready,
    input  wire [127:0] sxd_rdata,
    input  wire [1:0]   sxd_rresp,
    input  wire         sxd_rlast,
    input  wire         sxd_rvalid,
    output wire         sxd_rready,
    // ---- S_AXI_G2D（128b 相机帧写主口，只用写通道，ui_clk 200M 域） ----
    output wire [1:0]   sxg_awid,
    output wire [31:0]  sxg_awaddr,
    output wire [7:0]   sxg_awlen,
    output wire [2:0]   sxg_awsize,
    output wire [1:0]   sxg_awburst,
    output wire         sxg_awvalid,
    input  wire         sxg_awready,
    output wire [127:0] sxg_wdata,
    output wire [15:0]  sxg_wstrb,   // master 出 32b（内部），出口取低 16b（同原顶层互连侧口径）
    output wire         sxg_wlast,
    output wire         sxg_wvalid,
    input  wire         sxg_wready,
    input  wire [1:0]   sxg_bid,
    input  wire [1:0]   sxg_bresp,
    input  wire         sxg_bvalid,
    output wire         sxg_bready,
    // ---- S_AXI_POOL（64b 数据主口，pool_feed） ----
    output wire [31:0]  sxp_araddr,
    output wire [7:0]   sxp_arlen,
    output wire [2:0]   sxp_arsize,
    output wire [1:0]   sxp_arburst,
    output wire         sxp_arvalid,
    input  wire         sxp_arready,
    input  wire [63:0]  sxp_rdata,
    input  wire [1:0]   sxp_rresp,
    input  wire         sxp_rlast,
    input  wire         sxp_rvalid,
    output wire         sxp_rready,
    output wire [31:0]  sxp_awaddr,
    output wire [7:0]   sxp_awlen,
    output wire [2:0]   sxp_awsize,
    output wire [1:0]   sxp_awburst,
    output wire         sxp_awvalid,
    input  wire         sxp_awready,
    output wire [63:0]  sxp_wdata,
    output wire [7:0]   sxp_wstrb,
    output wire         sxp_wlast,
    output wire         sxp_wvalid,
    input  wire         sxp_wready,
    input  wire [1:0]   sxp_bresp,
    input  wire         sxp_bvalid,
    output wire         sxp_bready,
    // ---- M_AXI_POOLCFG（AXI-Lite 从口，pool_feed 配置） ----
    input  wire [31:0]  mxp_araddr,
    input  wire         mxp_arvalid,
    output wire         mxp_arready,
    output wire [31:0]  mxp_rdata,
    output wire [1:0]   mxp_rresp,
    output wire         mxp_rvalid,
    input  wire         mxp_rready,
    input  wire [31:0]  mxp_awaddr,
    input  wire         mxp_awvalid,
    output wire         mxp_awready,
    input  wire [31:0]  mxp_wdata,
    input  wire [3:0]   mxp_wstrb,
    input  wire         mxp_wvalid,
    output wire         mxp_wready,
    output wire [1:0]   mxp_bresp,
    output wire         mxp_bvalid,
    input  wire         mxp_bready,
    // ---- S_AXI_SNAP（64b 数据主口，snap_pp） ----
    output wire [31:0]  sxs_araddr,
    output wire [7:0]   sxs_arlen,
    output wire [2:0]   sxs_arsize,
    output wire [1:0]   sxs_arburst,
    output wire         sxs_arvalid,
    input  wire         sxs_arready,
    input  wire [63:0]  sxs_rdata,
    input  wire [1:0]   sxs_rresp,
    input  wire         sxs_rlast,
    input  wire         sxs_rvalid,
    output wire         sxs_rready,
    output wire [31:0]  sxs_awaddr,
    output wire [7:0]   sxs_awlen,
    output wire [2:0]   sxs_awsize,
    output wire [1:0]   sxs_awburst,
    output wire         sxs_awvalid,
    input  wire         sxs_awready,
    output wire [63:0]  sxs_wdata,
    output wire [7:0]   sxs_wstrb,
    output wire         sxs_wlast,
    output wire         sxs_wvalid,
    input  wire         sxs_wready,
    input  wire [1:0]   sxs_bresp,
    input  wire         sxs_bvalid,
    output wire         sxs_bready,
    // ---- M_AXI_SNAPCFG（AXI-Lite 从口，snap_pp 配置） ----
    input  wire [31:0]  mxs_araddr,
    input  wire         mxs_arvalid,
    output wire         mxs_arready,
    output wire [31:0]  mxs_rdata,
    output wire [1:0]   mxs_rresp,
    output wire         mxs_rvalid,
    input  wire         mxs_rready,
    input  wire [31:0]  mxs_awaddr,
    input  wire         mxs_awvalid,
    output wire         mxs_awready,
    input  wire [31:0]  mxs_wdata,
    input  wire [3:0]   mxs_wstrb,
    input  wire         mxs_wvalid,
    output wire         mxs_wready,
    output wire [1:0]   mxs_bresp,
    output wire         mxs_bvalid,
    input  wire         mxs_bready,
    // ---- S_AXI_TOPK（64b 数据主口，topk_pp；写通道受 license 门控3） ----
    output wire [31:0]  sxt_araddr,
    output wire [7:0]   sxt_arlen,
    output wire [2:0]   sxt_arsize,
    output wire [1:0]   sxt_arburst,
    output wire         sxt_arvalid,
    input  wire         sxt_arready,
    input  wire [63:0]  sxt_rdata,
    input  wire [1:0]   sxt_rresp,
    input  wire         sxt_rlast,
    input  wire         sxt_rvalid,
    output wire         sxt_rready,
    output wire [31:0]  sxt_awaddr,
    output wire [7:0]   sxt_awlen,
    output wire [2:0]   sxt_awsize,
    output wire [1:0]   sxt_awburst,
    output wire         sxt_awvalid,
    input  wire         sxt_awready,
    output wire [63:0]  sxt_wdata,
    output wire [7:0]   sxt_wstrb,
    output wire         sxt_wlast,
    output wire         sxt_wvalid,
    input  wire         sxt_wready,
    input  wire [1:0]   sxt_bresp,
    input  wire         sxt_bvalid,
    output wire         sxt_bready,
    // ---- M_AXI_TOPKCFG（AXI-Lite 从口，topk_pp 配置） ----
    input  wire [31:0]  mxt_araddr,
    input  wire         mxt_arvalid,
    output wire         mxt_arready,
    output wire [31:0]  mxt_rdata,
    output wire [1:0]   mxt_rresp,
    output wire         mxt_rvalid,
    input  wire         mxt_rready,
    input  wire [31:0]  mxt_awaddr,
    input  wire         mxt_awvalid,
    output wire         mxt_awready,
    input  wire [31:0]  mxt_wdata,
    input  wire [3:0]   mxt_wstrb,
    input  wire         mxt_wvalid,
    output wire         mxt_wready,
    output wire [1:0]   mxt_bresp,
    output wire         mxt_bvalid,
    input  wire         mxt_bready,
    // ---- S_AXI_ROMDMA（32b 只读数据主口，engine_rom_dma RLE 流） ----
    output wire [31:0]  sxr_araddr,
    output wire [7:0]   sxr_arlen,
    output wire [2:0]   sxr_arsize,
    output wire [1:0]   sxr_arburst,
    output wire         sxr_arvalid,
    input  wire         sxr_arready,
    input  wire [31:0]  sxr_rdata,
    input  wire [1:0]   sxr_rresp,
    input  wire         sxr_rlast,
    input  wire         sxr_rvalid,
    output wire         sxr_rready,
    // ---- S_AXI_TFLD（32b 只写数据主口，tf_loader 单字写） ----
    output wire [31:0]  sxl_awaddr,
    output wire         sxl_awvalid,
    input  wire         sxl_awready,
    output wire [31:0]  sxl_wdata,
    output wire         sxl_wvalid,
    input  wire         sxl_wready,
    input  wire [1:0]   sxl_bresp,
    input  wire         sxl_bvalid,
    // ---- TF 状态（bd_i MB 复位门控用；三通道放行：加载完成/旁路/加载失败） ----
    output wire         tf_ok,
    // ---- RGMII（ETH1，RTL8211E-VL） ----
    input  wire        eth1_rxc,
    input  wire        eth1_rx_ctrl,
    input  wire [3:0]  eth1_rxd,
    output wire        eth1_txc,
    output wire        eth1_tx_ctrl,
    output wire [3:0]  eth1_txd,
    output wire        eth1_rstn,
    output wire        eth1_mdc,
    inout  wire        eth1_mdio,
    // ---- 相机电源开关（继电器，低有效 pin=0=供电开） ----
    output wire        cam_pwr,
    // ---- TF 卡槽（SPI 模式） ----
    output wire        sd_clk,
    output wire        sd_cs,
    output wire        sd_mosi,
    input  wire        sd_miso,
    // ---- HDMI 输出（TMDS 差分，现板直用） ----
    output wire [2:0]  TMDS_DATA_P,
    output wire [2:0]  TMDS_DATA_N,
    output wire        TMDS_CLK_P,
    output wire        TMDS_CLK_N,
    output wire        HDMI_OUT_EN,
    // ---- IP3 新增：并行视频 taps（pixel_clk 域，KC705 ADV7511 用；现板悬空） ----
    output wire [23:0] vid_rgb,
    output wire        vid_de,
    output wire        vid_hsync,
    output wire        vid_vsync
);

    // =========================================================================
    // 内部线网总声明（全部前置——原顶层 M5d 教训：声明在使用之后会触发
    // Verilog 隐式 1-bit wire，32b 总线/状态全瘫；本文件一律先声明后使用）
    // =========================================================================
    // ---- engine ↔ AXI 主封装 ----
    wire         eng_req, eng_we, eng_ack;
    wire [7:0]   eng_blen;              // Phase 1a: LDW burst 长度-1
    wire [31:0]  eng_addr;
    wire [255:0] eng_wdata, eng_rdata;
    wire [31:0]  eng_cyc_mac, eng_cyc_tot;  // Phase 1a: busy-cycle 统计
    // §17.1 挂死狩猎调试读出线网
    wire [5:0]   eng_dbg_state;
    wire [6:0]   eng_dbg_at_h, eng_dbg_at_n, eng_dbg_at_m, eng_dbg_at_d;
    wire [11:0]  eng_dbg_ld_i;
    wire [287:0] eng_dbg_attn;
    wire [2:0]   eng_dbg_mst;
    // ---- engine ↔ AXI-Lite 配置 ----
    wire         eng_start, eng_done, eng_err;
    wire [2:0]   cfg_mode;
    wire [1:0]   cfg_k, cfg_s, cfg_pad;
    wire [9:0]   cfg_H, cfg_W, cfg_Ho, cfg_Wo;
    wire [6:0]   cfg_cit, cfg_cot, cfg_split, cfg_tiles;
    wire [5:0]   cfg_shM0, cfg_shM1, cfg_shY, cfg_shA, cfg_shB;
    wire [31:0]  cfg_multY, cfg_multA, cfg_multB;
    wire         cfg_act, cfg_bits16;
    wire [31:0]  cfg_in0, cfg_in1, cfg_wb, cfg_out;
    wire         cfg_we;
    wire [11:0]  cfg_waddr;
    wire [31:0]  cfg_wdata;
    wire         done_sticky, err_sticky;
    // ---- M5c: 相机电源开关 ----
    wire         cam_pwr_mb, cam_pwr_pol;   // MB 寄存器（0x44A00044）请求与极性

    // ---- M5b: g2d 状态线（显示读跟随 capture_bank） ----
    wire [1:0]   g2d_capture_bank;
    wire         g2d_frame_done;
    wire         g2d_rd_disable;
    wire         g2d_frame_ready;

    // ---- P8-2: engine_rom_dma 本地信号 ----
    wire         rdma_we, rdma_busy, rdma_err;
    wire [11:0]  rdma_waddr;
    wire [31:0]  rdma_wdata;
    // ---- M_AXI_CFG demux 三路从机应答 ----
    wire         axl_awready, axl_wready, axl_bvalid, axl_arready, axl_rvalid;
    wire [31:0]  axl_rdata;
    wire [1:0]   axl_bresp, axl_rresp;
    wire         rdm_awready, rdm_wready, rdm_bvalid, rdm_arready, rdm_rvalid;
    wire [31:0]  rdm_rdata;
    wire [1:0]   rdm_bresp, rdm_rresp;
    // IP3: license 第三路应答 + 三个门控输出
    wire         lic_awready, lic_wready, lic_bvalid, lic_arready, lic_rvalid;
    wire [31:0]  lic_rdata;
    wire [1:0]   lic_bresp, lic_rresp;
    wire         lic_eng_allow, lic_rdm_allow, lic_topk_allow;
    reg  [1:0]   aw_sel_r;                       // 最近 AW 事务归属（W 晚到场景用）
    wire [1:0]   aw_sel;
    wire [1:0]   ar_sel;
    // P8-2: engine cfg 口 mux 输出
    wire         cfg_we_f;
    wire [11:0]  cfg_waddr_f;
    wire [31:0]  cfg_wdata_f;

    // ---- M5d-TFLOAD 信号 ----
    // tf_ok = ld_done | bypass | ld_err：加载完成/开发旁路/加载失败（含无卡
    //   init_timeout ~10s）三通道放行 MB——无卡或卡坏时设备仍可启动到可诊断
    //   状态，且 JTAG 可接管（烧板开发流程必需）。
    wire         tf_ld_done, tf_ld_err, tf_kick, tf_bypass;
    wire [3:0]   tf_err_code, tf_state, tf_retry;
    wire [19:0]  tf_prog_sec;

    // ---- 显示通路 ----
    // axi_master_read 控制/数据线
    wire        rd_start, rd_ready, rd_done;
    wire [31:0] rd_adrs, rd_len;
    wire        rd_fifo_we;
    wire [127:0] rd_fifo_data;
    wire [127:0] line_wr_data;
    wire         line_wr_en, line_fifo_full;
    wire [11:0]  line_fifo_count;   // P4-O1: FIFO 写侧水位（顶部补水判据）
    wire [8:0]   line_cnt;
    wire         next_line_req, next_frame_pixel;
    // P5: topup 门控窗口配置与 frame_reader 调试导出
    wire [7:0]   cfg_guard;
    wire [2:0]   fr_state;
    wire [5:0]   fr_kick_dly;
    wire [7:0]   fr_guard_cnt;
    // M5b：capture_bank 同步（声明前移，更新逻辑在 next_frame_sync 之后）
    reg [1:0] cbnk_d1, cbnk_d2;
    wire [127:0] fifo_rd_data;
    wire         fifo_empty, fifo_rd_en;
    // M4D：帧消隐 FIFO 冲刷
    reg [5:0] flush_cnt;
    reg       fifo_flush;
    // fifo_flush（clk_50 域）→ pixel_clk 域同步
    reg ffpx_d1, ffpx_d2;
    // CDC：next_line_req / next_frame（pixel_clk → clk_50）
    reg nlr_d1, nlr_d2, nlr_d3;
    reg next_line_req_sync;
    reg nfr_d1, nfr_d2, nfr_d3, nfr_d4;
    reg next_frame_sync;

    // ---- M5b: GigE 采集链路 ----
    // GigE 上电复位延时
    reg [23:0] gige_rst_cnt;
    reg        gige_por_n;
    // M5c: 相机电源自动循环
    reg [31:0] pwr_cnt;
    reg        pwr_seq_run;
    wire       cam_pwr_logic;
    wire       gige_rst_n;
    // UDP RX 顶层互连
    wire        rxd_pkt_done;
    wire        rxd_wr_en;
    wire [31:0] rxd_wr_data;
    wire [15:0] rxd_wr_byte_num;
    wire [15:0] rxd_dst_port;
    wire        gvcp_ready;
    wire [1:0]  eth1_linkspeed;
    // M5c: GigE 调试信号
    wire [4:0] dbg_gvcp_state;
    wire [2:0] dbg_gvcp_step;
    wire       rx_seen, dbg_tx_seen, dbg_cam_valid;
    wire [7:0] dbg_pkt_gvcp, dbg_pkt_gvsp;
    // GVSP 帧起始 toggle 同步（eth1_rxc → clk_50）
    wire        gvsp_frame_start;
    reg  gvsp_fs_tgl;
    reg [1:0] gvsp_fs_sync;
    // 看门狗
    wire       wd_stream_bad;
    wire [7:0] wd_bad_count, wd_cur_sec, cfg_wd_timeout;
    // M5c: GigE 调试总线（CFG 0x48 只读）
    wire [8:0] g2d_dbg_line_cnt;
    wire [3:0] g2d_dbg_state;
    wire       g2d_dbg_fifo_full;
    wire [31:0] dbg_bus;
    // GVSP 解析器
    wire [7:0]  gvsp_pixel_data;
    wire        gvsp_pixel_valid;
    wire        gvsp_frame_done;
    wire [31:0] gvsp_pixel_format;
    wire        gvsp_pixel_format_valid;
    wire        gvsp_frame_lost;          // P4-O4：帧级丢包粘滞
    wire [7:0]  g2d_lost_frames;          // P4-O4：作废帧计数
    // GVSP → DDR 适配器 ↔ AXI 写 master
    wire         g2d_wr_start;
    wire [31:0]  g2d_wr_addr;
    wire [31:0]  g2d_wr_len;
    wire [127:0] g2d_wr_fifo_data;
    wire         wr_done;
    wire         wr_idle;
    wire         wr_fifo_re;
    // axi_master_write 内部全宽 ID/WSTRB（出口截取，同原顶层接线语义）
    wire [3:0]   sxg_awid_int;
    wire [31:0]  sxg_wstrb_int;

    // ---- P3c: topk_pp license 门控3 + frame_done ----
    wire         topk_awvalid_int, topk_wvalid_int;
    wire         topk_done_pulse;

    // =========================================================================
    // M_AXI_CFG AXI-Lite demux（IP3：两路扩三路）
    //   AWADDR[9:8]：2'b00 = u_axil（0x44A00000 低段）
    //                2'b01 = u_romdma（0x44A00100）
    //                2'b10 = u_license（0x44A00200，dna_license 地址口接 [7:0]）
    // =========================================================================
    always @(posedge clk_50) if (mxc_awvalid && mxc_awready) aw_sel_r <= mxc_awaddr[9:8];
    assign aw_sel = mxc_awvalid ? mxc_awaddr[9:8] : aw_sel_r;   // AW 同拍用当拍地址
    assign ar_sel = mxc_araddr[9:8];
    // 请求分发 / 响应或并（三从互斥：AXI-Lite 单 outstanding，一方有事务其余必空闲）
    assign mxc_awready = (aw_sel == 2'b01) ? rdm_awready :
                         (aw_sel == 2'b10) ? lic_awready : axl_awready;
    assign mxc_wready  = (aw_sel == 2'b01) ? rdm_wready  :
                         (aw_sel == 2'b10) ? lic_wready  : axl_wready;
    assign mxc_bvalid  = axl_bvalid | rdm_bvalid | lic_bvalid;
    assign mxc_bresp   = axl_bvalid ? axl_bresp : (rdm_bvalid ? rdm_bresp : lic_bresp);
    assign mxc_arready = (ar_sel == 2'b01) ? rdm_arready :
                         (ar_sel == 2'b10) ? lic_arready : axl_arready;
    assign mxc_rvalid  = axl_rvalid | rdm_rvalid | lic_rvalid;
    // 读数据/读响应 mux：沿用原优先级链（axl 最优先），lic 作第三腿兜底
    assign mxc_rdata   = axl_rvalid ? axl_rdata : (rdm_rvalid ? rdm_rdata : lic_rdata);
    assign mxc_rresp   = axl_rvalid ? axl_rresp : (rdm_rvalid ? rdm_rresp : lic_rresp);
    // P8-2: engine cfg 口 mux（DMA busy 期间接管；fw 保证 busy 时不写 R_ROM_DATA）
    // IP3 门控2：romdma 写腿受 lic_rdm_allow 门控（waddr/wdata 不动）
    assign cfg_we_f    = rdma_busy ? (rdma_we & lic_rdm_allow) : cfg_we;
    assign cfg_waddr_f = rdma_busy ? rdma_waddr : cfg_waddr;
    assign cfg_wdata_f = rdma_busy ? rdma_wdata : cfg_wdata;

    // =========================================================================
    // engine AXI 主封装（与 stage-3 相同）
    // 2026-07-23：BASE_ADDR=0x8000_0000，与 MB 同 DDR 基址（消灭 s00_mmu 双空间翻译破坏）
    // =========================================================================
    engine_axi_master #(.BASE_ADDR(32'h8000_0000)) u_axim (
        .clk(clk_50), .rst_n(rst_50_n),
        .eng_req(eng_req), .eng_we(eng_we), .eng_blen(eng_blen), .eng_addr(eng_addr),
        .eng_wdata(eng_wdata), .eng_rdata(eng_rdata), .eng_ack(eng_ack),
        .M_AXI_ARADDR(sxe_araddr), .M_AXI_ARLEN(sxe_arlen), .M_AXI_ARSIZE(sxe_arsize),
        .M_AXI_ARBURST(sxe_arburst), .M_AXI_ARVALID(sxe_arvalid), .M_AXI_ARREADY(sxe_arready),
        .M_AXI_RDATA(sxe_rdata), .M_AXI_RRESP(sxe_rresp), .M_AXI_RLAST(sxe_rlast),
        .M_AXI_RVALID(sxe_rvalid), .M_AXI_RREADY(),
        .M_AXI_AWADDR(sxe_awaddr), .M_AXI_AWLEN(sxe_awlen), .M_AXI_AWSIZE(sxe_awsize),
        .M_AXI_AWBURST(sxe_awburst), .M_AXI_AWVALID(sxe_awvalid), .M_AXI_AWREADY(sxe_awready),
        .M_AXI_WDATA(sxe_wdata), .M_AXI_WSTRB(sxe_wstrb), .M_AXI_WLAST(sxe_wlast),
        .M_AXI_WVALID(sxe_wvalid), .M_AXI_WREADY(sxe_wready),
        .M_AXI_BRESP(sxe_bresp), .M_AXI_BVALID(sxe_bvalid), .M_AXI_BREADY(),
        .dbg_mst(eng_dbg_mst)
    );

    engine_axil_cfg u_axil (
        .clk(clk_50), .rst_n(rst_50_n),
        // P8-2 demux 低段（AWADDR[9:8]==2'b00）；响应经或并回 mxc_*
        .S_AXI_AWADDR(mxc_awaddr[7:0]), .S_AXI_AWVALID(mxc_awvalid && (mxc_awaddr[9:8]==2'b00)), .S_AXI_AWREADY(axl_awready),
        .S_AXI_WDATA(mxc_wdata), .S_AXI_WSTRB(mxc_wstrb), .S_AXI_WVALID(mxc_wvalid && (aw_sel==2'b00)),
        .S_AXI_WREADY(axl_wready),
        .S_AXI_BRESP(axl_bresp), .S_AXI_BVALID(axl_bvalid), .S_AXI_BREADY(mxc_bready),
        .S_AXI_ARADDR(mxc_araddr[7:0]), .S_AXI_ARVALID(mxc_arvalid && (mxc_araddr[9:8]==2'b00)), .S_AXI_ARREADY(axl_arready),
        .S_AXI_RDATA(axl_rdata), .S_AXI_RRESP(axl_rresp), .S_AXI_RVALID(axl_rvalid),
        .S_AXI_RREADY(mxc_rready),
        .eng_start(eng_start), .eng_done(eng_done), .eng_err(eng_err),
        .cfg_mode(cfg_mode), .cfg_k(cfg_k), .cfg_s(cfg_s), .cfg_pad(cfg_pad),
        .cfg_H(cfg_H), .cfg_W(cfg_W), .cfg_Ho(cfg_Ho), .cfg_Wo(cfg_Wo),
        .cfg_cit(cfg_cit), .cfg_cot(cfg_cot), .cfg_split(cfg_split),
        .cfg_shM0(cfg_shM0), .cfg_shM1(cfg_shM1), .cfg_shY(cfg_shY),
        .cfg_multY(cfg_multY), .cfg_act(cfg_act), .cfg_bits16(cfg_bits16),
        .cfg_tiles(cfg_tiles), .cfg_shA(cfg_shA), .cfg_shB(cfg_shB),
        .cfg_multA(cfg_multA), .cfg_multB(cfg_multB),
        .cfg_in0(cfg_in0), .cfg_in1(cfg_in1), .cfg_wb(cfg_wb), .cfg_out(cfg_out),
        .cfg_we(cfg_we), .cfg_waddr(cfg_waddr), .cfg_wdata(cfg_wdata),
        .done_sticky(done_sticky), .err_sticky(err_sticky),
        .cam_pwr_mb(cam_pwr_mb), .cam_pwr_pol(cam_pwr_pol),
        .dbg_bus(dbg_bus),
        .dbg_lost(g2d_lost_frames),   // P4-O4：GVSP 丢包作废帧计数（0x10 读出）
        .cyc_mac(eng_cyc_mac), .cyc_tot(eng_cyc_tot),
        .dbg_state(eng_dbg_state), .dbg_at_h(eng_dbg_at_h), .dbg_at_n(eng_dbg_at_n),
        .dbg_at_m(eng_dbg_at_m), .dbg_at_d(eng_dbg_at_d), .dbg_ld_i(eng_dbg_ld_i),
        .dbg_attn(eng_dbg_attn), .dbg_mst(eng_dbg_mst),
        .cfg_guard(cfg_guard),                              // P5: topup 门控窗口（0x80 RW）
        .dbg_linefifo({line_fifo_full, line_fifo_count}),   // P5: 0x84 水位（同域直读）
        .dbg_fr({fr_state, fr_kick_dly, fr_guard_cnt}),     // P5: 0x88 FSM/窗口状态
        .cfg_wd_timeout(cfg_wd_timeout),                    // ①-B: 0x8C 看门狗超时秒
        .wd_status({wd_cur_sec, wd_stream_bad, wd_bad_count}), // ①-B: 0x8C 看门狗状态
        .tf_kick(tf_kick), .tf_bypass(tf_bypass),           // M5d-TFLOAD: 0x94 kick/bypass
        .tf_status({tf_ld_done, tf_ld_err, tf_err_code, tf_state, tf_retry, tf_prog_sec[17:0]}) // M5d-TFLOAD: 0x90
    );

    // =========================================================================
    // M5d-TFLOAD：TF 卡上电自举加载（weights@0x80080000 / rom3@0x8A040000）
    // 数据主 → S_AXI_TFLD（32b 单字写，S09）；状态挂 axil_cfg 0x90/0x94（同域）。
    // =========================================================================
    tf_loader u_tfload (
        .clk(clk_50), .rst_n(rst_50_n),
        .sd_cs(sd_cs), .sd_clk(sd_clk), .sd_mosi(sd_mosi), .sd_miso(sd_miso),
        .M_AXI_AWADDR(sxl_awaddr), .M_AXI_AWLEN(), .M_AXI_AWSIZE(), .M_AXI_AWBURST(),
        .M_AXI_AWVALID(sxl_awvalid), .M_AXI_AWREADY(sxl_awready),
        .M_AXI_WDATA(sxl_wdata), .M_AXI_WSTRB(), .M_AXI_WLAST(),
        .M_AXI_WVALID(sxl_wvalid), .M_AXI_WREADY(sxl_wready),
        .M_AXI_BRESP(sxl_bresp), .M_AXI_BVALID(sxl_bvalid), .M_AXI_BREADY(),
        .kick(tf_kick), .bypass(tf_bypass),
        .ld_done(tf_ld_done), .ld_err(tf_ld_err), .err_code(tf_err_code),
        .state_o(tf_state), .retry_cnt(tf_retry), .prog_sec(tf_prog_sec)
    );

    // tf_ok 三通道放行（送 bd_i 做 MB 复位门控）
    assign tf_ok = tf_ld_done | tf_bypass | tf_ld_err;

    // =========================================================================
    // P8-2：ROM 差分装载 DMA（AXI-Lite @M_AXI_CFG 段 0x44A00100+，demux 2'b01；
    //        数据主 → S_AXI_ROMDMA 读 DDR RLE 流，PL 解 RLE 直写 engine cfg 口）
    // =========================================================================
    engine_rom_dma u_romdma (
        .clk(clk_50), .rst_n(rst_50_n),
        .S_AXI_AWADDR(mxc_awaddr[7:0]), .S_AXI_AWVALID(mxc_awvalid && (mxc_awaddr[9:8]==2'b01)), .S_AXI_AWREADY(rdm_awready),
        .S_AXI_WDATA(mxc_wdata), .S_AXI_WVALID(mxc_wvalid && (aw_sel==2'b01)), .S_AXI_WREADY(rdm_wready),
        .S_AXI_BRESP(rdm_bresp), .S_AXI_BVALID(rdm_bvalid), .S_AXI_BREADY(mxc_bready),
        .S_AXI_ARADDR(mxc_araddr[7:0]), .S_AXI_ARVALID(mxc_arvalid && (mxc_araddr[9:8]==2'b01)), .S_AXI_ARREADY(rdm_arready),
        .S_AXI_RDATA(rdm_rdata), .S_AXI_RRESP(rdm_rresp), .S_AXI_RVALID(rdm_rvalid),
        .S_AXI_RREADY(mxc_rready),
        .M_AXI_ARADDR(sxr_araddr), .M_AXI_ARLEN(sxr_arlen), .M_AXI_ARSIZE(sxr_arsize),
        .M_AXI_ARBURST(sxr_arburst), .M_AXI_ARVALID(sxr_arvalid), .M_AXI_ARREADY(sxr_arready),
        .M_AXI_RDATA(sxr_rdata), .M_AXI_RRESP(sxr_rresp), .M_AXI_RLAST(sxr_rlast),
        .M_AXI_RVALID(sxr_rvalid), .M_AXI_RREADY(sxr_rready),
        .dma_we(rdma_we), .dma_waddr(rdma_waddr), .dma_wdata(rdma_wdata),
        .dma_busy(rdma_busy), .dma_err(rdma_err)
    );

    // =========================================================================
    // IP3：dna_license —— DNA 绑定 license 门控（M_AXI_CFG demux 2'b10，
    //      0x44A00200；寄存器表见 dna_license.v 文件头）
    // =========================================================================
    dna_license u_license (
        .clk(clk_50), .rstn(rst_50_n),
        .s_axil_awaddr(mxc_awaddr[7:0]), .s_axil_awvalid(mxc_awvalid && (mxc_awaddr[9:8]==2'b10)), .s_axil_awready(lic_awready),
        .s_axil_wdata(mxc_wdata), .s_axil_wvalid(mxc_wvalid && (aw_sel==2'b10)), .s_axil_wready(lic_wready),
        .s_axil_bresp(lic_bresp), .s_axil_bvalid(lic_bvalid), .s_axil_bready(mxc_bready),
        .s_axil_araddr(mxc_araddr[7:0]), .s_axil_arvalid(mxc_arvalid && (mxc_araddr[9:8]==2'b10)), .s_axil_arready(lic_arready),
        .s_axil_rdata(lic_rdata), .s_axil_rresp(lic_rresp), .s_axil_rvalid(lic_rvalid),
        .s_axil_rready(mxc_rready),
        .frame_done(topk_done_pulse),
        .eng_rstn_allow(lic_eng_allow),
        .romdma_go_allow(lic_rdm_allow),
        .topk_we_allow(lic_topk_allow)
    );

    engine #(.WGROUP(4)) u_eng (          // Phase 1a: OT 合并 4 + LDW burst
        .clk(clk_50), .rst_n(rst_50_n & lic_eng_allow),   // IP3 门控1：引擎复位受 license 门控
        .start(eng_start), .done(eng_done), .err(eng_err),
        .cfg_mode(cfg_mode), .cfg_k(cfg_k), .cfg_s(cfg_s), .cfg_pad(cfg_pad),
        .cfg_H(cfg_H), .cfg_W(cfg_W), .cfg_Ho(cfg_Ho), .cfg_Wo(cfg_Wo),
        .cfg_cit(cfg_cit), .cfg_cot(cfg_cot), .cfg_split(cfg_split),
        .cfg_shM0(cfg_shM0), .cfg_shM1(cfg_shM1), .cfg_shY(cfg_shY),
        .cfg_multY(cfg_multY), .cfg_act(cfg_act), .cfg_bits16(cfg_bits16),
        .cfg_tiles(cfg_tiles), .cfg_shA(cfg_shA), .cfg_shB(cfg_shB),
        .cfg_multA(cfg_multA), .cfg_multB(cfg_multB),
        .cfg_in0(cfg_in0), .cfg_in1(cfg_in1), .cfg_wb(cfg_wb), .cfg_out(cfg_out),
        .cfg_we(cfg_we_f), .cfg_waddr(cfg_waddr_f), .cfg_wdata(cfg_wdata_f),   // P8-2：DMA busy 期间 mux 接管
        .mem_req(eng_req), .mem_we(eng_we), .mem_addr(eng_addr), .mem_blen(eng_blen),
        .mem_wdata(eng_wdata), .mem_rdata(eng_rdata), .mem_ack(eng_ack),
        .cyc_mac(eng_cyc_mac), .cyc_tot(eng_cyc_tot),
        .dbg_state(eng_dbg_state), .dbg_at_h(eng_dbg_at_h), .dbg_at_n(eng_dbg_at_n),
        .dbg_at_m(eng_dbg_at_m), .dbg_at_d(eng_dbg_at_d), .dbg_ld_i(eng_dbg_ld_i),
        .dbg_attn(eng_dbg_attn)
    );

    // =========================================================================
    // 显示通路（stage-2 复用）：frame_reader + axi_master_read + FIFO + hdmi_display
    // （pixel_rst_n 同步器留胶合层——pixel_clk/video_locked/rst_n 均来自 bd_i/pad）
    // =========================================================================
    axi_master_read u_axi_master_read (
        .ARESETN      (rst_50_n),
        .ACLK         (clk_50),
        .M_AXI_ARID   (),
        .M_AXI_ARADDR (sxd_araddr),
        .M_AXI_ARLEN  (sxd_arlen),
        .M_AXI_ARSIZE (sxd_arsize),
        .M_AXI_ARBURST(sxd_arburst),
        .M_AXI_ARLOCK (),
        .M_AXI_ARCACHE(),
        .M_AXI_ARPROT (),
        .M_AXI_ARQOS  (),
        .M_AXI_ARUSER (),
        .M_AXI_ARVALID(sxd_arvalid),
        .M_AXI_ARREADY(sxd_arready),
        .M_AXI_RID    (1'b0),
        .M_AXI_RDATA  (sxd_rdata),
        .M_AXI_RRESP  (sxd_rresp),
        .M_AXI_RLAST  (sxd_rlast),
        .M_AXI_RUSER  (1'b0),
        .M_AXI_RVALID (sxd_rvalid),
        .M_AXI_RREADY (sxd_rready),
        .RD_START     (rd_start),
        .RD_ADRS      (rd_adrs),
        .RD_LEN       (rd_len),
        .RD_READY     (rd_ready),
        .RD_FIFO_WE   (rd_fifo_we),
        .RD_FIFO_DATA (rd_fifo_data),
        .RD_DONE      (rd_done)
    );

    // M5b：capture_bank（ui_clk 域，准静态——仅帧边界翻转）1 级同步进 clk_50；
    // P4-O2：cbnk_d2 改为仅 next_frame_sync（场消隐首行）装载——显示换 bank 只发生
    // 在帧边界（与 line_cnt 归零 + fifo_flush + kick 同刻），结构性消除帧内中缝拼接。
    // 更新逻辑移至 next_frame_sync 同步块之后（声明顺序依赖）。代价：换 bank 延迟
    // ≤1 显示帧（16.7ms），可忽略。
    frame_reader u_frame_reader (
        .ui_clk         (clk_50),
        .ui_rst_n       (rst_50_n),
        .next_line_req  (next_line_req_sync),
        .rd_ready       (rd_ready),
        .rd_start       (rd_start),
        .rd_addr        (rd_adrs),
        .rd_len         (rd_len),
        .rd_done        (rd_done),
        .rd_fifo_we     (rd_fifo_we),
        .rd_fifo_data   (rd_fifo_data),
        .line_wr_data   (line_wr_data),
        .line_wr_en     (line_wr_en),
        .line_fifo_full (line_fifo_full),
        .line_fifo_count(line_fifo_count),  // P4-O1：顶部补水水位
        .topup_guard    (cfg_guard),        // P5：复位恢复窗口门控
        .dbg_state      (fr_state),         // P5
        .dbg_kick_dly   (fr_kick_dly),      // P5
        .dbg_guard_cnt  (fr_guard_cnt),     // P5
        .display_bank   (cbnk_d2),        // M5b：跟随相机 capture_bank（P4-O2 vsync 门控）
        .line_cnt       (line_cnt),
        .rd_disable     (1'b0),           // 三 bank 结构无读写撞车
        .frame_ready    (1'b1),
        .next_frame     (next_frame_sync)
    );

    fifo_generator_0 u_fifo_line_buffer (
        .rst     (~rst_50_n | fifo_flush),
        .wr_clk  (clk_50),
        .din     (line_wr_data),
        .wr_en   (line_wr_en),
        .full    (line_fifo_full),
        .wr_data_count (line_fifo_count),   // P4-O1：写侧水位
        .rd_clk  (pixel_clk),
        .dout    (fifo_rd_data),
        .rd_en   (fifo_rd_en),
        .empty   (fifo_empty)
    );

    // fifo_flush（clk_50 域，24 拍）同步到 pixel_clk 域供 unpacker 冲刷
    always @(posedge pixel_clk or negedge pixel_rst_n) begin
        if (!pixel_rst_n) begin ffpx_d1 <= 1'b0; ffpx_d2 <= 1'b0; end
        else begin ffpx_d1 <= fifo_flush; ffpx_d2 <= ffpx_d1; end
    end

    hdmi_display u_hdmi_display (
        .pixel_clk      (pixel_clk),
        .pixel_rst_n    (pixel_rst_n),
        .frame_flush    (ffpx_d2),
        .serial_clk     (serial_clk),
        .TMDS_DATA_P    (TMDS_DATA_P),
        .TMDS_DATA_N    (TMDS_DATA_N),
        .TMDS_CLK_P     (TMDS_CLK_P),
        .TMDS_CLK_N     (TMDS_CLK_N),
        .HDMI_OUT_EN    (HDMI_OUT_EN),
        .next_line_req  (next_line_req),
        .next_frame     (next_frame_pixel),
        .fifo_rd_en     (fifo_rd_en),
        .fifo_rd_data   (fifo_rd_data),
        .fifo_empty     (fifo_empty),
        .dbg_active     (),
        .dbg_hsync      (),
        .dbg_vsync      (),
        // IP3：并行视频 taps 直出 IP 端口（KC705 ADV7511 用；现板顶层悬空）
        .vid_rgb        (vid_rgb),
        .vid_de         (vid_de),
        .vid_hsync      (vid_hsync),
        .vid_vsync      (vid_vsync)
    );

    // ---- CDC：next_line_req / next_frame（pixel_clk → clk_50，stage-2 同款多级同步+边沿） ----
    always @(posedge clk_50 or negedge rst_50_n) begin
        if (!rst_50_n) begin
            nlr_d1 <= 1'b0; nlr_d2 <= 1'b0; nlr_d3 <= 1'b0;
            next_line_req_sync <= 1'b0;
        end else begin
            nlr_d1 <= next_line_req;
            nlr_d2 <= nlr_d1;
            nlr_d3 <= nlr_d2;
            next_line_req_sync <= nlr_d2 && !nlr_d3;
        end
    end

    always @(posedge clk_50 or negedge rst_50_n) begin
        if (!rst_50_n) begin
            nfr_d1 <= 1'b0; nfr_d2 <= 1'b0; nfr_d3 <= 1'b0; nfr_d4 <= 1'b0;
            next_frame_sync <= 1'b0;
        end else begin
            nfr_d1 <= next_frame_pixel;
            nfr_d2 <= nfr_d1;
            nfr_d3 <= nfr_d2;
            nfr_d4 <= nfr_d3;
            next_frame_sync <= nfr_d3 && !nfr_d4;
        end
    end

    // ---- P4-O2：display_bank 仅在场消隐首行（next_frame_sync）更新 ----
    // cbnk_d1 每拍跟随 g2d_capture_bank（ui_clk 域准静态，原 1 级同步语义不变）；
    // cbnk_d2 装载使能型，帧边界才换 bank → 帧内不再出现两相机帧拼接中缝。
    always @(posedge clk_50 or negedge rst_50_n) begin
        if (!rst_50_n) begin cbnk_d1 <= 2'b0; cbnk_d2 <= 2'b0; end
        else begin
            cbnk_d1 <= g2d_capture_bank;
            if (next_frame_sync) cbnk_d2 <= cbnk_d1;
        end
    end

    // ---- 2026-07-23 M4D：帧消隐 FIFO 冲刷（水平环绕根因修复配套） ----
    // next_frame_sync（垂直消隐首行）触发 24 拍 fifo_flush，与 frame_reader 的
    // line_cnt 归零+line0 预取配套，消除 FIFO 内任何稳态 backlog。
    // fifo_generator 要求 rst ≥ 3 个最慢时钟（pixel_clk 25M → 6 拍 clk_50）。
    // M4D：32→24——frame_kick 的 AXI 首数据 rd_start 后 29 拍到达，32 拍窗口
    // 恰与其末拍交叠吞首拍（kick 注入 79/80，欠 1 拍起步）。
    always @(posedge clk_50 or negedge rst_50_n) begin
        if (!rst_50_n) begin
            flush_cnt  <= 6'd0;
            fifo_flush <= 1'b0;
        end else if (next_frame_sync) begin
            flush_cnt  <= 6'd24;
            fifo_flush <= 1'b1;
        end else if (flush_cnt != 6'd0) begin
            flush_cnt  <= flush_cnt - 1'b1;
            if (flush_cnt == 6'd1)
                fifo_flush <= 1'b0;
        end
    end

    // ---- 2026-07-23 M4D 发布版：ILA 取证已完成（488px 根因三层链修复），
    //      ila_display 移除以回收时序余量；dbg_active 恢复空接。 ----

    // =========================================================================
    // M5b: GigE 采集链路（阶段 2 移植）
    //   ETH1 → udp_rx_top(RGMII/ARP/GVCP 10 步初始化) → gvsp_parser
    //        → gvsp_to_ddr_adapter(Debayer RGB565 + 三 bank 行写)
    //        → axi_master_write → S_AXI_G2D(128b, ui_clk 200M 域) → MIG → DDR
    //   bank 基址 0x8C00_0000/0x8C10_0000/0x8C20_0000（见 M5_DESIGN.md）
    //   显示/MB 消费侧本步不动：capture_bank 等状态先引出备查。
    // =========================================================================

    // ---- GigE 上电复位延时（阶段 2 同款：7.5M 拍 =100ms @75M（§33），PHY 复位需足够脉宽） ----
    always @(posedge clk_50 or negedge rst_n) begin
        if (!rst_n) begin
            gige_rst_cnt <= 24'd0;
            gige_por_n   <= 1'b0;
        end else if (gige_rst_cnt < 24'd7_500_000) begin
            gige_rst_cnt <= gige_rst_cnt + 1'b1;
            gige_por_n   <= 1'b0;
        end else begin
            gige_por_n   <= 1'b1;
        end
    end

    // ---- M5c: 相机电源自动循环（配置完成后先断电 10s → 上电 → 等 boot 25s） ----
    //   铁律"断电 10 秒"；相机 boot 到应答 Discovery 实测 10~20s，取 25s 余量（累计 35s 进入 RUN）。
    //   RUN 后 cam_pwr 交还 MB 寄存器（0x44A00044，xsct mwr 随时远程重启）。
    //   配置完成第一拍即驱动确定态（关），把 B14 悬空窗口压到配置期间本身。
    //   P7：clk_50 域 50→60MHz（R8 保底档），墙钟不变——tick 常量 ×1.2（600M/2.1G，32bit 无符号不溢出）。
    localparam [31:0] PWR_OFF_TICKS = 32'd600_000_000;    // 10s @60MHz
    localparam [31:0] PWR_RUN_TICKS = 32'd2_100_000_000;  // 35s @60MHz（10s关+25s boot）
    always @(posedge clk_50 or negedge rst_n) begin
        if (!rst_n) begin
            pwr_cnt     <= 32'd0;
            pwr_seq_run <= 1'b0;
        end else if (!pwr_seq_run) begin
            if (pwr_cnt >= PWR_RUN_TICKS - 1) pwr_seq_run <= 1'b1;
            else                              pwr_cnt     <= pwr_cnt + 1'b1;
        end
    end
    // 逻辑电平（1=开）：自动段 10s 后拉开；RUN 段跟 MB 请求；pol_inv 极性翻转
    assign cam_pwr_logic = pwr_seq_run ? cam_pwr_mb : (pwr_cnt >= PWR_OFF_TICKS);
    assign cam_pwr = cam_pwr_logic ^ cam_pwr_pol;

    assign gige_rst_n = gige_por_n & rst_50_n & pwr_seq_run;

    // ---- UDP RX 顶层（内含 clk_wiz 50→200(IDELAY ref)/50(MDIO)、mdio、
    //      gmii_to_rgmii、arp_top、udp_rxd、udp_txd_gvcp、crc32、gvcp_controller） ----
    udp_rx_top u_udp_rx_top (
        .clk            (clk_50),
        .rst_n          (gige_rst_n),
        .phy_rxc        (eth1_rxc),
        .phy_rx_ctrl    (eth1_rx_ctrl),
        .phy_rxd        (eth1_rxd),
        .phy_txc        (eth1_txc),
        .phy_tx_ctrl    (eth1_tx_ctrl),
        .phy_txd        (eth1_txd),
        .phy_rstn       (eth1_rstn),
        .linkspeed      (eth1_linkspeed),
        .mdc            (eth1_mdc),
        .mdio           (eth1_mdio),
        .rxd_pkt_done   (rxd_pkt_done),
        .rxd_wr_en      (rxd_wr_en),
        .rxd_wr_data    (rxd_wr_data),
        .rxd_wr_byte_num(rxd_wr_byte_num),
        .rxd_dst_port   (rxd_dst_port),
        .gvcp_ready     (gvcp_ready),
        .dbg_gvcp_state (dbg_gvcp_state),
        .dbg_gvcp_step  (dbg_gvcp_step),
        .rx_seen        (rx_seen),
        .dbg_last_dport (),
        .dbg_pkt_total  (),
        .dbg_pkt_gvcp   (dbg_pkt_gvcp),
        .dbg_pkt_gvsp   (dbg_pkt_gvsp),
        .dbg_tx_seen    (dbg_tx_seen),
        .dbg_cam_valid  (dbg_cam_valid),
        .dbg_last_sip   (),
        .dbg_last_sport (),
        .dbg_last_dip   (),
        .wd_kick        (wd_stream_bad),
        .frame_start    (gvsp_frame_start)   // §33 ②：同 eth1_rxc 域，免 CDC
    );

    // =========================================================================
    // 产品化①-B：GVSP 流静默看门狗（clk_50 恒在域——gmii_rxc 相机断电即冻结，勿用）
    //   frame_start（eth1_rxc 域）toggle 化 → clk_50 双拍同步 → 看门狗事件；
    //   超时（CFG 0x8C，默认 3s，0=禁）无帧 → wd_stream_bad → gvcp wd_kick 全量重初始化；
    //   en=pwr_seq_run（上电序列+相机 boot 期屏蔽）。状态经 axil_cfg 0x8C 读回。
    // =========================================================================
    always @(posedge eth1_rxc or negedge gige_rst_n) begin
        if (!gige_rst_n)          gvsp_fs_tgl <= 1'b0;
        else if (gvsp_frame_start) gvsp_fs_tgl <= ~gvsp_fs_tgl;
    end
    always @(posedge clk_50 or negedge rst_50_n) begin
        if (!rst_50_n) gvsp_fs_sync <= 2'b00;
        else           gvsp_fs_sync <= {gvsp_fs_sync[0], gvsp_fs_tgl};
    end
    gvsp_watchdog #(.CLK_FREQ_HZ(32'd75_000_000)) u_gvsp_wd (
        .clk           (clk_50),
        .rst_n         (rst_50_n),
        .en            (pwr_seq_run),
        .fs_tgl        (gvsp_fs_sync[1]),
        .cfg_timeout_s (cfg_wd_timeout),
        .stream_bad    (wd_stream_bad),
        .bad_count     (wd_bad_count),
        .cur_sec       (wd_cur_sec)
    );

    // ---- M5c: GigE 调试总线（CFG 0x48 只读；跨域 quasi-static 调试读，不做同步） ----
    // [1:0]linkspeed(PHY link=相机供电铁证) [2]rx_seen [3]cam_valid [4]gvcp_ready
    // [9:5]gvcp_state [12:10]wr_step
    // [16:13]g2d状态机 [25:17]g2d行计数 [26]g2d_fifo_full [27]g2d帧完成 [28]AXI写idle
    // [29]tx_seen [30]pwr_seq_run [31]cam_pwr 引脚驱动值
    assign dbg_bus = {cam_pwr, pwr_seq_run, dbg_tx_seen,
                      wr_idle, g2d_frame_done, g2d_dbg_fifo_full,
                      g2d_dbg_line_cnt, g2d_dbg_state,
                      dbg_gvcp_step, dbg_gvcp_state,
                      gvcp_ready, dbg_cam_valid, rx_seen, eth1_linkspeed};

    // ---- GVSP 解析器（125MHz eth1_rxc 域，与阶段 2 一致） ----
    gvsp_parser u_gvsp_parser (
        .clk                (eth1_rxc),
        .rst_n              (gige_rst_n),
        .rxd_pkt_done       (rxd_pkt_done),
        .rxd_wr_en          (rxd_wr_en),
        .rxd_wr_data        (rxd_wr_data),
        .rxd_wr_byte_num    (rxd_wr_byte_num),
        .rxd_dst_port       (rxd_dst_port),
        .pixel_data         (gvsp_pixel_data),
        .pixel_valid        (gvsp_pixel_valid),
        .frame_start        (gvsp_frame_start),
        .frame_done         (gvsp_frame_done),
        .leader_pixel_format(gvsp_pixel_format),
        .pixel_format_valid (gvsp_pixel_format_valid),
        .format_mismatch    (),
        .leader_size_x      (),
        .leader_size_y      (),
        .block_id           (),
        .payload_pkt_cnt    (),
        .pkt_lost           (),
        .frame_lost         (gvsp_frame_lost),
        .dbg_state          ()
    );

    // ---- GVSP → DDR 适配器（Debayer RGB565 + 三 bank AXI 写控制） ----
    gvsp_to_ddr_adapter u_gvsp_to_ddr_adapter (
        .pixel_clk         (eth1_rxc),
        .pixel_rst_n       (gige_rst_n),
        .pixel_data        (gvsp_pixel_data),
        .pixel_valid       (gvsp_pixel_valid),
        .frame_start       (gvsp_frame_start),
        .frame_done        (gvsp_frame_done),
        .pixel_format      (gvsp_pixel_format),
        .pixel_format_valid(gvsp_pixel_format_valid),
        .ui_clk            (ui_clk),
        .ui_rst_n          (ui_rst_n),
        .wr_idle           (wr_idle),
        .wr_start          (g2d_wr_start),
        .wr_addr           (g2d_wr_addr),
        .wr_len            (g2d_wr_len),
        .wr_fifo_re        (wr_fifo_re),
        .wr_fifo_data      (g2d_wr_fifo_data),
        .capture_bank      (g2d_capture_bank),
        .frame_done_out    (g2d_frame_done),
        .rd_disable        (g2d_rd_disable),
        .frame_ready       (g2d_frame_ready),
        .frame_lost        (gvsp_frame_lost),   // P4-O4
        .lost_frames       (g2d_lost_frames),   // P4-O4
        .dbg_pixel_cnt     (),
        .dbg_line_cnt      (g2d_dbg_line_cnt),
        .dbg_fifo_full     (g2d_dbg_fifo_full),
        .dbg_state         (g2d_dbg_state),
        .dbg_wr_data       ()
    );

    // ---- AXI 写 master（阶段 2 原样；WR_FIFO_DATA 直连 adapter——
    //      阶段 2 血泪：wr_fifo_data_mux 悬空被综合钳 0 → 全黑屏，接线后须
    //      grep 验证"有驱动+有消费"，此处 g2d_wr_fifo_data 直连无中转） ----
    axi_master_write u_axi_master_write_g2d (
        .ARESETN      (ui_rst_n),
        .ACLK         (ui_clk),
        .M_AXI_AWID   (sxg_awid_int),
        .M_AXI_AWADDR (sxg_awaddr),
        .M_AXI_AWLEN  (sxg_awlen),
        .M_AXI_AWSIZE (sxg_awsize),
        .M_AXI_AWBURST(sxg_awburst),
        .M_AXI_AWLOCK (),
        .M_AXI_AWCACHE(),
        .M_AXI_AWPROT (),
        .M_AXI_AWQOS  (),
        .M_AXI_AWUSER (),
        .M_AXI_AWVALID(sxg_awvalid),
        .M_AXI_AWREADY(sxg_awready),
        .M_AXI_WDATA  (sxg_wdata),
        .M_AXI_WSTRB  (sxg_wstrb_int),
        .M_AXI_WLAST  (sxg_wlast),
        .M_AXI_WUSER  (),
        .M_AXI_WVALID (sxg_wvalid),
        .M_AXI_WREADY (sxg_wready),
        .M_AXI_BID    (sxg_bid[0:0]),
        .M_AXI_BRESP  (sxg_bresp),
        .M_AXI_BUSER  (1'b0),
        .M_AXI_BVALID (sxg_bvalid),
        .M_AXI_BREADY (sxg_bready),
        .WR_START     (g2d_wr_start),
        .WR_ADRS      (g2d_wr_addr),
        .WR_LEN       (g2d_wr_len),
        .WR_READY     (),   // 模块内部未驱动（悬空 Z）——阶段 2 与 WR_IDLE 并接同线
                           // 在 Vivado 2024.1 触发 DRC MDRV-1 多驱动硬错误，空接消除
        .WR_FIFO_RE   (wr_fifo_re),
        .WR_FIFO_EMPTY(1'b0),
        .WR_FIFO_AEMPTY(1'b0),
        .WR_FIFO_DATA (g2d_wr_fifo_data),
        .WR_DONE      (wr_done),
        .WR_IDLE      (wr_idle)
    );

    // G2D 出口截取：bd_i 侧只取 awid[1:0] / wstrb[15:0]（原顶层接线语义逐位保持）
    assign sxg_awid  = sxg_awid_int[1:0];
    assign sxg_wstrb = sxg_wstrb_int[15:0];

    // =========================================================================
    // P3a: pool_feed —— 相机帧→96×96 池化→引擎输入区 直灌（50M 域）
    //   数据主 → S_AXI_POOL(64b)；配置从 ← M_AXI_POOLCFG(lite 子集)
    // =========================================================================
    pool_feed u_pool_feed (
        .clk(clk_50), .rst_n(rst_50_n),
        // AXI4-Lite 从（配置）
        .S_AXI_AWADDR(mxp_awaddr[7:0]), .S_AXI_AWVALID(mxp_awvalid), .S_AXI_AWREADY(mxp_awready),
        .S_AXI_WDATA(mxp_wdata), .S_AXI_WSTRB(mxp_wstrb), .S_AXI_WVALID(mxp_wvalid),
        .S_AXI_WREADY(mxp_wready),
        .S_AXI_BRESP(mxp_bresp), .S_AXI_BVALID(mxp_bvalid), .S_AXI_BREADY(mxp_bready),
        .S_AXI_ARADDR(mxp_araddr[7:0]), .S_AXI_ARVALID(mxp_arvalid), .S_AXI_ARREADY(mxp_arready),
        .S_AXI_RDATA(mxp_rdata), .S_AXI_RRESP(mxp_rresp), .S_AXI_RVALID(mxp_rvalid),
        .S_AXI_RREADY(mxp_rready),
        // AXI4 主（64b 数据）
        .M_AXI_ARADDR(sxp_araddr), .M_AXI_ARLEN(sxp_arlen), .M_AXI_ARSIZE(sxp_arsize),
        .M_AXI_ARBURST(sxp_arburst), .M_AXI_ARVALID(sxp_arvalid), .M_AXI_ARREADY(sxp_arready),
        .M_AXI_RDATA(sxp_rdata), .M_AXI_RRESP(sxp_rresp), .M_AXI_RLAST(sxp_rlast),
        .M_AXI_RVALID(sxp_rvalid), .M_AXI_RREADY(sxp_rready),
        .M_AXI_AWADDR(sxp_awaddr), .M_AXI_AWLEN(sxp_awlen), .M_AXI_AWSIZE(sxp_awsize),
        .M_AXI_AWBURST(sxp_awburst), .M_AXI_AWVALID(sxp_awvalid), .M_AXI_AWREADY(sxp_awready),
        .M_AXI_WDATA(sxp_wdata), .M_AXI_WSTRB(sxp_wstrb), .M_AXI_WLAST(sxp_wlast),
        .M_AXI_WVALID(sxp_wvalid), .M_AXI_WREADY(sxp_wready),
        .M_AXI_BRESP(sxp_bresp), .M_AXI_BVALID(sxp_bvalid), .M_AXI_BREADY(sxp_bready)
    );

    // =========================================================================
    // P3b: snap_pp —— CLS→sigmoid→g_zall 快照协处理（50M 域，单测 GZ+AMAX 全 bit-exact）
    //   数据主 → S_AXI_SNAP(64b)；配置从 ← M_AXI_SNAPCFG(lite 子集)
    // =========================================================================
    snap_pp u_snap_pp (
        .clk(clk_50), .rst_n(rst_50_n),
        // AXI4-Lite 从（配置）
        .S_AXI_AWADDR(mxs_awaddr[7:0]), .S_AXI_AWVALID(mxs_awvalid), .S_AXI_AWREADY(mxs_awready),
        .S_AXI_WDATA(mxs_wdata), .S_AXI_WSTRB(mxs_wstrb), .S_AXI_WVALID(mxs_wvalid),
        .S_AXI_WREADY(mxs_wready),
        .S_AXI_BRESP(mxs_bresp), .S_AXI_BVALID(mxs_bvalid), .S_AXI_BREADY(mxs_bready),
        .S_AXI_ARADDR(mxs_araddr[7:0]), .S_AXI_ARVALID(mxs_arvalid), .S_AXI_ARREADY(mxs_arready),
        .S_AXI_RDATA(mxs_rdata), .S_AXI_RRESP(mxs_rresp), .S_AXI_RVALID(mxs_rvalid),
        .S_AXI_RREADY(mxs_rready),
        // AXI4 主（64b 数据）
        .M_AXI_ARADDR(sxs_araddr), .M_AXI_ARLEN(sxs_arlen), .M_AXI_ARSIZE(sxs_arsize),
        .M_AXI_ARBURST(sxs_arburst), .M_AXI_ARVALID(sxs_arvalid), .M_AXI_ARREADY(sxs_arready),
        .M_AXI_RDATA(sxs_rdata), .M_AXI_RRESP(sxs_rresp), .M_AXI_RLAST(sxs_rlast),
        .M_AXI_RVALID(sxs_rvalid), .M_AXI_RREADY(sxs_rready),
        .M_AXI_AWADDR(sxs_awaddr), .M_AXI_AWLEN(sxs_awlen), .M_AXI_AWSIZE(sxs_awsize),
        .M_AXI_AWBURST(sxs_awburst), .M_AXI_AWVALID(sxs_awvalid), .M_AXI_AWREADY(sxs_awready),
        .M_AXI_WDATA(sxs_wdata), .M_AXI_WSTRB(sxs_wstrb), .M_AXI_WLAST(sxs_wlast),
        .M_AXI_WVALID(sxs_wvalid), .M_AXI_WREADY(sxs_wready),
        .M_AXI_BRESP(sxs_bresp), .M_AXI_BVALID(sxs_bvalid), .M_AXI_BREADY(sxs_bready)
    );

    // =========================================================================
    // P3c topk_pp：top-K 堆选择协处理器（clk_50/rst_50_n 同 snap_pp 域）
    // IP3 门控3：M_AXI 写通道 awvalid/wvalid 出口侧 AND lic_topk_allow；
    //             ready 回路不变（sxt_awready/sxt_wready 直回）。
    // IP3 frame_done：done_pulse（busy 下降沿单拍）→ u_license.frame_done。
    // =========================================================================
    assign sxt_awvalid = topk_awvalid_int & lic_topk_allow;
    assign sxt_wvalid  = topk_wvalid_int & lic_topk_allow;

    topk_pp u_topk_pp (
        .clk(clk_50), .rst_n(rst_50_n),
        // AXI4-Lite 从（配置）
        .S_AXI_AWADDR(mxt_awaddr[7:0]), .S_AXI_AWVALID(mxt_awvalid), .S_AXI_AWREADY(mxt_awready),
        .S_AXI_WDATA(mxt_wdata), .S_AXI_WSTRB(mxt_wstrb), .S_AXI_WVALID(mxt_wvalid),
        .S_AXI_WREADY(mxt_wready),
        .S_AXI_BRESP(mxt_bresp), .S_AXI_BVALID(mxt_bvalid), .S_AXI_BREADY(mxt_bready),
        .S_AXI_ARADDR(mxt_araddr[7:0]), .S_AXI_ARVALID(mxt_arvalid), .S_AXI_ARREADY(mxt_arready),
        .S_AXI_RDATA(mxt_rdata), .S_AXI_RRESP(mxt_rresp), .S_AXI_RVALID(mxt_rvalid),
        .S_AXI_RREADY(mxt_rready),
        // AXI4 主（64b 数据）
        .M_AXI_ARADDR(sxt_araddr), .M_AXI_ARLEN(sxt_arlen), .M_AXI_ARSIZE(sxt_arsize),
        .M_AXI_ARBURST(sxt_arburst), .M_AXI_ARVALID(sxt_arvalid), .M_AXI_ARREADY(sxt_arready),
        .M_AXI_RDATA(sxt_rdata), .M_AXI_RRESP(sxt_rresp), .M_AXI_RLAST(sxt_rlast),
        .M_AXI_RVALID(sxt_rvalid), .M_AXI_RREADY(sxt_rready),
        .M_AXI_AWADDR(sxt_awaddr), .M_AXI_AWLEN(sxt_awlen), .M_AXI_AWSIZE(sxt_awsize),
        .M_AXI_AWBURST(sxt_awburst),
        .M_AXI_AWVALID(topk_awvalid_int), .M_AXI_AWREADY(sxt_awready),   // 门控3（出口侧 AND）
        .M_AXI_WDATA(sxt_wdata), .M_AXI_WSTRB(sxt_wstrb), .M_AXI_WLAST(sxt_wlast),
        .M_AXI_WVALID(topk_wvalid_int), .M_AXI_WREADY(sxt_wready),       // 门控3（出口侧 AND）
        .M_AXI_BRESP(sxt_bresp), .M_AXI_BVALID(sxt_bvalid), .M_AXI_BREADY(sxt_bready),
        .done_pulse(topk_done_pulse)                                     // IP3：帧完成脉冲 → license
    );

endmodule
