// =============================================================================
// async_fifo.v
// 标准 Gray 码双时钟异步 FIFO
// 纯 Verilog 实现, 无需 FIFO IP 核, 便于 Icarus 仿真与 Vivado 综合
// 用途: gvsp_to_ddr_adapter 的 pixel_clk(125MHz) → ui_clk(200MHz) 像素缓冲
// §33（2026-07-29）：组合读(FWFT) → 同步读寄存储（标准读语义）
//   原因: 1024 深分布式 RAM 异步读 mux 树(LUT6+MUXF7+MUXF8) + Debayer 加法器
//   单拍 7.9ns > 200M 的 5ns 预算（impl_1 clk_pll_i WNS -2.985 / 5224EP）。
//   rd_en 后下一拍 dout 有效；mem 改推 BRAM（同步读天然契合, 读写路径都短）。
//   消费侧 gvsp_to_ddr_adapter 已配套 pop_d1 流水（弹出当拍锁存上下文）。
// =============================================================================
module async_fifo #(
    parameter DW = 8,        // 数据宽度
    parameter AW = 10        // 地址位宽, 深度 = 2^AW = 1024
)(
    // 写时钟域
    input  wire           wr_clk,
    input  wire           wr_rst_n,
    input  wire           wr_en,
    input  wire [DW-1:0]  din,
    output wire           full,
    // 读时钟域
    input  wire           rd_clk,
    input  wire           rd_rst_n,
    input  wire           rd_en,
    output wire [DW-1:0]  dout,     // §33：标准读——rd_en 后下一拍有效（BRAM 同步读）
    output wire           empty
);

localparam DEPTH = (1 << AW);

// 存储（§33：同步读 → BRAM SDP；写 wr_clk / 读 rd_clk 双钟各自寄存）
(* ram_style = "block" *) reg [DW-1:0] mem [0:DEPTH-1];

// =========================================================================
// 写指针 (wr_clk 域, 二进制 + Gray)
// =========================================================================
reg [AW:0] wr_ptr_bin, wr_ptr_gray;

wire [AW:0] wr_ptr_bin_next  = wr_ptr_bin + ((wr_en && !full) ? 1'b1 : 1'b0);
wire [AW:0] wr_ptr_gray_next = (wr_ptr_bin_next >> 1) ^ wr_ptr_bin_next;

always @(posedge wr_clk or negedge wr_rst_n) begin
    if (!wr_rst_n) begin
        wr_ptr_bin  <= {(AW+1){1'b0}};
        wr_ptr_gray <= {(AW+1){1'b0}};
    end else begin
        wr_ptr_bin  <= wr_ptr_bin_next;
        wr_ptr_gray <= wr_ptr_gray_next;
    end
end

// 写存储
always @(posedge wr_clk) begin
    if (wr_en && !full)
        mem[wr_ptr_bin[AW-1:0]] <= din;
end

// =========================================================================
// 读指针 (rd_clk 域, 二进制 + Gray)
// =========================================================================
reg [AW:0] rd_ptr_bin, rd_ptr_gray;

wire [AW:0] rd_ptr_bin_next  = rd_ptr_bin + ((rd_en && !empty) ? 1'b1 : 1'b0);
wire [AW:0] rd_ptr_gray_next = (rd_ptr_bin_next >> 1) ^ rd_ptr_bin_next;

always @(posedge rd_clk or negedge rd_rst_n) begin
    if (!rd_rst_n) begin
        rd_ptr_bin  <= {(AW+1){1'b0}};
        rd_ptr_gray <= {(AW+1){1'b0}};
    end else begin
        rd_ptr_bin  <= rd_ptr_bin_next;
        rd_ptr_gray <= rd_ptr_gray_next;
    end
end

// =========================================================================
// 指针跨域同步 (2级触发器)
// =========================================================================
reg [AW:0] rd_gray_w1, rd_gray_w2;   // 读指针 → 写域
reg [AW:0] wr_gray_r1, wr_gray_r2;   // 写指针 → 读域

always @(posedge wr_clk or negedge wr_rst_n) begin
    if (!wr_rst_n) begin
        rd_gray_w1 <= {(AW+1){1'b0}};
        rd_gray_w2 <= {(AW+1){1'b0}};
    end else begin
        rd_gray_w1 <= rd_ptr_gray;
        rd_gray_w2 <= rd_gray_w1;
    end
end

always @(posedge rd_clk or negedge rd_rst_n) begin
    if (!rd_rst_n) begin
        wr_gray_r1 <= {(AW+1){1'b0}};
        wr_gray_r2 <= {(AW+1){1'b0}};
    end else begin
        wr_gray_r1 <= wr_ptr_gray;
        wr_gray_r2 <= wr_gray_r1;
    end
end

// =========================================================================
// full / empty 判断
// =========================================================================
// full 必须寄存器化: 若用组合逻辑 wr_ptr_gray_next→full→wr_ptr_bin_next
// →wr_ptr_gray_next 会形成组合环, 仿真器在特定取值下零时间振荡卡死
reg full_r;
always @(posedge wr_clk or negedge wr_rst_n) begin
    if (!wr_rst_n)
        full_r <= 1'b0;
    else
        full_r <= (wr_ptr_gray_next == {~rd_gray_w2[AW:AW-1], rd_gray_w2[AW-2:0]});
end
assign full = full_r;

// empty: 读指针追平同步后的写指针 (两侧均为寄存器, 无组合环)
assign empty = (rd_ptr_gray == wr_gray_r2);

// §33：同步读寄存（BRAM 推断：地址 rd_ptr_bin 本为寄存器，读数据再寄存一拍）
// rd_en 于拍 T 弹出 → 拍 T+1 dout = mem[rd_ptr(T)] 即被弹字；无弹出时 dout
// 持续跟踪 mem[rd_ptr]，仅 pop_d1 那一拍被消费侧采样，语义严格等价标准读。
reg [DW-1:0] dout_r;
always @(posedge rd_clk) begin
    dout_r <= mem[rd_ptr_bin[AW-1:0]];
end
assign dout = dout_r;

endmodule
