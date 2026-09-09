// ============================================================================
// window_gen.v — 3×3 窗口生成器（每拍 1 列）
// 输入三行同列像素（line_buffer 的 row0/1/2 输出），内部列移位寄存：
//   拍 t 采样后，win[ky][kx] = 行 ky、列 x-2+kx（kx=2 为最新列）。
// out_win 打包顺序 tap-major：tap = ky*3+kx，tap*PIX_W 起。
// bypass=1（1×1 卷积旁路）：中心 tap(4) 直接输出 in_row0（零延迟），
// 其余 tap 保持移位窗（不使用）。
// 边界零像素由控制侧以 in_pix=0 注入（本模块无坐标概念）。
// ============================================================================
module window_gen #(
    parameter PIX_W = 256
) (
    input  wire                clk,
    input  wire                rst_n,
    input  wire                in_valid,
    input  wire                bypass,
    input  wire [PIX_W-1:0]    in_row0,
    input  wire [PIX_W-1:0]    in_row1,
    input  wire [PIX_W-1:0]    in_row2,
    output wire [9*PIX_W-1:0]  out_win,
    output reg                 out_valid
);
    reg [PIX_W-1:0] w [0:2][0:2];   // w[行][列]，列 2 = 最新
    integer r;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (r = 0; r < 3; r = r + 1) begin
                w[r][0] <= {PIX_W{1'b0}};
                w[r][1] <= {PIX_W{1'b0}};
                w[r][2] <= {PIX_W{1'b0}};
            end
            out_valid <= 1'b0;
        end else begin
            out_valid <= in_valid;
            if (in_valid) begin
                for (r = 0; r < 3; r = r + 1) begin
                    w[r][0] <= w[r][1];
                    w[r][1] <= w[r][2];
                end
                w[0][2] <= in_row2;   // tap ky=0 = 最旧行（窗顶）
                w[1][2] <= in_row1;
                w[2][2] <= in_row0;   // tap ky=2 = 当前行（窗底）
            end
        end
    end
    genvar gy, gx;
    generate
        for (gy = 0; gy < 3; gy = gy + 1) begin : ROW
            for (gx = 0; gx < 3; gx = gx + 1) begin : COL
                assign out_win[(gy*3+gx)*PIX_W +: PIX_W] =
                    (bypass && gy == 1 && gx == 1) ? in_row0 : w[gy][gx];
            end
        end
    endgenerate
endmodule
