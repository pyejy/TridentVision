# gen_stubs.py — 机械生成 sim/stubs.v（复用 tools/lint_stubs_bd.v 的 BD 端口表，避免手抄出错）
# 输出：TridentVision_ip/ip_core/sim/stubs.v
# 内容：fifo_generator_0 / clk_wiz / gmii_to_rgmii / rgb2dvi / tv3h_bd_wrapper 最小桩
import re, pathlib

ROOT = pathlib.Path(r"C:\Users\ASUS\Documents\kimi\workspace")
SRC_BD = ROOT / r"TridentVision_auto_work\stage3_hdmi\tools\lint_stubs_bd.v"
OUT    = ROOT / r"TridentVision_ip\ip_core\sim\stubs.v"

bd_text = SRC_BD.read_text(encoding="utf-8")

# 抽出 tv3h_bd_wrapper 模块（含 tie-0 驱动），到 endmodule 为止（rgb2dvi 在其后，不取）
m = re.search(r"module tv3h_bd_wrapper.*?^endmodule", bd_text, re.S | re.M)
assert m, "tv3h_bd_wrapper not found in lint_stubs_bd.v"
bd_stub = m.group(0)

header = """// ============================================================================
// stubs.v — tv3_ip_core 层次 elaboration 用最小桩（不参与综合、不参与交付）
// 覆盖：fifo_generator_0（行缓冲 FIFO IP）、clk_wiz（udp_rx_top 内部）、
//       gmii_to_rgmii（GigE IP）、rgb2dvi（TMDS 编码 IP，hdmi_display 内部）、
//       tv3h_bd_wrapper（BD：MIG+MicroBlaze+SmartConnect+clk_wiz——
//       端口表机械取自 stage3_hdmi/tools/lint_stubs_bd.v，与新胶合顶层
//       bd_i 例化逐一对账；内部端口全部 tie 0）。
// DNA_PORT 不在这里：复用同目录 DNA_PORT_sim.v（license 回归共用，防重名）。
// ============================================================================

// ---- fifo_generator_0：行缓冲异步 FIFO（128b，FWFT；水位宽按顶层 12b 口径） ----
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

// ---- clk_wiz：udp_rx_top 内部 50→200(IDELAY ref)/50(MDIO) ----
module clk_wiz (
    input  wire clk_in1,
    output wire clk_out1,
    output wire clk_out2,
    input  wire resetn
);
    assign clk_out1 = clk_in1; assign clk_out2 = clk_in1;
endmodule

// ---- gmii_to_rgmii：RGMII↔GMII 转换 IP ----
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

// ---- rgb2dvi：TMDS 编码 IP（hdmi_display 内部；方向按真实 IP 口径） ----
module rgb2dvi #(
    parameter kClkRange = 1, parameter kGenerateSerialClk = 1'b0
)(
    output wire        TMDS_Clk_p,
    output wire        TMDS_Clk_n,
    output wire [2:0]  TMDS_Data_p,
    output wire [2:0]  TMDS_Data_n,
    input  wire        aRst,
    input  wire [23:0] vid_pData,
    input  wire        vid_pVDE,
    input  wire        vid_pHSync,
    input  wire        vid_pVSync,
    input  wire        PixelClk,
    input  wire        SerialClk
);
    assign TMDS_Clk_p = 1'b0; assign TMDS_Clk_n = 1'b0;
    assign TMDS_Data_p = 3'd0; assign TMDS_Data_n = 3'd0;
endmodule

"""

OUT.write_text(header + bd_stub + "\n", encoding="utf-8")
print("written:", OUT)
print("bytes:", OUT.stat().st_size)
