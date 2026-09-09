// ============================================================================
// engine_rom_dma.v — P8-2：ROM 差分装载 DMA 直灌（M4C P8）
// 功能：替代 fw 逐字 AXI-Lite 写 R_ROM_DATA 的差分装载（实测 45ms/帧，
//   546 chunk / 72,932 dirty 字，0.62us/字）——PL 侧 AXI 读 RLE 流 + 解码，
//   cfg_we 每拍一字直写 engine 配置 RAM，目标 <10ms/帧。
// RLE 流格式（v3 差分，与 fw Phase 1d-I 语义逐位一致）：
//   chunk = [hdr][lit×L]；hdr = (L<<16)|Z；
//   Z = rom_addr 跳过字数（数组跨帧持留，跳=不写）；L = 连续写字数。
//   终止：produced(ΣZ+ΣL) >= rom_n。
// 寄存器（AXI-Lite 从，本地字节地址；顶层 demux 到 0x44A00100 段）：
//   0x00 DMA_SA   W：流起始 DDR 字节地址
//   0x04 DMA_NW   W：流总字数（32b 字；AR 段发放上限，多读不越段）
//   0x08 DMA_RN   W：rom_n 产出字数（终止条件）
//   0x0C DMA_GO   W：bit0 启动（busy 时忽略）；R：{30'b0, err, busy}
//   0x10 DMA_BASE W：cfg 写起始地址（12b，= 原 fw 写 R_ROM_ADDR 语义）
// AXI master 读：32b INCR burst ≤64（OPT-①：16→64，AR 段数 ÷4，显示争用下单段 latency 摊薄），RREADY 恒 1（解码 1 拍/字，无反压）。
// cfg 口：busy 期间由顶层 mux 接管 engine cfg_we/cfg_waddr/cfg_wdata。
// ============================================================================
module engine_rom_dma (
    input  wire        clk,
    input  wire        rst_n,
    // ---- AXI4-Lite 从（寄存器） ----
    input  wire [7:0]  S_AXI_AWADDR,
    input  wire        S_AXI_AWVALID,
    output wire        S_AXI_AWREADY,
    input  wire [31:0] S_AXI_WDATA,
    input  wire        S_AXI_WVALID,
    output wire        S_AXI_WREADY,
    output wire [1:0]  S_AXI_BRESP,
    output wire        S_AXI_BVALID,
    input  wire        S_AXI_BREADY,
    input  wire [7:0]  S_AXI_ARADDR,
    input  wire        S_AXI_ARVALID,
    output wire        S_AXI_ARREADY,
    output reg  [31:0] S_AXI_RDATA,
    output wire [1:0]  S_AXI_RRESP,
    output wire        S_AXI_RVALID,
    input  wire        S_AXI_RREADY,
    // ---- AXI4 主（只读，32b） ----
    output reg  [31:0] M_AXI_ARADDR,
    output wire [7:0]  M_AXI_ARLEN,
    output wire [2:0]  M_AXI_ARSIZE,
    output wire [1:0]  M_AXI_ARBURST,
    output reg         M_AXI_ARVALID,
    input  wire        M_AXI_ARREADY,
    input  wire [31:0] M_AXI_RDATA,
    input  wire [1:0]  M_AXI_RRESP,
    input  wire        M_AXI_RLAST,
    input  wire        M_AXI_RVALID,
    output wire        M_AXI_RREADY,
    // ---- engine cfg 写口（顶层 mux busy 期间接管） ----
    output reg         dma_we,
    output reg  [11:0] dma_waddr,
    output reg  [31:0] dma_wdata,
    output reg         dma_busy,
    output reg         dma_err
);
    // ---------------- AXI-Lite 从（同 axil_cfg 同拍接收模型） ----------------
    reg        awpend, wpend;
    reg [5:0]  awaddr_r;
    reg [31:0] wdata_r;
    reg        bvalid_r;
    reg        arready_r;
    reg        rvalid_r;
    wire [5:0] awidx = awpend ? awaddr_r : S_AXI_AWADDR[7:2];
    wire       wr_go = (S_AXI_AWVALID || awpend) && (S_AXI_WVALID || wpend);

    assign S_AXI_AWREADY = !awpend;
    assign S_AXI_WREADY  = !wpend;
    assign S_AXI_BRESP   = 2'b00;
    assign S_AXI_BVALID  = bvalid_r;
    assign S_AXI_ARREADY = arready_r;
    assign S_AXI_RRESP   = 2'b00;
    assign S_AXI_RVALID  = rvalid_r;

    reg [31:0] reg_sa, reg_nw, reg_rn;
    reg [11:0] reg_base;
    reg        go_pulse;
    wire [31:0] wr_data = wpend ? wdata_r : S_AXI_WDATA;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            awpend <= 0; wpend <= 0; bvalid_r <= 0;
            awaddr_r <= 0; wdata_r <= 0;
            arready_r <= 1; rvalid_r <= 0; S_AXI_RDATA <= 0;
            reg_sa <= 0; reg_nw <= 0; reg_rn <= 0; reg_base <= 0;
            go_pulse <= 0;
        end else begin
            if (S_AXI_AWVALID && S_AXI_AWREADY && !wr_go) begin
                awpend <= 1; awaddr_r <= S_AXI_AWADDR[7:2];
            end
            if (S_AXI_WVALID && S_AXI_WREADY && !wr_go) begin
                wpend <= 1; wdata_r <= S_AXI_WDATA;
            end
            go_pulse <= 0;
            if (wr_go && !bvalid_r) begin
                awpend <= 0; wpend <= 0;
                bvalid_r <= 1;
                case (awidx)
                6'h00: reg_sa   <= wr_data;
                6'h01: reg_nw   <= wr_data;
                6'h02: reg_rn   <= wr_data;
                6'h03: if (wr_data & 32'h1) go_pulse <= 1;
                6'h04: reg_base <= wr_data[11:0];
                default: ;
                endcase
            end
            if (bvalid_r && S_AXI_BREADY) bvalid_r <= 0;
            if (S_AXI_ARVALID && arready_r) begin
                arready_r <= 0;
                rvalid_r  <= 1;
                case (S_AXI_ARADDR[7:2])
                6'h00:   S_AXI_RDATA <= reg_sa;
                6'h01:   S_AXI_RDATA <= reg_nw;
                6'h02:   S_AXI_RDATA <= reg_rn;
                6'h03:   S_AXI_RDATA <= {30'b0, dma_err, dma_busy};
                6'h04:   S_AXI_RDATA <= {20'b0, reg_base};
                default: S_AXI_RDATA <= 32'hDEAD_0000 | {26'b0, S_AXI_ARADDR[7:2]};
                endcase
            end
            if (rvalid_r && S_AXI_RREADY) begin
                rvalid_r <= 0; arready_r <= 1;
            end
        end
    end

    // ---------------- DMA 读 + RLE 解码 FSM ----------------
    localparam S_IDLE = 0, S_AR = 1, S_R = 2, S_DONE = 3, S_DRAIN = 4;
    localparam D_HDR = 0, D_LIT = 1;
    reg [2:0]  st;
    reg        dst;                      // 解码子状态
    reg [31:0] cur_sa;                   // 下一 AR 字节地址
    reg [31:0] words_left;               // 流剩余字数（AR 段上限）
    reg [31:0] produced;                 // 已产出（ΣZ+ΣL）
    reg [31:0] rn_r;
    reg [15:0] lleft;
    reg [11:0] rom_addr;
    reg [7:0]  rleft;                    // 本 AR 段剩余 beat-1
    reg [7:0]  drain_left;               // 提前终止后残留 R beat 排空计数
    reg [7:0]  arlen_r;

    assign M_AXI_ARLEN   = arlen_r;
    assign M_AXI_ARSIZE  = 3'b010;       // 4B
    assign M_AXI_ARBURST = 2'b01;        // INCR
    assign M_AXI_RREADY  = 1'b1;         // 解码 1 拍/字，无反压

    wire [12:0] room_b = 13'd4096 - {1'b0, cur_sa[11:0]};  // 4KB 页内余量（AXI INCR 不跨 4KB；13bit 防 4096 截断）
    wire [31:0] room_w = {21'b0, room_b[12:2]};            // 余量字数（cur_sa 4B 对齐恒 ≥1）
    wire [31:0] seg0 = (words_left >= 32'd64) ? 32'd64 : words_left;   // OPT-①：段上限 16→64
    wire [31:0] seg  = (seg0 > room_w) ? room_w : seg0;    // 本 AR 段字数（≤64、不跨 4KB）

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; dst <= D_HDR;
            M_AXI_ARADDR <= 0; M_AXI_ARVALID <= 0; arlen_r <= 0;
            cur_sa <= 0; words_left <= 0; produced <= 0; rn_r <= 0;
            lleft <= 0; rom_addr <= 0; rleft <= 0;
            dma_we <= 0; dma_waddr <= 0; dma_wdata <= 0;
            dma_busy <= 0; dma_err <= 0;
        end else begin
            dma_we <= 0;                       // 单拍脉冲
            case (st)
            S_IDLE: begin
                dma_err <= 0;
                if (go_pulse && !dma_busy) begin
                    dma_busy   <= 1;
                    cur_sa     <= reg_sa;
                    words_left <= reg_nw;
                    produced   <= 0;
                    rn_r       <= reg_rn;
                    rom_addr   <= reg_base;
                    dst        <= D_HDR;
                    st         <= (reg_nw == 0) ? S_DONE : S_AR;   // 空流直入收尾（err 由 S_DONE 判）
                end
            end
            S_AR: begin
                M_AXI_ARADDR  <= cur_sa;
                arlen_r       <= seg[7:0] - 8'd1;
                M_AXI_ARVALID <= 1;
                rleft         <= seg[7:0] - 8'd1;
                st            <= S_R;
            end
            // AR 握手：ARVALID 保持到 ARREADY（S_R 首拍判）
            S_R: begin
                if (M_AXI_ARVALID) begin
                    if (M_AXI_ARREADY) M_AXI_ARVALID <= 0;
                end else if (M_AXI_RVALID) begin
                    // 每 beat 一字直消费（RREADY 恒 1）
                    cur_sa     <= cur_sa + 32'd4;
                    words_left <= words_left - 32'd1;
                    if (M_AXI_RRESP != 2'b00) dma_err <= 1;
                    if (dst == D_HDR) begin
                        rom_addr <= rom_addr + {4'b0, M_AXI_RDATA[15:0]} + 12'd0;
                        produced <= produced + {16'b0, M_AXI_RDATA[15:0]};
                        if (M_AXI_RDATA[31:16] != 16'd0) begin
                            lleft <= M_AXI_RDATA[31:16];
                            dst   <= D_LIT;
                        end
                    end else begin
                        dma_we    <= 1;
                        dma_waddr <= rom_addr;
                        dma_wdata <= M_AXI_RDATA;
                        rom_addr  <= rom_addr + 12'd1;
                        produced  <= produced + 32'd1;
                        lleft     <= lleft - 16'd1;
                        if (lleft == 16'd1) dst <= D_HDR;
                    end
                    // 段推进 / 终止
                    if (rleft == 8'd0) begin
                        if (words_left > 32'd1) st <= S_AR;      // 本拍已消费 1 字
                        else                    st <= S_DONE;
                    end else rleft <= rleft - 8'd1;
                    // produced 到 rn：提前收尾（末 chunk 边界应恰好相等）；残留 R beat 排空
                    if ((dst == D_LIT  && produced + 32'd1 >= rn_r) ||
                        (dst == D_HDR  && produced + {16'b0, M_AXI_RDATA[15:0]} >= rn_r
                                        && M_AXI_RDATA[31:16] == 16'd0)) begin
                        if (rleft != 8'd0) begin
                            drain_left <= rleft;          // 本拍后残留 beat 数
                            st         <= S_DRAIN;
                        end else st <= S_DONE;
                    end
                end
            end
            S_DRAIN: begin               // 排空本 AR 段残留 R beat（防错位污染下一 GO）
                if (M_AXI_RVALID) begin
                    if (drain_left <= 8'd1) st <= S_DONE;
                    else                    drain_left <= drain_left - 8'd1;
                end
            end
            S_DONE: begin
                dma_err  <= dma_err | (produced < rn_r);   // 流截短/RRESP 已 sticky
                dma_busy <= 0;
                st       <= S_IDLE;
            end
            default: st <= S_IDLE;
            endcase
        end
    end
endmodule
