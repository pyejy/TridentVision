// ============================================================================
// conv_engine.v — 卷积引擎 v1（地址计算取数版，Cin<=16 单 ICH tile）
// 流程：OCH tile 循环 → 载 9 tap×2048b 权重缓冲 → 逐输出像素 9 tap 地址计算
//       读激活（越界补零）→ mac_array 16×16 → requant_pipe（含 SiLU）逐通道
//       反量化 → 写 256b 输出字（16 OCH×int16，pixel-major tile 布局）。
// 每通道尺度表 multm_rom/bias_rom 由 testbench $readmemh 层次化预载。
// ============================================================================
module conv_engine #(
    parameter H_IN    = 96,
    parameter W_IN    = 96,
    parameter H_OUT   = 48,
    parameter W_OUT   = 48,
    parameter K       = 3,
    parameter S       = 2,
    parameter PAD     = 1,
    parameter TILES   = 4,
    parameter SHIFTM  = 20,
    parameter MULTY   = 72682854,
    parameter SHIFTY  = 32,
    parameter BITS16  = 1,
    parameter ACT     = 1,
    parameter ACT_BASE = 0,
    parameter W_BASE   = 9216,
    parameter OUT_BASE = 9504
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         start,
    output reg          done,
    // mem master（256bit 字地址）
    output reg          mem_req,
    output reg          mem_we,
    output reg  [31:0]  mem_addr,
    output reg  [255:0] mem_wdata,
    input  wire [255:0] mem_rdata,
    input  wire         mem_ack
);
    // ---------------- 每通道尺度 ROM（tb 预载） ----------------
    reg signed [31:0] multm_rom [0:255];
    reg signed [31:0] bias_rom  [0:255];

    // ---------------- 权重缓冲：9 tap × 2048b ----------------
    reg [2047:0] wbuf [0:8];

    // ---------------- FSM ----------------
    localparam S_IDLE    = 0,
               S_LDW_REQ = 1,
               S_LDW_CAP = 2,
               S_TAP_REQ = 3,
               S_TAP_CAP = 4,
               S_ACC_WAIT= 5,
               S_RQ_FEED = 6,
               S_RQ_DRAIN= 7,
               S_WR_REQ  = 8,
               S_WR_WAIT = 9,
               S_DONE    = 10;
    reg [3:0] state;
    reg [2:0] tile;
    reg [7:0] oy, ox, cnt;
    reg [3:0] tap;
    reg [4:0] rq_odx;
    reg       rq_active;
    reg [255:0] out_word;

    // tap → ky/kx
    wire [1:0] ky = (tap >= 6) ? 2'd2 : (tap >= 3) ? 2'd1 : 2'd0;
    wire [1:0] kx = tap - {ky, 1'b0} - ky;   // tap - 3*ky
    // 输入坐标（有符号）
    wire signed [9:0] iy = $signed({2'b0, oy}) * S + ky - PAD;
    wire signed [9:0] ix = $signed({2'b0, ox}) * S + kx - PAD;
    wire in_bounds = (iy >= 0) && (iy < H_IN) && (ix >= 0) && (ix < W_IN);
    wire [31:0] act_addr = ACT_BASE + iy * W_IN + ix;

    // ---------------- mac_array ----------------
    // mac_valid/mac_act/mac_first/mac_tap 同拍寄存，与 mac 采样沿对齐
    reg  [255:0] mac_act;
    reg          mac_valid, mac_first;
    reg  [3:0]   mac_tap;
    wire [767:0] mac_acc;
    wire         mac_out_valid;
    mac_array #(.OCH(16), .ICH(16)) u_mac (
        .clk(clk), .rst_n(rst_n),
        .in_valid(mac_valid), .in_first(mac_first),
        .in_act(mac_act), .in_w(wbuf[mac_tap]),
        .out_acc(mac_acc), .out_valid(mac_out_valid)
    );

    // ---------------- requant_pipe ----------------
    // rq_valid/rq_ch 同拍寄存，与 pipe 采样沿对齐
    reg          rq_valid;
    reg  [3:0]   rq_ch;
    wire         rq_out_valid;
    wire signed [15:0] rq_out_data;
    wire signed [47:0] rq_acc = $signed(mac_acc[rq_ch*48 +: 48]);
    requant_pipe u_rq (
        .clk(clk), .rst_n(rst_n),
        .in_valid(rq_valid), .in_first(1'b1), .in_last(1'b1),
        .in_acc(rq_acc),
        .in_multM(multm_rom[{tile, rq_ch}]),
        .in_shiftM(SHIFTM[5:0]),
        .in_bias_q13(bias_rom[{tile, rq_ch}]),
        .in_multY(MULTY),
        .in_shiftY(SHIFTY[5:0]),
        .in_bits16(BITS16[0]), .in_act(ACT[0]),
        .out_valid(rq_out_valid), .out_data(rq_out_data)
    );

    // ---------------- 主 FSM ----------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE; done <= 0;
            mem_req <= 0; mem_we <= 0; mem_addr <= 0; mem_wdata <= 0;
            tile <= 0; oy <= 0; ox <= 0; cnt <= 0; tap <= 0;
            rq_odx <= 0; rq_active <= 0;
            mac_valid <= 0; mac_act <= 0; mac_first <= 0; mac_tap <= 0;
            rq_valid <= 0; rq_ch <= 0;
            out_word <= 0;
        end else begin
            // 默认脉冲信号
            mac_valid <= 0;
            rq_valid  <= 0;
            mem_req   <= 0;
            mem_we    <= 0;

            // requant 输出捕获（跨状态有效）
            if (rq_active && rq_out_valid) begin
                out_word[rq_odx*16 +: 16] <= rq_out_data;
                rq_odx <= rq_odx + 1;
            end

            case (state)
            S_IDLE: begin
                done <= 0;
                if (start) begin
                    tile <= 0; oy <= 0; ox <= 0; cnt <= 0; tap <= 0;
                    state <= S_LDW_REQ;
                end
            end
            // ---- 权重装载：72 字/tile ----
            S_LDW_REQ: begin
                mem_req  <= 1;
                mem_addr <= W_BASE + tile * 72 + cnt;
                state    <= S_LDW_CAP;
            end
            S_LDW_CAP: begin
                if (mem_ack) begin
                    wbuf[cnt[6:3]][cnt[2:0]*256 +: 256] <= mem_rdata;
                    if (cnt == 71) begin
                        cnt <= 0; tap <= 0;
                        state <= S_TAP_REQ;
                    end else begin
                        cnt <= cnt + 1;
                        state <= S_LDW_REQ;
                    end
                end
            end
            // ---- 9 tap 地址计算读激活 ----
            S_TAP_REQ: begin
                if (in_bounds) begin
                    mem_req  <= 1;
                    mem_addr <= act_addr;
                end
                state <= S_TAP_CAP;
            end
            S_TAP_CAP: begin
                if (!in_bounds || mem_ack) begin
                    mac_valid <= 1;
                    mac_first <= (tap == 0);
                    mac_tap   <= tap;
                    mac_act   <= in_bounds ? mem_rdata : 256'd0;
                    if (tap == 8) begin
                        tap   <= 0;
                        state <= S_ACC_WAIT;
                    end else begin
                        tap   <= tap + 1;
                        state <= S_TAP_REQ;
                    end
                end
            end
            // ---- 等 mac 累加寄存稳定 ----
            S_ACC_WAIT: begin
                cnt       <= 0;
                rq_odx    <= 0;
                rq_active <= 1;
                state     <= S_RQ_FEED;
            end
            // ---- 16 通道逐个过 requant_pipe ----
            S_RQ_FEED: begin
                if (cnt < 16) begin
                    rq_valid <= 1;
                    rq_ch    <= cnt[3:0];
                    cnt      <= cnt + 1;
                end else begin
                    state <= S_RQ_DRAIN;
                end
            end
            S_RQ_DRAIN: begin
                if (rq_odx == 16) begin
                    rq_active <= 0;
                    state     <= S_WR_REQ;
                end
            end
            // ---- 写输出字 ----
            S_WR_REQ: begin
                mem_req   <= 1;
                mem_we    <= 1;
                mem_addr  <= OUT_BASE + tile * (H_OUT * W_OUT) + oy * W_OUT + ox;
                mem_wdata <= out_word;
                state     <= S_WR_WAIT;
            end
            S_WR_WAIT: begin
                if (mem_ack) begin
                    if (ox == W_OUT - 1) begin
                        ox <= 0;
                        if (oy == H_OUT - 1) begin
                            oy <= 0;
                            if (tile == TILES - 1) begin
                                state <= S_DONE;
                            end else begin
                                tile  <= tile + 1;
                                cnt   <= 0;
                                state <= S_LDW_REQ;
                            end
                        end else begin
                            oy    <= oy + 1;
                            state <= S_TAP_REQ;
                        end
                    end else begin
                        ox    <= ox + 1;
                        state <= S_TAP_REQ;
                    end
                end
            end
            S_DONE: begin
                done  <= 1;
                state <= S_IDLE;
            end
            default: state <= S_IDLE;
            endcase
        end
    end
endmodule
