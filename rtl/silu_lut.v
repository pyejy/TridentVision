// ============================================================================
// silu_lut.v — SiLU 激活 LUT（Q6.13 → Q6.13）
// 表与 yolo26_c/lut_silu_{y,dy}.mem 同源（256 段，域 [-8,24]，18bit Q6.13）。
// 关键规则（FIXED_VALIDATION.md §2.3）：
//   域外 mux：x >  24*8192 (=196608) → 恒等直通；x < -8*8192 (=-65536) → 钳 0
//   插值：off=clamp(x+65536,0,262143)；idx=off>>10；frac=off&1023；
//         y = Y[idx] + ((frac*DY[idx])>>>10)        （插值内部恒 floor）
//   18bit 解绕：Y 表项模 2^18 存储，[16,24] 段符号扩展后为负，
//         若 y_se < -8192 则 y += 2^18（本模块内一个 mux）
// ROM initial $readmemh：FPGA 综合工具按 ROM 初始化处理（非逻辑块），
// 文件路径用 plusarg SILU_DIR 或默认当前目录。
// ============================================================================
module silu_lut (
    input  wire signed [31:0] x,
    output wire signed [31:0] y
);
    // ---- ROM（18bit 原始表项）
    reg [17:0] rom_y  [0:255];
    reg [17:0] rom_dy [0:255];
    initial begin
`ifdef SILU_MEM_DIR
        $readmemh({`SILU_MEM_DIR, "/lut_silu_y.mem"},  rom_y);
        $readmemh({`SILU_MEM_DIR, "/lut_silu_dy.mem"}, rom_dy);
`else
        $readmemh("lut_silu_y.mem",  rom_y);
        $readmemh("lut_silu_dy.mem", rom_dy);
`endif
    end

    wire ident = (x > 32'sd196608);
    wire zero  = (x < -32'sd65536);

    // off = clamp(x + 65536, 0, 262143)
    wire signed [31:0] off_s = x + 32'sd65536;
    wire [17:0] off = (off_s < 0) ? 18'd0 :
                      (off_s > 32'sd262143) ? 18'd262143 : off_s[17:0];
    wire [7:0] idx  = off[17:10];
    wire [9:0] frac = off[9:0];

    // Y 表项：符号扩展 18→32，[16,24] 回绕段解绕（< -8192 则 +2^18）
    wire signed [31:0] y_se = {{14{rom_y[idx][17]}}, rom_y[idx]};
    wire signed [31:0] y_unwrap = (y_se < -32'sd8192) ? y_se + 32'sd262144 : y_se;

    // DY 表项：有符号 18bit；frac(无符号 10bit) × dy → 有符号 28bit，>>>10 floor
    // 注意：拼接 {} 在 Verilog 中恒为无符号，对其 >>> 会退化为逻辑右移！
    // 必须直接对有符号 wire 移位（位宽扩展到 LHS 时符号扩展）。
    wire signed [17:0] dy_se = rom_dy[idx];
    wire signed [27:0] prod  = $signed({1'b0, frac}) * dy_se;
    wire signed [31:0] interp = prod >>> 10;

    wire signed [31:0] y_lut = y_unwrap + interp;

    assign y = ident ? x : (zero ? 32'sd0 : y_lut);
endmodule
