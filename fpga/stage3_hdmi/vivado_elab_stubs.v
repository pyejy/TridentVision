// ============================================================================
// vivado_elab_stubs.v — check_elab_ip3.tcl 专用最小桩（仅综合前 elab 用，不进工程）
// 背景：vivado/tv3h.gen/sources_1/ip 下无 fifo_generator_0 / clk_wiz 已生成桩，
//       非工程模式 elab 需要这两个模块的端口定义。
// 端口与 TridentVision_ip/ip_core/sim/stubs.v 保持一致（iverilog 已验证）。
// 注：gmii_to_rgmii 是 gige/ 真实 RTL，不桩；DNA_PORT/OSERDES 等 unisim Vivado 内建。
// ============================================================================
`timescale 1ns/1ps

// ---- fifo_generator_0：128bit × 2048 深异步 FIFO（FWFT + wr_data_count） ----
module fifo_generator_0 (
    input  wire         rst,
    input  wire         wr_clk,
    input  wire [127:0] din,
    input  wire         wr_en,
    output wire         full,
    output wire [11:0]  wr_data_count,
    input  wire         rd_clk,
    output wire [127:0] dout,
    input  wire         rd_en,
    output wire         empty
);
    assign full = 1'b0; assign dout = 128'd0; assign empty = 1'b1;
    assign wr_data_count = 12'd0;
endmodule

// ---- clk_wiz：udp_rx_top 内部 75→200(IDELAY ref)/50(MDIO) ----
module clk_wiz (
    input  wire clk_in1,
    output wire clk_out1,
    output wire clk_out2,
    input  wire resetn
);
    assign clk_out1 = clk_in1; assign clk_out2 = clk_in1;
endmodule
