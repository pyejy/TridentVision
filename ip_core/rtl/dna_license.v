// ============================================================================
// dna_license.v — DNA-bound license gate for TridentVision engine IP
// 7-series DNA_PORT (57-bit) / key-mode license / trial frame quota 4000
// Verilog-2001. Security grade: deterrent-level (see KC705_IP_PACKAGING_PLAN.md §2)
//
// v2 (2026-08-14 时序修复)：PRF 由 48 轮组合长链（WNS -213ns 实锤）改为
// 迭代式 FSM（1 轮/拍 ≈4.5ns）。DNA 读完后自动依序迭代 fp→full_key→trial_key
// （72 拍 ≈1µs@75M），全部落成寄存器；key 比较 = 寄存器等值比较，无慢路径。
// v3 (2026-08-15 写通道死锁修复)：原 wr_fire=awvalid&wvalid&awready&wready
// 同拍型在 axi_interconnect 把 AW/W 拆成两拍时 bvalid 永不返回（总线挂死）。
// 改为 pend 锁存型，逐行对齐 engine_axil_cfg：AW/W 任意顺序到达各自锁存，
// 两者齐后同拍 fire 给 B；前提与 u_axil 相同——上游 AXI-Lite 单 outstanding。
// Fingerprint = F(DNA, SALT1)  (96-bit, readable while locked, keys_ready 后有效)
// Full key    = G(F, SALT2, 8'hF1)   Trial key = G(F, SALT2, 8'h7E)
// Gating outputs are 3 distributed registered copies of `unlocked`.
// Trial counter persisted to TF card reserved sector by firmware (assist path:
// fw reads sector at boot -> TRIAL_LOAD; polls STATUS.persist_req -> saves
// TRIAL_REMAIN -> writes PERSIST_ACK).
// ============================================================================
`timescale 1ns/1ps
module dna_license #(
    parameter [63:0] SALT1        = 64'h5452_4944_454E_5431, // "TRIDENT1"
    parameter [63:0] SALT2        = 64'h5452_4944_454E_5432, // "TRIDENT2"
    parameter [15:0] TRIAL_FRAMES = 16'd4000                 // 仅 keygen/文档口径；RTL 计数上限由 TRIAL_LOAD 给
)(
    input  wire        clk,
    input  wire        rstn,
    // ---------------- AXI4-Lite slave (word addressing, addr[7:0]) ---------
    input  wire [7:0]  s_axil_awaddr,
    input  wire        s_axil_awvalid,
    output wire        s_axil_awready,
    input  wire [31:0] s_axil_wdata,
    input  wire        s_axil_wvalid,
    output wire        s_axil_wready,
    output wire [1:0]  s_axil_bresp,
    output wire        s_axil_bvalid,
    input  wire        s_axil_bready,
    input  wire [7:0]  s_axil_araddr,
    input  wire        s_axil_arvalid,
    output reg         s_axil_arready,
    output reg  [31:0] s_axil_rdata,
    output reg  [1:0]  s_axil_rresp,
    output reg         s_axil_rvalid,
    input  wire        s_axil_rready,
    // ---------------- engine side ------------------------------------------
    input  wire        frame_done,       // 1-clk pulse per identified frame (sync'd by integrator)
    output reg         eng_rstn_allow,   // gate: engine reset release
    output reg         romdma_go_allow,  // gate: romdma GO
    output reg         topk_we_allow     // gate: topk result writeback
);
    // ---------------- register map -----------------------------------------
    // 0x00 STATUS RO : [0]dna_valid [1]unlocked [2]unlock_full [3]unlock_trial
    //                  [4]trial_loaded [5]persist_req [6]keys_ready
    // 0x04 FP0 RO (fp[95:64])  0x08 FP1  0x0C FP2 (fp[31:0])
    // 0x10 KEY0 WO (key[95:64]) 0x14 KEY1  0x18 KEY2 (write triggers compare)
    // 0x1C TRIAL_LOAD WO (boot restore of remaining frames; locked once trial active)
    // 0x20 TRIAL_REMAIN RO
    // 0x24 PERSIST_ACK WO (any value: clear persist_req)
    localparam A_STATUS=8'h00, A_FP0=8'h04, A_FP1=8'h08, A_FP2=8'h0C,
               A_KEY0=8'h10, A_KEY1=8'h14, A_KEY2=8'h18,
               A_TLOAD=8'h1C, A_TREM=8'h20, A_PACK=8'h24;

    // ---------------- PRF 单轮（ARX）— must match sim/prf_ref.py ------------
    function [95:0] prf1;
        input [95:0] s;
        input [4:0]  i;
        reg [31:0] a, b, c, k;
        begin
            a = s[95:64]; b = s[63:32]; c = s[31:0];
            k = 32'h9E3779B9 + i*32'h7F4A7C15;
            a = a + b; a = {a[24:0], a[31:25]}; a = a ^ c;         // rotl 7
            c = c + a; c = {c[22:0], c[31:23]}; c = c ^ b;         // rotl 9
            b = b + c; b = {b[18:0], b[31:19]}; b = b ^ (a + k);   // rotl 13
            prf1 = {a, b, c};
        end
    endfunction

    // ---------------- DNA read FSM ------------------------------------------
    localparam S_WAIT=2'd0, S_READ=2'd1, S_SHIFT=2'd2, S_DONE=2'd3;
    reg  [1:0]  dst;
    reg  [7:0]  wait_cnt;
    reg  [5:0]  bit_cnt;
    reg         dna_read, dna_shft;
    reg  [56:0] dna_reg;
    reg         dna_valid;
    wire        dna_dout;

    DNA_PORT #( .SIM_DNA_VALUE(57'h1FFFFFFFFFFFFFF) ) u_dna (
        .DOUT (dna_dout),
        .DIN  (1'b0),
        .READ (dna_read),
        .SHIFT(dna_shft),
        .CLK  (clk)
    );

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            dst <= S_WAIT; wait_cnt <= 8'd0; bit_cnt <= 6'd0;
            dna_read <= 1'b0; dna_shft <= 1'b0; dna_reg <= 57'd0; dna_valid <= 1'b0;
        end else begin
            dna_read <= 1'b0; dna_shft <= 1'b0;
            case (dst)
                S_WAIT: begin                              // 上电稳定 32 拍
                    if (wait_cnt == 8'd31) dst <= S_READ;
                    else wait_cnt <= wait_cnt + 8'd1;
                end
                S_READ: begin dna_read <= 1'b1; bit_cnt <= 6'd0; dst <= S_SHIFT; end
                S_SHIFT: begin
                    if (dna_shft) begin                     // 首拍留给 READ 装载，次拍起采样
                        dna_reg <= {dna_reg[55:0], dna_dout}; // MSB first
                        if (bit_cnt == 6'd56) dst <= S_DONE;
                        else bit_cnt <= bit_cnt + 6'd1;
                    end
                    dna_shft <= 1'b1;
                end
                S_DONE: begin dna_valid <= 1'b1; end
            endcase
        end
    end

    // ---------------- 迭代式 PRF FSM（fp → full → trial，共 72 拍） ---------
    localparam P_IDLE=2'd0, P_RUN=2'd1, P_NEXT=2'd2, P_DONE=2'd3;
    localparam J_FP=2'd0, J_FULL=2'd1, J_TRIAL=2'd2;
    reg  [1:0]  pst;
    reg  [1:0]  pjob;
    reg  [4:0]  round_cnt;
    reg  [95:0] pstate;
    reg  [95:0] fp_r, exp_full_r, exp_trial_r;
    reg         keys_ready;

    wire [95:0] seed_fp    = { SALT1[31:0]  ^ 32'h444E4101 ^ dna_reg[31:0],
                               SALT1[63:32] ^ 32'h444E4102 ^ {7'h0, dna_reg[56:32]},
                               32'h9E3779B9 };
    wire [95:0] seed_trial = { fp_r[95:64] ^ SALT2[31:0]  ^ {24'h0, 8'h7E},
                               fp_r[63:32] ^ SALT2[63:32],
                               fp_r[31:0]  ^ 32'hA5A55A5A };

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            pst <= P_IDLE; pjob <= J_FP; round_cnt <= 5'd0; pstate <= 96'd0;
            fp_r <= 96'd0; exp_full_r <= 96'd0; exp_trial_r <= 96'd0; keys_ready <= 1'b0;
        end else begin
            case (pst)
                P_IDLE: begin
                    if (dna_valid && !keys_ready) begin    // DNA 读完即启动 fp 迭代
                        pstate <= seed_fp; pjob <= J_FP; round_cnt <= 5'd0; pst <= P_RUN;
                    end
                end
                P_RUN: begin
                    pstate <= prf1(pstate, round_cnt);
                    if (round_cnt == 5'd23) pst <= P_NEXT;
                    else round_cnt <= round_cnt + 5'd1;
                end
                P_NEXT: begin                              // 收结果、串下一个 job
                    round_cnt <= 5'd0;
                    if (pjob == J_FP) begin
                        // pstate 即 fp 结果；下一 job 的种子必须直接取 pstate
                        // （fp_r 的 NBA 写入本拍末才生效，取旧值会错）
                        fp_r <= pstate;
                        pstate <= { pstate[95:64] ^ SALT2[31:0] ^ {24'h0, 8'hF1},
                                    pstate[63:32] ^ SALT2[63:32],
                                    pstate[31:0]  ^ 32'hA5A55A5A };
                        pjob <= J_FULL; pst <= P_RUN;
                    end else if (pjob == J_FULL) begin
                        exp_full_r <= pstate;
                        pstate <= seed_trial;               // 取自已稳定的 fp_r，安全
                        pjob <= J_TRIAL; pst <= P_RUN;
                    end else begin
                        exp_trial_r <= pstate; keys_ready <= 1'b1; pst <= P_DONE;
                    end
                end
                P_DONE: ;
            endcase
        end
    end

    // ---------------- license state ------------------------------------------
    reg [95:0] key_reg;
    reg        unlock_full, unlock_trial;
    reg [15:0] trial_remain;
    reg        trial_loaded;
    reg        persist_req;

    wire unlocked = unlock_full | (unlock_trial & trial_loaded & (trial_remain != 16'd0));

    // ---------------- AXI-Lite write（v3：pend 锁存型，逐行对齐 engine_axil_cfg） --
    // AW 与 W 任一先到都锁存，两者齐后同拍执行写并给 B；B 被接受后清除。
    // awready/wready 组合输出 !awpend/!wpend，兼容 axi_interconnect 的 AW/W 拆拍。
    reg        awpend, wpend;
    reg [7:0]  awaddr_r;
    reg [31:0] wdata_r;
    reg        bvalid_r;
    wire [7:0]  awidx   = awpend ? awaddr_r : s_axil_awaddr;
    wire [31:0] wr_data = wpend  ? wdata_r  : s_axil_wdata;
    wire        wr_go   = (s_axil_awvalid || awpend) && (s_axil_wvalid || wpend);

    assign s_axil_awready = !awpend;
    assign s_axil_wready  = !wpend;
    assign s_axil_bresp   = 2'b00;
    assign s_axil_bvalid  = bvalid_r;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            awpend <= 1'b0; wpend <= 1'b0; bvalid_r <= 1'b0;
            awaddr_r <= 8'd0; wdata_r <= 32'd0;
            key_reg <= 96'd0; unlock_full <= 1'b0; unlock_trial <= 1'b0;
            trial_remain <= 16'd0; trial_loaded <= 1'b0; persist_req <= 1'b0;
        end else begin
            // ---- 写地址/数据锁存（仅当本拍不能立即执行时才锁存；
            //      同拍到达且立即执行则不置 pend，防止 bvalid 排空后二次执行） ----
            if (s_axil_awvalid && s_axil_awready && !wr_go) begin
                awpend   <= 1'b1;
                awaddr_r <= s_axil_awaddr;
            end
            if (s_axil_wvalid && s_axil_wready && !wr_go) begin
                wpend   <= 1'b1;
                wdata_r <= s_axil_wdata;
            end
            // ---- 写执行：AW/W 齐（live 或 latched）且 B 已排空 ----
            if (wr_go && !bvalid_r) begin
                awpend <= 1'b0; wpend <= 1'b0;
                bvalid_r <= 1'b1;
                case (awidx)
                    A_KEY0: key_reg[95:64] <= wr_data;
                    A_KEY1: key_reg[63:32] <= wr_data;
                    A_KEY2: if (keys_ready) begin
                        key_reg[31:0] <= wr_data;
                        if ({key_reg[95:32], wr_data} == exp_full_r)
                            unlock_full <= 1'b1;
                        if ({key_reg[95:32], wr_data} == exp_trial_r)
                            unlock_trial <= 1'b1;
                    end
                    A_TLOAD: if (!unlock_trial) begin           // boot 恢复，仅 trial 未激活时可写
                        trial_remain <= wr_data[15:0];
                        trial_loaded <= 1'b1;
                    end
                    A_PACK: persist_req <= 1'b0;
                    default: ;
                endcase
            end
            if (bvalid_r && s_axil_bready) bvalid_r <= 1'b0;
            // 试用计数：每帧 -1，每 16 帧与归零时请求持久化
            if (frame_done && unlock_trial && !unlock_full && trial_loaded && (trial_remain != 16'd0)) begin
                trial_remain <= trial_remain - 16'd1;
                if ((trial_remain[3:0] == 4'h1) || (trial_remain == 16'd1))
                    persist_req <= 1'b1;
            end
        end
    end

    // ---------------- AXI-Lite read -------------------------------------------
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            s_axil_arready <= 1'b1; s_axil_rvalid <= 1'b0;
            s_axil_rresp <= 2'b00; s_axil_rdata <= 32'd0;
        end else begin
            if (s_axil_rvalid & s_axil_rready) begin
                s_axil_rvalid <= 1'b0; s_axil_arready <= 1'b1;
            end
            if (s_axil_arvalid & s_axil_arready) begin
                s_axil_arready <= 1'b0; s_axil_rvalid <= 1'b1; s_axil_rresp <= 2'b00;
                case (s_axil_araddr)
                    A_STATUS: s_axil_rdata <= {25'd0, keys_ready, persist_req, trial_loaded,
                                               unlock_trial, unlock_full, unlocked, dna_valid};
                    A_FP0:    s_axil_rdata <= fp_r[95:64];
                    A_FP1:    s_axil_rdata <= fp_r[63:32];
                    A_FP2:    s_axil_rdata <= fp_r[31:0];
                    A_TREM:   s_axil_rdata <= {16'd0, trial_remain};
                    default:  s_axil_rdata <= 32'hDEAD_0000;
                endcase
            end
        end
    end

    // ---------------- 分布式门控（三份同源拷贝） -----------------------------
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            eng_rstn_allow <= 1'b0; romdma_go_allow <= 1'b0; topk_we_allow <= 1'b0;
        end else begin
            eng_rstn_allow <= unlocked;
            romdma_go_allow <= unlocked;
            topk_we_allow  <= unlocked;
        end
    end
endmodule
