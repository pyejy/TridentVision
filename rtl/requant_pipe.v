// ============================================================================
// requant_pipe.v — 反量化 + 激活流水线（每输出像素每通道一次）
// 数据通路（FIXED_VALIDATION.md §2.2，与 yolo26_fixed.c 逐算子一致）：
//   组累加：y_g = RHU(acc_g × multM, shiftM)          （每输入通道组一次）
//   末组：  y13 = Σ_g y_g + bias_q13                   （Q6.13 域，int32 钳位）
//   激活：  v13 = act ? SiLU_LUT(y13) : y13
//   输出：  out = sat_bits( RHU(v13 × multY, shiftY) )（int8 ±127 / int16 ±32767）
// RHU：右移前加 1<<(shift-1)；shift=0 时直通。
// 流水线：S1 组乘累加 → S2 bias+钳位 → S3 LUT → S4 输出乘饱和。4 级。
// ============================================================================
module requant_pipe (
    input  wire        clk,
    input  wire        rst_n,
    // 组输入（多组时按组依次送；first 与 last 可同时为 1 = 单组）
    input  wire        in_valid,
    input  wire        in_first,
    input  wire        in_last,
    input  wire signed [47:0] in_acc,
    input  wire signed [31:0] in_multM,    // 该组该通道 multM（正）
    input  wire [5:0]  in_shiftM,
    // 层常量（每通道，整个层有效期间保持稳定）
    input  wire signed [31:0] in_bias_q13,
    input  wire signed [31:0] in_multY,
    input  wire [5:0]  in_shiftY,
    input  wire        in_bits16,          // 1=int16，0=int8
    input  wire        in_act,             // 1=SiLU LUT
    output reg         out_valid,
    output reg  signed [15:0] out_data
);
    // ---------------- RHU 函数（int64 域） ----------------
    function signed [63:0] rhu_shift;
        input signed [63:0] a;
        input [5:0] sh;
        begin
            if (sh == 0) rhu_shift = a;
            else         rhu_shift = (a + (64'sd1 <<< (sh - 1))) >>> sh;
        end
    endfunction

    // ---------------- S1a：组乘积寄存（P7 75MHz：S1 拆两段，§18.2 100MHz 断点三同款） ----------------
    // 13.33ns 下 in_acc(48b)×in_multM(32b)+RHU+64b 累加单拍放不下；
    // 拆两段——本拍只出乘积（引导 DSP MREG/PREG 吸收），RHU+累加移到 S1b。
    // 注意 Verilog 乘法位宽规则：乘积宽度 = max(操作数宽, LHS 宽) —— 必须 64bit 显式求积。
    // 值/序与单拍版逐位一致，仅晚一拍（消费侧 out_valid 等待语义兼容，§26 OOC 标定）。
    reg signed [63:0] s1a_prod;
    reg  [5:0]        s1a_shiftM;
    reg               s1a_first, s1a_last, s1a_valid;
    reg signed [31:0] s1a_bias;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s1a_prod <= 64'sd0; s1a_shiftM <= 6'd0;
            s1a_first <= 1'b0; s1a_last <= 1'b0; s1a_valid <= 1'b0;
            s1a_bias <= 32'sd0;
        end else begin
            s1a_valid <= in_valid;
            if (in_valid) begin
                s1a_prod   <= $signed(in_acc) * $signed(in_multM);
                s1a_shiftM <= in_shiftM;
                s1a_first  <= in_first;
                s1a_last   <= in_last;
                s1a_bias   <= in_bias_q13;
            end
        end
    end

    // ---------------- S1b：RHU + 组累加 ----------------
    reg signed [63:0] y13_acc;
    reg signed [31:0] s1_bias;   // bias 随数据打拍：反压/连发时 S2 不能读端口当前值
    reg               s1_last, s1_valid;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            y13_acc  <= 64'sd0;
            s1_bias  <= 32'sd0;
            s1_last  <= 1'b0;
            s1_valid <= 1'b0;
        end else if (s1a_valid) begin
            y13_acc  <= (s1a_first ? 64'sd0 : y13_acc) +
                        rhu_shift(s1a_prod, s1a_shiftM);
            s1_bias  <= s1a_bias;
            s1_last  <= s1a_last;
            s1_valid <= 1'b1;
        end else begin
            s1_valid <= 1'b0;
        end
    end

    // ---------------- S2：+ bias_q13（Q13 域），int32 钳位 ----------------
    // 顺序与 C 一致：先加 bias 再钳位（实测 |y13| < 2^22，钳位永不触发，仅防御）
    // bias 必须用 s1_bias（与 y13_acc 同拍寄存），端口值此时已属下一通道。
    reg signed [31:0] y13_r;
    reg               s2_valid;
    wire signed [63:0] y13_biased = y13_acc + s1_bias;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            y13_r    <= 32'sd0;
            s2_valid <= 1'b0;
        end else begin
            s2_valid <= 1'b0;
            if (s1_valid && s1_last) begin
                if (y13_biased > 64'sd2147483647)       y13_r <= 32'sd2147483647;
                else if (y13_biased < -64'sd2147483648) y13_r <= -32'sd2147483648;
                else                                    y13_r <= y13_biased[31:0];
                s2_valid <= 1'b1;
            end
        end
    end

    // ---------------- S3：SiLU LUT（或旁路） ----------------
    wire signed [31:0] silu_y;
    silu_lut u_silu (.x(y13_r), .y(silu_y));
    reg signed [31:0] v13_r;
    reg               s3_valid;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            v13_r    <= 32'sd0;
            s3_valid <= 1'b0;
        end else begin
            v13_r    <= in_act ? silu_y : y13_r;
            s3_valid <= s2_valid;
        end
    end

    // ---------------- S4：×multY，RHU，饱和 ----------------
    wire signed [63:0] prod  = $signed(v13_r) * $signed(in_multY);
    wire signed [63:0] o64   = rhu_shift(prod, in_shiftY);
    wire signed [63:0] qmax  = in_bits16 ? 64'sd32767 : 64'sd127;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            out_data  <= 16'sd0;
            out_valid <= 1'b0;
        end else begin
            out_valid <= s3_valid;
            if (o64 > qmax)       out_data <= in_bits16 ? 16'sd32767 : 16'sd127;
            else if (o64 < -qmax) out_data <= in_bits16 ? -16'sd32767 : -16'sd127;
            else                  out_data <= o64[15:0];
        end
    end
endmodule
