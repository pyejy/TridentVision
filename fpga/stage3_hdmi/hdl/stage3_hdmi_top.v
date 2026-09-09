// ============================================================================
// stage3_hdmi_top.v — TridentVision stage3_hdmi 顶层（M4D 线 2）
// = stage-3 计算栈（MB + engine + MIG）+ stage-2 显示链路复用
//   DDR 帧缓冲(0x8400_0000，与 MB 同基址) → axi_master_read → FIFO → hdmi_display → TMDS
// 显示读走 SmartConnect S02(S_AXI_DISP, 128b, clk_50 50M 域——S02 pin 时钟域只读、
// clk_map 实际绑 aclk(50M)，故显示读整个 AXI 侧放 50M 与 SmartConnect 同步）；
// 叠加方案 (a)：检测框由 MB 固件直接写 FB 像素（RTL 零叠加逻辑）。
// ============================================================================
module stage3_hdmi_top (
    input  wire        sys_clk,          // 50MHz, G22
    input  wire        rst_n,            // 低有效, D26
    // DDR3
    inout  [31:0]      DDR3_dq,
    inout  [3:0]       DDR3_dqs_n,
    inout  [3:0]       DDR3_dqs_p,
    output [14:0]      DDR3_addr,
    output [2:0]       DDR3_ba,
    output             DDR3_ras_n,
    output             DDR3_cas_n,
    output             DDR3_we_n,
    output             DDR3_reset_n,
    output [0:0]       DDR3_ck_p,
    output [0:0]       DDR3_ck_n,
    output [0:0]       DDR3_cke,
    output [0:0]       DDR3_cs_n,
    output [3:0]       DDR3_dm,
    output [0:0]       DDR3_odt,
    // 状态
    output wire        locked,           // A23
    output wire        calib_done,       // A24
    // UART
    input  wire        uart_rxd,         // B20
    output wire        uart_txd,         // C22
    // HDMI1 输出（TMDS 差分）
    output wire [2:0]  TMDS_DATA_P1,
    output wire [2:0]  TMDS_DATA_N1,
    output wire        TMDS_CLK_P1,
    output wire        TMDS_CLK_N1,
    output wire        HDMI_OUT_EN1,
    // ---- M5b: GigE ETH1 接口 (RTL8211E-VL, BANK34 LVCMOS18, 阶段 2 验证引脚) ----
    input  wire        eth1_rxc,         // 125MHz RX clock, AB2
    input  wire        eth1_rx_ctrl,     // AF4
    input  wire [3:0]  eth1_rxd,         // AF3, AC3, AE2, AE1
    output wire        eth1_txc,         // AC2
    output wire        eth1_tx_ctrl,     // Y1
    output wire [3:0]  eth1_txd,         // AC1, AB1, AB4, Y3
    output wire        eth1_rstn,        // Y2
    output wire        eth1_mdc,         // W1
    inout  wire        eth1_mdio,        // AF5
    // ---- M5c: 相机电源开关（继电器，B14，BANK16 HR LVCMOS33） ----
    output wire        cam_pwr,          // M5c-POLFIX：继电器低有效 pin=0=供电开（pol_inv 复位默认 1）
    // ---- M5d-TFLOAD: TF 卡槽（SPI 模式，G24/F24/F23/G25，同板 34tf 工程验证） ----
    output wire        sd_clk,
    output wire        sd_cs,
    output wire        sd_mosi,
    input  wire        sd_miso
);

    wire        clk_50;
    wire [0:0]  rst_50_n_w;
    wire        rst_50_n = rst_50_n_w[0];
    wire        pixel_clk, serial_clk, video_locked;
    wire        ui_clk, ui_rst_n;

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

    // ---- BD wrapper 接口线 ----
    wire [31:0]  sxe_araddr, sxe_awaddr;
    wire [7:0]   sxe_arlen, sxe_awlen;
    wire [2:0]   sxe_arsize, sxe_awsize;
    wire [1:0]   sxe_arburst, sxe_awburst;
    wire         sxe_arvalid, sxe_arready, sxe_awvalid, sxe_awready;
    wire [255:0] sxe_rdata, sxe_wdata;
    wire [1:0]   sxe_rresp, sxe_bresp;
    wire         sxe_rlast, sxe_rvalid, sxe_wvalid, sxe_wready, sxe_bvalid;
    wire [31:0]  sxe_wstrb;
    wire         sxe_wlast;

    wire [31:0]  mxc_araddr, mxc_awaddr, mxc_rdata, mxc_wdata;
    wire [3:0]   mxc_wstrb;
    wire         mxc_arvalid, mxc_awvalid, mxc_wvalid;
    wire         mxc_arready, mxc_awready, mxc_wready;
    wire         mxc_rvalid, mxc_bvalid, mxc_rready, mxc_bready;
    wire [1:0]   mxc_rresp, mxc_bresp;

    // ---- 显示读 S_AXI_DISP（128b 从，axi_master_read 接入） ----
    wire [31:0]  sxd_araddr;
    wire [7:0]   sxd_arlen;
    wire [2:0]   sxd_arsize;
    wire [1:0]   sxd_arburst;
    wire         sxd_arvalid, sxd_arready;
    wire [127:0] sxd_rdata;
    wire [1:0]   sxd_rresp;
    wire         sxd_rlast, sxd_rvalid, sxd_rready;

    // ---- M5b: g2d 写 S_AXI_G2D（128b 从，axi_master_write 接入，ui_clk 200M 域） ----
    wire [3:0]   sxg_awid;
    wire [31:0]  sxg_awaddr;
    wire [7:0]   sxg_awlen;
    wire [2:0]   sxg_awsize;
    wire [1:0]   sxg_awburst;
    wire         sxg_awvalid, sxg_awready;
    wire [127:0] sxg_wdata;
    wire [31:0]  sxg_wstrb;   // master 出 32b（阶段 2 同），互连侧取低 16b
    wire         sxg_wlast, sxg_wvalid, sxg_wready;
    wire [1:0]   sxg_bid;
    wire [1:0]   sxg_bresp;
    wire         sxg_bvalid, sxg_bready;

    // ---- M5b: g2d 状态线（显示读跟随 capture_bank；声明前移供显示段引用） ----
    wire [1:0]   g2d_capture_bank;
    wire         g2d_frame_done;
    wire         g2d_rd_disable;
    wire         g2d_frame_ready;

    // ---- P3a: pool_feed S_AXI_POOL（64b 数据主出，50M 域） ----
    wire [31:0]  sxp_araddr, sxp_awaddr;
    wire [7:0]   sxp_arlen, sxp_awlen;
    wire [2:0]   sxp_arsize, sxp_awsize;
    wire [1:0]   sxp_arburst, sxp_awburst;
    wire         sxp_arvalid, sxp_arready, sxp_awvalid, sxp_awready;
    wire [63:0]  sxp_rdata, sxp_wdata;
    wire [1:0]   sxp_rresp, sxp_bresp;
    wire         sxp_rlast, sxp_rvalid, sxp_rready, sxp_wvalid, sxp_wready, sxp_bvalid, sxp_bready;
    wire [7:0]   sxp_wstrb;
    wire         sxp_wlast;
    // ---- P3a: pool_feed M_AXI_POOLCFG（AXI-Lite 配置从，接互连 M05 主） ----
    wire [31:0]  mxp_araddr, mxp_awaddr, mxp_rdata, mxp_wdata;
    wire [3:0]   mxp_wstrb;
    wire         mxp_arvalid, mxp_awvalid, mxp_wvalid;
    wire         mxp_arready, mxp_awready, mxp_wready;
    wire         mxp_rvalid, mxp_bvalid, mxp_rready, mxp_bready;
    wire [1:0]   mxp_rresp, mxp_bresp;

    // ---- P3b: snap_pp S_AXI_SNAP（64b 数据主出，50M 域） ----
    wire [31:0]  sxs_araddr, sxs_awaddr;
    wire [7:0]   sxs_arlen, sxs_awlen;
    wire [2:0]   sxs_arsize, sxs_awsize;
    wire [1:0]   sxs_arburst, sxs_awburst;
    wire         sxs_arvalid, sxs_arready, sxs_awvalid, sxs_awready;
    wire [63:0]  sxs_rdata, sxs_wdata;
    wire [1:0]   sxs_rresp, sxs_bresp;
    wire         sxs_rlast, sxs_rvalid, sxs_rready, sxs_wvalid, sxs_wready, sxs_bvalid, sxs_bready;
    wire [7:0]   sxs_wstrb;
    wire         sxs_wlast;
    // ---- P3b: snap_pp M_AXI_SNAPCFG（AXI-Lite 配置从，接互连 M06 主） ----
    wire [31:0]  mxs_araddr, mxs_awaddr, mxs_rdata, mxs_wdata;
    wire [3:0]   mxs_wstrb;
    wire         mxs_arvalid, mxs_awvalid, mxs_wvalid;
    wire         mxs_arready, mxs_awready, mxs_wready;
    wire         mxs_rvalid, mxs_bvalid, mxs_rready, mxs_bready;
    wire [1:0]   mxs_rresp, mxs_bresp;
    // ---- P3c: topk_pp S_AXI_TOPK（64b 数据主出，50M 域） ----
    wire [31:0]  sxt_araddr, sxt_awaddr;
    wire [7:0]   sxt_arlen, sxt_awlen;
    wire [2:0]   sxt_arsize, sxt_awsize;
    wire [1:0]   sxt_arburst, sxt_awburst;
    wire         sxt_arvalid, sxt_arready, sxt_awvalid, sxt_awready;
    wire [63:0]  sxt_rdata, sxt_wdata;
    wire [1:0]   sxt_rresp, sxt_bresp;
    wire         sxt_rlast, sxt_rvalid, sxt_rready, sxt_wvalid, sxt_wready, sxt_bvalid, sxt_bready;
    wire [7:0]   sxt_wstrb;
    wire         sxt_wlast;
    // ---- P3c: topk_pp M_AXI_TOPKCFG（AXI-Lite 配置从，接互连 M07 主） ----
    wire [31:0]  mxt_araddr, mxt_awaddr, mxt_rdata, mxt_wdata;
    wire [3:0]   mxt_wstrb;
    wire         mxt_arvalid, mxt_awvalid, mxt_wvalid;
    wire         mxt_arready, mxt_awready, mxt_wready;
    wire         mxt_rvalid, mxt_bvalid, mxt_rready, mxt_bready;
    wire [1:0]   mxt_rresp, mxt_bresp;

    // ---- P8-2: S_AXI_ROMDMA（32b 从，engine_rom_dma 数据主读 RLE 流；ID tie 0 同 TOPK 先例） ----
    wire [31:0]  sxr_araddr;
    wire [7:0]   sxr_arlen;
    wire [2:0]   sxr_arsize;
    wire [1:0]   sxr_arburst;
    wire         sxr_arvalid, sxr_arready;
    wire [31:0]  sxr_rdata;
    wire [1:0]   sxr_rresp;
    wire         sxr_rlast, sxr_rvalid, sxr_rready;
    // ---- P8-2: engine_rom_dma 本地信号 + M_AXI_CFG AXI-Lite demux（AWADDR[8]：0=axil_cfg 低段 / 1=rom_dma 高段） ----
    wire         rdma_we, rdma_busy, rdma_err;
    wire [11:0]  rdma_waddr;
    wire [31:0]  rdma_wdata;
    wire         axl_awready, axl_wready, axl_bvalid, axl_arready, axl_rvalid;
    wire [31:0]  axl_rdata;
    wire [1:0]   axl_bresp, axl_rresp;
    wire         rdm_awready, rdm_wready, rdm_bvalid, rdm_arready, rdm_rvalid;
    wire [31:0]  rdm_rdata;
    wire [1:0]   rdm_bresp, rdm_rresp;
    reg          aw_sel_r;                       // 最近 AW 事务归属（W 晚到场景用）
    always @(posedge clk_50) if (mxc_awvalid && mxc_awready) aw_sel_r <= mxc_awaddr[8];
    wire         aw_sel = mxc_awvalid ? mxc_awaddr[8] : aw_sel_r;   // AW 同拍用当拍地址
    wire         ar_sel = mxc_araddr[8];
    // 请求分发 / 响应或并（两从互斥：AXI-Lite 单 outstanding，一方有事务另一方必空闲）
    assign mxc_awready = aw_sel ? rdm_awready : axl_awready;
    assign mxc_wready  = aw_sel ? rdm_wready  : axl_wready;
    assign mxc_bvalid  = axl_bvalid | rdm_bvalid;
    assign mxc_bresp   = axl_bvalid ? axl_bresp : rdm_bresp;
    assign mxc_arready = ar_sel ? rdm_arready : axl_arready;
    assign mxc_rvalid  = axl_rvalid | rdm_rvalid;
    assign mxc_rdata   = axl_rvalid ? axl_rdata : rdm_rdata;
    assign mxc_rresp   = axl_rvalid ? axl_rresp : rdm_rresp;
    // P8-2: engine cfg 口 mux（DMA busy 期间接管；fw 保证 busy 时不写 R_ROM_DATA）
    wire         cfg_we_f    = rdma_busy ? rdma_we    : cfg_we;
    wire [11:0]  cfg_waddr_f = rdma_busy ? rdma_waddr : cfg_waddr;
    wire [31:0]  cfg_wdata_f = rdma_busy ? rdma_wdata : cfg_wdata;

    // =========================================================================
    // M5d-TFLOAD 信号声明（必须在 bd_i/u_axil/u_tfload 所有使用点之前：
    // 声明在使用之后会触发 Verilog 隐式 1-bit wire，32b 总线/状态全瘫）
    // tf_ok = ld_done | bypass | ld_err：
    //   加载完成/开发旁路/加载失败（含无卡 init_timeout ~10s）三通道放行 MB——
    //   无卡或卡坏时设备仍可启动到可诊断状态，且 JTAG 可接管（烧板开发流程必需）。
    // =========================================================================
    wire [31:0]  sxl_awaddr, sxl_wdata;
    wire         sxl_awvalid, sxl_awready, sxl_wvalid, sxl_wready;
    wire [1:0]   sxl_bresp;
    wire         sxl_bvalid;
    wire         tf_ld_done, tf_ld_err, tf_kick, tf_bypass;
    wire [3:0]   tf_err_code, tf_state, tf_retry;
    wire [19:0]  tf_prog_sec;
    wire         tf_ok = tf_ld_done | tf_bypass | tf_ld_err;

    // =========================================================================
    // BD：MicroBlaze 子系统 + MIG + SmartConnect + 视频时钟
    // =========================================================================
    tv3h_bd_wrapper bd_i (
        .sys_clk (sys_clk),
        .rst_n   (rst_n),
        .locked  (locked),
        .calib_done (calib_done),
        .clk_50  (clk_50),
        .rst_50_n (rst_50_n_w),
        .pixel_clk (pixel_clk),
        .serial_clk (serial_clk),
        .video_locked (video_locked),
        .ui_clk (ui_clk),
        .ui_rst_n (ui_rst_n),
        .uart_rxd (uart_rxd),
        .uart_txd (uart_txd),
        // DDR3
        .DDR3_dq(DDR3_dq), .DDR3_dqs_n(DDR3_dqs_n), .DDR3_dqs_p(DDR3_dqs_p),
        .DDR3_addr(DDR3_addr), .DDR3_ba(DDR3_ba),
        .DDR3_ras_n(DDR3_ras_n), .DDR3_cas_n(DDR3_cas_n), .DDR3_we_n(DDR3_we_n),
        .DDR3_reset_n(DDR3_reset_n), .DDR3_ck_p(DDR3_ck_p), .DDR3_ck_n(DDR3_ck_n),
        .DDR3_cke(DDR3_cke), .DDR3_cs_n(DDR3_cs_n), .DDR3_dm(DDR3_dm), .DDR3_odt(DDR3_odt),
        // S_AXI_ENGINE（256b 从）
        .S_AXI_ENGINE_araddr (sxe_araddr),
        .S_AXI_ENGINE_arlen  (sxe_arlen),
        .S_AXI_ENGINE_arsize (sxe_arsize),
        .S_AXI_ENGINE_arburst(sxe_arburst),
        .S_AXI_ENGINE_arlock (1'b0),
        .S_AXI_ENGINE_arcache(4'b0011),
        .S_AXI_ENGINE_arprot (3'b000),
        .S_AXI_ENGINE_arqos  (4'b1100),   // OPT-②：引擎读提 QoS（显示/G2D 保持 0，MIG 仲裁倾斜引擎侧）
        .S_AXI_ENGINE_arvalid(sxe_arvalid),
        .S_AXI_ENGINE_arready(sxe_arready),
        .S_AXI_ENGINE_rdata  (sxe_rdata),
        .S_AXI_ENGINE_rresp  (sxe_rresp),
        .S_AXI_ENGINE_rlast  (sxe_rlast),
        .S_AXI_ENGINE_rvalid (sxe_rvalid),
        .S_AXI_ENGINE_rready (1'b1),
        .S_AXI_ENGINE_awaddr (sxe_awaddr),
        .S_AXI_ENGINE_awlen  (sxe_awlen),
        .S_AXI_ENGINE_awsize (sxe_awsize),
        .S_AXI_ENGINE_awburst(sxe_awburst),
        .S_AXI_ENGINE_awlock (1'b0),
        .S_AXI_ENGINE_awcache(4'b0011),
        .S_AXI_ENGINE_awprot (3'b000),
        .S_AXI_ENGINE_awqos  (4'b0000),
        .S_AXI_ENGINE_awvalid(sxe_awvalid),
        .S_AXI_ENGINE_awready(sxe_awready),
        .S_AXI_ENGINE_wdata  (sxe_wdata),
        .S_AXI_ENGINE_wstrb  (sxe_wstrb),
        .S_AXI_ENGINE_wlast  (sxe_wlast),
        .S_AXI_ENGINE_wvalid (sxe_wvalid),
        .S_AXI_ENGINE_wready (sxe_wready),
        .S_AXI_ENGINE_bresp  (sxe_bresp),
        .S_AXI_ENGINE_bvalid (sxe_bvalid),
        .S_AXI_ENGINE_bready (1'b1),
        // M_AXI_CFG（AXI 主出；lite 子集接适配器）
        .M_AXI_CFG_araddr (mxc_araddr),
        .M_AXI_CFG_arburst(), .M_AXI_CFG_arcache(), .M_AXI_CFG_arlen(),
        .M_AXI_CFG_arlock(), .M_AXI_CFG_arprot(), .M_AXI_CFG_arqos(), .M_AXI_CFG_arsize(),
        .M_AXI_CFG_arvalid(mxc_arvalid),
        .M_AXI_CFG_arready(mxc_arready),
        .M_AXI_CFG_rdata  (mxc_rdata),
        .M_AXI_CFG_rresp  (mxc_rresp),
        .M_AXI_CFG_rlast  (1'b1),
        .M_AXI_CFG_rvalid (mxc_rvalid),
        .M_AXI_CFG_rready (mxc_rready),
        .M_AXI_CFG_awaddr (mxc_awaddr),
        .M_AXI_CFG_awburst(), .M_AXI_CFG_awcache(), .M_AXI_CFG_awlen(),
        .M_AXI_CFG_awlock(), .M_AXI_CFG_awprot(), .M_AXI_CFG_awqos(), .M_AXI_CFG_awsize(),
        .M_AXI_CFG_awvalid(mxc_awvalid),
        .M_AXI_CFG_awready(mxc_awready),
        .M_AXI_CFG_wdata  (mxc_wdata),
        .M_AXI_CFG_wstrb  (mxc_wstrb),
        .M_AXI_CFG_wlast  (),
        .M_AXI_CFG_wvalid (mxc_wvalid),
        .M_AXI_CFG_wready (mxc_wready),
        .M_AXI_CFG_bresp  (mxc_bresp),
        .M_AXI_CFG_bvalid (mxc_bvalid),
        .M_AXI_CFG_bready (mxc_bready),
        // S_AXI_DISP（128b 从，显示帧读；只用读通道，写通道 tie off）
        .S_AXI_DISP_araddr (sxd_araddr),
        .S_AXI_DISP_arlen  (sxd_arlen),
        .S_AXI_DISP_arsize (sxd_arsize),
        .S_AXI_DISP_arburst(sxd_arburst),
        .S_AXI_DISP_arlock (1'b0),
        .S_AXI_DISP_arcache(4'b0011),
        .S_AXI_DISP_arprot (3'b000),
        .S_AXI_DISP_arqos  (4'b0000),
        .S_AXI_DISP_arvalid(sxd_arvalid),
        .S_AXI_DISP_arready(sxd_arready),
        .S_AXI_DISP_rdata  (sxd_rdata),
        .S_AXI_DISP_rresp  (sxd_rresp),
        .S_AXI_DISP_rlast  (sxd_rlast),
        .S_AXI_DISP_rvalid (sxd_rvalid),
        .S_AXI_DISP_rready (sxd_rready),
        .S_AXI_DISP_awaddr (32'b0),
        .S_AXI_DISP_awlen  (8'b0),
        .S_AXI_DISP_awsize (3'b0),
        .S_AXI_DISP_awburst(2'b0),
        .S_AXI_DISP_awlock (1'b0),
        .S_AXI_DISP_awcache(4'b0),
        .S_AXI_DISP_awprot (3'b0),
        .S_AXI_DISP_awqos  (4'b0),
        .S_AXI_DISP_awvalid(1'b0),
        .S_AXI_DISP_awready(),
        .S_AXI_DISP_wdata  (128'b0),
        .S_AXI_DISP_wstrb  (16'b0),
        .S_AXI_DISP_wlast  (1'b0),
        .S_AXI_DISP_wvalid (1'b0),
        .S_AXI_DISP_wready (),
        .S_AXI_DISP_bresp  (),
        .S_AXI_DISP_bvalid (),
        .S_AXI_DISP_bready (1'b1),
        // S_AXI_G2D（128b 从，M5b 相机帧写 axi_master_write；只用写通道，读通道 tie off）
        .S_AXI_G2D_awid   (sxg_awid[1:0]),
        .S_AXI_G2D_awaddr (sxg_awaddr),
        .S_AXI_G2D_awlen  (sxg_awlen),
        .S_AXI_G2D_awsize (sxg_awsize),
        .S_AXI_G2D_awburst(sxg_awburst),
        .S_AXI_G2D_awlock (1'b0),
        .S_AXI_G2D_awcache(4'b0011),
        .S_AXI_G2D_awprot (3'b000),
        .S_AXI_G2D_awqos  (4'b0000),
        .S_AXI_G2D_awvalid(sxg_awvalid),
        .S_AXI_G2D_awready(sxg_awready),
        .S_AXI_G2D_wdata  (sxg_wdata),
        .S_AXI_G2D_wstrb  (sxg_wstrb[15:0]),
        .S_AXI_G2D_wlast  (sxg_wlast),
        .S_AXI_G2D_wvalid (sxg_wvalid),
        .S_AXI_G2D_wready (sxg_wready),
        .S_AXI_G2D_bid    (sxg_bid),
        .S_AXI_G2D_bresp  (sxg_bresp),
        .S_AXI_G2D_bvalid (sxg_bvalid),
        .S_AXI_G2D_bready (sxg_bready),
        .S_AXI_G2D_arid   (2'b00),
        .S_AXI_G2D_araddr (32'b0),
        .S_AXI_G2D_arlen  (8'b0),
        .S_AXI_G2D_arsize (3'b0),
        .S_AXI_G2D_arburst(2'b0),
        .S_AXI_G2D_arlock (1'b0),
        .S_AXI_G2D_arcache(4'b0),
        .S_AXI_G2D_arprot (3'b0),
        .S_AXI_G2D_arqos  (4'b0),
        .S_AXI_G2D_arvalid(1'b0),
        .S_AXI_G2D_arready(),
        .S_AXI_G2D_rdata  (),
        .S_AXI_G2D_rid    (),
        .S_AXI_G2D_rresp  (),
        .S_AXI_G2D_rlast  (),
        .S_AXI_G2D_rvalid (),
        .S_AXI_G2D_rready (1'b1),
        // S_AXI_POOL（64b 从，P3a pool_feed 数据主接入）
        // P3b 顺手清理：wrapper ID [2:0] 显式 tie 0（原综合钳 0 无功能差，S01/S02 同先例不接）
        .S_AXI_POOL_awid   (3'b000),
        .S_AXI_POOL_arid   (3'b000),
        .S_AXI_POOL_bid    (),
        .S_AXI_POOL_rid    (),
        .S_AXI_POOL_araddr (sxp_araddr),
        .S_AXI_POOL_arlen  (sxp_arlen),
        .S_AXI_POOL_arsize (sxp_arsize),
        .S_AXI_POOL_arburst(sxp_arburst),
        .S_AXI_POOL_arlock (1'b0),
        .S_AXI_POOL_arcache(4'b0011),
        .S_AXI_POOL_arprot (3'b000),
        .S_AXI_POOL_arqos  (4'b0000),
        .S_AXI_POOL_arvalid(sxp_arvalid),
        .S_AXI_POOL_arready(sxp_arready),
        .S_AXI_POOL_rdata  (sxp_rdata),
        .S_AXI_POOL_rresp  (sxp_rresp),
        .S_AXI_POOL_rlast  (sxp_rlast),
        .S_AXI_POOL_rvalid (sxp_rvalid),
        .S_AXI_POOL_rready (sxp_rready),
        .S_AXI_POOL_awaddr (sxp_awaddr),
        .S_AXI_POOL_awlen  (sxp_awlen),
        .S_AXI_POOL_awsize (sxp_awsize),
        .S_AXI_POOL_awburst(sxp_awburst),
        .S_AXI_POOL_awlock (1'b0),
        .S_AXI_POOL_awcache(4'b0011),
        .S_AXI_POOL_awprot (3'b000),
        .S_AXI_POOL_awqos  (4'b0000),
        .S_AXI_POOL_awvalid(sxp_awvalid),
        .S_AXI_POOL_awready(sxp_awready),
        .S_AXI_POOL_wdata  (sxp_wdata),
        .S_AXI_POOL_wstrb  (sxp_wstrb),
        .S_AXI_POOL_wlast  (sxp_wlast),
        .S_AXI_POOL_wvalid (sxp_wvalid),
        .S_AXI_POOL_wready (sxp_wready),
        .S_AXI_POOL_bresp  (sxp_bresp),
        .S_AXI_POOL_bvalid (sxp_bvalid),
        .S_AXI_POOL_bready (sxp_bready),
        // M_AXI_POOLCFG（AXI 主出；lite 子集接 pool_feed 配置从，照 M_AXI_CFG 先例）
        .M_AXI_POOLCFG_araddr (mxp_araddr),
        .M_AXI_POOLCFG_arburst(), .M_AXI_POOLCFG_arcache(), .M_AXI_POOLCFG_arlen(),
        .M_AXI_POOLCFG_arlock(), .M_AXI_POOLCFG_arprot(), .M_AXI_POOLCFG_arqos(), .M_AXI_POOLCFG_arsize(),
        .M_AXI_POOLCFG_arvalid(mxp_arvalid),
        .M_AXI_POOLCFG_arready(mxp_arready),
        .M_AXI_POOLCFG_rdata  (mxp_rdata),
        .M_AXI_POOLCFG_rresp  (mxp_rresp),
        .M_AXI_POOLCFG_rlast  (1'b1),
        .M_AXI_POOLCFG_rvalid (mxp_rvalid),
        .M_AXI_POOLCFG_rready (mxp_rready),
        .M_AXI_POOLCFG_awaddr (mxp_awaddr),
        .M_AXI_POOLCFG_awburst(), .M_AXI_POOLCFG_awcache(), .M_AXI_POOLCFG_awlen(),
        .M_AXI_POOLCFG_awlock(), .M_AXI_POOLCFG_awprot(), .M_AXI_POOLCFG_awqos(), .M_AXI_POOLCFG_awsize(),
        .M_AXI_POOLCFG_awvalid(mxp_awvalid),
        .M_AXI_POOLCFG_awready(mxp_awready),
        .M_AXI_POOLCFG_wdata  (mxp_wdata),
        .M_AXI_POOLCFG_wstrb  (mxp_wstrb),
        .M_AXI_POOLCFG_wlast  (),
        .M_AXI_POOLCFG_wvalid (mxp_wvalid),
        .M_AXI_POOLCFG_wready (mxp_wready),
        .M_AXI_POOLCFG_bresp  (mxp_bresp),
        .M_AXI_POOLCFG_bvalid (mxp_bvalid),
        .M_AXI_POOLCFG_bready (mxp_bready),
        // S_AXI_SNAP（64b 从，P3b snap_pp 数据主接入；ID tie 0 同 POOL 先例）
        .S_AXI_SNAP_awid   (3'b000),
        .S_AXI_SNAP_arid   (3'b000),
        .S_AXI_SNAP_bid    (),
        .S_AXI_SNAP_rid    (),
        .S_AXI_SNAP_araddr (sxs_araddr),
        .S_AXI_SNAP_arlen  (sxs_arlen),
        .S_AXI_SNAP_arsize (sxs_arsize),
        .S_AXI_SNAP_arburst(sxs_arburst),
        .S_AXI_SNAP_arlock (1'b0),
        .S_AXI_SNAP_arcache(4'b0011),
        .S_AXI_SNAP_arprot (3'b000),
        .S_AXI_SNAP_arqos  (4'b0000),
        .S_AXI_SNAP_arvalid(sxs_arvalid),
        .S_AXI_SNAP_arready(sxs_arready),
        .S_AXI_SNAP_rdata  (sxs_rdata),
        .S_AXI_SNAP_rresp  (sxs_rresp),
        .S_AXI_SNAP_rlast  (sxs_rlast),
        .S_AXI_SNAP_rvalid (sxs_rvalid),
        .S_AXI_SNAP_rready (sxs_rready),
        .S_AXI_SNAP_awaddr (sxs_awaddr),
        .S_AXI_SNAP_awlen  (sxs_awlen),
        .S_AXI_SNAP_awsize (sxs_awsize),
        .S_AXI_SNAP_awburst(sxs_awburst),
        .S_AXI_SNAP_awlock (1'b0),
        .S_AXI_SNAP_awcache(4'b0011),
        .S_AXI_SNAP_awprot (3'b000),
        .S_AXI_SNAP_awqos  (4'b0000),
        .S_AXI_SNAP_awvalid(sxs_awvalid),
        .S_AXI_SNAP_awready(sxs_awready),
        .S_AXI_SNAP_wdata  (sxs_wdata),
        .S_AXI_SNAP_wstrb  (sxs_wstrb),
        .S_AXI_SNAP_wlast  (sxs_wlast),
        .S_AXI_SNAP_wvalid (sxs_wvalid),
        .S_AXI_SNAP_wready (sxs_wready),
        .S_AXI_SNAP_bresp  (sxs_bresp),
        .S_AXI_SNAP_bvalid (sxs_bvalid),
        .S_AXI_SNAP_bready (sxs_bready),
        // M_AXI_SNAPCFG（AXI 主出；lite 子集接 snap_pp 配置从，照 M_AXI_POOLCFG 先例）
        .M_AXI_SNAPCFG_araddr (mxs_araddr),
        .M_AXI_SNAPCFG_arburst(), .M_AXI_SNAPCFG_arcache(), .M_AXI_SNAPCFG_arlen(),
        .M_AXI_SNAPCFG_arlock(), .M_AXI_SNAPCFG_arprot(), .M_AXI_SNAPCFG_arqos(), .M_AXI_SNAPCFG_arsize(),
        .M_AXI_SNAPCFG_arvalid(mxs_arvalid),
        .M_AXI_SNAPCFG_arready(mxs_arready),
        .M_AXI_SNAPCFG_rdata  (mxs_rdata),
        .M_AXI_SNAPCFG_rresp  (mxs_rresp),
        .M_AXI_SNAPCFG_rlast  (1'b1),
        .M_AXI_SNAPCFG_rvalid (mxs_rvalid),
        .M_AXI_SNAPCFG_rready (mxs_rready),
        .M_AXI_SNAPCFG_awaddr (mxs_awaddr),
        .M_AXI_SNAPCFG_awburst(), .M_AXI_SNAPCFG_awcache(), .M_AXI_SNAPCFG_awlen(),
        .M_AXI_SNAPCFG_awlock(), .M_AXI_SNAPCFG_awprot(), .M_AXI_SNAPCFG_awqos(), .M_AXI_SNAPCFG_awsize(),
        .M_AXI_SNAPCFG_awvalid(mxs_awvalid),
        .M_AXI_SNAPCFG_awready(mxs_awready),
        .M_AXI_SNAPCFG_wdata  (mxs_wdata),
        .M_AXI_SNAPCFG_wstrb  (mxs_wstrb),
        .M_AXI_SNAPCFG_wlast  (),
        .M_AXI_SNAPCFG_wvalid (mxs_wvalid),
        .M_AXI_SNAPCFG_wready (mxs_wready),
        .M_AXI_SNAPCFG_bresp  (mxs_bresp),
        .M_AXI_SNAPCFG_bvalid (mxs_bvalid),
        .M_AXI_SNAPCFG_bready (mxs_bready),
        // S_AXI_TOPK（64b 从，P3c topk_pp 数据主接入；ID tie 0 同 POOL/SNAP 先例）
        .S_AXI_TOPK_awid   (3'b000),
        .S_AXI_TOPK_arid   (3'b000),
        .S_AXI_TOPK_bid    (),
        .S_AXI_TOPK_rid    (),
        .S_AXI_TOPK_araddr (sxt_araddr),
        .S_AXI_TOPK_arlen  (sxt_arlen),
        .S_AXI_TOPK_arsize (sxt_arsize),
        .S_AXI_TOPK_arburst(sxt_arburst),
        .S_AXI_TOPK_arlock (1'b0),
        .S_AXI_TOPK_arcache(4'b0011),
        .S_AXI_TOPK_arprot (3'b000),
        .S_AXI_TOPK_arqos  (4'b0000),
        .S_AXI_TOPK_arvalid(sxt_arvalid),
        .S_AXI_TOPK_arready(sxt_arready),
        .S_AXI_TOPK_rdata  (sxt_rdata),
        .S_AXI_TOPK_rresp  (sxt_rresp),
        .S_AXI_TOPK_rlast  (sxt_rlast),
        .S_AXI_TOPK_rvalid (sxt_rvalid),
        .S_AXI_TOPK_rready (sxt_rready),
        .S_AXI_TOPK_awaddr (sxt_awaddr),
        .S_AXI_TOPK_awlen  (sxt_awlen),
        .S_AXI_TOPK_awsize (sxt_awsize),
        .S_AXI_TOPK_awburst(sxt_awburst),
        .S_AXI_TOPK_awlock (1'b0),
        .S_AXI_TOPK_awcache(4'b0011),
        .S_AXI_TOPK_awprot (3'b000),
        .S_AXI_TOPK_awqos  (4'b0000),
        .S_AXI_TOPK_awvalid(sxt_awvalid),
        .S_AXI_TOPK_awready(sxt_awready),
        .S_AXI_TOPK_wdata  (sxt_wdata),
        .S_AXI_TOPK_wstrb  (sxt_wstrb),
        .S_AXI_TOPK_wlast  (sxt_wlast),
        .S_AXI_TOPK_wvalid (sxt_wvalid),
        .S_AXI_TOPK_wready (sxt_wready),
        .S_AXI_TOPK_bresp  (sxt_bresp),
        .S_AXI_TOPK_bvalid (sxt_bvalid),
        .S_AXI_TOPK_bready (sxt_bready),
        // S_AXI_ROMDMA（32b 从，P8-2 engine_rom_dma 只读数据主；写通道 tie 0）
        .S_AXI_ROMDMA_awid   (3'b000),
        .S_AXI_ROMDMA_arid   (3'b000),
        .S_AXI_ROMDMA_bid    (),
        .S_AXI_ROMDMA_rid    (),
        .S_AXI_ROMDMA_araddr (sxr_araddr),
        .S_AXI_ROMDMA_arlen  (sxr_arlen),
        .S_AXI_ROMDMA_arsize (sxr_arsize),
        .S_AXI_ROMDMA_arburst(sxr_arburst),
        .S_AXI_ROMDMA_arlock (1'b0),
        .S_AXI_ROMDMA_arcache(4'b0011),
        .S_AXI_ROMDMA_arprot (3'b000),
        .S_AXI_ROMDMA_arqos  (4'b1111),   // OPT-②：romdma 读最高 QoS（rom 段在帧关键路径串行等待上）
        .S_AXI_ROMDMA_arvalid(sxr_arvalid),
        .S_AXI_ROMDMA_arready(sxr_arready),
        .S_AXI_ROMDMA_rdata  (sxr_rdata),
        .S_AXI_ROMDMA_rresp  (sxr_rresp),
        .S_AXI_ROMDMA_rlast  (sxr_rlast),
        .S_AXI_ROMDMA_rvalid (sxr_rvalid),
        .S_AXI_ROMDMA_rready (sxr_rready),
        .S_AXI_ROMDMA_awaddr (32'b0),
        .S_AXI_ROMDMA_awlen  (8'b0),
        .S_AXI_ROMDMA_awsize (3'b0),
        .S_AXI_ROMDMA_awburst(2'b0),
        .S_AXI_ROMDMA_awlock (1'b0),
        .S_AXI_ROMDMA_awcache(4'b0),
        .S_AXI_ROMDMA_awprot (3'b0),
        .S_AXI_ROMDMA_awqos  (4'b0),
        .S_AXI_ROMDMA_awvalid(1'b0),
        .S_AXI_ROMDMA_awready(),
        .S_AXI_ROMDMA_wdata  (32'b0),
        .S_AXI_ROMDMA_wstrb  (4'b0),
        .S_AXI_ROMDMA_wlast  (1'b0),
        .S_AXI_ROMDMA_wvalid (1'b0),
        .S_AXI_ROMDMA_wready (),
        .S_AXI_ROMDMA_bresp  (),
        .S_AXI_ROMDMA_bvalid (),
        .S_AXI_ROMDMA_bready (1'b0),
        // M_AXI_TOPKCFG（AXI 主出；lite 子集接 topk_pp 配置从，照 M_AXI_SNAPCFG 先例）
        .M_AXI_TOPKCFG_araddr (mxt_araddr),
        .M_AXI_TOPKCFG_arburst(), .M_AXI_TOPKCFG_arcache(), .M_AXI_TOPKCFG_arlen(),
        .M_AXI_TOPKCFG_arlock(), .M_AXI_TOPKCFG_arprot(), .M_AXI_TOPKCFG_arqos(), .M_AXI_TOPKCFG_arsize(),
        .M_AXI_TOPKCFG_arvalid(mxt_arvalid),
        .M_AXI_TOPKCFG_arready(mxt_arready),
        .M_AXI_TOPKCFG_rdata  (mxt_rdata),
        .M_AXI_TOPKCFG_rresp  (mxt_rresp),
        .M_AXI_TOPKCFG_rlast  (1'b1),
        .M_AXI_TOPKCFG_rvalid (mxt_rvalid),
        .M_AXI_TOPKCFG_rready (mxt_rready),
        .M_AXI_TOPKCFG_awaddr (mxt_awaddr),
        .M_AXI_TOPKCFG_awburst(), .M_AXI_TOPKCFG_awcache(), .M_AXI_TOPKCFG_awlen(),
        .M_AXI_TOPKCFG_awlock(), .M_AXI_TOPKCFG_awprot(), .M_AXI_TOPKCFG_awqos(), .M_AXI_TOPKCFG_awsize(),
        .M_AXI_TOPKCFG_awvalid(mxt_awvalid),
        .M_AXI_TOPKCFG_awready(mxt_awready),
        .M_AXI_TOPKCFG_wdata  (mxt_wdata),
        .M_AXI_TOPKCFG_wstrb  (mxt_wstrb),
        .M_AXI_TOPKCFG_wlast  (),
        .M_AXI_TOPKCFG_wvalid (mxt_wvalid),
        .M_AXI_TOPKCFG_wready (mxt_wready),
        .M_AXI_TOPKCFG_bresp  (mxt_bresp),
        .M_AXI_TOPKCFG_bvalid (mxt_bvalid),
        .M_AXI_TOPKCFG_bready (mxt_bready),
        // M5d-TFLOAD: S_AXI_TFLD（32b 从，tf_loader 单字写主；读通道 tie 0，ID tie 0 同 ROMDMA 先例）
        .S_AXI_TFLD_awid   (3'b000),
        .S_AXI_TFLD_awaddr (sxl_awaddr),
        .S_AXI_TFLD_awlen  (8'd0),
        .S_AXI_TFLD_awsize (3'b010),
        .S_AXI_TFLD_awburst(2'b01),
        .S_AXI_TFLD_awlock (1'b0),
        .S_AXI_TFLD_awcache(4'b0011),
        .S_AXI_TFLD_awprot (3'b000),
        .S_AXI_TFLD_awqos  (4'b0000),
        .S_AXI_TFLD_awvalid(sxl_awvalid),
        .S_AXI_TFLD_awready(sxl_awready),
        .S_AXI_TFLD_wdata  (sxl_wdata),
        .S_AXI_TFLD_wstrb  (4'b1111),
        .S_AXI_TFLD_wlast  (1'b1),
        .S_AXI_TFLD_wvalid (sxl_wvalid),
        .S_AXI_TFLD_wready (sxl_wready),
        .S_AXI_TFLD_bid    (),
        .S_AXI_TFLD_bresp  (sxl_bresp),
        .S_AXI_TFLD_bvalid (sxl_bvalid),
        .S_AXI_TFLD_bready (1'b1),
        .S_AXI_TFLD_arid   (3'b000),
        .S_AXI_TFLD_araddr (32'b0),
        .S_AXI_TFLD_arlen  (8'b0),
        .S_AXI_TFLD_arsize (3'b0),
        .S_AXI_TFLD_arburst(2'b0),
        .S_AXI_TFLD_arlock (1'b0),
        .S_AXI_TFLD_arcache(4'b0),
        .S_AXI_TFLD_arprot (3'b0),
        .S_AXI_TFLD_arqos  (4'b0),
        .S_AXI_TFLD_arvalid(1'b0),
        .S_AXI_TFLD_arready(),
        .S_AXI_TFLD_rdata  (),
        .S_AXI_TFLD_rresp  (),
        .S_AXI_TFLD_rlast  (),
        .S_AXI_TFLD_rvalid (),
        .S_AXI_TFLD_rready (1'b0),
        .S_AXI_TFLD_rid    (),
        // M5d-TFLOAD: MB 复位门控（BD 内 mb_reset OR ~tf_ok；加载完成前 MB 扣复位）
        .tf_ok             (tf_ok)
    );

    // =========================================================================
    // engine AXI 主封装 + 配置适配器 + 本体（与 stage-3 相同）
    // =========================================================================
    // 2026-07-23：BASE_ADDR=0x8000_0000，与 MB 同 DDR 基址（消灭 s00_mmu 双空间翻译破坏）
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
        // P8-2 demux 低段（AWADDR[8]=0）；响应经顶层或并回 mxc_*
        .S_AXI_AWADDR(mxc_awaddr[7:0]), .S_AXI_AWVALID(mxc_awvalid && !mxc_awaddr[8]), .S_AXI_AWREADY(axl_awready),
        .S_AXI_WDATA(mxc_wdata), .S_AXI_WSTRB(mxc_wstrb), .S_AXI_WVALID(mxc_wvalid && !aw_sel),
        .S_AXI_WREADY(axl_wready),
        .S_AXI_BRESP(axl_bresp), .S_AXI_BVALID(axl_bvalid), .S_AXI_BREADY(mxc_bready),
        .S_AXI_ARADDR(mxc_araddr[7:0]), .S_AXI_ARVALID(mxc_arvalid && !mxc_araddr[8]), .S_AXI_ARREADY(axl_arready),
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
    // tf_ok 三通道放行见 bd_i 上方声明块（信号已前移声明，勿在此重复声明）。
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

    // =========================================================================
    // P8-2：ROM 差分装载 DMA（AXI-Lite @M_AXI_CFG 高段 0x44A00100+，demux AWADDR[8]；
    //        数据主 → S_AXI_ROMDMA 读 DDR RLE 流，PL 解 RLE 直写 engine cfg 口）
    // =========================================================================
    engine_rom_dma u_romdma (
        .clk(clk_50), .rst_n(rst_50_n),
        .S_AXI_AWADDR(mxc_awaddr[7:0]), .S_AXI_AWVALID(mxc_awvalid && mxc_awaddr[8]), .S_AXI_AWREADY(rdm_awready),
        .S_AXI_WDATA(mxc_wdata), .S_AXI_WVALID(mxc_wvalid && aw_sel), .S_AXI_WREADY(rdm_wready),
        .S_AXI_BRESP(rdm_bresp), .S_AXI_BVALID(rdm_bvalid), .S_AXI_BREADY(mxc_bready),
        .S_AXI_ARADDR(mxc_araddr[7:0]), .S_AXI_ARVALID(mxc_arvalid && mxc_araddr[8]), .S_AXI_ARREADY(rdm_arready),
        .S_AXI_RDATA(rdm_rdata), .S_AXI_RRESP(rdm_rresp), .S_AXI_RVALID(rdm_rvalid),
        .S_AXI_RREADY(mxc_rready),
        .M_AXI_ARADDR(sxr_araddr), .M_AXI_ARLEN(sxr_arlen), .M_AXI_ARSIZE(sxr_arsize),
        .M_AXI_ARBURST(sxr_arburst), .M_AXI_ARVALID(sxr_arvalid), .M_AXI_ARREADY(sxr_arready),
        .M_AXI_RDATA(sxr_rdata), .M_AXI_RRESP(sxr_rresp), .M_AXI_RLAST(sxr_rlast),
        .M_AXI_RVALID(sxr_rvalid), .M_AXI_RREADY(sxr_rready),
        .dma_we(rdma_we), .dma_waddr(rdma_waddr), .dma_wdata(rdma_wdata),
        .dma_busy(rdma_busy), .dma_err(rdma_err)
    );

    engine #(.WGROUP(4)) u_eng (          // Phase 1a: OT 合并 4 + LDW burst
        .clk(clk_50), .rst_n(rst_50_n),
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
    // =========================================================================
    wire         pixel_rst_n;
    reg          vid_rst_r1, vid_rst_r2;
    always @(posedge pixel_clk or negedge rst_n) begin
        if (!rst_n) begin vid_rst_r1 <= 1'b0; vid_rst_r2 <= 1'b0; end
        else begin vid_rst_r1 <= 1'b1; vid_rst_r2 <= vid_rst_r1; end
    end
    assign pixel_rst_n = vid_rst_r2 & video_locked;

    // axi_master_read 控制/数据线
    wire        rd_start, rd_ready, rd_done;
    wire [31:0] rd_adrs, rd_len;
    wire        rd_fifo_we;
    wire [127:0] rd_fifo_data;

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

    // M5b：capture_bank（ui_clk 域，准静态——仅帧边界翻转）1 级同步进 clk_50；
    // P4-O2：cbnk_d2 改为仅 next_frame_sync（场消隐首行）装载——显示换 bank 只发生
    // 在帧边界（与 line_cnt 归零 + fifo_flush + kick 同刻），结构性消除帧内中缝拼接。
    // 更新逻辑移至 next_frame_sync 同步块之后（声明顺序依赖）。代价：换 bank 延迟
    // ≤1 显示帧（16.7ms），可忽略。
    reg [1:0] cbnk_d1, cbnk_d2;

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

    wire [127:0] fifo_rd_data;
    wire         fifo_empty, fifo_rd_en;

    // ---- 2026-07-23 M4D：帧消隐 FIFO 冲刷（声明前置；脉冲生成逻辑见文件尾） ----
    reg [5:0] flush_cnt;
    reg       fifo_flush;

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

    // fifo_flush（clk_50 域，32 拍≈640ns）同步到 pixel_clk 域供 unpacker 冲刷
    reg ffpx_d1, ffpx_d2;
    always @(posedge pixel_clk or negedge pixel_rst_n) begin
        if (!pixel_rst_n) begin ffpx_d1 <= 1'b0; ffpx_d2 <= 1'b0; end
        else begin ffpx_d1 <= fifo_flush; ffpx_d2 <= ffpx_d1; end
    end

    hdmi_display u_hdmi_display (
        .pixel_clk      (pixel_clk),
        .pixel_rst_n    (pixel_rst_n),
        .frame_flush    (ffpx_d2),
        .serial_clk     (serial_clk),
        .TMDS_DATA_P    (TMDS_DATA_P1),
        .TMDS_DATA_N    (TMDS_DATA_N1),
        .TMDS_CLK_P     (TMDS_CLK_P1),
        .TMDS_CLK_N     (TMDS_CLK_N1),
        .HDMI_OUT_EN    (HDMI_OUT_EN1),
        .next_line_req  (next_line_req),
        .next_frame     (next_frame_pixel),
        .fifo_rd_en     (fifo_rd_en),
        .fifo_rd_data   (fifo_rd_data),
        .fifo_empty     (fifo_empty),
        .dbg_active     (),
        .dbg_hsync      (),
        .dbg_vsync      ()
    );

    // ---- CDC：next_line_req / next_frame（pixel_clk → clk_50，stage-2 同款多级同步+边沿） ----
    reg nlr_d1, nlr_d2, nlr_d3;
    reg next_line_req_sync;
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

    reg nfr_d1, nfr_d2, nfr_d3, nfr_d4;
    reg next_frame_sync;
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
    reg [23:0] gige_rst_cnt;
    reg        gige_por_n;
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
    reg [31:0] pwr_cnt;
    reg        pwr_seq_run;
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
    wire cam_pwr_logic = pwr_seq_run ? cam_pwr_mb : (pwr_cnt >= PWR_OFF_TICKS);
    assign cam_pwr = cam_pwr_logic ^ cam_pwr_pol;

    wire gige_rst_n = gige_por_n & rst_50_n & pwr_seq_run;

    // ---- UDP RX 顶层（内含 clk_wiz 50→200(IDELAY ref)/50(MDIO)、mdio、
    //      gmii_to_rgmii、arp_top、udp_rxd、udp_txd_gvcp、crc32、gvcp_controller） ----
    wire        rxd_pkt_done;
    wire        rxd_wr_en;
    wire [31:0] rxd_wr_data;
    wire [15:0] rxd_wr_byte_num;
    wire [15:0] rxd_dst_port;
    wire        gvcp_ready;
    wire [1:0]  eth1_linkspeed;

    // ---- M5c: GigE 调试信号声明 ----
    wire [4:0] dbg_gvcp_state;
    wire [2:0] dbg_gvcp_step;
    wire       rx_seen, dbg_tx_seen, dbg_cam_valid;
    wire [7:0] dbg_pkt_gvcp, dbg_pkt_gvsp;

    // =========================================================================
    wire        gvsp_frame_start;   // §33：前移声明（原在下方 GVSP 解析器组，供 udp_rx_top 例化引用）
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
    reg  gvsp_fs_tgl;                       // eth1_rxc 域：frame_start toggle
    always @(posedge eth1_rxc or negedge gige_rst_n) begin
        if (!gige_rst_n)          gvsp_fs_tgl <= 1'b0;
        else if (gvsp_frame_start) gvsp_fs_tgl <= ~gvsp_fs_tgl;
    end
    reg [1:0] gvsp_fs_sync;                 // clk_50 域双拍同步
    always @(posedge clk_50 or negedge rst_50_n) begin
        if (!rst_50_n) gvsp_fs_sync <= 2'b00;
        else           gvsp_fs_sync <= {gvsp_fs_sync[0], gvsp_fs_tgl};
    end
    wire       wd_stream_bad;
    wire [7:0] wd_bad_count, wd_cur_sec, cfg_wd_timeout;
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
    wire [8:0] g2d_dbg_line_cnt;
    wire [3:0] g2d_dbg_state;
    wire       g2d_dbg_fifo_full;
    wire [31:0] dbg_bus = {cam_pwr, pwr_seq_run, dbg_tx_seen,
                           wr_idle, g2d_frame_done, g2d_dbg_fifo_full,
                           g2d_dbg_line_cnt, g2d_dbg_state,
                           dbg_gvcp_step, dbg_gvcp_state,
                           gvcp_ready, dbg_cam_valid, rx_seen, eth1_linkspeed};

    // ---- GVSP 解析器（125MHz eth1_rxc 域，与阶段 2 一致） ----
    wire [7:0]  gvsp_pixel_data;
    wire        gvsp_pixel_valid;
    // §33：gvsp_frame_start 声明已前移至 line 1055（u_udp_rx_top 例化需引用）
    wire        gvsp_frame_done;
    wire [31:0] gvsp_pixel_format;
    wire        gvsp_pixel_format_valid;
    wire        gvsp_frame_lost;          // P4-O4：帧级丢包粘滞
    wire [7:0]  g2d_lost_frames;          // P4-O4：作废帧计数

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
    // （g2d_capture_bank / frame_done / rd_disable / frame_ready 声明已前移到 S_AXI_G2D 声明区）
    wire         g2d_wr_start;
    wire [31:0]  g2d_wr_addr;
    wire [31:0]  g2d_wr_len;
    wire [127:0] g2d_wr_fifo_data;
    wire         wr_done;
    wire         wr_idle;
    wire         wr_fifo_re;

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
        .M_AXI_AWID   (sxg_awid),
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
        .M_AXI_WSTRB  (sxg_wstrb),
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
    // =========================================================================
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
        .M_AXI_AWBURST(sxt_awburst), .M_AXI_AWVALID(sxt_awvalid), .M_AXI_AWREADY(sxt_awready),
        .M_AXI_WDATA(sxt_wdata), .M_AXI_WSTRB(sxt_wstrb), .M_AXI_WLAST(sxt_wlast),
        .M_AXI_WVALID(sxt_wvalid), .M_AXI_WREADY(sxt_wready),
        .M_AXI_BRESP(sxt_bresp), .M_AXI_BVALID(sxt_bvalid), .M_AXI_BREADY(sxt_bready)
    );

endmodule