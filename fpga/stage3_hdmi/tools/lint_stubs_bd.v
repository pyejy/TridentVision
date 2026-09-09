// lint_stubs_bd.v — iverilog 全捞用 BD/rgb2dvi 桩（不参与综合）
// §33 机械再生：tv3h_bd 端口表取自 vivado/tv3h.gen/.../synth/tv3h_bd.v（含 P3a 后 S_AXI_POOL 等）
module tv3h_bd_wrapper(
    output [14:0]       DDR3_addr,
    output [2:0]        DDR3_ba,
    output              DDR3_cas_n,
    output [0:0]        DDR3_ck_n,
    output [0:0]        DDR3_ck_p,
    output [0:0]        DDR3_cke,
    output [0:0]        DDR3_cs_n,
    output [3:0]        DDR3_dm,
    inout  [31:0]       DDR3_dq,
    inout  [3:0]        DDR3_dqs_n,
    inout  [3:0]        DDR3_dqs_p,
    output [0:0]        DDR3_odt,
    output              DDR3_ras_n,
    output              DDR3_reset_n,
    output              DDR3_we_n,
    output [31:0]       M_AXI_CFG_araddr,
    output [1:0]        M_AXI_CFG_arburst,
    output [3:0]        M_AXI_CFG_arcache,
    output [7:0]        M_AXI_CFG_arlen,
    output [0:0]        M_AXI_CFG_arlock,
    output [2:0]        M_AXI_CFG_arprot,
    output [3:0]        M_AXI_CFG_arqos,
    input               M_AXI_CFG_arready,
    output [3:0]        M_AXI_CFG_arregion,
    output [2:0]        M_AXI_CFG_arsize,
    output              M_AXI_CFG_arvalid,
    output [31:0]       M_AXI_CFG_awaddr,
    output [1:0]        M_AXI_CFG_awburst,
    output [3:0]        M_AXI_CFG_awcache,
    output [7:0]        M_AXI_CFG_awlen,
    output [0:0]        M_AXI_CFG_awlock,
    output [2:0]        M_AXI_CFG_awprot,
    output [3:0]        M_AXI_CFG_awqos,
    input               M_AXI_CFG_awready,
    output [3:0]        M_AXI_CFG_awregion,
    output [2:0]        M_AXI_CFG_awsize,
    output              M_AXI_CFG_awvalid,
    output              M_AXI_CFG_bready,
    input  [1:0]        M_AXI_CFG_bresp,
    input               M_AXI_CFG_bvalid,
    input  [31:0]       M_AXI_CFG_rdata,
    input               M_AXI_CFG_rlast,
    output              M_AXI_CFG_rready,
    input  [1:0]        M_AXI_CFG_rresp,
    input               M_AXI_CFG_rvalid,
    output [31:0]       M_AXI_CFG_wdata,
    output              M_AXI_CFG_wlast,
    input               M_AXI_CFG_wready,
    output [3:0]        M_AXI_CFG_wstrb,
    output              M_AXI_CFG_wvalid,
    output [31:0]       M_AXI_POOLCFG_araddr,
    output [1:0]        M_AXI_POOLCFG_arburst,
    output [3:0]        M_AXI_POOLCFG_arcache,
    output [7:0]        M_AXI_POOLCFG_arlen,
    output [0:0]        M_AXI_POOLCFG_arlock,
    output [2:0]        M_AXI_POOLCFG_arprot,
    output [3:0]        M_AXI_POOLCFG_arqos,
    input               M_AXI_POOLCFG_arready,
    output [3:0]        M_AXI_POOLCFG_arregion,
    output [2:0]        M_AXI_POOLCFG_arsize,
    output              M_AXI_POOLCFG_arvalid,
    output [31:0]       M_AXI_POOLCFG_awaddr,
    output [1:0]        M_AXI_POOLCFG_awburst,
    output [3:0]        M_AXI_POOLCFG_awcache,
    output [7:0]        M_AXI_POOLCFG_awlen,
    output [0:0]        M_AXI_POOLCFG_awlock,
    output [2:0]        M_AXI_POOLCFG_awprot,
    output [3:0]        M_AXI_POOLCFG_awqos,
    input               M_AXI_POOLCFG_awready,
    output [3:0]        M_AXI_POOLCFG_awregion,
    output [2:0]        M_AXI_POOLCFG_awsize,
    output              M_AXI_POOLCFG_awvalid,
    output              M_AXI_POOLCFG_bready,
    input  [1:0]        M_AXI_POOLCFG_bresp,
    input               M_AXI_POOLCFG_bvalid,
    input  [31:0]       M_AXI_POOLCFG_rdata,
    input               M_AXI_POOLCFG_rlast,
    output              M_AXI_POOLCFG_rready,
    input  [1:0]        M_AXI_POOLCFG_rresp,
    input               M_AXI_POOLCFG_rvalid,
    output [31:0]       M_AXI_POOLCFG_wdata,
    output              M_AXI_POOLCFG_wlast,
    input               M_AXI_POOLCFG_wready,
    output [3:0]        M_AXI_POOLCFG_wstrb,
    output              M_AXI_POOLCFG_wvalid,
    output [31:0]       M_AXI_SNAPCFG_araddr,
    output [1:0]        M_AXI_SNAPCFG_arburst,
    output [3:0]        M_AXI_SNAPCFG_arcache,
    output [7:0]        M_AXI_SNAPCFG_arlen,
    output [0:0]        M_AXI_SNAPCFG_arlock,
    output [2:0]        M_AXI_SNAPCFG_arprot,
    output [3:0]        M_AXI_SNAPCFG_arqos,
    input               M_AXI_SNAPCFG_arready,
    output [3:0]        M_AXI_SNAPCFG_arregion,
    output [2:0]        M_AXI_SNAPCFG_arsize,
    output              M_AXI_SNAPCFG_arvalid,
    output [31:0]       M_AXI_SNAPCFG_awaddr,
    output [1:0]        M_AXI_SNAPCFG_awburst,
    output [3:0]        M_AXI_SNAPCFG_awcache,
    output [7:0]        M_AXI_SNAPCFG_awlen,
    output [0:0]        M_AXI_SNAPCFG_awlock,
    output [2:0]        M_AXI_SNAPCFG_awprot,
    output [3:0]        M_AXI_SNAPCFG_awqos,
    input               M_AXI_SNAPCFG_awready,
    output [3:0]        M_AXI_SNAPCFG_awregion,
    output [2:0]        M_AXI_SNAPCFG_awsize,
    output              M_AXI_SNAPCFG_awvalid,
    output              M_AXI_SNAPCFG_bready,
    input  [1:0]        M_AXI_SNAPCFG_bresp,
    input               M_AXI_SNAPCFG_bvalid,
    input  [31:0]       M_AXI_SNAPCFG_rdata,
    input               M_AXI_SNAPCFG_rlast,
    output              M_AXI_SNAPCFG_rready,
    input  [1:0]        M_AXI_SNAPCFG_rresp,
    input               M_AXI_SNAPCFG_rvalid,
    output [31:0]       M_AXI_SNAPCFG_wdata,
    output              M_AXI_SNAPCFG_wlast,
    input               M_AXI_SNAPCFG_wready,
    output [3:0]        M_AXI_SNAPCFG_wstrb,
    output              M_AXI_SNAPCFG_wvalid,
    output [31:0]       M_AXI_TOPKCFG_araddr,
    output [1:0]        M_AXI_TOPKCFG_arburst,
    output [3:0]        M_AXI_TOPKCFG_arcache,
    output [7:0]        M_AXI_TOPKCFG_arlen,
    output [0:0]        M_AXI_TOPKCFG_arlock,
    output [2:0]        M_AXI_TOPKCFG_arprot,
    output [3:0]        M_AXI_TOPKCFG_arqos,
    input               M_AXI_TOPKCFG_arready,
    output [3:0]        M_AXI_TOPKCFG_arregion,
    output [2:0]        M_AXI_TOPKCFG_arsize,
    output              M_AXI_TOPKCFG_arvalid,
    output [31:0]       M_AXI_TOPKCFG_awaddr,
    output [1:0]        M_AXI_TOPKCFG_awburst,
    output [3:0]        M_AXI_TOPKCFG_awcache,
    output [7:0]        M_AXI_TOPKCFG_awlen,
    output [0:0]        M_AXI_TOPKCFG_awlock,
    output [2:0]        M_AXI_TOPKCFG_awprot,
    output [3:0]        M_AXI_TOPKCFG_awqos,
    input               M_AXI_TOPKCFG_awready,
    output [3:0]        M_AXI_TOPKCFG_awregion,
    output [2:0]        M_AXI_TOPKCFG_awsize,
    output              M_AXI_TOPKCFG_awvalid,
    output              M_AXI_TOPKCFG_bready,
    input  [1:0]        M_AXI_TOPKCFG_bresp,
    input               M_AXI_TOPKCFG_bvalid,
    input  [31:0]       M_AXI_TOPKCFG_rdata,
    input               M_AXI_TOPKCFG_rlast,
    output              M_AXI_TOPKCFG_rready,
    input  [1:0]        M_AXI_TOPKCFG_rresp,
    input               M_AXI_TOPKCFG_rvalid,
    output [31:0]       M_AXI_TOPKCFG_wdata,
    output              M_AXI_TOPKCFG_wlast,
    input               M_AXI_TOPKCFG_wready,
    output [3:0]        M_AXI_TOPKCFG_wstrb,
    output              M_AXI_TOPKCFG_wvalid,
    input  [31:0]       S_AXI_DISP_araddr,
    input  [1:0]        S_AXI_DISP_arburst,
    input  [3:0]        S_AXI_DISP_arcache,
    input  [3:0]        S_AXI_DISP_arid,
    input  [7:0]        S_AXI_DISP_arlen,
    input  [0:0]        S_AXI_DISP_arlock,
    input  [2:0]        S_AXI_DISP_arprot,
    input  [3:0]        S_AXI_DISP_arqos,
    output              S_AXI_DISP_arready,
    input  [2:0]        S_AXI_DISP_arsize,
    input               S_AXI_DISP_arvalid,
    input  [31:0]       S_AXI_DISP_awaddr,
    input  [1:0]        S_AXI_DISP_awburst,
    input  [3:0]        S_AXI_DISP_awcache,
    input  [3:0]        S_AXI_DISP_awid,
    input  [7:0]        S_AXI_DISP_awlen,
    input  [0:0]        S_AXI_DISP_awlock,
    input  [2:0]        S_AXI_DISP_awprot,
    input  [3:0]        S_AXI_DISP_awqos,
    output              S_AXI_DISP_awready,
    input  [2:0]        S_AXI_DISP_awsize,
    input               S_AXI_DISP_awvalid,
    output [3:0]        S_AXI_DISP_bid,
    input               S_AXI_DISP_bready,
    output [1:0]        S_AXI_DISP_bresp,
    output              S_AXI_DISP_bvalid,
    output [127:0]      S_AXI_DISP_rdata,
    output [3:0]        S_AXI_DISP_rid,
    output              S_AXI_DISP_rlast,
    input               S_AXI_DISP_rready,
    output [1:0]        S_AXI_DISP_rresp,
    output              S_AXI_DISP_rvalid,
    input  [127:0]      S_AXI_DISP_wdata,
    input               S_AXI_DISP_wlast,
    output              S_AXI_DISP_wready,
    input  [15:0]       S_AXI_DISP_wstrb,
    input               S_AXI_DISP_wvalid,
    input  [31:0]       S_AXI_ENGINE_araddr,
    input  [1:0]        S_AXI_ENGINE_arburst,
    input  [3:0]        S_AXI_ENGINE_arcache,
    input  [3:0]        S_AXI_ENGINE_arid,
    input  [7:0]        S_AXI_ENGINE_arlen,
    input  [0:0]        S_AXI_ENGINE_arlock,
    input  [2:0]        S_AXI_ENGINE_arprot,
    input  [3:0]        S_AXI_ENGINE_arqos,
    output              S_AXI_ENGINE_arready,
    input  [2:0]        S_AXI_ENGINE_arsize,
    input               S_AXI_ENGINE_arvalid,
    input  [31:0]       S_AXI_ENGINE_awaddr,
    input  [1:0]        S_AXI_ENGINE_awburst,
    input  [3:0]        S_AXI_ENGINE_awcache,
    input  [3:0]        S_AXI_ENGINE_awid,
    input  [7:0]        S_AXI_ENGINE_awlen,
    input  [0:0]        S_AXI_ENGINE_awlock,
    input  [2:0]        S_AXI_ENGINE_awprot,
    input  [3:0]        S_AXI_ENGINE_awqos,
    output              S_AXI_ENGINE_awready,
    input  [2:0]        S_AXI_ENGINE_awsize,
    input               S_AXI_ENGINE_awvalid,
    output [3:0]        S_AXI_ENGINE_bid,
    input               S_AXI_ENGINE_bready,
    output [1:0]        S_AXI_ENGINE_bresp,
    output              S_AXI_ENGINE_bvalid,
    output [255:0]      S_AXI_ENGINE_rdata,
    output [3:0]        S_AXI_ENGINE_rid,
    output              S_AXI_ENGINE_rlast,
    input               S_AXI_ENGINE_rready,
    output [1:0]        S_AXI_ENGINE_rresp,
    output              S_AXI_ENGINE_rvalid,
    input  [255:0]      S_AXI_ENGINE_wdata,
    input               S_AXI_ENGINE_wlast,
    output              S_AXI_ENGINE_wready,
    input  [31:0]       S_AXI_ENGINE_wstrb,
    input               S_AXI_ENGINE_wvalid,
    input  [31:0]       S_AXI_G2D_araddr,
    input  [1:0]        S_AXI_G2D_arburst,
    input  [3:0]        S_AXI_G2D_arcache,
    input  [3:0]        S_AXI_G2D_arid,
    input  [7:0]        S_AXI_G2D_arlen,
    input  [0:0]        S_AXI_G2D_arlock,
    input  [2:0]        S_AXI_G2D_arprot,
    input  [3:0]        S_AXI_G2D_arqos,
    output              S_AXI_G2D_arready,
    input  [2:0]        S_AXI_G2D_arsize,
    input               S_AXI_G2D_arvalid,
    input  [31:0]       S_AXI_G2D_awaddr,
    input  [1:0]        S_AXI_G2D_awburst,
    input  [3:0]        S_AXI_G2D_awcache,
    input  [3:0]        S_AXI_G2D_awid,
    input  [7:0]        S_AXI_G2D_awlen,
    input  [0:0]        S_AXI_G2D_awlock,
    input  [2:0]        S_AXI_G2D_awprot,
    input  [3:0]        S_AXI_G2D_awqos,
    output              S_AXI_G2D_awready,
    input  [2:0]        S_AXI_G2D_awsize,
    input               S_AXI_G2D_awvalid,
    output [3:0]        S_AXI_G2D_bid,
    input               S_AXI_G2D_bready,
    output [1:0]        S_AXI_G2D_bresp,
    output              S_AXI_G2D_bvalid,
    output [127:0]      S_AXI_G2D_rdata,
    output [3:0]        S_AXI_G2D_rid,
    output              S_AXI_G2D_rlast,
    input               S_AXI_G2D_rready,
    output [1:0]        S_AXI_G2D_rresp,
    output              S_AXI_G2D_rvalid,
    input  [127:0]      S_AXI_G2D_wdata,
    input               S_AXI_G2D_wlast,
    output              S_AXI_G2D_wready,
    input  [15:0]       S_AXI_G2D_wstrb,
    input               S_AXI_G2D_wvalid,
    input  [31:0]       S_AXI_POOL_araddr,
    input  [1:0]        S_AXI_POOL_arburst,
    input  [3:0]        S_AXI_POOL_arcache,
    input  [3:0]        S_AXI_POOL_arid,
    input  [7:0]        S_AXI_POOL_arlen,
    input  [0:0]        S_AXI_POOL_arlock,
    input  [2:0]        S_AXI_POOL_arprot,
    input  [3:0]        S_AXI_POOL_arqos,
    output              S_AXI_POOL_arready,
    input  [2:0]        S_AXI_POOL_arsize,
    input               S_AXI_POOL_arvalid,
    input  [31:0]       S_AXI_POOL_awaddr,
    input  [1:0]        S_AXI_POOL_awburst,
    input  [3:0]        S_AXI_POOL_awcache,
    input  [3:0]        S_AXI_POOL_awid,
    input  [7:0]        S_AXI_POOL_awlen,
    input  [0:0]        S_AXI_POOL_awlock,
    input  [2:0]        S_AXI_POOL_awprot,
    input  [3:0]        S_AXI_POOL_awqos,
    output              S_AXI_POOL_awready,
    input  [2:0]        S_AXI_POOL_awsize,
    input               S_AXI_POOL_awvalid,
    output [3:0]        S_AXI_POOL_bid,
    input               S_AXI_POOL_bready,
    output [1:0]        S_AXI_POOL_bresp,
    output              S_AXI_POOL_bvalid,
    output [63:0]       S_AXI_POOL_rdata,
    output [3:0]        S_AXI_POOL_rid,
    output              S_AXI_POOL_rlast,
    input               S_AXI_POOL_rready,
    output [1:0]        S_AXI_POOL_rresp,
    output              S_AXI_POOL_rvalid,
    input  [63:0]       S_AXI_POOL_wdata,
    input               S_AXI_POOL_wlast,
    output              S_AXI_POOL_wready,
    input  [7:0]        S_AXI_POOL_wstrb,
    input               S_AXI_POOL_wvalid,
    input  [31:0]       S_AXI_ROMDMA_araddr,
    input  [1:0]        S_AXI_ROMDMA_arburst,
    input  [3:0]        S_AXI_ROMDMA_arcache,
    input  [3:0]        S_AXI_ROMDMA_arid,
    input  [7:0]        S_AXI_ROMDMA_arlen,
    input  [0:0]        S_AXI_ROMDMA_arlock,
    input  [2:0]        S_AXI_ROMDMA_arprot,
    input  [3:0]        S_AXI_ROMDMA_arqos,
    output              S_AXI_ROMDMA_arready,
    input  [2:0]        S_AXI_ROMDMA_arsize,
    input               S_AXI_ROMDMA_arvalid,
    input  [31:0]       S_AXI_ROMDMA_awaddr,
    input  [1:0]        S_AXI_ROMDMA_awburst,
    input  [3:0]        S_AXI_ROMDMA_awcache,
    input  [3:0]        S_AXI_ROMDMA_awid,
    input  [7:0]        S_AXI_ROMDMA_awlen,
    input  [0:0]        S_AXI_ROMDMA_awlock,
    input  [2:0]        S_AXI_ROMDMA_awprot,
    input  [3:0]        S_AXI_ROMDMA_awqos,
    output              S_AXI_ROMDMA_awready,
    input  [2:0]        S_AXI_ROMDMA_awsize,
    input               S_AXI_ROMDMA_awvalid,
    output [3:0]        S_AXI_ROMDMA_bid,
    input               S_AXI_ROMDMA_bready,
    output [1:0]        S_AXI_ROMDMA_bresp,
    output              S_AXI_ROMDMA_bvalid,
    output [31:0]       S_AXI_ROMDMA_rdata,
    output [3:0]        S_AXI_ROMDMA_rid,
    output              S_AXI_ROMDMA_rlast,
    input               S_AXI_ROMDMA_rready,
    output [1:0]        S_AXI_ROMDMA_rresp,
    output              S_AXI_ROMDMA_rvalid,
    input  [31:0]       S_AXI_ROMDMA_wdata,
    input               S_AXI_ROMDMA_wlast,
    output              S_AXI_ROMDMA_wready,
    input  [3:0]        S_AXI_ROMDMA_wstrb,
    input               S_AXI_ROMDMA_wvalid,
    input  [31:0]       S_AXI_SNAP_araddr,
    input  [1:0]        S_AXI_SNAP_arburst,
    input  [3:0]        S_AXI_SNAP_arcache,
    input  [3:0]        S_AXI_SNAP_arid,
    input  [7:0]        S_AXI_SNAP_arlen,
    input  [0:0]        S_AXI_SNAP_arlock,
    input  [2:0]        S_AXI_SNAP_arprot,
    input  [3:0]        S_AXI_SNAP_arqos,
    output              S_AXI_SNAP_arready,
    input  [2:0]        S_AXI_SNAP_arsize,
    input               S_AXI_SNAP_arvalid,
    input  [31:0]       S_AXI_SNAP_awaddr,
    input  [1:0]        S_AXI_SNAP_awburst,
    input  [3:0]        S_AXI_SNAP_awcache,
    input  [3:0]        S_AXI_SNAP_awid,
    input  [7:0]        S_AXI_SNAP_awlen,
    input  [0:0]        S_AXI_SNAP_awlock,
    input  [2:0]        S_AXI_SNAP_awprot,
    input  [3:0]        S_AXI_SNAP_awqos,
    output              S_AXI_SNAP_awready,
    input  [2:0]        S_AXI_SNAP_awsize,
    input               S_AXI_SNAP_awvalid,
    output [3:0]        S_AXI_SNAP_bid,
    input               S_AXI_SNAP_bready,
    output [1:0]        S_AXI_SNAP_bresp,
    output              S_AXI_SNAP_bvalid,
    output [63:0]       S_AXI_SNAP_rdata,
    output [3:0]        S_AXI_SNAP_rid,
    output              S_AXI_SNAP_rlast,
    input               S_AXI_SNAP_rready,
    output [1:0]        S_AXI_SNAP_rresp,
    output              S_AXI_SNAP_rvalid,
    input  [63:0]       S_AXI_SNAP_wdata,
    input               S_AXI_SNAP_wlast,
    output              S_AXI_SNAP_wready,
    input  [7:0]        S_AXI_SNAP_wstrb,
    input               S_AXI_SNAP_wvalid,
    input  [31:0]       S_AXI_TFLD_araddr,
    input  [1:0]        S_AXI_TFLD_arburst,
    input  [3:0]        S_AXI_TFLD_arcache,
    input  [3:0]        S_AXI_TFLD_arid,
    input  [7:0]        S_AXI_TFLD_arlen,
    input  [0:0]        S_AXI_TFLD_arlock,
    input  [2:0]        S_AXI_TFLD_arprot,
    input  [3:0]        S_AXI_TFLD_arqos,
    output              S_AXI_TFLD_arready,
    input  [2:0]        S_AXI_TFLD_arsize,
    input               S_AXI_TFLD_arvalid,
    input  [31:0]       S_AXI_TFLD_awaddr,
    input  [1:0]        S_AXI_TFLD_awburst,
    input  [3:0]        S_AXI_TFLD_awcache,
    input  [3:0]        S_AXI_TFLD_awid,
    input  [7:0]        S_AXI_TFLD_awlen,
    input  [0:0]        S_AXI_TFLD_awlock,
    input  [2:0]        S_AXI_TFLD_awprot,
    input  [3:0]        S_AXI_TFLD_awqos,
    output              S_AXI_TFLD_awready,
    input  [2:0]        S_AXI_TFLD_awsize,
    input               S_AXI_TFLD_awvalid,
    output [3:0]        S_AXI_TFLD_bid,
    input               S_AXI_TFLD_bready,
    output [1:0]        S_AXI_TFLD_bresp,
    output              S_AXI_TFLD_bvalid,
    output [31:0]       S_AXI_TFLD_rdata,
    output [3:0]        S_AXI_TFLD_rid,
    output              S_AXI_TFLD_rlast,
    input               S_AXI_TFLD_rready,
    output [1:0]        S_AXI_TFLD_rresp,
    output              S_AXI_TFLD_rvalid,
    input  [31:0]       S_AXI_TFLD_wdata,
    input               S_AXI_TFLD_wlast,
    output              S_AXI_TFLD_wready,
    input  [3:0]        S_AXI_TFLD_wstrb,
    input               S_AXI_TFLD_wvalid,
    input  [31:0]       S_AXI_TOPK_araddr,
    input  [1:0]        S_AXI_TOPK_arburst,
    input  [3:0]        S_AXI_TOPK_arcache,
    input  [3:0]        S_AXI_TOPK_arid,
    input  [7:0]        S_AXI_TOPK_arlen,
    input  [0:0]        S_AXI_TOPK_arlock,
    input  [2:0]        S_AXI_TOPK_arprot,
    input  [3:0]        S_AXI_TOPK_arqos,
    output              S_AXI_TOPK_arready,
    input  [2:0]        S_AXI_TOPK_arsize,
    input               S_AXI_TOPK_arvalid,
    input  [31:0]       S_AXI_TOPK_awaddr,
    input  [1:0]        S_AXI_TOPK_awburst,
    input  [3:0]        S_AXI_TOPK_awcache,
    input  [3:0]        S_AXI_TOPK_awid,
    input  [7:0]        S_AXI_TOPK_awlen,
    input  [0:0]        S_AXI_TOPK_awlock,
    input  [2:0]        S_AXI_TOPK_awprot,
    input  [3:0]        S_AXI_TOPK_awqos,
    output              S_AXI_TOPK_awready,
    input  [2:0]        S_AXI_TOPK_awsize,
    input               S_AXI_TOPK_awvalid,
    output [3:0]        S_AXI_TOPK_bid,
    input               S_AXI_TOPK_bready,
    output [1:0]        S_AXI_TOPK_bresp,
    output              S_AXI_TOPK_bvalid,
    output [63:0]       S_AXI_TOPK_rdata,
    output [3:0]        S_AXI_TOPK_rid,
    output              S_AXI_TOPK_rlast,
    input               S_AXI_TOPK_rready,
    output [1:0]        S_AXI_TOPK_rresp,
    output              S_AXI_TOPK_rvalid,
    input  [63:0]       S_AXI_TOPK_wdata,
    input               S_AXI_TOPK_wlast,
    output              S_AXI_TOPK_wready,
    input  [7:0]        S_AXI_TOPK_wstrb,
    input               S_AXI_TOPK_wvalid,
    output              calib_done,
    output              clk_50,
    output              locked,
    output              pixel_clk,
    output [0:0]        rst_50_n,
    input               rst_n,
    output              serial_clk,
    input               sys_clk,
    input               tf_ok,
    input               uart_rxd,
    output              uart_txd,
    output              ui_clk,
    output [0:0]        ui_rst_n,
    output              video_locked
);
    assign DDR3_addr = 15'd0;
    assign DDR3_ba = 3'd0;
    assign DDR3_cas_n = 1'd0;
    assign DDR3_ck_n = 1'd0;
    assign DDR3_ck_p = 1'd0;
    assign DDR3_cke = 1'd0;
    assign DDR3_cs_n = 1'd0;
    assign DDR3_dm = 4'd0;
    assign DDR3_odt = 1'd0;
    assign DDR3_ras_n = 1'd0;
    assign DDR3_reset_n = 1'd0;
    assign DDR3_we_n = 1'd0;
    assign M_AXI_CFG_araddr = 32'd0;
    assign M_AXI_CFG_arburst = 2'd0;
    assign M_AXI_CFG_arcache = 4'd0;
    assign M_AXI_CFG_arlen = 8'd0;
    assign M_AXI_CFG_arlock = 1'd0;
    assign M_AXI_CFG_arprot = 3'd0;
    assign M_AXI_CFG_arqos = 4'd0;
    assign M_AXI_CFG_arregion = 4'd0;
    assign M_AXI_CFG_arsize = 3'd0;
    assign M_AXI_CFG_arvalid = 1'd0;
    assign M_AXI_CFG_awaddr = 32'd0;
    assign M_AXI_CFG_awburst = 2'd0;
    assign M_AXI_CFG_awcache = 4'd0;
    assign M_AXI_CFG_awlen = 8'd0;
    assign M_AXI_CFG_awlock = 1'd0;
    assign M_AXI_CFG_awprot = 3'd0;
    assign M_AXI_CFG_awqos = 4'd0;
    assign M_AXI_CFG_awregion = 4'd0;
    assign M_AXI_CFG_awsize = 3'd0;
    assign M_AXI_CFG_awvalid = 1'd0;
    assign M_AXI_CFG_bready = 1'd0;
    assign M_AXI_CFG_rready = 1'd0;
    assign M_AXI_CFG_wdata = 32'd0;
    assign M_AXI_CFG_wlast = 1'd0;
    assign M_AXI_CFG_wstrb = 4'd0;
    assign M_AXI_CFG_wvalid = 1'd0;
    assign M_AXI_POOLCFG_araddr = 32'd0;
    assign M_AXI_POOLCFG_arburst = 2'd0;
    assign M_AXI_POOLCFG_arcache = 4'd0;
    assign M_AXI_POOLCFG_arlen = 8'd0;
    assign M_AXI_POOLCFG_arlock = 1'd0;
    assign M_AXI_POOLCFG_arprot = 3'd0;
    assign M_AXI_POOLCFG_arqos = 4'd0;
    assign M_AXI_POOLCFG_arregion = 4'd0;
    assign M_AXI_POOLCFG_arsize = 3'd0;
    assign M_AXI_POOLCFG_arvalid = 1'd0;
    assign M_AXI_POOLCFG_awaddr = 32'd0;
    assign M_AXI_POOLCFG_awburst = 2'd0;
    assign M_AXI_POOLCFG_awcache = 4'd0;
    assign M_AXI_POOLCFG_awlen = 8'd0;
    assign M_AXI_POOLCFG_awlock = 1'd0;
    assign M_AXI_POOLCFG_awprot = 3'd0;
    assign M_AXI_POOLCFG_awqos = 4'd0;
    assign M_AXI_POOLCFG_awregion = 4'd0;
    assign M_AXI_POOLCFG_awsize = 3'd0;
    assign M_AXI_POOLCFG_awvalid = 1'd0;
    assign M_AXI_POOLCFG_bready = 1'd0;
    assign M_AXI_POOLCFG_rready = 1'd0;
    assign M_AXI_POOLCFG_wdata = 32'd0;
    assign M_AXI_POOLCFG_wlast = 1'd0;
    assign M_AXI_POOLCFG_wstrb = 4'd0;
    assign M_AXI_POOLCFG_wvalid = 1'd0;
    assign M_AXI_SNAPCFG_araddr = 32'd0;
    assign M_AXI_SNAPCFG_arburst = 2'd0;
    assign M_AXI_SNAPCFG_arcache = 4'd0;
    assign M_AXI_SNAPCFG_arlen = 8'd0;
    assign M_AXI_SNAPCFG_arlock = 1'd0;
    assign M_AXI_SNAPCFG_arprot = 3'd0;
    assign M_AXI_SNAPCFG_arqos = 4'd0;
    assign M_AXI_SNAPCFG_arregion = 4'd0;
    assign M_AXI_SNAPCFG_arsize = 3'd0;
    assign M_AXI_SNAPCFG_arvalid = 1'd0;
    assign M_AXI_SNAPCFG_awaddr = 32'd0;
    assign M_AXI_SNAPCFG_awburst = 2'd0;
    assign M_AXI_SNAPCFG_awcache = 4'd0;
    assign M_AXI_SNAPCFG_awlen = 8'd0;
    assign M_AXI_SNAPCFG_awlock = 1'd0;
    assign M_AXI_SNAPCFG_awprot = 3'd0;
    assign M_AXI_SNAPCFG_awqos = 4'd0;
    assign M_AXI_SNAPCFG_awregion = 4'd0;
    assign M_AXI_SNAPCFG_awsize = 3'd0;
    assign M_AXI_SNAPCFG_awvalid = 1'd0;
    assign M_AXI_SNAPCFG_bready = 1'd0;
    assign M_AXI_SNAPCFG_rready = 1'd0;
    assign M_AXI_SNAPCFG_wdata = 32'd0;
    assign M_AXI_SNAPCFG_wlast = 1'd0;
    assign M_AXI_SNAPCFG_wstrb = 4'd0;
    assign M_AXI_SNAPCFG_wvalid = 1'd0;
    assign M_AXI_TOPKCFG_araddr = 32'd0;
    assign M_AXI_TOPKCFG_arburst = 2'd0;
    assign M_AXI_TOPKCFG_arcache = 4'd0;
    assign M_AXI_TOPKCFG_arlen = 8'd0;
    assign M_AXI_TOPKCFG_arlock = 1'd0;
    assign M_AXI_TOPKCFG_arprot = 3'd0;
    assign M_AXI_TOPKCFG_arqos = 4'd0;
    assign M_AXI_TOPKCFG_arregion = 4'd0;
    assign M_AXI_TOPKCFG_arsize = 3'd0;
    assign M_AXI_TOPKCFG_arvalid = 1'd0;
    assign M_AXI_TOPKCFG_awaddr = 32'd0;
    assign M_AXI_TOPKCFG_awburst = 2'd0;
    assign M_AXI_TOPKCFG_awcache = 4'd0;
    assign M_AXI_TOPKCFG_awlen = 8'd0;
    assign M_AXI_TOPKCFG_awlock = 1'd0;
    assign M_AXI_TOPKCFG_awprot = 3'd0;
    assign M_AXI_TOPKCFG_awqos = 4'd0;
    assign M_AXI_TOPKCFG_awregion = 4'd0;
    assign M_AXI_TOPKCFG_awsize = 3'd0;
    assign M_AXI_TOPKCFG_awvalid = 1'd0;
    assign M_AXI_TOPKCFG_bready = 1'd0;
    assign M_AXI_TOPKCFG_rready = 1'd0;
    assign M_AXI_TOPKCFG_wdata = 32'd0;
    assign M_AXI_TOPKCFG_wlast = 1'd0;
    assign M_AXI_TOPKCFG_wstrb = 4'd0;
    assign M_AXI_TOPKCFG_wvalid = 1'd0;
    assign S_AXI_DISP_arready = 1'd0;
    assign S_AXI_DISP_awready = 1'd0;
    assign S_AXI_DISP_bid = 4'd0;
    assign S_AXI_DISP_bresp = 2'd0;
    assign S_AXI_DISP_bvalid = 1'd0;
    assign S_AXI_DISP_rdata = 128'd0;
    assign S_AXI_DISP_rid = 4'd0;
    assign S_AXI_DISP_rlast = 1'd0;
    assign S_AXI_DISP_rresp = 2'd0;
    assign S_AXI_DISP_rvalid = 1'd0;
    assign S_AXI_DISP_wready = 1'd0;
    assign S_AXI_ENGINE_arready = 1'd0;
    assign S_AXI_ENGINE_awready = 1'd0;
    assign S_AXI_ENGINE_bid = 4'd0;
    assign S_AXI_ENGINE_bresp = 2'd0;
    assign S_AXI_ENGINE_bvalid = 1'd0;
    assign S_AXI_ENGINE_rdata = 256'd0;
    assign S_AXI_ENGINE_rid = 4'd0;
    assign S_AXI_ENGINE_rlast = 1'd0;
    assign S_AXI_ENGINE_rresp = 2'd0;
    assign S_AXI_ENGINE_rvalid = 1'd0;
    assign S_AXI_ENGINE_wready = 1'd0;
    assign S_AXI_G2D_arready = 1'd0;
    assign S_AXI_G2D_awready = 1'd0;
    assign S_AXI_G2D_bid = 4'd0;
    assign S_AXI_G2D_bresp = 2'd0;
    assign S_AXI_G2D_bvalid = 1'd0;
    assign S_AXI_G2D_rdata = 128'd0;
    assign S_AXI_G2D_rid = 4'd0;
    assign S_AXI_G2D_rlast = 1'd0;
    assign S_AXI_G2D_rresp = 2'd0;
    assign S_AXI_G2D_rvalid = 1'd0;
    assign S_AXI_G2D_wready = 1'd0;
    assign S_AXI_POOL_arready = 1'd0;
    assign S_AXI_POOL_awready = 1'd0;
    assign S_AXI_POOL_bid = 4'd0;
    assign S_AXI_POOL_bresp = 2'd0;
    assign S_AXI_POOL_bvalid = 1'd0;
    assign S_AXI_POOL_rdata = 64'd0;
    assign S_AXI_POOL_rid = 4'd0;
    assign S_AXI_POOL_rlast = 1'd0;
    assign S_AXI_POOL_rresp = 2'd0;
    assign S_AXI_POOL_rvalid = 1'd0;
    assign S_AXI_POOL_wready = 1'd0;
    assign S_AXI_ROMDMA_arready = 1'd0;
    assign S_AXI_ROMDMA_awready = 1'd0;
    assign S_AXI_ROMDMA_bid = 4'd0;
    assign S_AXI_ROMDMA_bresp = 2'd0;
    assign S_AXI_ROMDMA_bvalid = 1'd0;
    assign S_AXI_ROMDMA_rdata = 32'd0;
    assign S_AXI_ROMDMA_rid = 4'd0;
    assign S_AXI_ROMDMA_rlast = 1'd0;
    assign S_AXI_ROMDMA_rresp = 2'd0;
    assign S_AXI_ROMDMA_rvalid = 1'd0;
    assign S_AXI_ROMDMA_wready = 1'd0;
    assign S_AXI_SNAP_arready = 1'd0;
    assign S_AXI_SNAP_awready = 1'd0;
    assign S_AXI_SNAP_bid = 4'd0;
    assign S_AXI_SNAP_bresp = 2'd0;
    assign S_AXI_SNAP_bvalid = 1'd0;
    assign S_AXI_SNAP_rdata = 64'd0;
    assign S_AXI_SNAP_rid = 4'd0;
    assign S_AXI_SNAP_rlast = 1'd0;
    assign S_AXI_SNAP_rresp = 2'd0;
    assign S_AXI_SNAP_rvalid = 1'd0;
    assign S_AXI_SNAP_wready = 1'd0;
    assign S_AXI_TFLD_arready = 1'd0;
    assign S_AXI_TFLD_awready = 1'd0;
    assign S_AXI_TFLD_bid = 4'd0;
    assign S_AXI_TFLD_bresp = 2'd0;
    assign S_AXI_TFLD_bvalid = 1'd0;
    assign S_AXI_TFLD_rdata = 32'd0;
    assign S_AXI_TFLD_rid = 4'd0;
    assign S_AXI_TFLD_rlast = 1'd0;
    assign S_AXI_TFLD_rresp = 2'd0;
    assign S_AXI_TFLD_rvalid = 1'd0;
    assign S_AXI_TFLD_wready = 1'd0;
    assign S_AXI_TOPK_arready = 1'd0;
    assign S_AXI_TOPK_awready = 1'd0;
    assign S_AXI_TOPK_bid = 4'd0;
    assign S_AXI_TOPK_bresp = 2'd0;
    assign S_AXI_TOPK_bvalid = 1'd0;
    assign S_AXI_TOPK_rdata = 64'd0;
    assign S_AXI_TOPK_rid = 4'd0;
    assign S_AXI_TOPK_rlast = 1'd0;
    assign S_AXI_TOPK_rresp = 2'd0;
    assign S_AXI_TOPK_rvalid = 1'd0;
    assign S_AXI_TOPK_wready = 1'd0;
    assign calib_done = 1'd0;
    assign clk_50 = 1'd0;
    assign locked = 1'd0;
    assign pixel_clk = 1'd0;
    assign rst_50_n = 1'd0;
    assign serial_clk = 1'd0;
    assign uart_txd = 1'd0;
    assign ui_clk = 1'd0;
    assign ui_rst_n = 1'd0;
    assign video_locked = 1'd0;
endmodule

module rgb2dvi #(
    parameter kClkRange = 1, parameter kGenerateSerialClk = 1'b0
)(
    TMDS_Clk_p, TMDS_Clk_n, TMDS_Data_p, TMDS_Data_n,
    aRst, vid_pData, vid_pVDE, vid_pHSync, vid_pVSync, PixelClk, SerialClk
);
    input TMDS_Clk_p, TMDS_Clk_n;
    input [2:0] TMDS_Data_p, TMDS_Data_n;
    input aRst, PixelClk, SerialClk;
    input [23:0] vid_pData;
    input vid_pVDE, vid_pHSync, vid_pVSync;
endmodule

