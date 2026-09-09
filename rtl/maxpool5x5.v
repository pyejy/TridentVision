// ============================================================================
// maxpool5x5.v — 流式 5×5 最大池化（每拍 1 像素，stride 由控制侧决定）
// 4 条 WIDTH 深行链 → 5 行同列像素；5×5 列移位窗；每 16bit 通道独立
// 有符号最大值。out_valid 跟随 in_valid 打 3 拍（v6 树化流水后）。
// 边界由控制侧注入垫值像素（负数域池化应垫 -32768，本模块无坐标概念）。
// len = 流行长（含垫值环），行链有效延迟 = len；WIDTH = 链物理深度上限。
//
// v4 综合化（M4a 修订）：移位链 → 级联环形 BRAM（line_buffer v3 同款模板）。
//   每级一个 RAM（(* ram_style = "block" *)）：同步写 mem_k[wptr] <= 上级
//   输出；同步读 rd_k <= mem_k[raddr]（READ_FIRST 旧值）。
//   raddr = (wptr+1-len) mod WIDTH：该位置旧值恰为 len 个有效拍前写入。
//   级联相位使寄存读延迟被环相位吸收——每级净延迟恰好 len，rd_k = 当前
//   像素延迟 k·len，与旧移位链逐拍对齐（级联 tap 必须取 len 而非 WIDTH，
//   M3 P1 教训不变）。约束：len ≥ 2（实际 pool len = W+4 ≥ 9）。
//
// v6（M4b 第二轮）：25 路 max 由"25 级顺序比较链"改"对树 + 2 级流水"——
//   v5 综合 WNS=-19.8ns 的关键路径正是该链（61 级逻辑：28×CARRY4 +
//   LUT4/6，布线估计占 74.6%）。max 满足结合律/交换律，任意分组
//   bit-exact。Stage A：25→7（两级对树）寄存；Stage B：7→1（三级对树）
//   寄存出 out_pix。每段 ≤3 级比较。out_valid = in_valid 打 3 拍
//   （原 1 拍），engine POOL 的 P_HOLD→P_WR_REQ 已加两态配平。
// ============================================================================
module maxpool5x5 #(
    parameter WIDTH = 640,
    parameter NCH   = 16
) (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 in_valid,
    input  wire [NCH*16-1:0]    in_pix,
    input  wire [9:0]           len,
    output reg  [NCH*16-1:0]    out_pix,
    output reg                  out_valid
);
    localparam PIX_W = NCH * 16;

    // ---- 4 级环形 BRAM 行链：mem1..mem4（级联，每级净延迟 len） ----
    (* ram_style = "block" *) reg [PIX_W-1:0] mem1 [0:WIDTH-1];
    (* ram_style = "block" *) reg [PIX_W-1:0] mem2 [0:WIDTH-1];
    (* ram_style = "block" *) reg [PIX_W-1:0] mem3 [0:WIDTH-1];
    (* ram_style = "block" *) reg [PIX_W-1:0] mem4 [0:WIDTH-1];
    reg  [PIX_W-1:0] rd1, rd2, rd3, rd4;
    reg  [9:0] wptr;

    // raddr = (wptr + 1 - len) mod WIDTH（wptr+1-len ∈ [1-WIDTH, WIDTH]，
    // +WIDTH 后一次条件减即完成回绕；len=WIDTH 时退化为 line_buffer 的 wptr+1）
    wire [11:0] raddr_raw = {2'b0, wptr} + 12'd1 + WIDTH - {2'b0, len};
    wire [9:0]  raddr = (raddr_raw >= WIDTH) ? raddr_raw - WIDTH : raddr_raw[9:0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) wptr <= 10'd0;
        else if (in_valid)
            wptr <= (wptr == WIDTH-1) ? 10'd0 : wptr + 10'd1;
    end

    always @(posedge clk) begin
        if (in_valid) begin
            mem1[wptr] <= in_pix;   // 第 1 级写当前像素
            rd1 <= mem1[raddr];     // 同步读（旧值 = len 有效拍前）
            mem2[wptr] <= rd1;      // 级联：第 k 级写第 k-1 级读出
            rd2 <= mem2[raddr];
            mem3[wptr] <= rd2;
            rd3 <= mem3[raddr];
            mem4[wptr] <= rd3;
            rd4 <= mem4[raddr];
        end
    end

    // ---- 5×5 列窗：w[行][列]，列 4 = 最新（与移位链版逐拍一致） ----
    reg [PIX_W-1:0] w [0:4][0:4];
    integer r;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (r = 0; r < 5; r = r + 1) begin
                w[r][0] <= {PIX_W{1'b0}};
                w[r][1] <= {PIX_W{1'b0}};
                w[r][2] <= {PIX_W{1'b0}};
                w[r][3] <= {PIX_W{1'b0}};
                w[r][4] <= {PIX_W{1'b0}};
            end
        end else if (in_valid) begin
            for (r = 0; r < 5; r = r + 1) begin
                w[r][0] <= w[r][1];
                w[r][1] <= w[r][2];
                w[r][2] <= w[r][3];
                w[r][3] <= w[r][4];
            end
            w[0][4] <= rd4;        // 最旧行（延迟 4·len）
            w[1][4] <= rd3;
            w[2][4] <= rd2;
            w[3][4] <= rd1;        // 上一行（延迟 len）
            w[4][4] <= in_pix;     // 当前行
        end
    end

    // ---- 16bit 有符号二路 max ----
    function signed [15:0] mx2;
        input signed [15:0] a, b;
        mx2 = (a > b) ? a : b;
    endfunction

    // ---- 流水寄存声明前置（iverilog 对"先引用后声明"的数组会隐式生成标量 wire，
    //      导致 Stage B 永远读 X —— 必须在所有引用之前声明） ----
    reg [PIX_W-1:0] tA_r [0:6];
    reg             vld_t1, vld_t2;

    // ---- Stage A（组合）：25→7 两级对树，打包进 tA_c ----
    integer c2, k, j;
    reg signed [15:0] va [0:24];
    reg signed [15:0] l1 [0:12];
    reg signed [15:0] l2 [0:6];
    reg [PIX_W-1:0]   tA_c [0:6];
    always @(*) begin
        for (c2 = 0; c2 < NCH; c2 = c2 + 1) begin
            for (k = 0; k < 25; k = k + 1)
                va[k] = w[k/5][k%5][c2*16 +: 16];       // 行主序展平窗格
            for (j = 0; j < 12; j = j + 1)
                l1[j] = mx2(va[2*j], va[2*j+1]);        // L1：25→13
            l1[12] = va[24];
            for (j = 0; j < 6; j = j + 1)
                l2[j] = mx2(l1[2*j], l1[2*j+1]);        // L2：13→7
            l2[6] = l1[12];
            for (j = 0; j < 7; j = j + 1)
                tA_c[j][c2*16 +: 16] = l2[j];
        end
    end

    // ---- Stage B（组合）：7→1 三级对树，打包进 out_c ----
    reg signed [15:0] vb [0:6];
    reg signed [15:0] b1 [0:3];
    reg signed [15:0] b2 [0:1];
    reg signed [15:0] b3;
    reg [PIX_W-1:0]   out_c;
    always @(*) begin
        for (c2 = 0; c2 < NCH; c2 = c2 + 1) begin
            for (j = 0; j < 7; j = j + 1)
                vb[j] = tA_r[j][c2*16 +: 16];
            b1[0] = mx2(vb[0], vb[1]);                  // B1：7→4
            b1[1] = mx2(vb[2], vb[3]);
            b1[2] = mx2(vb[4], vb[5]);
            b1[3] = vb[6];
            b2[0] = mx2(b1[0], b1[1]);                  // B2：4→2
            b2[1] = mx2(b1[2], b1[3]);
            b3    = mx2(b2[0], b2[1]);                  // B3：2→1
            out_c[c2*16 +: 16] = b3;
        end
    end

    // ---- 流水寄存 + 有效链：vld_t1（tA 采样）、vld_t2（out_pix 采样） ----
    integer t;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            vld_t1 <= 1'b0; vld_t2 <= 1'b0; out_valid <= 1'b0;
        end else begin
            vld_t1    <= in_valid;   // 窗更新下一拍采 tA
            vld_t2    <= vld_t1;     // 再下一拍采 out_pix
            out_valid <= vld_t2;     // out_valid = in_valid + 3 拍
            if (vld_t1)
                for (t = 0; t < 7; t = t + 1) tA_r[t] <= tA_c[t];
            if (vld_t2)
                out_pix <= out_c;
        end
    end
endmodule
