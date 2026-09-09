// ============================================================================
// kc705_ex_top.v — P5 KC705 范例工程胶合顶层（xc7k325tffg900-2）
// = kc705_ex_bd（MicroBlaze+MIG SODIMM+interconnect，参考 tv3h_bd 逐位移植）
//   + tv3_ip_core（加密 IP 内核，RTL 源码方式）
//   + sys_clk_p/n 200M 差分 → IBUFDS+BUFG → bd_i.sys_clk（替代自定义板 util_ds_buf）
//   + pixel_rst_n 同步器（照 stage3_hdmi_top 原样）
// IO 策略：SYSCLK/CPU_RESET 真锁（范例 XDC）；RGMII/SD/TMDS/UART/cam_pwr/vid taps
//   拉成顶层端口但留虚（UCIO-1/NSTD-1 降级 Warning），保留全部真实逻辑负载。
// ============================================================================
module kc705_ex_top (
    input  wire        sys_clk_p,        // 200MHz LVDS, AD12
    input  wire        sys_clk_n,        // AD11
    input  wire        rst_n,            // CPU_RESET 低有效, AB7
    // DDR3 SODIMM
    inout  [63:0]      DDR3_dq,
    inout  [7:0]       DDR3_dqs_n,
    inout  [7:0]       DDR3_dqs_p,
    output [13:0]      DDR3_addr,
    output [2:0]       DDR3_ba,
    output             DDR3_ras_n,
    output             DDR3_cas_n,
    output             DDR3_we_n,
    output             DDR3_reset_n,
    output [0:0]       DDR3_ck_p,
    output [0:0]       DDR3_ck_n,
    output [0:0]       DDR3_cke,
    output [0:0]       DDR3_cs_n,
    output [7:0]       DDR3_dm,
    output [0:0]       DDR3_odt,
    // 状态
    output wire        locked,
    output wire        calib_done,
    // UART
    input  wire        uart_rxd,
    output wire        uart_txd,
    // HDMI 输出（TMDS 差分；KC705 无 HDMI 连接器，留虚保留真实负载）
    output wire [2:0]  TMDS_DATA_P1,
    output wire [2:0]  TMDS_DATA_N1,
    output wire        TMDS_CLK_P1,
    output wire        TMDS_CLK_N1,
    output wire        HDMI_OUT_EN1,
    // IP3 并行视频 taps（pixel_clk 域；KC705 范例留虚）
    output wire [23:0] vid_rgb,
    output wire        vid_de,
    output wire        vid_hsync,
    output wire        vid_vsync,
    // GigE ETH1（RGMII；KC705 板载 PHY 非 RGMII 同序，范例留虚）
    input  wire        eth1_rxc,
    input  wire        eth1_rx_ctrl,
    input  wire [3:0]  eth1_rxd,
    output wire        eth1_txc,
    output wire        eth1_tx_ctrl,
    output wire [3:0]  eth1_txd,
    output wire        eth1_rstn,
    output wire        eth1_mdc,
    inout  wire        eth1_mdio,
    // 相机电源开关
    output wire        cam_pwr,
    // TF 卡槽（SPI 模式）
    output wire        sd_clk,
    output wire        sd_cs,
    output wire        sd_mosi,
    input  wire        sd_miso
);

    // ---- 200M 差分 → 单端 BUFG（KC705 SYSCLK；对应自定义板 util_ds_buf 前置） ----
    wire sys_clk_ibuf, sys_clk;
    IBUFDS ibufds_sys (.I(sys_clk_p), .IB(sys_clk_n), .O(sys_clk_ibuf));
    BUFG   bufg_sys   (.I(sys_clk_ibuf), .O(sys_clk));

    // ---- bd_i 输出时钟/复位 ----
    wire        clk_50;
    wire [0:0]  rst_50_n_w;
    wire        rst_50_n = rst_50_n_w[0];
    wire        pixel_clk, serial_clk, video_locked;
    wire        ui_clk, ui_rst_n;

    // ---- 视频像素域复位同步器（照 stage3_hdmi_top 原样） ----
    wire        pixel_rst_n;
    reg         vid_rst_r1, vid_rst_r2;
    always @(posedge pixel_clk or negedge rst_n) begin
        if (!rst_n) begin vid_rst_r1 <= 1'b0; vid_rst_r2 <= 1'b0; end
        else begin vid_rst_r1 <= 1'b1; vid_rst_r2 <= vid_rst_r1; end
    end
    assign pixel_rst_n = vid_rst_r2 & video_locked;

    // =========================================================================
    // bd_i ↔ tv3_ip_core 对接线网（与 stage3_hdmi_top 同名）
    // =========================================================================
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
    wire [31:0]  sxd_araddr;
    wire [7:0]   sxd_arlen;
    wire [2:0]   sxd_arsize;
    wire [1:0]   sxd_arburst;
    wire         sxd_arvalid, sxd_arready;
    wire [127:0] sxd_rdata;
    wire [1:0]   sxd_rresp;
    wire         sxd_rlast, sxd_rvalid, sxd_rready;
    wire [1:0]   sxg_awid;
    wire [31:0]  sxg_awaddr;
    wire [7:0]   sxg_awlen;
    wire [2:0]   sxg_awsize;
    wire [1:0]   sxg_awburst;
    wire         sxg_awvalid, sxg_awready;
    wire [127:0] sxg_wdata;
    wire [15:0]  sxg_wstrb;
    wire         sxg_wlast, sxg_wvalid, sxg_wready;
    wire [1:0]   sxg_bid;
    wire [1:0]   sxg_bresp;
    wire         sxg_bvalid, sxg_bready;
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
    wire [31:0]  mxp_araddr, mxp_awaddr, mxp_rdata, mxp_wdata;
    wire [3:0]   mxp_wstrb;
    wire         mxp_arvalid, mxp_awvalid, mxp_wvalid;
    wire         mxp_arready, mxp_awready, mxp_wready;
    wire         mxp_rvalid, mxp_bvalid, mxp_rready, mxp_bready;
    wire [1:0]   mxp_rresp, mxp_bresp;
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
    wire [31:0]  mxs_araddr, mxs_awaddr, mxs_rdata, mxs_wdata;
    wire [3:0]   mxs_wstrb;
    wire         mxs_arvalid, mxs_awvalid, mxs_wvalid;
    wire         mxs_arready, mxs_awready, mxs_wready;
    wire         mxs_rvalid, mxs_bvalid, mxs_rready, mxs_bready;
    wire [1:0]   mxs_rresp, mxs_bresp;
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
    wire [31:0]  mxt_araddr, mxt_awaddr, mxt_rdata, mxt_wdata;
    wire [3:0]   mxt_wstrb;
    wire         mxt_arvalid, mxt_awvalid, mxt_wvalid;
    wire         mxt_arready, mxt_awready, mxt_wready;
    wire         mxt_rvalid, mxt_bvalid, mxt_rready, mxt_bready;
    wire [1:0]   mxt_rresp, mxt_bresp;
    wire [31:0]  sxr_araddr;
    wire [7:0]   sxr_arlen;
    wire [2:0]   sxr_arsize;
    wire [1:0]   sxr_arburst;
    wire         sxr_arvalid, sxr_arready;
    wire [31:0]  sxr_rdata;
    wire [1:0]   sxr_rresp;
    wire         sxr_rlast, sxr_rvalid, sxr_rready;
    wire [31:0]  sxl_awaddr, sxl_wdata;
    wire         sxl_awvalid, sxl_awready, sxl_wvalid, sxl_wready;
    wire [1:0]   sxl_bresp;
    wire         sxl_bvalid;
    wire         tf_ok;

    // =========================================================================
    // BD：MicroBlaze 子系统 + MIG SODIMM + interconnect + 视频时钟
    // =========================================================================
    kc705_ex_bd_wrapper bd_i (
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
        .S_AXI_ENGINE_arqos  (4'b0000),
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
        // M_AXI_CFG（AXI 主出；lite 子集）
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
        // S_AXI_DISP（128b 从；只用读通道）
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
        // S_AXI_G2D（128b 从；只用写通道）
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
        // S_AXI_POOL + M_AXI_POOLCFG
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
        // S_AXI_SNAP + M_AXI_SNAPCFG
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
        // S_AXI_TOPK + M_AXI_TOPKCFG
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
        // S_AXI_ROMDMA（32b 只读）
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
        .S_AXI_ROMDMA_arqos  (4'b0000),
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
        // M5d-TFLOAD: S_AXI_TFLD（32b 只写）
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
        // MB 复位门控
        .tf_ok             (tf_ok)
    );

    // =========================================================================
    // 加密 IP 内核（tv3_ip_core）：与 stage3_hdmi_top 例化逐位一致
    // =========================================================================
    tv3_ip_core u_ip_core (
        .clk_50          (clk_50),
        .rst_50_n        (rst_50_n),
        .rst_n           (rst_n),
        .pixel_clk       (pixel_clk),
        .pixel_rst_n     (pixel_rst_n),
        .serial_clk      (serial_clk),
        .ui_clk          (ui_clk),
        .ui_rst_n        (ui_rst_n),
        .sxe_araddr      (sxe_araddr),
        .sxe_arlen       (sxe_arlen),
        .sxe_arsize      (sxe_arsize),
        .sxe_arburst     (sxe_arburst),
        .sxe_arvalid     (sxe_arvalid),
        .sxe_arready     (sxe_arready),
        .sxe_rdata       (sxe_rdata),
        .sxe_rresp       (sxe_rresp),
        .sxe_rlast       (sxe_rlast),
        .sxe_rvalid      (sxe_rvalid),
        .sxe_awaddr      (sxe_awaddr),
        .sxe_awlen       (sxe_awlen),
        .sxe_awsize      (sxe_awsize),
        .sxe_awburst     (sxe_awburst),
        .sxe_awvalid     (sxe_awvalid),
        .sxe_awready     (sxe_awready),
        .sxe_wdata       (sxe_wdata),
        .sxe_wstrb       (sxe_wstrb),
        .sxe_wlast       (sxe_wlast),
        .sxe_wvalid      (sxe_wvalid),
        .sxe_wready      (sxe_wready),
        .sxe_bresp       (sxe_bresp),
        .sxe_bvalid      (sxe_bvalid),
        .mxc_araddr      (mxc_araddr),
        .mxc_arvalid     (mxc_arvalid),
        .mxc_arready     (mxc_arready),
        .mxc_rdata       (mxc_rdata),
        .mxc_rresp       (mxc_rresp),
        .mxc_rvalid      (mxc_rvalid),
        .mxc_rready      (mxc_rready),
        .mxc_awaddr      (mxc_awaddr),
        .mxc_awvalid     (mxc_awvalid),
        .mxc_awready     (mxc_awready),
        .mxc_wdata       (mxc_wdata),
        .mxc_wstrb       (mxc_wstrb),
        .mxc_wvalid      (mxc_wvalid),
        .mxc_wready      (mxc_wready),
        .mxc_bresp       (mxc_bresp),
        .mxc_bvalid      (mxc_bvalid),
        .mxc_bready      (mxc_bready),
        .sxd_araddr      (sxd_araddr),
        .sxd_arlen       (sxd_arlen),
        .sxd_arsize      (sxd_arsize),
        .sxd_arburst     (sxd_arburst),
        .sxd_arvalid     (sxd_arvalid),
        .sxd_arready     (sxd_arready),
        .sxd_rdata       (sxd_rdata),
        .sxd_rresp       (sxd_rresp),
        .sxd_rlast       (sxd_rlast),
        .sxd_rvalid      (sxd_rvalid),
        .sxd_rready      (sxd_rready),
        .sxg_awid        (sxg_awid),
        .sxg_awaddr      (sxg_awaddr),
        .sxg_awlen       (sxg_awlen),
        .sxg_awsize      (sxg_awsize),
        .sxg_awburst     (sxg_awburst),
        .sxg_awvalid     (sxg_awvalid),
        .sxg_awready     (sxg_awready),
        .sxg_wdata       (sxg_wdata),
        .sxg_wstrb       (sxg_wstrb),
        .sxg_wlast       (sxg_wlast),
        .sxg_wvalid      (sxg_wvalid),
        .sxg_wready      (sxg_wready),
        .sxg_bid         (sxg_bid),
        .sxg_bresp       (sxg_bresp),
        .sxg_bvalid      (sxg_bvalid),
        .sxg_bready      (sxg_bready),
        .sxp_araddr      (sxp_araddr),
        .sxp_arlen       (sxp_arlen),
        .sxp_arsize      (sxp_arsize),
        .sxp_arburst     (sxp_arburst),
        .sxp_arvalid     (sxp_arvalid),
        .sxp_arready     (sxp_arready),
        .sxp_rdata       (sxp_rdata),
        .sxp_rresp       (sxp_rresp),
        .sxp_rlast       (sxp_rlast),
        .sxp_rvalid      (sxp_rvalid),
        .sxp_rready      (sxp_rready),
        .sxp_awaddr      (sxp_awaddr),
        .sxp_awlen       (sxp_awlen),
        .sxp_awsize      (sxp_awsize),
        .sxp_awburst     (sxp_awburst),
        .sxp_awvalid     (sxp_awvalid),
        .sxp_awready     (sxp_awready),
        .sxp_wdata       (sxp_wdata),
        .sxp_wstrb       (sxp_wstrb),
        .sxp_wlast       (sxp_wlast),
        .sxp_wvalid      (sxp_wvalid),
        .sxp_wready      (sxp_wready),
        .sxp_bresp       (sxp_bresp),
        .sxp_bvalid      (sxp_bvalid),
        .sxp_bready      (sxp_bready),
        .mxp_araddr      (mxp_araddr),
        .mxp_arvalid     (mxp_arvalid),
        .mxp_arready     (mxp_arready),
        .mxp_rdata       (mxp_rdata),
        .mxp_rresp       (mxp_rresp),
        .mxp_rvalid      (mxp_rvalid),
        .mxp_rready      (mxp_rready),
        .mxp_awaddr      (mxp_awaddr),
        .mxp_awvalid     (mxp_awvalid),
        .mxp_awready     (mxp_awready),
        .mxp_wdata       (mxp_wdata),
        .mxp_wstrb       (mxp_wstrb),
        .mxp_wvalid      (mxp_wvalid),
        .mxp_wready      (mxp_wready),
        .mxp_bresp       (mxp_bresp),
        .mxp_bvalid      (mxp_bvalid),
        .mxp_bready      (mxp_bready),
        .sxs_araddr      (sxs_araddr),
        .sxs_arlen       (sxs_arlen),
        .sxs_arsize      (sxs_arsize),
        .sxs_arburst     (sxs_arburst),
        .sxs_arvalid     (sxs_arvalid),
        .sxs_arready     (sxs_arready),
        .sxs_rdata       (sxs_rdata),
        .sxs_rresp       (sxs_rresp),
        .sxs_rlast       (sxs_rlast),
        .sxs_rvalid      (sxs_rvalid),
        .sxs_rready      (sxs_rready),
        .sxs_awaddr      (sxs_awaddr),
        .sxs_awlen       (sxs_awlen),
        .sxs_awsize      (sxs_awsize),
        .sxs_awburst     (sxs_awburst),
        .sxs_awvalid     (sxs_awvalid),
        .sxs_awready     (sxs_awready),
        .sxs_wdata       (sxs_wdata),
        .sxs_wstrb       (sxs_wstrb),
        .sxs_wlast       (sxs_wlast),
        .sxs_wvalid      (sxs_wvalid),
        .sxs_wready      (sxs_wready),
        .sxs_bresp       (sxs_bresp),
        .sxs_bvalid      (sxs_bvalid),
        .sxs_bready      (sxs_bready),
        .mxs_araddr      (mxs_araddr),
        .mxs_arvalid     (mxs_arvalid),
        .mxs_arready     (mxs_arready),
        .mxs_rdata       (mxs_rdata),
        .mxs_rresp       (mxs_rresp),
        .mxs_rvalid      (mxs_rvalid),
        .mxs_rready      (mxs_rready),
        .mxs_awaddr      (mxs_awaddr),
        .mxs_awvalid     (mxs_awvalid),
        .mxs_awready     (mxs_awready),
        .mxs_wdata       (mxs_wdata),
        .mxs_wstrb       (mxs_wstrb),
        .mxs_wvalid      (mxs_wvalid),
        .mxs_wready      (mxs_wready),
        .mxs_bresp       (mxs_bresp),
        .mxs_bvalid      (mxs_bvalid),
        .mxs_bready      (mxs_bready),
        .sxt_araddr      (sxt_araddr),
        .sxt_arlen       (sxt_arlen),
        .sxt_arsize      (sxt_arsize),
        .sxt_arburst     (sxt_arburst),
        .sxt_arvalid     (sxt_arvalid),
        .sxt_arready     (sxt_arready),
        .sxt_rdata       (sxt_rdata),
        .sxt_rresp       (sxt_rresp),
        .sxt_rlast       (sxt_rlast),
        .sxt_rvalid      (sxt_rvalid),
        .sxt_rready      (sxt_rready),
        .sxt_awaddr      (sxt_awaddr),
        .sxt_awlen       (sxt_awlen),
        .sxt_awsize      (sxt_awsize),
        .sxt_awburst     (sxt_awburst),
        .sxt_awvalid     (sxt_awvalid),
        .sxt_awready     (sxt_awready),
        .sxt_wdata       (sxt_wdata),
        .sxt_wstrb       (sxt_wstrb),
        .sxt_wlast       (sxt_wlast),
        .sxt_wvalid      (sxt_wvalid),
        .sxt_wready      (sxt_wready),
        .sxt_bresp       (sxt_bresp),
        .sxt_bvalid      (sxt_bvalid),
        .sxt_bready      (sxt_bready),
        .mxt_araddr      (mxt_araddr),
        .mxt_arvalid     (mxt_arvalid),
        .mxt_arready     (mxt_arready),
        .mxt_rdata       (mxt_rdata),
        .mxt_rresp       (mxt_rresp),
        .mxt_rvalid      (mxt_rvalid),
        .mxt_rready      (mxt_rready),
        .mxt_awaddr      (mxt_awaddr),
        .mxt_awvalid     (mxt_awvalid),
        .mxt_awready     (mxt_awready),
        .mxt_wdata       (mxt_wdata),
        .mxt_wstrb       (mxt_wstrb),
        .mxt_wvalid      (mxt_wvalid),
        .mxt_wready      (mxt_wready),
        .mxt_bresp       (mxt_bresp),
        .mxt_bvalid      (mxt_bvalid),
        .mxt_bready      (mxt_bready),
        .sxr_araddr      (sxr_araddr),
        .sxr_arlen       (sxr_arlen),
        .sxr_arsize      (sxr_arsize),
        .sxr_arburst     (sxr_arburst),
        .sxr_arvalid     (sxr_arvalid),
        .sxr_arready     (sxr_arready),
        .sxr_rdata       (sxr_rdata),
        .sxr_rresp       (sxr_rresp),
        .sxr_rlast       (sxr_rlast),
        .sxr_rvalid      (sxr_rvalid),
        .sxr_rready      (sxr_rready),
        .sxl_awaddr      (sxl_awaddr),
        .sxl_awvalid     (sxl_awvalid),
        .sxl_awready     (sxl_awready),
        .sxl_wdata       (sxl_wdata),
        .sxl_wvalid      (sxl_wvalid),
        .sxl_wready      (sxl_wready),
        .sxl_bresp       (sxl_bresp),
        .sxl_bvalid      (sxl_bvalid),
        .tf_ok           (tf_ok),
        .eth1_rxc        (eth1_rxc),
        .eth1_rx_ctrl    (eth1_rx_ctrl),
        .eth1_rxd        (eth1_rxd),
        .eth1_txc        (eth1_txc),
        .eth1_tx_ctrl    (eth1_tx_ctrl),
        .eth1_txd        (eth1_txd),
        .eth1_rstn       (eth1_rstn),
        .eth1_mdc        (eth1_mdc),
        .eth1_mdio       (eth1_mdio),
        .cam_pwr         (cam_pwr),
        .sd_clk          (sd_clk),
        .sd_cs           (sd_cs),
        .sd_mosi         (sd_mosi),
        .sd_miso         (sd_miso),
        .TMDS_DATA_P     (TMDS_DATA_P1),
        .TMDS_DATA_N     (TMDS_DATA_N1),
        .TMDS_CLK_P      (TMDS_CLK_P1),
        .TMDS_CLK_N      (TMDS_CLK_N1),
        .HDMI_OUT_EN     (HDMI_OUT_EN1),
        .vid_rgb         (vid_rgb),
        .vid_de          (vid_de),
        .vid_hsync       (vid_hsync),
        .vid_vsync       (vid_vsync)
    );

endmodule
