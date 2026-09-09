// ============================================================================
// line_buffer.v — N 行 BRAM 行缓冲（流式，每拍 1 像素）
// out_row0 = 当前行输入直通，out_row1 = 上一行同列，out_row2 = 上上行同列。
// v3 综合化（M4a）：移位链 → 环形 BRAM（同步写 + 同步读 READ_FIRST 旧值）。
//   每级一个 RAM：写 mem[wptr]<=上游；读 rd<=mem[wptr+1 mod WIDTH]（该位置
//   旧值恰为 WIDTH 拍前写入）。寄存读出与原移位链版延迟逐拍对齐，U2 不变。
// ============================================================================
module line_buffer #(
    parameter WIDTH = 640,          // 行宽（像素）
    parameter PIX_W = 256           // 像素位宽（16ch × int16 打包）
) (
    input  wire              clk,
    input  wire              rst_n,
    input  wire              in_valid,
    input  wire [PIX_W-1:0]  in_pix,
    output wire [PIX_W-1:0]  out_row0,
    output wire [PIX_W-1:0]  out_row1,
    output wire [PIX_W-1:0]  out_row2
);
    (* ram_style = "block" *) reg [PIX_W-1:0] mem1 [0:WIDTH-1];
    (* ram_style = "block" *) reg [PIX_W-1:0] mem2 [0:WIDTH-1];
    reg [9:0] wptr;
    reg [PIX_W-1:0] rd1, rd2;
    wire [9:0] raddr = (wptr == WIDTH-1) ? 10'd0 : wptr + 10'd1;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) wptr <= 10'd0;
        else if (in_valid)
            wptr <= (wptr == WIDTH-1) ? 10'd0 : wptr + 10'd1;
    end

    always @(posedge clk) begin
        if (in_valid) begin
            mem1[wptr] <= in_pix;   // 同步写
            rd1 <= mem1[raddr];     // 同步读（旧值 = WIDTH 拍前写入的像素）
            mem2[wptr] <= rd1;      // 第二级写第一级输出
            rd2 <= mem2[raddr];
        end
    end

    assign out_row0 = in_pix;
    assign out_row1 = rd1;
    assign out_row2 = rd2;
endmodule
