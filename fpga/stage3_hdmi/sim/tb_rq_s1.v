// tb_rq_s1.v — S1 单拍版(v0) vs S1a/S1b 拆分版(线上) 等价性比对
// 判据：同激励下 out_data 序列逐值相等、out_valid 脉冲序列等长（相位差允许）
`timescale 1ns/1ps
module tb_rq_s1;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg         in_valid = 0, in_first = 0, in_last = 0;
    reg signed [47:0] in_acc = 0;
    reg  [31:0] in_multM = 0;
    reg  [5:0]  in_shiftM = 0;
    reg signed [31:0] in_bias_q13 = 0;
    reg  [31:0] in_multY = 32'd18913;
    reg  [5:0]  in_shiftY = 6'd13;
    reg         in_bits16 = 1, in_act = 0;
    reg b16_t = 1, act_t = 0;

    wire        v0_valid, v1_valid;
    wire signed [15:0] v0_data, v1_data;

    requant_pipe_v0 u_v0 (
        .clk(clk), .rst_n(rst_n),
        .in_valid(in_valid), .in_first(in_first), .in_last(in_last),
        .in_acc(in_acc), .in_multM(in_multM), .in_shiftM(in_shiftM),
        .in_bias_q13(in_bias_q13), .in_multY(in_multY), .in_shiftY(in_shiftY),
        .in_bits16(in_bits16), .in_act(in_act),
        .out_valid(v0_valid), .out_data(v0_data)
    );
    requant_pipe u_v1 (
        .clk(clk), .rst_n(rst_n),
        .in_valid(in_valid), .in_first(in_first), .in_last(in_last),
        .in_acc(in_acc), .in_multM(in_multM), .in_shiftM(in_shiftM),
        .in_bias_q13(in_bias_q13), .in_multY(in_multY), .in_shiftY(in_shiftY),
        .in_bits16(in_bits16), .in_act(in_act),
        .out_valid(v1_valid), .out_data(v1_data)
    );

    // ---- 输出序列采集（valid 驱动压栈） ----
    integer n0 = 0, n1 = 0, errs = 0;
    reg signed [15:0] q0 [0:1023];
    reg signed [15:0] q1 [0:1023];
    always @(posedge clk) begin
        if (v0_valid) begin q0[n0] <= v0_data; n0 <= n0 + 1; end
        if (v1_valid) begin q1[n1] <= v1_data; n1 <= n1 + 1; end
    end

    integer i, g, seed = 32'h12345678;
    reg signed [47:0] acc_rnd;
    initial begin
        repeat (4) @(posedge clk); rst_n <= 1;
        @(posedge clk);
        // 4 组 × 16 通道连发（模拟 RQ 段发射），组间 0/2 拍间隔交替
        for (g = 0; g < 64; g = g + 1) begin
            for (i = 0; i < 16; i = i + 1) begin
                seed = seed * 32'h19660D + 32'h3C6EF35F;
                acc_rnd = {seed[15:0], seed[31:16], seed[7:0], seed[15:8]};
                in_valid <= 1;
                in_first <= (i == 0);
                in_last  <= (i == 15);
                in_acc   <= acc_rnd >>> 8;      // 压到 40bit 量级模拟真实 acc
                in_multM <= {seed[23:0], 8'd0} | 32'h10000;
                in_shiftM<= seed[5:0] % 20;
                in_bias_q13 <= $signed(seed) >>> 9;
                @(posedge clk);
            end
            in_valid <= 0; in_first <= 0; in_last <= 0;
            repeat (g % 3) @(posedge clk); if (g % 4 == 3) begin b16_t = ~b16_t; in_bits16 = b16_t; end if (g % 8 == 7) begin act_t = ~act_t; in_act = act_t; end      // 组间间隔 0/1/2 拍交替（连发/反压混合）
        end
        repeat (12) @(posedge clk);             // 排空流水
        // ---- 比对 ----
        if (n0 != n1) begin
            $display("FAIL: valid count mismatch v0=%0d v1=%0d", n0, n1); errs = errs + 1;
        end else begin
            $display("valid count match: %0d", n0);
            for (i = 0; i < n0; i = i + 1)
                if (q0[i] !== q1[i]) begin
                    if (errs < 10) $display("MISMATCH[%0d]: v0=%0d v1=%0d", i, q0[i], q1[i]);
                    errs = errs + 1;
                end
        end
        if (errs == 0) $display("S1-EQUIV: ALL PASS (%0d samples)", n0);
        else           $display("S1-EQUIV: %0d ERRORS", errs);
        $finish;
    end
endmodule
