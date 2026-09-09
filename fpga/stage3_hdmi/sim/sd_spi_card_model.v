// ============================================================================
// sd_spi_card_model.v — tb 专用 SD 卡行为模型（SPI 模式, SDHC 块寻址）
// 配合 spi_master CPOL=1/CPHA=1：idle SCK 高；MISO 下降沿更新、MOSI 上升沿采样。
// 命令支持：CMD0/CMD8(R7)/CMD55/ACMD41(首次 idle 注入)/CMD16/CMD17(0xFE+512B+2B)
// 错误注入：inj_absent=1 MISO 恒 1；inj_super_bad=1 super_crc 字段翻转；inj_wt_bad=1
//   weights 区首字节翻转。注入是"读时翻转"，mem 本体不动（撤注入即恢复）。
// 镜像：$readmemh HEX_FILE（字节数组, 每行一个 hex 字节），LBA*n+512 线性布局。
// ============================================================================
`timescale 1ns/1ps
module sd_spi_card_model #(
    parameter HEX_FILE   = "tb_tf_image.hex",
    parameter MEM_BYTES  = 26*512,          // 迷你镜像 26 扇区
    parameter WT_LBA     = 16,              // inj_wt_bad 目标区
    parameter SUPER_CRC_OFF = 10'd56        // super_crc 字段在 LBA0 的偏移
)(
    input  wire sd_clk,
    input  wire sd_cs,
    input  wire sd_mosi,
    output reg  sd_miso,
    input  wire inj_absent,
    input  wire inj_super_bad,
    input  wire inj_wt_bad
);
    reg [7:0] mem [0:MEM_BYTES-1];
    integer i;
    initial begin
        for (i = 0; i < MEM_BYTES; i = i + 1) mem[i] = 8'h00;
        $readmemh(HEX_FILE, mem);
    end

    // ---------------- MISO 发送（下降沿更新；tx_n==0 装载 tx_next） ----------------
    reg [7:0] tx_sh, tx_next;
    reg [2:0] tx_n;
    always @(negedge sd_clk or posedge sd_cs) begin
        if (sd_cs) begin
            sd_miso <= 1'b1;
            tx_sh   <= 8'hFF;
            tx_n    <= 3'd0;
        end else if (inj_absent) begin
            sd_miso <= 1'b1;               // 卡缺席：MISO 恒高
        end else begin
            if (tx_n == 3'd0) begin
                sd_miso <= tx_next[7];
                tx_sh   <= {tx_next[6:0], 1'b1};
                tx_n    <= 3'd1;
            end else begin
                sd_miso <= tx_sh[7];
                tx_sh   <= {tx_sh[6:0], 1'b1};
                tx_n    <= (tx_n == 3'd7) ? 3'd0 : tx_n + 3'd1;
            end
        end
    end

    // ---------------- MOSI 接收 + 命令状态机（上升沿采样） ----------------
    reg [7:0]  rx_sh;
    reg [2:0]  rx_n;
    reg [2:0]  cmd_idx;             // 0..5 命令字节计数
    reg [47:0] cmd_buf;
    reg        resp_phase;          // 0=收命令 1=吐响应
    reg [9:0]  resp_idx;            // 响应队列进度
    reg [9:0]  resp_len;
    reg [31:0] cur_lba;
    reg        acmd41_seen;         // 首次 ACMD41 回 idle(0x01)
    reg [7:0]  resp_byte;

    // 响应字节查表（组合）：resp_idx → 本字节内容
    // 布局：CMD8:  [0]=R1 [1..4]=R7；CMD17: [0]=R1 [1]=FF [2]=FE [3..514]=data [515,516]=FF
    reg [7:0] cmd_kind;             // 8'd8 / 8'd17 / 8'd0 其它
    always @(*) begin
        resp_byte = 8'hFF;
        if (cmd_kind == 8'd8) begin
            case (resp_idx)
                10'd0: resp_byte = 8'h01;
                10'd1: resp_byte = 8'h00;
                10'd2: resp_byte = 8'h00;
                10'd3: resp_byte = 8'h01;
                10'd4: resp_byte = 8'hAA;
                default: resp_byte = 8'hFF;
            endcase
        end else if (cmd_kind == 8'd41) begin
            case (resp_idx)
                10'd0: resp_byte = acmd41_seen ? 8'h00 : 8'h01;
                default: resp_byte = 8'hFF;
            endcase
        end else if (cmd_kind == 8'd17) begin
            if (resp_idx == 10'd0)      resp_byte = 8'h00;
            else if (resp_idx == 10'd1) resp_byte = 8'hFF;
            else if (resp_idx == 10'd2) resp_byte = 8'hFE;
            else if (resp_idx >= 10'd3 && resp_idx <= 10'd514) begin
                resp_byte = mem[cur_lba*512 + (resp_idx - 10'd3)];
                // 错误注入：super_crc 字段翻转 / weights 区首字节翻转
                if (inj_super_bad && cur_lba == 32'd0 &&
                    (resp_idx - 10'd3) >= SUPER_CRC_OFF && (resp_idx - 10'd3) < SUPER_CRC_OFF + 4)
                    resp_byte = resp_byte ^ 8'hA5;
                if (inj_wt_bad && cur_lba == WT_LBA && resp_idx == 10'd3)
                    resp_byte = resp_byte ^ 8'h5A;
            end else resp_byte = 8'hFF;
        end else begin                  // CMD0/CMD8(同idle)/CMD55 → R1=0x01；CMD16/CMD17 就绪后 → 0x00
            case (resp_idx)
                10'd0: resp_byte = (cmd_kind == 8'd16 || cmd_kind == 8'd17) ? 8'h00 : 8'h01;
                default: resp_byte = 8'hFF;
            endcase
        end
    end

    wire [7:0]  rx_byte = {rx_sh[6:0], sd_mosi};
    wire [47:0] cmd_full = {cmd_buf[39:0], rx_byte};
    always @(posedge sd_clk or posedge sd_cs) begin
        if (sd_cs) begin
            rx_sh <= 8'd0;  rx_n <= 3'd0;
            cmd_idx <= 3'd0;  cmd_buf <= 48'd0;
            resp_phase <= 1'b0;  resp_idx <= 10'd0;  resp_len <= 10'd0;
            cmd_kind <= 8'd0;  tx_next <= 8'hFF;
        end else begin
            rx_sh <= rx_byte;
            if (rx_n == 3'd7) begin
                rx_n <= 3'd0;
                if (!resp_phase) begin
                    // ---- 收命令 6 字节 ----
                    cmd_buf <= cmd_full;
                    if (cmd_idx == 3'd5) begin
                        cmd_idx <= 3'd0;
                        resp_phase <= 1'b1;
                        resp_idx <= 10'd0;
                        case (cmd_full[45:40])                // 命令号（去 0x40 前缀）
                            6'd8:  begin cmd_kind <= 8'd8;  resp_len <= 10'd5;  end
                            6'd55: begin cmd_kind <= 8'd55; resp_len <= 10'd1;  end
                            6'd41: begin cmd_kind <= 8'd41; resp_len <= 10'd1;
                                         acmd41_seen <= 1'b1; end
                            6'd17: begin cmd_kind <= 8'd17; resp_len <= 10'd517;
                                         cur_lba <= cmd_full[39:8]; end
                            6'd16: begin cmd_kind <= 8'd16; resp_len <= 10'd1;  end
                            default: begin cmd_kind <= 8'd0; resp_len <= 10'd1; end
                        endcase
                        tx_next <= 8'hFF;      // 占位；R1 在下一字节边界经 resp_byte 装载
                    end else begin
                        cmd_idx <= cmd_idx + 3'd1;
                        tx_next <= 8'hFF;
                    end
                end else begin
                    // ---- 吐响应：本字节已被收，准备下一字节 ----
                    resp_idx <= resp_idx + 10'd1;
                    tx_next <= resp_byte;      // 注意: resp_byte 用旧 resp_idx（组合, 本拍）
                    if (resp_idx >= resp_len) tx_next <= 8'hFF;
                end
            end else begin
                rx_n <= rx_n + 3'd1;
            end
        end
    end
endmodule
