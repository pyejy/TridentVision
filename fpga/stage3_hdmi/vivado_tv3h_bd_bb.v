// ============================================================================
// vivado_tv3h_bd_bb.v — tv3h_bd 黑盒桩（gen_bd_blackbox.py 自动生成，勿手改）
// 仅供 check_elab_ip3.tcl 综合前 elab 使用：端口声明与 BD 生成物 synth/tv3h_bd.v
// 逐字一致，内部为空（output 悬空，elab 阶段不致命）。不进工程、不参与综合。
// ============================================================================
`timescale 1 ps / 1 ps

module tv3h_bd
   (DDR3_addr,
    DDR3_ba,
    DDR3_cas_n,
    DDR3_ck_n,
    DDR3_ck_p,
    DDR3_cke,
    DDR3_cs_n,
    DDR3_dm,
    DDR3_dq,
    DDR3_dqs_n,
    DDR3_dqs_p,
    DDR3_odt,
    DDR3_ras_n,
    DDR3_reset_n,
    DDR3_we_n,
    M_AXI_CFG_araddr,
    M_AXI_CFG_arburst,
    M_AXI_CFG_arcache,
    M_AXI_CFG_arlen,
    M_AXI_CFG_arlock,
    M_AXI_CFG_arprot,
    M_AXI_CFG_arqos,
    M_AXI_CFG_arready,
    M_AXI_CFG_arregion,
    M_AXI_CFG_arsize,
    M_AXI_CFG_arvalid,
    M_AXI_CFG_awaddr,
    M_AXI_CFG_awburst,
    M_AXI_CFG_awcache,
    M_AXI_CFG_awlen,
    M_AXI_CFG_awlock,
    M_AXI_CFG_awprot,
    M_AXI_CFG_awqos,
    M_AXI_CFG_awready,
    M_AXI_CFG_awregion,
    M_AXI_CFG_awsize,
    M_AXI_CFG_awvalid,
    M_AXI_CFG_bready,
    M_AXI_CFG_bresp,
    M_AXI_CFG_bvalid,
    M_AXI_CFG_rdata,
    M_AXI_CFG_rlast,
    M_AXI_CFG_rready,
    M_AXI_CFG_rresp,
    M_AXI_CFG_rvalid,
    M_AXI_CFG_wdata,
    M_AXI_CFG_wlast,
    M_AXI_CFG_wready,
    M_AXI_CFG_wstrb,
    M_AXI_CFG_wvalid,
    M_AXI_POOLCFG_araddr,
    M_AXI_POOLCFG_arburst,
    M_AXI_POOLCFG_arcache,
    M_AXI_POOLCFG_arlen,
    M_AXI_POOLCFG_arlock,
    M_AXI_POOLCFG_arprot,
    M_AXI_POOLCFG_arqos,
    M_AXI_POOLCFG_arready,
    M_AXI_POOLCFG_arregion,
    M_AXI_POOLCFG_arsize,
    M_AXI_POOLCFG_arvalid,
    M_AXI_POOLCFG_awaddr,
    M_AXI_POOLCFG_awburst,
    M_AXI_POOLCFG_awcache,
    M_AXI_POOLCFG_awlen,
    M_AXI_POOLCFG_awlock,
    M_AXI_POOLCFG_awprot,
    M_AXI_POOLCFG_awqos,
    M_AXI_POOLCFG_awready,
    M_AXI_POOLCFG_awregion,
    M_AXI_POOLCFG_awsize,
    M_AXI_POOLCFG_awvalid,
    M_AXI_POOLCFG_bready,
    M_AXI_POOLCFG_bresp,
    M_AXI_POOLCFG_bvalid,
    M_AXI_POOLCFG_rdata,
    M_AXI_POOLCFG_rlast,
    M_AXI_POOLCFG_rready,
    M_AXI_POOLCFG_rresp,
    M_AXI_POOLCFG_rvalid,
    M_AXI_POOLCFG_wdata,
    M_AXI_POOLCFG_wlast,
    M_AXI_POOLCFG_wready,
    M_AXI_POOLCFG_wstrb,
    M_AXI_POOLCFG_wvalid,
    M_AXI_SNAPCFG_araddr,
    M_AXI_SNAPCFG_arburst,
    M_AXI_SNAPCFG_arcache,
    M_AXI_SNAPCFG_arlen,
    M_AXI_SNAPCFG_arlock,
    M_AXI_SNAPCFG_arprot,
    M_AXI_SNAPCFG_arqos,
    M_AXI_SNAPCFG_arready,
    M_AXI_SNAPCFG_arregion,
    M_AXI_SNAPCFG_arsize,
    M_AXI_SNAPCFG_arvalid,
    M_AXI_SNAPCFG_awaddr,
    M_AXI_SNAPCFG_awburst,
    M_AXI_SNAPCFG_awcache,
    M_AXI_SNAPCFG_awlen,
    M_AXI_SNAPCFG_awlock,
    M_AXI_SNAPCFG_awprot,
    M_AXI_SNAPCFG_awqos,
    M_AXI_SNAPCFG_awready,
    M_AXI_SNAPCFG_awregion,
    M_AXI_SNAPCFG_awsize,
    M_AXI_SNAPCFG_awvalid,
    M_AXI_SNAPCFG_bready,
    M_AXI_SNAPCFG_bresp,
    M_AXI_SNAPCFG_bvalid,
    M_AXI_SNAPCFG_rdata,
    M_AXI_SNAPCFG_rlast,
    M_AXI_SNAPCFG_rready,
    M_AXI_SNAPCFG_rresp,
    M_AXI_SNAPCFG_rvalid,
    M_AXI_SNAPCFG_wdata,
    M_AXI_SNAPCFG_wlast,
    M_AXI_SNAPCFG_wready,
    M_AXI_SNAPCFG_wstrb,
    M_AXI_SNAPCFG_wvalid,
    M_AXI_TOPKCFG_araddr,
    M_AXI_TOPKCFG_arburst,
    M_AXI_TOPKCFG_arcache,
    M_AXI_TOPKCFG_arlen,
    M_AXI_TOPKCFG_arlock,
    M_AXI_TOPKCFG_arprot,
    M_AXI_TOPKCFG_arqos,
    M_AXI_TOPKCFG_arready,
    M_AXI_TOPKCFG_arregion,
    M_AXI_TOPKCFG_arsize,
    M_AXI_TOPKCFG_arvalid,
    M_AXI_TOPKCFG_awaddr,
    M_AXI_TOPKCFG_awburst,
    M_AXI_TOPKCFG_awcache,
    M_AXI_TOPKCFG_awlen,
    M_AXI_TOPKCFG_awlock,
    M_AXI_TOPKCFG_awprot,
    M_AXI_TOPKCFG_awqos,
    M_AXI_TOPKCFG_awready,
    M_AXI_TOPKCFG_awregion,
    M_AXI_TOPKCFG_awsize,
    M_AXI_TOPKCFG_awvalid,
    M_AXI_TOPKCFG_bready,
    M_AXI_TOPKCFG_bresp,
    M_AXI_TOPKCFG_bvalid,
    M_AXI_TOPKCFG_rdata,
    M_AXI_TOPKCFG_rlast,
    M_AXI_TOPKCFG_rready,
    M_AXI_TOPKCFG_rresp,
    M_AXI_TOPKCFG_rvalid,
    M_AXI_TOPKCFG_wdata,
    M_AXI_TOPKCFG_wlast,
    M_AXI_TOPKCFG_wready,
    M_AXI_TOPKCFG_wstrb,
    M_AXI_TOPKCFG_wvalid,
    S_AXI_DISP_araddr,
    S_AXI_DISP_arburst,
    S_AXI_DISP_arcache,
    S_AXI_DISP_arid,
    S_AXI_DISP_arlen,
    S_AXI_DISP_arlock,
    S_AXI_DISP_arprot,
    S_AXI_DISP_arqos,
    S_AXI_DISP_arready,
    S_AXI_DISP_arsize,
    S_AXI_DISP_arvalid,
    S_AXI_DISP_awaddr,
    S_AXI_DISP_awburst,
    S_AXI_DISP_awcache,
    S_AXI_DISP_awid,
    S_AXI_DISP_awlen,
    S_AXI_DISP_awlock,
    S_AXI_DISP_awprot,
    S_AXI_DISP_awqos,
    S_AXI_DISP_awready,
    S_AXI_DISP_awsize,
    S_AXI_DISP_awvalid,
    S_AXI_DISP_bid,
    S_AXI_DISP_bready,
    S_AXI_DISP_bresp,
    S_AXI_DISP_bvalid,
    S_AXI_DISP_rdata,
    S_AXI_DISP_rid,
    S_AXI_DISP_rlast,
    S_AXI_DISP_rready,
    S_AXI_DISP_rresp,
    S_AXI_DISP_rvalid,
    S_AXI_DISP_wdata,
    S_AXI_DISP_wlast,
    S_AXI_DISP_wready,
    S_AXI_DISP_wstrb,
    S_AXI_DISP_wvalid,
    S_AXI_ENGINE_araddr,
    S_AXI_ENGINE_arburst,
    S_AXI_ENGINE_arcache,
    S_AXI_ENGINE_arid,
    S_AXI_ENGINE_arlen,
    S_AXI_ENGINE_arlock,
    S_AXI_ENGINE_arprot,
    S_AXI_ENGINE_arqos,
    S_AXI_ENGINE_arready,
    S_AXI_ENGINE_arsize,
    S_AXI_ENGINE_arvalid,
    S_AXI_ENGINE_awaddr,
    S_AXI_ENGINE_awburst,
    S_AXI_ENGINE_awcache,
    S_AXI_ENGINE_awid,
    S_AXI_ENGINE_awlen,
    S_AXI_ENGINE_awlock,
    S_AXI_ENGINE_awprot,
    S_AXI_ENGINE_awqos,
    S_AXI_ENGINE_awready,
    S_AXI_ENGINE_awsize,
    S_AXI_ENGINE_awvalid,
    S_AXI_ENGINE_bid,
    S_AXI_ENGINE_bready,
    S_AXI_ENGINE_bresp,
    S_AXI_ENGINE_bvalid,
    S_AXI_ENGINE_rdata,
    S_AXI_ENGINE_rid,
    S_AXI_ENGINE_rlast,
    S_AXI_ENGINE_rready,
    S_AXI_ENGINE_rresp,
    S_AXI_ENGINE_rvalid,
    S_AXI_ENGINE_wdata,
    S_AXI_ENGINE_wlast,
    S_AXI_ENGINE_wready,
    S_AXI_ENGINE_wstrb,
    S_AXI_ENGINE_wvalid,
    S_AXI_G2D_araddr,
    S_AXI_G2D_arburst,
    S_AXI_G2D_arcache,
    S_AXI_G2D_arid,
    S_AXI_G2D_arlen,
    S_AXI_G2D_arlock,
    S_AXI_G2D_arprot,
    S_AXI_G2D_arqos,
    S_AXI_G2D_arready,
    S_AXI_G2D_arsize,
    S_AXI_G2D_arvalid,
    S_AXI_G2D_awaddr,
    S_AXI_G2D_awburst,
    S_AXI_G2D_awcache,
    S_AXI_G2D_awid,
    S_AXI_G2D_awlen,
    S_AXI_G2D_awlock,
    S_AXI_G2D_awprot,
    S_AXI_G2D_awqos,
    S_AXI_G2D_awready,
    S_AXI_G2D_awsize,
    S_AXI_G2D_awvalid,
    S_AXI_G2D_bid,
    S_AXI_G2D_bready,
    S_AXI_G2D_bresp,
    S_AXI_G2D_bvalid,
    S_AXI_G2D_rdata,
    S_AXI_G2D_rid,
    S_AXI_G2D_rlast,
    S_AXI_G2D_rready,
    S_AXI_G2D_rresp,
    S_AXI_G2D_rvalid,
    S_AXI_G2D_wdata,
    S_AXI_G2D_wlast,
    S_AXI_G2D_wready,
    S_AXI_G2D_wstrb,
    S_AXI_G2D_wvalid,
    S_AXI_POOL_araddr,
    S_AXI_POOL_arburst,
    S_AXI_POOL_arcache,
    S_AXI_POOL_arid,
    S_AXI_POOL_arlen,
    S_AXI_POOL_arlock,
    S_AXI_POOL_arprot,
    S_AXI_POOL_arqos,
    S_AXI_POOL_arready,
    S_AXI_POOL_arsize,
    S_AXI_POOL_arvalid,
    S_AXI_POOL_awaddr,
    S_AXI_POOL_awburst,
    S_AXI_POOL_awcache,
    S_AXI_POOL_awid,
    S_AXI_POOL_awlen,
    S_AXI_POOL_awlock,
    S_AXI_POOL_awprot,
    S_AXI_POOL_awqos,
    S_AXI_POOL_awready,
    S_AXI_POOL_awsize,
    S_AXI_POOL_awvalid,
    S_AXI_POOL_bid,
    S_AXI_POOL_bready,
    S_AXI_POOL_bresp,
    S_AXI_POOL_bvalid,
    S_AXI_POOL_rdata,
    S_AXI_POOL_rid,
    S_AXI_POOL_rlast,
    S_AXI_POOL_rready,
    S_AXI_POOL_rresp,
    S_AXI_POOL_rvalid,
    S_AXI_POOL_wdata,
    S_AXI_POOL_wlast,
    S_AXI_POOL_wready,
    S_AXI_POOL_wstrb,
    S_AXI_POOL_wvalid,
    S_AXI_ROMDMA_araddr,
    S_AXI_ROMDMA_arburst,
    S_AXI_ROMDMA_arcache,
    S_AXI_ROMDMA_arid,
    S_AXI_ROMDMA_arlen,
    S_AXI_ROMDMA_arlock,
    S_AXI_ROMDMA_arprot,
    S_AXI_ROMDMA_arqos,
    S_AXI_ROMDMA_arready,
    S_AXI_ROMDMA_arsize,
    S_AXI_ROMDMA_arvalid,
    S_AXI_ROMDMA_awaddr,
    S_AXI_ROMDMA_awburst,
    S_AXI_ROMDMA_awcache,
    S_AXI_ROMDMA_awid,
    S_AXI_ROMDMA_awlen,
    S_AXI_ROMDMA_awlock,
    S_AXI_ROMDMA_awprot,
    S_AXI_ROMDMA_awqos,
    S_AXI_ROMDMA_awready,
    S_AXI_ROMDMA_awsize,
    S_AXI_ROMDMA_awvalid,
    S_AXI_ROMDMA_bid,
    S_AXI_ROMDMA_bready,
    S_AXI_ROMDMA_bresp,
    S_AXI_ROMDMA_bvalid,
    S_AXI_ROMDMA_rdata,
    S_AXI_ROMDMA_rid,
    S_AXI_ROMDMA_rlast,
    S_AXI_ROMDMA_rready,
    S_AXI_ROMDMA_rresp,
    S_AXI_ROMDMA_rvalid,
    S_AXI_ROMDMA_wdata,
    S_AXI_ROMDMA_wlast,
    S_AXI_ROMDMA_wready,
    S_AXI_ROMDMA_wstrb,
    S_AXI_ROMDMA_wvalid,
    S_AXI_SNAP_araddr,
    S_AXI_SNAP_arburst,
    S_AXI_SNAP_arcache,
    S_AXI_SNAP_arid,
    S_AXI_SNAP_arlen,
    S_AXI_SNAP_arlock,
    S_AXI_SNAP_arprot,
    S_AXI_SNAP_arqos,
    S_AXI_SNAP_arready,
    S_AXI_SNAP_arsize,
    S_AXI_SNAP_arvalid,
    S_AXI_SNAP_awaddr,
    S_AXI_SNAP_awburst,
    S_AXI_SNAP_awcache,
    S_AXI_SNAP_awid,
    S_AXI_SNAP_awlen,
    S_AXI_SNAP_awlock,
    S_AXI_SNAP_awprot,
    S_AXI_SNAP_awqos,
    S_AXI_SNAP_awready,
    S_AXI_SNAP_awsize,
    S_AXI_SNAP_awvalid,
    S_AXI_SNAP_bid,
    S_AXI_SNAP_bready,
    S_AXI_SNAP_bresp,
    S_AXI_SNAP_bvalid,
    S_AXI_SNAP_rdata,
    S_AXI_SNAP_rid,
    S_AXI_SNAP_rlast,
    S_AXI_SNAP_rready,
    S_AXI_SNAP_rresp,
    S_AXI_SNAP_rvalid,
    S_AXI_SNAP_wdata,
    S_AXI_SNAP_wlast,
    S_AXI_SNAP_wready,
    S_AXI_SNAP_wstrb,
    S_AXI_SNAP_wvalid,
    S_AXI_TFLD_araddr,
    S_AXI_TFLD_arburst,
    S_AXI_TFLD_arcache,
    S_AXI_TFLD_arid,
    S_AXI_TFLD_arlen,
    S_AXI_TFLD_arlock,
    S_AXI_TFLD_arprot,
    S_AXI_TFLD_arqos,
    S_AXI_TFLD_arready,
    S_AXI_TFLD_arsize,
    S_AXI_TFLD_arvalid,
    S_AXI_TFLD_awaddr,
    S_AXI_TFLD_awburst,
    S_AXI_TFLD_awcache,
    S_AXI_TFLD_awid,
    S_AXI_TFLD_awlen,
    S_AXI_TFLD_awlock,
    S_AXI_TFLD_awprot,
    S_AXI_TFLD_awqos,
    S_AXI_TFLD_awready,
    S_AXI_TFLD_awsize,
    S_AXI_TFLD_awvalid,
    S_AXI_TFLD_bid,
    S_AXI_TFLD_bready,
    S_AXI_TFLD_bresp,
    S_AXI_TFLD_bvalid,
    S_AXI_TFLD_rdata,
    S_AXI_TFLD_rid,
    S_AXI_TFLD_rlast,
    S_AXI_TFLD_rready,
    S_AXI_TFLD_rresp,
    S_AXI_TFLD_rvalid,
    S_AXI_TFLD_wdata,
    S_AXI_TFLD_wlast,
    S_AXI_TFLD_wready,
    S_AXI_TFLD_wstrb,
    S_AXI_TFLD_wvalid,
    S_AXI_TOPK_araddr,
    S_AXI_TOPK_arburst,
    S_AXI_TOPK_arcache,
    S_AXI_TOPK_arid,
    S_AXI_TOPK_arlen,
    S_AXI_TOPK_arlock,
    S_AXI_TOPK_arprot,
    S_AXI_TOPK_arqos,
    S_AXI_TOPK_arready,
    S_AXI_TOPK_arsize,
    S_AXI_TOPK_arvalid,
    S_AXI_TOPK_awaddr,
    S_AXI_TOPK_awburst,
    S_AXI_TOPK_awcache,
    S_AXI_TOPK_awid,
    S_AXI_TOPK_awlen,
    S_AXI_TOPK_awlock,
    S_AXI_TOPK_awprot,
    S_AXI_TOPK_awqos,
    S_AXI_TOPK_awready,
    S_AXI_TOPK_awsize,
    S_AXI_TOPK_awvalid,
    S_AXI_TOPK_bid,
    S_AXI_TOPK_bready,
    S_AXI_TOPK_bresp,
    S_AXI_TOPK_bvalid,
    S_AXI_TOPK_rdata,
    S_AXI_TOPK_rid,
    S_AXI_TOPK_rlast,
    S_AXI_TOPK_rready,
    S_AXI_TOPK_rresp,
    S_AXI_TOPK_rvalid,
    S_AXI_TOPK_wdata,
    S_AXI_TOPK_wlast,
    S_AXI_TOPK_wready,
    S_AXI_TOPK_wstrb,
    S_AXI_TOPK_wvalid,
    calib_done,
    clk_50,
    locked,
    pixel_clk,
    rst_50_n,
    rst_n,
    serial_clk,
    sys_clk,
    tf_ok,
    uart_rxd,
    uart_txd,
    ui_clk,
    ui_rst_n,
    video_locked);
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 ADDR" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME DDR3, AXI_ARBITRATION_SCHEME TDM, BURST_LENGTH 8, CAN_DEBUG false, CAS_LATENCY 11, CAS_WRITE_LATENCY 11, CS_ENABLED true, DATA_MASK_ENABLED true, DATA_WIDTH 8, MEMORY_TYPE COMPONENTS, MEM_ADDR_MAP ROW_COLUMN_BANK, SLOT Single, TIMEPERIOD_PS 1250" *) output [14:0]DDR3_addr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 BA" *) output [2:0]DDR3_ba;
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 CAS_N" *) output DDR3_cas_n;
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 CK_N" *) output [0:0]DDR3_ck_n;
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 CK_P" *) output [0:0]DDR3_ck_p;
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 CKE" *) output [0:0]DDR3_cke;
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 CS_N" *) output [0:0]DDR3_cs_n;
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 DM" *) output [3:0]DDR3_dm;
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 DQ" *) inout [31:0]DDR3_dq;
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 DQS_N" *) inout [3:0]DDR3_dqs_n;
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 DQS_P" *) inout [3:0]DDR3_dqs_p;
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 ODT" *) output [0:0]DDR3_odt;
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 RAS_N" *) output DDR3_ras_n;
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 RESET_N" *) output DDR3_reset_n;
  (* X_INTERFACE_INFO = "xilinx.com:interface:ddrx:1.0 DDR3 WE_N" *) output DDR3_we_n;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG ARADDR" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXI_CFG, ADDR_WIDTH 32, ARUSER_WIDTH 0, AWUSER_WIDTH 0, BUSER_WIDTH 0, DATA_WIDTH 32, FREQ_HZ 75000000, HAS_BRESP 1, HAS_BURST 1, HAS_CACHE 1, HAS_LOCK 1, HAS_PROT 1, HAS_QOS 1, HAS_REGION 0, HAS_RRESP 1, HAS_WSTRB 1, ID_WIDTH 0, INSERT_VIP 0, MAX_BURST_LENGTH 256, NUM_READ_OUTSTANDING 2, NUM_READ_THREADS 1, NUM_WRITE_OUTSTANDING 2, NUM_WRITE_THREADS 1, PHASE 0.0, PROTOCOL AXI4, READ_WRITE_MODE READ_WRITE, RUSER_BITS_PER_BYTE 0, RUSER_WIDTH 0, SUPPORTS_NARROW_BURST 1, WUSER_BITS_PER_BYTE 0, WUSER_WIDTH 0" *) output [31:0]M_AXI_CFG_araddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG ARBURST" *) output [1:0]M_AXI_CFG_arburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG ARCACHE" *) output [3:0]M_AXI_CFG_arcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG ARLEN" *) output [7:0]M_AXI_CFG_arlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG ARLOCK" *) output [0:0]M_AXI_CFG_arlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG ARPROT" *) output [2:0]M_AXI_CFG_arprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG ARQOS" *) output [3:0]M_AXI_CFG_arqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG ARREADY" *) input M_AXI_CFG_arready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG ARREGION" *) output [3:0]M_AXI_CFG_arregion;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG ARSIZE" *) output [2:0]M_AXI_CFG_arsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG ARVALID" *) output M_AXI_CFG_arvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG AWADDR" *) output [31:0]M_AXI_CFG_awaddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG AWBURST" *) output [1:0]M_AXI_CFG_awburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG AWCACHE" *) output [3:0]M_AXI_CFG_awcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG AWLEN" *) output [7:0]M_AXI_CFG_awlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG AWLOCK" *) output [0:0]M_AXI_CFG_awlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG AWPROT" *) output [2:0]M_AXI_CFG_awprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG AWQOS" *) output [3:0]M_AXI_CFG_awqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG AWREADY" *) input M_AXI_CFG_awready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG AWREGION" *) output [3:0]M_AXI_CFG_awregion;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG AWSIZE" *) output [2:0]M_AXI_CFG_awsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG AWVALID" *) output M_AXI_CFG_awvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG BREADY" *) output M_AXI_CFG_bready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG BRESP" *) input [1:0]M_AXI_CFG_bresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG BVALID" *) input M_AXI_CFG_bvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG RDATA" *) input [31:0]M_AXI_CFG_rdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG RLAST" *) input M_AXI_CFG_rlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG RREADY" *) output M_AXI_CFG_rready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG RRESP" *) input [1:0]M_AXI_CFG_rresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG RVALID" *) input M_AXI_CFG_rvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG WDATA" *) output [31:0]M_AXI_CFG_wdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG WLAST" *) output M_AXI_CFG_wlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG WREADY" *) input M_AXI_CFG_wready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG WSTRB" *) output [3:0]M_AXI_CFG_wstrb;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_CFG WVALID" *) output M_AXI_CFG_wvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG ARADDR" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXI_POOLCFG, ADDR_WIDTH 32, ARUSER_WIDTH 0, AWUSER_WIDTH 0, BUSER_WIDTH 0, DATA_WIDTH 32, FREQ_HZ 75000000, HAS_BRESP 1, HAS_BURST 1, HAS_CACHE 1, HAS_LOCK 1, HAS_PROT 1, HAS_QOS 1, HAS_REGION 0, HAS_RRESP 1, HAS_WSTRB 1, ID_WIDTH 0, INSERT_VIP 0, MAX_BURST_LENGTH 256, NUM_READ_OUTSTANDING 2, NUM_READ_THREADS 1, NUM_WRITE_OUTSTANDING 2, NUM_WRITE_THREADS 1, PHASE 0.0, PROTOCOL AXI4, READ_WRITE_MODE READ_WRITE, RUSER_BITS_PER_BYTE 0, RUSER_WIDTH 0, SUPPORTS_NARROW_BURST 1, WUSER_BITS_PER_BYTE 0, WUSER_WIDTH 0" *) output [31:0]M_AXI_POOLCFG_araddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG ARBURST" *) output [1:0]M_AXI_POOLCFG_arburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG ARCACHE" *) output [3:0]M_AXI_POOLCFG_arcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG ARLEN" *) output [7:0]M_AXI_POOLCFG_arlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG ARLOCK" *) output [0:0]M_AXI_POOLCFG_arlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG ARPROT" *) output [2:0]M_AXI_POOLCFG_arprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG ARQOS" *) output [3:0]M_AXI_POOLCFG_arqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG ARREADY" *) input M_AXI_POOLCFG_arready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG ARREGION" *) output [3:0]M_AXI_POOLCFG_arregion;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG ARSIZE" *) output [2:0]M_AXI_POOLCFG_arsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG ARVALID" *) output M_AXI_POOLCFG_arvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG AWADDR" *) output [31:0]M_AXI_POOLCFG_awaddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG AWBURST" *) output [1:0]M_AXI_POOLCFG_awburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG AWCACHE" *) output [3:0]M_AXI_POOLCFG_awcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG AWLEN" *) output [7:0]M_AXI_POOLCFG_awlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG AWLOCK" *) output [0:0]M_AXI_POOLCFG_awlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG AWPROT" *) output [2:0]M_AXI_POOLCFG_awprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG AWQOS" *) output [3:0]M_AXI_POOLCFG_awqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG AWREADY" *) input M_AXI_POOLCFG_awready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG AWREGION" *) output [3:0]M_AXI_POOLCFG_awregion;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG AWSIZE" *) output [2:0]M_AXI_POOLCFG_awsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG AWVALID" *) output M_AXI_POOLCFG_awvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG BREADY" *) output M_AXI_POOLCFG_bready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG BRESP" *) input [1:0]M_AXI_POOLCFG_bresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG BVALID" *) input M_AXI_POOLCFG_bvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG RDATA" *) input [31:0]M_AXI_POOLCFG_rdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG RLAST" *) input M_AXI_POOLCFG_rlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG RREADY" *) output M_AXI_POOLCFG_rready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG RRESP" *) input [1:0]M_AXI_POOLCFG_rresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG RVALID" *) input M_AXI_POOLCFG_rvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG WDATA" *) output [31:0]M_AXI_POOLCFG_wdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG WLAST" *) output M_AXI_POOLCFG_wlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG WREADY" *) input M_AXI_POOLCFG_wready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG WSTRB" *) output [3:0]M_AXI_POOLCFG_wstrb;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_POOLCFG WVALID" *) output M_AXI_POOLCFG_wvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG ARADDR" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXI_SNAPCFG, ADDR_WIDTH 32, ARUSER_WIDTH 0, AWUSER_WIDTH 0, BUSER_WIDTH 0, DATA_WIDTH 32, FREQ_HZ 75000000, HAS_BRESP 1, HAS_BURST 1, HAS_CACHE 1, HAS_LOCK 1, HAS_PROT 1, HAS_QOS 1, HAS_REGION 0, HAS_RRESP 1, HAS_WSTRB 1, ID_WIDTH 0, INSERT_VIP 0, MAX_BURST_LENGTH 256, NUM_READ_OUTSTANDING 2, NUM_READ_THREADS 1, NUM_WRITE_OUTSTANDING 2, NUM_WRITE_THREADS 1, PHASE 0.0, PROTOCOL AXI4, READ_WRITE_MODE READ_WRITE, RUSER_BITS_PER_BYTE 0, RUSER_WIDTH 0, SUPPORTS_NARROW_BURST 1, WUSER_BITS_PER_BYTE 0, WUSER_WIDTH 0" *) output [31:0]M_AXI_SNAPCFG_araddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG ARBURST" *) output [1:0]M_AXI_SNAPCFG_arburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG ARCACHE" *) output [3:0]M_AXI_SNAPCFG_arcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG ARLEN" *) output [7:0]M_AXI_SNAPCFG_arlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG ARLOCK" *) output [0:0]M_AXI_SNAPCFG_arlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG ARPROT" *) output [2:0]M_AXI_SNAPCFG_arprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG ARQOS" *) output [3:0]M_AXI_SNAPCFG_arqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG ARREADY" *) input M_AXI_SNAPCFG_arready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG ARREGION" *) output [3:0]M_AXI_SNAPCFG_arregion;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG ARSIZE" *) output [2:0]M_AXI_SNAPCFG_arsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG ARVALID" *) output M_AXI_SNAPCFG_arvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG AWADDR" *) output [31:0]M_AXI_SNAPCFG_awaddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG AWBURST" *) output [1:0]M_AXI_SNAPCFG_awburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG AWCACHE" *) output [3:0]M_AXI_SNAPCFG_awcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG AWLEN" *) output [7:0]M_AXI_SNAPCFG_awlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG AWLOCK" *) output [0:0]M_AXI_SNAPCFG_awlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG AWPROT" *) output [2:0]M_AXI_SNAPCFG_awprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG AWQOS" *) output [3:0]M_AXI_SNAPCFG_awqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG AWREADY" *) input M_AXI_SNAPCFG_awready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG AWREGION" *) output [3:0]M_AXI_SNAPCFG_awregion;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG AWSIZE" *) output [2:0]M_AXI_SNAPCFG_awsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG AWVALID" *) output M_AXI_SNAPCFG_awvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG BREADY" *) output M_AXI_SNAPCFG_bready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG BRESP" *) input [1:0]M_AXI_SNAPCFG_bresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG BVALID" *) input M_AXI_SNAPCFG_bvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG RDATA" *) input [31:0]M_AXI_SNAPCFG_rdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG RLAST" *) input M_AXI_SNAPCFG_rlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG RREADY" *) output M_AXI_SNAPCFG_rready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG RRESP" *) input [1:0]M_AXI_SNAPCFG_rresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG RVALID" *) input M_AXI_SNAPCFG_rvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG WDATA" *) output [31:0]M_AXI_SNAPCFG_wdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG WLAST" *) output M_AXI_SNAPCFG_wlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG WREADY" *) input M_AXI_SNAPCFG_wready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG WSTRB" *) output [3:0]M_AXI_SNAPCFG_wstrb;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_SNAPCFG WVALID" *) output M_AXI_SNAPCFG_wvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG ARADDR" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXI_TOPKCFG, ADDR_WIDTH 32, ARUSER_WIDTH 0, AWUSER_WIDTH 0, BUSER_WIDTH 0, DATA_WIDTH 32, FREQ_HZ 75000000, HAS_BRESP 1, HAS_BURST 1, HAS_CACHE 1, HAS_LOCK 1, HAS_PROT 1, HAS_QOS 1, HAS_REGION 0, HAS_RRESP 1, HAS_WSTRB 1, ID_WIDTH 0, INSERT_VIP 0, MAX_BURST_LENGTH 256, NUM_READ_OUTSTANDING 2, NUM_READ_THREADS 1, NUM_WRITE_OUTSTANDING 2, NUM_WRITE_THREADS 1, PHASE 0.0, PROTOCOL AXI4, READ_WRITE_MODE READ_WRITE, RUSER_BITS_PER_BYTE 0, RUSER_WIDTH 0, SUPPORTS_NARROW_BURST 1, WUSER_BITS_PER_BYTE 0, WUSER_WIDTH 0" *) output [31:0]M_AXI_TOPKCFG_araddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG ARBURST" *) output [1:0]M_AXI_TOPKCFG_arburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG ARCACHE" *) output [3:0]M_AXI_TOPKCFG_arcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG ARLEN" *) output [7:0]M_AXI_TOPKCFG_arlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG ARLOCK" *) output [0:0]M_AXI_TOPKCFG_arlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG ARPROT" *) output [2:0]M_AXI_TOPKCFG_arprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG ARQOS" *) output [3:0]M_AXI_TOPKCFG_arqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG ARREADY" *) input M_AXI_TOPKCFG_arready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG ARREGION" *) output [3:0]M_AXI_TOPKCFG_arregion;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG ARSIZE" *) output [2:0]M_AXI_TOPKCFG_arsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG ARVALID" *) output M_AXI_TOPKCFG_arvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG AWADDR" *) output [31:0]M_AXI_TOPKCFG_awaddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG AWBURST" *) output [1:0]M_AXI_TOPKCFG_awburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG AWCACHE" *) output [3:0]M_AXI_TOPKCFG_awcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG AWLEN" *) output [7:0]M_AXI_TOPKCFG_awlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG AWLOCK" *) output [0:0]M_AXI_TOPKCFG_awlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG AWPROT" *) output [2:0]M_AXI_TOPKCFG_awprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG AWQOS" *) output [3:0]M_AXI_TOPKCFG_awqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG AWREADY" *) input M_AXI_TOPKCFG_awready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG AWREGION" *) output [3:0]M_AXI_TOPKCFG_awregion;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG AWSIZE" *) output [2:0]M_AXI_TOPKCFG_awsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG AWVALID" *) output M_AXI_TOPKCFG_awvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG BREADY" *) output M_AXI_TOPKCFG_bready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG BRESP" *) input [1:0]M_AXI_TOPKCFG_bresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG BVALID" *) input M_AXI_TOPKCFG_bvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG RDATA" *) input [31:0]M_AXI_TOPKCFG_rdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG RLAST" *) input M_AXI_TOPKCFG_rlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG RREADY" *) output M_AXI_TOPKCFG_rready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG RRESP" *) input [1:0]M_AXI_TOPKCFG_rresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG RVALID" *) input M_AXI_TOPKCFG_rvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG WDATA" *) output [31:0]M_AXI_TOPKCFG_wdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG WLAST" *) output M_AXI_TOPKCFG_wlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG WREADY" *) input M_AXI_TOPKCFG_wready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG WSTRB" *) output [3:0]M_AXI_TOPKCFG_wstrb;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_TOPKCFG WVALID" *) output M_AXI_TOPKCFG_wvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP ARADDR" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI_DISP, ADDR_WIDTH 32, ARUSER_WIDTH 0, AWUSER_WIDTH 0, BUSER_WIDTH 0, DATA_WIDTH 128, FREQ_HZ 75000000, HAS_BRESP 1, HAS_BURST 1, HAS_CACHE 1, HAS_LOCK 1, HAS_PROT 1, HAS_QOS 1, HAS_REGION 0, HAS_RRESP 1, HAS_WSTRB 1, ID_WIDTH 4, INSERT_VIP 0, MAX_BURST_LENGTH 256, NUM_READ_OUTSTANDING 2, NUM_READ_THREADS 1, NUM_WRITE_OUTSTANDING 2, NUM_WRITE_THREADS 1, PHASE 0.0, PROTOCOL AXI4, READ_WRITE_MODE READ_WRITE, RUSER_BITS_PER_BYTE 0, RUSER_WIDTH 0, SUPPORTS_NARROW_BURST 1, WUSER_BITS_PER_BYTE 0, WUSER_WIDTH 0" *) input [31:0]S_AXI_DISP_araddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP ARBURST" *) input [1:0]S_AXI_DISP_arburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP ARCACHE" *) input [3:0]S_AXI_DISP_arcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP ARID" *) input [3:0]S_AXI_DISP_arid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP ARLEN" *) input [7:0]S_AXI_DISP_arlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP ARLOCK" *) input [0:0]S_AXI_DISP_arlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP ARPROT" *) input [2:0]S_AXI_DISP_arprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP ARQOS" *) input [3:0]S_AXI_DISP_arqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP ARREADY" *) output S_AXI_DISP_arready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP ARSIZE" *) input [2:0]S_AXI_DISP_arsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP ARVALID" *) input S_AXI_DISP_arvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP AWADDR" *) input [31:0]S_AXI_DISP_awaddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP AWBURST" *) input [1:0]S_AXI_DISP_awburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP AWCACHE" *) input [3:0]S_AXI_DISP_awcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP AWID" *) input [3:0]S_AXI_DISP_awid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP AWLEN" *) input [7:0]S_AXI_DISP_awlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP AWLOCK" *) input [0:0]S_AXI_DISP_awlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP AWPROT" *) input [2:0]S_AXI_DISP_awprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP AWQOS" *) input [3:0]S_AXI_DISP_awqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP AWREADY" *) output S_AXI_DISP_awready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP AWSIZE" *) input [2:0]S_AXI_DISP_awsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP AWVALID" *) input S_AXI_DISP_awvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP BID" *) output [3:0]S_AXI_DISP_bid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP BREADY" *) input S_AXI_DISP_bready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP BRESP" *) output [1:0]S_AXI_DISP_bresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP BVALID" *) output S_AXI_DISP_bvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP RDATA" *) output [127:0]S_AXI_DISP_rdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP RID" *) output [3:0]S_AXI_DISP_rid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP RLAST" *) output S_AXI_DISP_rlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP RREADY" *) input S_AXI_DISP_rready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP RRESP" *) output [1:0]S_AXI_DISP_rresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP RVALID" *) output S_AXI_DISP_rvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP WDATA" *) input [127:0]S_AXI_DISP_wdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP WLAST" *) input S_AXI_DISP_wlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP WREADY" *) output S_AXI_DISP_wready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP WSTRB" *) input [15:0]S_AXI_DISP_wstrb;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_DISP WVALID" *) input S_AXI_DISP_wvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE ARADDR" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI_ENGINE, ADDR_WIDTH 32, ARUSER_WIDTH 0, AWUSER_WIDTH 0, BUSER_WIDTH 0, DATA_WIDTH 256, FREQ_HZ 75000000, HAS_BRESP 1, HAS_BURST 1, HAS_CACHE 1, HAS_LOCK 1, HAS_PROT 1, HAS_QOS 1, HAS_REGION 0, HAS_RRESP 1, HAS_WSTRB 1, ID_WIDTH 4, INSERT_VIP 0, MAX_BURST_LENGTH 256, NUM_READ_OUTSTANDING 2, NUM_READ_THREADS 1, NUM_WRITE_OUTSTANDING 2, NUM_WRITE_THREADS 1, PHASE 0.0, PROTOCOL AXI4, READ_WRITE_MODE READ_WRITE, RUSER_BITS_PER_BYTE 0, RUSER_WIDTH 0, SUPPORTS_NARROW_BURST 1, WUSER_BITS_PER_BYTE 0, WUSER_WIDTH 0" *) input [31:0]S_AXI_ENGINE_araddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE ARBURST" *) input [1:0]S_AXI_ENGINE_arburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE ARCACHE" *) input [3:0]S_AXI_ENGINE_arcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE ARID" *) input [3:0]S_AXI_ENGINE_arid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE ARLEN" *) input [7:0]S_AXI_ENGINE_arlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE ARLOCK" *) input [0:0]S_AXI_ENGINE_arlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE ARPROT" *) input [2:0]S_AXI_ENGINE_arprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE ARQOS" *) input [3:0]S_AXI_ENGINE_arqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE ARREADY" *) output S_AXI_ENGINE_arready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE ARSIZE" *) input [2:0]S_AXI_ENGINE_arsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE ARVALID" *) input S_AXI_ENGINE_arvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE AWADDR" *) input [31:0]S_AXI_ENGINE_awaddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE AWBURST" *) input [1:0]S_AXI_ENGINE_awburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE AWCACHE" *) input [3:0]S_AXI_ENGINE_awcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE AWID" *) input [3:0]S_AXI_ENGINE_awid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE AWLEN" *) input [7:0]S_AXI_ENGINE_awlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE AWLOCK" *) input [0:0]S_AXI_ENGINE_awlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE AWPROT" *) input [2:0]S_AXI_ENGINE_awprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE AWQOS" *) input [3:0]S_AXI_ENGINE_awqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE AWREADY" *) output S_AXI_ENGINE_awready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE AWSIZE" *) input [2:0]S_AXI_ENGINE_awsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE AWVALID" *) input S_AXI_ENGINE_awvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE BID" *) output [3:0]S_AXI_ENGINE_bid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE BREADY" *) input S_AXI_ENGINE_bready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE BRESP" *) output [1:0]S_AXI_ENGINE_bresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE BVALID" *) output S_AXI_ENGINE_bvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE RDATA" *) output [255:0]S_AXI_ENGINE_rdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE RID" *) output [3:0]S_AXI_ENGINE_rid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE RLAST" *) output S_AXI_ENGINE_rlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE RREADY" *) input S_AXI_ENGINE_rready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE RRESP" *) output [1:0]S_AXI_ENGINE_rresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE RVALID" *) output S_AXI_ENGINE_rvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE WDATA" *) input [255:0]S_AXI_ENGINE_wdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE WLAST" *) input S_AXI_ENGINE_wlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE WREADY" *) output S_AXI_ENGINE_wready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE WSTRB" *) input [31:0]S_AXI_ENGINE_wstrb;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ENGINE WVALID" *) input S_AXI_ENGINE_wvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D ARADDR" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI_G2D, ADDR_WIDTH 32, ARUSER_WIDTH 0, AWUSER_WIDTH 0, BUSER_WIDTH 0, DATA_WIDTH 128, FREQ_HZ 200000000, HAS_BRESP 1, HAS_BURST 1, HAS_CACHE 1, HAS_LOCK 1, HAS_PROT 1, HAS_QOS 1, HAS_REGION 0, HAS_RRESP 1, HAS_WSTRB 1, ID_WIDTH 4, INSERT_VIP 0, MAX_BURST_LENGTH 256, NUM_READ_OUTSTANDING 2, NUM_READ_THREADS 1, NUM_WRITE_OUTSTANDING 2, NUM_WRITE_THREADS 1, PHASE 0.0, PROTOCOL AXI4, READ_WRITE_MODE READ_WRITE, RUSER_BITS_PER_BYTE 0, RUSER_WIDTH 0, SUPPORTS_NARROW_BURST 1, WUSER_BITS_PER_BYTE 0, WUSER_WIDTH 0" *) input [31:0]S_AXI_G2D_araddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D ARBURST" *) input [1:0]S_AXI_G2D_arburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D ARCACHE" *) input [3:0]S_AXI_G2D_arcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D ARID" *) input [3:0]S_AXI_G2D_arid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D ARLEN" *) input [7:0]S_AXI_G2D_arlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D ARLOCK" *) input [0:0]S_AXI_G2D_arlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D ARPROT" *) input [2:0]S_AXI_G2D_arprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D ARQOS" *) input [3:0]S_AXI_G2D_arqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D ARREADY" *) output S_AXI_G2D_arready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D ARSIZE" *) input [2:0]S_AXI_G2D_arsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D ARVALID" *) input S_AXI_G2D_arvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D AWADDR" *) input [31:0]S_AXI_G2D_awaddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D AWBURST" *) input [1:0]S_AXI_G2D_awburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D AWCACHE" *) input [3:0]S_AXI_G2D_awcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D AWID" *) input [3:0]S_AXI_G2D_awid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D AWLEN" *) input [7:0]S_AXI_G2D_awlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D AWLOCK" *) input [0:0]S_AXI_G2D_awlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D AWPROT" *) input [2:0]S_AXI_G2D_awprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D AWQOS" *) input [3:0]S_AXI_G2D_awqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D AWREADY" *) output S_AXI_G2D_awready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D AWSIZE" *) input [2:0]S_AXI_G2D_awsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D AWVALID" *) input S_AXI_G2D_awvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D BID" *) output [3:0]S_AXI_G2D_bid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D BREADY" *) input S_AXI_G2D_bready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D BRESP" *) output [1:0]S_AXI_G2D_bresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D BVALID" *) output S_AXI_G2D_bvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D RDATA" *) output [127:0]S_AXI_G2D_rdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D RID" *) output [3:0]S_AXI_G2D_rid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D RLAST" *) output S_AXI_G2D_rlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D RREADY" *) input S_AXI_G2D_rready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D RRESP" *) output [1:0]S_AXI_G2D_rresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D RVALID" *) output S_AXI_G2D_rvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D WDATA" *) input [127:0]S_AXI_G2D_wdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D WLAST" *) input S_AXI_G2D_wlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D WREADY" *) output S_AXI_G2D_wready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D WSTRB" *) input [15:0]S_AXI_G2D_wstrb;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_G2D WVALID" *) input S_AXI_G2D_wvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL ARADDR" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI_POOL, ADDR_WIDTH 32, ARUSER_WIDTH 0, AWUSER_WIDTH 0, BUSER_WIDTH 0, DATA_WIDTH 64, FREQ_HZ 75000000, HAS_BRESP 1, HAS_BURST 1, HAS_CACHE 1, HAS_LOCK 1, HAS_PROT 1, HAS_QOS 1, HAS_REGION 0, HAS_RRESP 1, HAS_WSTRB 1, ID_WIDTH 4, INSERT_VIP 0, MAX_BURST_LENGTH 256, NUM_READ_OUTSTANDING 2, NUM_READ_THREADS 1, NUM_WRITE_OUTSTANDING 2, NUM_WRITE_THREADS 1, PHASE 0.0, PROTOCOL AXI4, READ_WRITE_MODE READ_WRITE, RUSER_BITS_PER_BYTE 0, RUSER_WIDTH 0, SUPPORTS_NARROW_BURST 1, WUSER_BITS_PER_BYTE 0, WUSER_WIDTH 0" *) input [31:0]S_AXI_POOL_araddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL ARBURST" *) input [1:0]S_AXI_POOL_arburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL ARCACHE" *) input [3:0]S_AXI_POOL_arcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL ARID" *) input [3:0]S_AXI_POOL_arid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL ARLEN" *) input [7:0]S_AXI_POOL_arlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL ARLOCK" *) input [0:0]S_AXI_POOL_arlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL ARPROT" *) input [2:0]S_AXI_POOL_arprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL ARQOS" *) input [3:0]S_AXI_POOL_arqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL ARREADY" *) output S_AXI_POOL_arready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL ARSIZE" *) input [2:0]S_AXI_POOL_arsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL ARVALID" *) input S_AXI_POOL_arvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL AWADDR" *) input [31:0]S_AXI_POOL_awaddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL AWBURST" *) input [1:0]S_AXI_POOL_awburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL AWCACHE" *) input [3:0]S_AXI_POOL_awcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL AWID" *) input [3:0]S_AXI_POOL_awid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL AWLEN" *) input [7:0]S_AXI_POOL_awlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL AWLOCK" *) input [0:0]S_AXI_POOL_awlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL AWPROT" *) input [2:0]S_AXI_POOL_awprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL AWQOS" *) input [3:0]S_AXI_POOL_awqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL AWREADY" *) output S_AXI_POOL_awready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL AWSIZE" *) input [2:0]S_AXI_POOL_awsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL AWVALID" *) input S_AXI_POOL_awvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL BID" *) output [3:0]S_AXI_POOL_bid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL BREADY" *) input S_AXI_POOL_bready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL BRESP" *) output [1:0]S_AXI_POOL_bresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL BVALID" *) output S_AXI_POOL_bvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL RDATA" *) output [63:0]S_AXI_POOL_rdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL RID" *) output [3:0]S_AXI_POOL_rid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL RLAST" *) output S_AXI_POOL_rlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL RREADY" *) input S_AXI_POOL_rready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL RRESP" *) output [1:0]S_AXI_POOL_rresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL RVALID" *) output S_AXI_POOL_rvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL WDATA" *) input [63:0]S_AXI_POOL_wdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL WLAST" *) input S_AXI_POOL_wlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL WREADY" *) output S_AXI_POOL_wready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL WSTRB" *) input [7:0]S_AXI_POOL_wstrb;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_POOL WVALID" *) input S_AXI_POOL_wvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA ARADDR" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI_ROMDMA, ADDR_WIDTH 32, ARUSER_WIDTH 0, AWUSER_WIDTH 0, BUSER_WIDTH 0, DATA_WIDTH 32, FREQ_HZ 75000000, HAS_BRESP 1, HAS_BURST 1, HAS_CACHE 1, HAS_LOCK 1, HAS_PROT 1, HAS_QOS 1, HAS_REGION 0, HAS_RRESP 1, HAS_WSTRB 1, ID_WIDTH 4, INSERT_VIP 0, MAX_BURST_LENGTH 256, NUM_READ_OUTSTANDING 2, NUM_READ_THREADS 1, NUM_WRITE_OUTSTANDING 2, NUM_WRITE_THREADS 1, PHASE 0.0, PROTOCOL AXI4, READ_WRITE_MODE READ_WRITE, RUSER_BITS_PER_BYTE 0, RUSER_WIDTH 0, SUPPORTS_NARROW_BURST 1, WUSER_BITS_PER_BYTE 0, WUSER_WIDTH 0" *) input [31:0]S_AXI_ROMDMA_araddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA ARBURST" *) input [1:0]S_AXI_ROMDMA_arburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA ARCACHE" *) input [3:0]S_AXI_ROMDMA_arcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA ARID" *) input [3:0]S_AXI_ROMDMA_arid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA ARLEN" *) input [7:0]S_AXI_ROMDMA_arlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA ARLOCK" *) input [0:0]S_AXI_ROMDMA_arlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA ARPROT" *) input [2:0]S_AXI_ROMDMA_arprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA ARQOS" *) input [3:0]S_AXI_ROMDMA_arqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA ARREADY" *) output S_AXI_ROMDMA_arready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA ARSIZE" *) input [2:0]S_AXI_ROMDMA_arsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA ARVALID" *) input S_AXI_ROMDMA_arvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA AWADDR" *) input [31:0]S_AXI_ROMDMA_awaddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA AWBURST" *) input [1:0]S_AXI_ROMDMA_awburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA AWCACHE" *) input [3:0]S_AXI_ROMDMA_awcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA AWID" *) input [3:0]S_AXI_ROMDMA_awid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA AWLEN" *) input [7:0]S_AXI_ROMDMA_awlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA AWLOCK" *) input [0:0]S_AXI_ROMDMA_awlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA AWPROT" *) input [2:0]S_AXI_ROMDMA_awprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA AWQOS" *) input [3:0]S_AXI_ROMDMA_awqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA AWREADY" *) output S_AXI_ROMDMA_awready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA AWSIZE" *) input [2:0]S_AXI_ROMDMA_awsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA AWVALID" *) input S_AXI_ROMDMA_awvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA BID" *) output [3:0]S_AXI_ROMDMA_bid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA BREADY" *) input S_AXI_ROMDMA_bready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA BRESP" *) output [1:0]S_AXI_ROMDMA_bresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA BVALID" *) output S_AXI_ROMDMA_bvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA RDATA" *) output [31:0]S_AXI_ROMDMA_rdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA RID" *) output [3:0]S_AXI_ROMDMA_rid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA RLAST" *) output S_AXI_ROMDMA_rlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA RREADY" *) input S_AXI_ROMDMA_rready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA RRESP" *) output [1:0]S_AXI_ROMDMA_rresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA RVALID" *) output S_AXI_ROMDMA_rvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA WDATA" *) input [31:0]S_AXI_ROMDMA_wdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA WLAST" *) input S_AXI_ROMDMA_wlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA WREADY" *) output S_AXI_ROMDMA_wready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA WSTRB" *) input [3:0]S_AXI_ROMDMA_wstrb;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_ROMDMA WVALID" *) input S_AXI_ROMDMA_wvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP ARADDR" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI_SNAP, ADDR_WIDTH 32, ARUSER_WIDTH 0, AWUSER_WIDTH 0, BUSER_WIDTH 0, DATA_WIDTH 64, FREQ_HZ 75000000, HAS_BRESP 1, HAS_BURST 1, HAS_CACHE 1, HAS_LOCK 1, HAS_PROT 1, HAS_QOS 1, HAS_REGION 0, HAS_RRESP 1, HAS_WSTRB 1, ID_WIDTH 4, INSERT_VIP 0, MAX_BURST_LENGTH 256, NUM_READ_OUTSTANDING 2, NUM_READ_THREADS 1, NUM_WRITE_OUTSTANDING 2, NUM_WRITE_THREADS 1, PHASE 0.0, PROTOCOL AXI4, READ_WRITE_MODE READ_WRITE, RUSER_BITS_PER_BYTE 0, RUSER_WIDTH 0, SUPPORTS_NARROW_BURST 1, WUSER_BITS_PER_BYTE 0, WUSER_WIDTH 0" *) input [31:0]S_AXI_SNAP_araddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP ARBURST" *) input [1:0]S_AXI_SNAP_arburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP ARCACHE" *) input [3:0]S_AXI_SNAP_arcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP ARID" *) input [3:0]S_AXI_SNAP_arid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP ARLEN" *) input [7:0]S_AXI_SNAP_arlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP ARLOCK" *) input [0:0]S_AXI_SNAP_arlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP ARPROT" *) input [2:0]S_AXI_SNAP_arprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP ARQOS" *) input [3:0]S_AXI_SNAP_arqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP ARREADY" *) output S_AXI_SNAP_arready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP ARSIZE" *) input [2:0]S_AXI_SNAP_arsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP ARVALID" *) input S_AXI_SNAP_arvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP AWADDR" *) input [31:0]S_AXI_SNAP_awaddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP AWBURST" *) input [1:0]S_AXI_SNAP_awburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP AWCACHE" *) input [3:0]S_AXI_SNAP_awcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP AWID" *) input [3:0]S_AXI_SNAP_awid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP AWLEN" *) input [7:0]S_AXI_SNAP_awlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP AWLOCK" *) input [0:0]S_AXI_SNAP_awlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP AWPROT" *) input [2:0]S_AXI_SNAP_awprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP AWQOS" *) input [3:0]S_AXI_SNAP_awqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP AWREADY" *) output S_AXI_SNAP_awready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP AWSIZE" *) input [2:0]S_AXI_SNAP_awsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP AWVALID" *) input S_AXI_SNAP_awvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP BID" *) output [3:0]S_AXI_SNAP_bid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP BREADY" *) input S_AXI_SNAP_bready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP BRESP" *) output [1:0]S_AXI_SNAP_bresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP BVALID" *) output S_AXI_SNAP_bvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP RDATA" *) output [63:0]S_AXI_SNAP_rdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP RID" *) output [3:0]S_AXI_SNAP_rid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP RLAST" *) output S_AXI_SNAP_rlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP RREADY" *) input S_AXI_SNAP_rready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP RRESP" *) output [1:0]S_AXI_SNAP_rresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP RVALID" *) output S_AXI_SNAP_rvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP WDATA" *) input [63:0]S_AXI_SNAP_wdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP WLAST" *) input S_AXI_SNAP_wlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP WREADY" *) output S_AXI_SNAP_wready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP WSTRB" *) input [7:0]S_AXI_SNAP_wstrb;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_SNAP WVALID" *) input S_AXI_SNAP_wvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD ARADDR" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI_TFLD, ADDR_WIDTH 32, ARUSER_WIDTH 0, AWUSER_WIDTH 0, BUSER_WIDTH 0, DATA_WIDTH 32, FREQ_HZ 75000000, HAS_BRESP 1, HAS_BURST 1, HAS_CACHE 1, HAS_LOCK 1, HAS_PROT 1, HAS_QOS 1, HAS_REGION 0, HAS_RRESP 1, HAS_WSTRB 1, ID_WIDTH 4, INSERT_VIP 0, MAX_BURST_LENGTH 256, NUM_READ_OUTSTANDING 2, NUM_READ_THREADS 1, NUM_WRITE_OUTSTANDING 2, NUM_WRITE_THREADS 1, PHASE 0.0, PROTOCOL AXI4, READ_WRITE_MODE READ_WRITE, RUSER_BITS_PER_BYTE 0, RUSER_WIDTH 0, SUPPORTS_NARROW_BURST 1, WUSER_BITS_PER_BYTE 0, WUSER_WIDTH 0" *) input [31:0]S_AXI_TFLD_araddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD ARBURST" *) input [1:0]S_AXI_TFLD_arburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD ARCACHE" *) input [3:0]S_AXI_TFLD_arcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD ARID" *) input [3:0]S_AXI_TFLD_arid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD ARLEN" *) input [7:0]S_AXI_TFLD_arlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD ARLOCK" *) input [0:0]S_AXI_TFLD_arlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD ARPROT" *) input [2:0]S_AXI_TFLD_arprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD ARQOS" *) input [3:0]S_AXI_TFLD_arqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD ARREADY" *) output S_AXI_TFLD_arready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD ARSIZE" *) input [2:0]S_AXI_TFLD_arsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD ARVALID" *) input S_AXI_TFLD_arvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD AWADDR" *) input [31:0]S_AXI_TFLD_awaddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD AWBURST" *) input [1:0]S_AXI_TFLD_awburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD AWCACHE" *) input [3:0]S_AXI_TFLD_awcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD AWID" *) input [3:0]S_AXI_TFLD_awid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD AWLEN" *) input [7:0]S_AXI_TFLD_awlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD AWLOCK" *) input [0:0]S_AXI_TFLD_awlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD AWPROT" *) input [2:0]S_AXI_TFLD_awprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD AWQOS" *) input [3:0]S_AXI_TFLD_awqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD AWREADY" *) output S_AXI_TFLD_awready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD AWSIZE" *) input [2:0]S_AXI_TFLD_awsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD AWVALID" *) input S_AXI_TFLD_awvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD BID" *) output [3:0]S_AXI_TFLD_bid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD BREADY" *) input S_AXI_TFLD_bready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD BRESP" *) output [1:0]S_AXI_TFLD_bresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD BVALID" *) output S_AXI_TFLD_bvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD RDATA" *) output [31:0]S_AXI_TFLD_rdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD RID" *) output [3:0]S_AXI_TFLD_rid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD RLAST" *) output S_AXI_TFLD_rlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD RREADY" *) input S_AXI_TFLD_rready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD RRESP" *) output [1:0]S_AXI_TFLD_rresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD RVALID" *) output S_AXI_TFLD_rvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD WDATA" *) input [31:0]S_AXI_TFLD_wdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD WLAST" *) input S_AXI_TFLD_wlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD WREADY" *) output S_AXI_TFLD_wready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD WSTRB" *) input [3:0]S_AXI_TFLD_wstrb;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TFLD WVALID" *) input S_AXI_TFLD_wvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK ARADDR" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI_TOPK, ADDR_WIDTH 32, ARUSER_WIDTH 0, AWUSER_WIDTH 0, BUSER_WIDTH 0, DATA_WIDTH 64, FREQ_HZ 75000000, HAS_BRESP 1, HAS_BURST 1, HAS_CACHE 1, HAS_LOCK 1, HAS_PROT 1, HAS_QOS 1, HAS_REGION 0, HAS_RRESP 1, HAS_WSTRB 1, ID_WIDTH 4, INSERT_VIP 0, MAX_BURST_LENGTH 256, NUM_READ_OUTSTANDING 2, NUM_READ_THREADS 1, NUM_WRITE_OUTSTANDING 2, NUM_WRITE_THREADS 1, PHASE 0.0, PROTOCOL AXI4, READ_WRITE_MODE READ_WRITE, RUSER_BITS_PER_BYTE 0, RUSER_WIDTH 0, SUPPORTS_NARROW_BURST 1, WUSER_BITS_PER_BYTE 0, WUSER_WIDTH 0" *) input [31:0]S_AXI_TOPK_araddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK ARBURST" *) input [1:0]S_AXI_TOPK_arburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK ARCACHE" *) input [3:0]S_AXI_TOPK_arcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK ARID" *) input [3:0]S_AXI_TOPK_arid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK ARLEN" *) input [7:0]S_AXI_TOPK_arlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK ARLOCK" *) input [0:0]S_AXI_TOPK_arlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK ARPROT" *) input [2:0]S_AXI_TOPK_arprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK ARQOS" *) input [3:0]S_AXI_TOPK_arqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK ARREADY" *) output S_AXI_TOPK_arready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK ARSIZE" *) input [2:0]S_AXI_TOPK_arsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK ARVALID" *) input S_AXI_TOPK_arvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK AWADDR" *) input [31:0]S_AXI_TOPK_awaddr;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK AWBURST" *) input [1:0]S_AXI_TOPK_awburst;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK AWCACHE" *) input [3:0]S_AXI_TOPK_awcache;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK AWID" *) input [3:0]S_AXI_TOPK_awid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK AWLEN" *) input [7:0]S_AXI_TOPK_awlen;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK AWLOCK" *) input [0:0]S_AXI_TOPK_awlock;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK AWPROT" *) input [2:0]S_AXI_TOPK_awprot;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK AWQOS" *) input [3:0]S_AXI_TOPK_awqos;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK AWREADY" *) output S_AXI_TOPK_awready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK AWSIZE" *) input [2:0]S_AXI_TOPK_awsize;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK AWVALID" *) input S_AXI_TOPK_awvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK BID" *) output [3:0]S_AXI_TOPK_bid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK BREADY" *) input S_AXI_TOPK_bready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK BRESP" *) output [1:0]S_AXI_TOPK_bresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK BVALID" *) output S_AXI_TOPK_bvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK RDATA" *) output [63:0]S_AXI_TOPK_rdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK RID" *) output [3:0]S_AXI_TOPK_rid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK RLAST" *) output S_AXI_TOPK_rlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK RREADY" *) input S_AXI_TOPK_rready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK RRESP" *) output [1:0]S_AXI_TOPK_rresp;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK RVALID" *) output S_AXI_TOPK_rvalid;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK WDATA" *) input [63:0]S_AXI_TOPK_wdata;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK WLAST" *) input S_AXI_TOPK_wlast;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK WREADY" *) output S_AXI_TOPK_wready;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK WSTRB" *) input [7:0]S_AXI_TOPK_wstrb;
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_TOPK WVALID" *) input S_AXI_TOPK_wvalid;
  output calib_done;
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 CLK.CLK_50 CLK" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME CLK.CLK_50, CLK_DOMAIN tv3h_bd_sys_clk, FREQ_HZ 75000000, FREQ_TOLERANCE_HZ 0, INSERT_VIP 0, PHASE 0.0" *) output clk_50;
  output locked;
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 CLK.PIXEL_CLK CLK" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME CLK.PIXEL_CLK, CLK_DOMAIN tv3h_bd_sys_clk, FREQ_HZ 25178571, FREQ_TOLERANCE_HZ 0, INSERT_VIP 0, PHASE 0.0" *) output pixel_clk;
  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 RST.RST_50_N RST" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME RST.RST_50_N, INSERT_VIP 0, POLARITY ACTIVE_LOW" *) output [0:0]rst_50_n;
  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 RST.RST_N RST" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME RST.RST_N, INSERT_VIP 0, POLARITY ACTIVE_LOW" *) input rst_n;
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 CLK.SERIAL_CLK CLK" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME CLK.SERIAL_CLK, CLK_DOMAIN tv3h_bd_sys_clk, FREQ_HZ 125892857, FREQ_TOLERANCE_HZ 0, INSERT_VIP 0, PHASE 0.0" *) output serial_clk;
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 CLK.SYS_CLK CLK" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME CLK.SYS_CLK, CLK_DOMAIN tv3h_bd_sys_clk, FREQ_HZ 50000000, FREQ_TOLERANCE_HZ 0, INSERT_VIP 0, PHASE 0.0" *) input sys_clk;
  input tf_ok;
  (* X_INTERFACE_INFO = "xilinx.com:interface:uart:1.0 uart RxD" *) input uart_rxd;
  (* X_INTERFACE_INFO = "xilinx.com:interface:uart:1.0 uart TxD" *) output uart_txd;
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 CLK.UI_CLK CLK" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME CLK.UI_CLK, CLK_DOMAIN tv3h_bd_mig_7series_0_0_ui_clk, FREQ_HZ 200000000, FREQ_TOLERANCE_HZ 0, INSERT_VIP 0, PHASE 0" *) output ui_clk;
  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 RST.UI_RST_N RST" *) (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME RST.UI_RST_N, INSERT_VIP 0, POLARITY ACTIVE_LOW" *) output [0:0]ui_rst_n;
  output video_locked;

endmodule
