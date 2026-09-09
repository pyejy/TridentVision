// lint_stubs.v — iverilog 全捞用 IP/厂商原语桩（不参与综合）
module fifo_generator_0 (
    input  wire         rst,
    input  wire         wr_clk,
    input  wire [127:0] din,
    input  wire         wr_en,
    output wire         full,
    output wire [10:0]  wr_data_count,
    input  wire         rd_clk,
    output wire [127:0] dout,
    input  wire         rd_en,
    output wire         empty
);
    assign full = 1'b0; assign dout = 128'd0; assign empty = 1'b1;
    assign wr_data_count = 11'd0;
endmodule

module clk_wiz (
    input  wire clk_in1,
    output wire clk_out1,
    output wire clk_out2,
    input  wire resetn
);
    assign clk_out1 = clk_in1; assign clk_out2 = clk_in1;
endmodule

module gmii_to_rgmii(
    input              refclk_200m,
    output             gmii_rxc,
    output             gmii_rxdv,
    output      [7:0]  gmii_rxd,
    output             gmii_txc,
    input              gmii_txen,
    input       [7:0]  gmii_txd,
    input              rgmii_rxc,
    input              rgmii_rx_ctrl,
    input       [3:0]  rgmii_rxd,
    output             rgmii_txc,
    output             rgmii_tx_ctrl,
    output      [3:0]  rgmii_txd
);
    assign gmii_rxc = rgmii_rxc; assign gmii_rxdv = rgmii_rx_ctrl;
    assign gmii_rxd = 8'd0; assign gmii_txc = rgmii_rxc;
    assign rgmii_txc = 1'b0; assign rgmii_tx_ctrl = 1'b0; assign rgmii_txd = 4'd0;
endmodule
