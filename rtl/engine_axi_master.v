// ============================================================================
// engine_axi_master.v — engine 256bit req/ack 内存口 → AXI4 主（M4c）
// engine 协议：req 单拍脉冲发起事务；ack 单拍脉冲完成（读时 rdata 同拍有效）。
//   engine 任意长 ack 延迟都能等（REQ→CAP 状态机），与 mem_model LAT 无关。
// AXI 侧：单 outstanding、单 beat（len=0，32B，INCR）。字节地址 = BASE_ADDR +
//   (eng_addr << 5)。eng_addr 为 256b 字地址（与 mem_model / tb 语义一致）。
// 性能说明：engine 每次只发一个事务并等 ack，本封装不改变该模型；MIG 侧
//   宽度转换（256→128）与时钟转换（50MHz→ui_clk）由 SmartConnect 完成。
//   Phase 1a：读通道支持 ARLEN 突发（eng_blen=长度-1，engine LDW 16 字对齐
//   段内截断，不跨 4KB）；写通道保持单 beat。
//   P8-3：写通道支持 AWLEN 突发（eng_blen>0，engine WR 攒 16 字对齐段 burst）。
//   协议（与 engine/mem_model 三方一致）：eng_ack 总数恒 = blen+1——
//   W beat 0..blen-1 组合同拍各 1 ack（engine 当拍换字，背靠背 beat 不错位），
//   末 beat 不给，BVALID 到手给终 ack（寄存）。eng_blen=0 退化为原单字行为（仅 B ack）。
// ============================================================================
module engine_axi_master #(
    parameter [31:0] BASE_ADDR = 32'h0000_0000
) (
    input  wire         clk,
    input  wire         rst_n,
    // ---- engine 侧 ----
    input  wire         eng_req,
    input  wire         eng_we,
    input  wire [7:0]   eng_blen,      // burst 长度-1（0=单字；读专用，随 eng_req 单拍有效）
    input  wire [31:0]  eng_addr,      // 256b 字地址
    input  wire [255:0] eng_wdata,
    output wire [255:0] eng_rdata,
    output wire         eng_ack,
    // ---- AXI4 主（读通道） ----
    output reg  [31:0]  M_AXI_ARADDR,
    output wire [7:0]   M_AXI_ARLEN,
    output wire [2:0]   M_AXI_ARSIZE,
    output wire [1:0]   M_AXI_ARBURST,
    output reg          M_AXI_ARVALID,
    input  wire         M_AXI_ARREADY,
    input  wire [255:0] M_AXI_RDATA,
    input  wire [1:0]   M_AXI_RRESP,
    input  wire         M_AXI_RLAST,
    input  wire         M_AXI_RVALID,
    output wire         M_AXI_RREADY,
    // ---- AXI4 主（写通道） ----
    output reg  [31:0]  M_AXI_AWADDR,
    output wire [7:0]   M_AXI_AWLEN,
    output wire [2:0]   M_AXI_AWSIZE,
    output wire [1:0]   M_AXI_AWBURST,
    output reg          M_AXI_AWVALID,
    input  wire         M_AXI_AWREADY,
    output wire [255:0] M_AXI_WDATA,        // P8-3：组合直采 eng_wdata（burst 换字同拍节奏）
    output wire [31:0]  M_AXI_WSTRB,
    output wire         M_AXI_WLAST,
    output reg          M_AXI_WVALID,
    input  wire         M_AXI_WREADY,
    input  wire [1:0]   M_AXI_BRESP,
    input  wire         M_AXI_BVALID,
    output wire         M_AXI_BREADY,
    // ---- §17.1 调试读出：master FSM 状态镜像（只读） ----
    output wire [2:0]   dbg_mst
);
    reg  [7:0]  arlen_r;             // 读突发长度锁存（eng_blen 随 req 单拍有效）
    reg  [7:0]  awlen_r;             // P8-3：写突发长度锁存
    reg  [7:0]  rleft;               // 本事务剩余 R beat 数-1
    reg  [7:0]  wleft;               // P8-3：本事务剩余 W beat 数-1
    assign M_AXI_ARLEN   = arlen_r;
    assign M_AXI_ARSIZE  = 3'b101;        // 32B
    assign M_AXI_ARBURST = 2'b01;         // INCR
    assign M_AXI_RREADY  = 1'b1;          // 随时可收（单 outstanding）
    assign M_AXI_AWLEN   = awlen_r;       // P8-3：写 burst（0=单字兼容）
    assign M_AXI_AWSIZE  = 3'b101;
    assign M_AXI_AWBURST = 2'b01;
    assign M_AXI_WSTRB   = 32'hFFFF_FFFF;
    assign M_AXI_WLAST   = (wleft == 8'd0);   // P8-3：末 beat 标志
    assign M_AXI_BREADY  = 1'b1;

    localparam S_IDLE = 0, S_AR = 1, S_R = 2, S_AW = 3, S_W = 4, S_B = 5;
    reg [2:0] st;
    reg       eng_ack_r;
    reg [255:0] eng_rdata_r;
    assign eng_rdata = eng_rdata_r;
    // P8-3 修正：W beat ack 改组合同拍——原寄存器 ack 使 engine 换字晚 1 拍，
    //   WREADY 连续（背靠背 beat）时 beat k+1 采到 word k 残值（写流逐拍错位、末字丢失）。
    //   组合同拍 ack：engine 当拍换字，下一 beat WDATA 已更新。读/B 终 ack 仍寄存。
    wire      w_beat_ack = (st == S_W) && M_AXI_WREADY && (wleft != 8'd0);
    assign    eng_ack    = eng_ack_r | w_beat_ack;   // 两源状态互斥（S_W vs S_R/S_B）

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE;
            M_AXI_ARVALID <= 0; M_AXI_ARADDR <= 0;
            M_AXI_AWVALID <= 0; M_AXI_AWADDR <= 0;
            M_AXI_WVALID  <= 0;
            eng_rdata_r <= 0; eng_ack_r <= 0;
            arlen_r <= 0; rleft <= 0;
            awlen_r <= 0; wleft <= 0;
        end else begin
            eng_ack_r <= 0;             // 单拍脉冲
            case (st)
            S_IDLE: begin
                if (eng_req) begin
                    if (eng_we) begin
                        M_AXI_AWADDR  <= BASE_ADDR + {eng_addr[26:0], 5'b0};
                        M_AXI_AWVALID <= 1;
                        awlen_r       <= eng_blen;   // P8-3：写 burst 长度锁存（0=单字）
                        wleft         <= eng_blen;
                        st <= S_AW;
                    end else begin
                        M_AXI_ARADDR  <= BASE_ADDR + {eng_addr[26:0], 5'b0};
                        M_AXI_ARVALID <= 1;
                        arlen_r       <= eng_blen;
                        rleft         <= eng_blen;
                        st <= S_AR;
                    end
                end
            end
            S_AR: if (M_AXI_ARREADY) begin
                M_AXI_ARVALID <= 0;
                st <= S_R;
            end
            S_R: if (M_AXI_RVALID) begin // RREADY 常高，每 beat 一个 eng_ack（engine 对间隔无假设）
                eng_rdata_r <= M_AXI_RDATA;
                eng_ack_r   <= 1;
                if (rleft == 8'd0) st <= S_IDLE;   // 末 beat（应同时 RLAST，信任计数）
                else rleft <= rleft - 8'd1;
            end
            S_AW: if (M_AXI_AWREADY) begin
                M_AXI_AWVALID <= 0;
                M_AXI_WVALID  <= 1;      // W 通道开闸（WDATA 组合直采 eng_wdata）
                st <= S_W;
            end
            // P8-3 写 burst：每 W beat 收下（WREADY）——非末 beat 组合同拍 eng_ack 换字
            // （w_beat_ack 线，见上）；末 beat 不给 ack。
            S_W: if (M_AXI_WREADY) begin
                if (wleft == 8'd0) begin
                    M_AXI_WVALID <= 0;
                    st <= S_B;
                end else begin
                    wleft   <= wleft - 8'd1;
                end
            end
            S_B: if (M_AXI_BVALID) begin // BREADY 常高，同拍完成（终 ack，寄存）
                eng_ack_r <= 1;
                st <= S_IDLE;
            end
            default: st <= S_IDLE;
            endcase
        end
    end
    assign M_AXI_WDATA = eng_wdata;   // P8-3：组合直采（burst 换字同拍节奏；单字 eng_wdata 保持）
    assign dbg_mst = st;   // §17.1 只读镜像
endmodule
