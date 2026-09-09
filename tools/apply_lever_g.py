# -*- coding: utf-8 -*-
# 杠杆 G 第二步：FILL/MAC 重叠预取 —— 双半区 lbuf + 单 outstanding 仲裁 + pf FSM
# 锚点精确替换；每处替换前校验锚点唯一。
import io, sys

P = "accel/rtl/engine.v"
s = io.open(P, encoding="utf-8").read()

def rep(old, new, tag):
    n = s.count(old)
    if n != 1:
        print("FAIL %s: anchor count=%d" % (tag, n)); sys.exit(1)
    return s.replace(old, new)

# A1: localparam 加 CL_FILL_WAIT=56
s = rep("""               C_WR_POP   = 55;                 // P9-A4：消费者弹字（生产者 P_LD/P_FEED 并行喂）""",
        """               C_WR_POP   = 55,                 // P9-A4：消费者弹字（生产者 P_LD/P_FEED 并行喂）
               CL_FILL_WAIT = 56;                // 杠杆 G：等下一段预取完成（pf_done）后交割半区""", "A1")

# A2: lbuf 双半区
s = rep("""    (* ram_style = "block" *) reg [255:0] lbuf [0:287];          // 3 行×96 字（槽=iy%3，k=1 用 1 槽）""",
        """    (* ram_style = "block" *) reg [255:0] lbuf [0:575];          // 杠杆 G：双半区×(3 行×96 字)，半区基 = half?288:0""", "A2")

# A3: 大声明/逻辑块，插在 act_addr 之后（其前的 localparam/wire 均已声明，无前向引用）
BLOCK = """
    // ==================== 杠杆 G：FILL/MAC 重叠预取（双半区 lbuf + 单 outstanding 仲裁） ====================
    // 不变量：wr_half = 下一个被填半区（串行填与预取共用），mac_half = MAC 正读半区；
    //   段首消费点统一 mac_half<=wr_half; wr_half<=~wr_half; 并 kick 后继段预取。
    // 预取只改 FILL 发起时机与 lbuf 半区；填入数据/行序/槽位(fiy%3) 与串行路径逐位一致。
    // 仲裁：主优先；pf 仅在 mac_safe（主绝不发 req 的窗）且总线空闲时发射；
    //   主被 pf 在飞挡住时 pend 锁存（mq_* 参数是单拍脉冲，必须锁存），pf 排空即补发。
    reg        mq_req, mq_we;
    reg [31:0] mq_addr;
    reg [7:0]  mq_blen;
    reg [255:0] mq_wdata;
    reg        mac_half, wr_half;
    reg        pf_kick, pf_kill;
    reg [9:0]  pf_noy;
    reg [6:0]  pf_nit;
    reg        main_pend, pf_pend, arb_inflight, ack_main;
    reg [7:0]  arb_cnt;
    reg        mp_we;
    reg [31:0] mp_addr;
    reg [7:0]  mp_blen;
    reg [255:0] mp_wdata;
    wire       mem_ack_m = mem_ack &&  ack_main;
    wire       mem_ack_p = mem_ack && !ack_main;
    wire       mac_safe  = (state == CT_FEED) || (state == CT_MAC4)
                         || (state == C_ACCSAVE) || (state == C_ACCSAVE2) || (state == C_ACCSAVE3)
                         || (state == C_ACCSAVE4) || (state == C_ACCSAVE5) || (state == C_ACC_RMW)
                         || (state == CL_FILL_WAIT);
    // ---- 后继段（oy,it）：边界态经 CL_FILL_WAIT 一拍后 it/oy NBA 已更新，本组合即"将进入段"之后继 ----
    wire       nx_last_it = (it == cfg_cit - 7'd1);
    wire       nx_last_oy = (oy == cfg_Ho - 10'd1);
    wire       has_next   = !nx_last_it || !nx_last_oy;
    wire [9:0] next_oy    = nx_last_it ? oy + 10'd1 : oy;
    wire [6:0] next_it    = nx_last_it ? 7'd0 : it + 7'd1;
    // ---- pf 发射参数打拍（割断 pf_addr 两级乘法 → mem_addr 的组合路径） ----
    reg  [31:0] pf_raddr;
    reg  [7:0]  pf_rblen;
    wire       main_fire = (mq_req || main_pend) && !(arb_inflight && !ack_main);
    wire       pf_fire   = pf_pend && !arb_inflight && !mq_req && !main_pend && mac_safe;
    wire [7:0] fire_blen = main_fire ? (main_pend ? mp_blen : mq_blen) : pf_rblen;
    assign mem_req   = main_fire || pf_fire;
    assign mem_we    = main_fire ? (main_pend ? mp_we : mq_we) : 1'b0;
    assign mem_addr  = main_fire ? (main_pend ? mp_addr : mq_addr) : pf_raddr;
    assign mem_blen  = fire_blen;
    // 写 burst 期间主 FSM 逐拍换字（C_WR_WAIT），首拍后直通 mq_wdata；pf 恒读不写
    assign mem_wdata = (main_fire || (arb_inflight && ack_main))
                       ? ((main_pend && main_fire) ? mp_wdata : mq_wdata) : 256'd0;
    // ---- 仲裁寄存器（job 间经 E_IDLE 自清；单 outstanding：第 blen+1 个 ack 清 inflight） ----
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            main_pend <= 1'b0; mp_we <= 1'b0; mp_addr <= 32'd0; mp_blen <= 8'd0; mp_wdata <= 256'd0;
            arb_inflight <= 1'b0; ack_main <= 1'b0; arb_cnt <= 8'd0;
        end else if (state == E_IDLE) begin
            main_pend <= 1'b0; arb_inflight <= 1'b0; ack_main <= 1'b0; arb_cnt <= 8'd0;
        end else begin
            if (mq_req && !main_fire) begin          // 被 pf 在飞挡住 → 锁存参数待补发
                main_pend <= 1'b1;
                mp_we     <= mq_we;
                mp_addr   <= mq_addr;
                mp_blen   <= mq_blen;
                mp_wdata  <= mq_wdata;
            end else if (main_fire) begin
                main_pend <= 1'b0;
            end
            if (main_fire || pf_fire) begin
                arb_inflight <= 1'b1;
                ack_main     <= main_fire;
                arb_cnt      <= fire_blen;
            end else if (mem_ack) begin
                if (arb_cnt == 8'd0) arb_inflight <= 1'b0;
                else                 arb_cnt <= arb_cnt - 8'd1;
            end
        end
    end
    // ---- 预取 FSM：镜像主侧 CL_FILL 行公式（fiy%3 槽位 / pad 行跳过 / k=1 单行），填 wr_half 半区 ----
    localparam PF_IDLE = 2'd0, PF_REQ = 2'd1, PF_CAP = 2'd2;
    reg [1:0]  pf_state;
    reg        pf_done;
    reg [9:0]  pf_oy;
    reg [6:0]  pf_it;
    reg [2:0]  pf_fcnt;
    reg [6:0]  pf_wcnt;
    reg [6:0]  pf_bcnt;
    reg [6:0]  pf_lblen;             // beats-1
    wire       pf_g1   = (pf_it >= cfg_split);
    wire [6:0] pf_lt   = pf_g1 ? (pf_it - cfg_split) : pf_it;
    wire [31:0] pf_base = pf_g1 ? cfg_in1 : cfg_in0;
    wire [1:0] pf_fky  = (cfg_k == 1) ? 2'd0 : pf_fcnt[1:0];
    wire signed [11:0] pf_fiy = $signed({2'b0, pf_oy}) * cfg_s + pf_fky - cfg_pad;
    wire       pf_fiy_in = (pf_fiy >= 0) && (pf_fiy < cfg_H);
    wire [8:0] pf_slot = (pf_fiy % 3) * 9'd96;
    wire [31:0] pf_addr = pf_base + pf_lt * plane_in + pf_fiy * cfg_W + {25'b0, pf_wcnt};
    wire [6:0] pf_room = 7'd64 - {1'b0, pf_addr[5:0]};
    wire [7:0] pf_rem  = {1'b0, cfg_W[7:0]} - {1'b0, pf_wcnt};
    wire [6:0] pf_blen = (pf_rem < {1'b0, pf_room}) ? pf_rem[6:0] : pf_room;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pf_state <= PF_IDLE; pf_done <= 1'b0; pf_pend <= 1'b0;
            pf_oy <= 10'd0; pf_it <= 7'd0; pf_fcnt <= 3'd0; pf_wcnt <= 7'd0;
            pf_bcnt <= 7'd0; pf_lblen <= 7'd0; pf_raddr <= 32'd0; pf_rblen <= 8'd0;
        end else if ((state == E_IDLE) || pf_kill) begin
            pf_state <= PF_IDLE; pf_done <= 1'b0; pf_pend <= 1'b0;
        end else begin
            case (pf_state)
            PF_IDLE: begin
                if (pf_kick) begin
                    pf_oy    <= pf_noy;
                    pf_it    <= pf_nit;
                    pf_fcnt  <= 3'd0;
                    pf_wcnt  <= 7'd0;
                    pf_done  <= 1'b0;
                    pf_state <= PF_REQ;
                end
            end
            PF_REQ: begin
                if (pf_fcnt >= ((cfg_k == 1) ? 3'd1 : 3'd3)) begin
                    pf_done  <= 1'b1;
                    pf_state <= PF_IDLE;
                end else if (!pf_fiy_in) begin
                    pf_fcnt  <= pf_fcnt + 3'd1;              // pad 行跳过（CT_FEED 按 in_bounds 喂零）
                end else if (!pf_pend) begin
                    pf_raddr <= pf_addr;                     // 打拍锁存发射参数
                    pf_rblen <= {1'b0, pf_blen} - 8'd1;
                    pf_pend  <= 1'b1;
                end else if (pf_fire) begin
                    pf_pend  <= 1'b0;
                    pf_bcnt  <= 7'd0;
                    pf_lblen <= pf_rblen[6:0];
                    pf_state <= PF_CAP;
                end
            end
            PF_CAP: begin
                if (mem_ack_p) begin
                    pf_wcnt <= pf_wcnt + 7'd1;
                    if (pf_bcnt == pf_lblen) begin           // 本对齐段完
                        pf_bcnt <= 7'd0;
                        if (pf_wcnt == cfg_W - 10'd1) begin  // 本行完 → 下一 ky
                            pf_wcnt <= 7'd0;
                            pf_fcnt <= pf_fcnt + 3'd1;
                        end
                        pf_state <= PF_REQ;                  // 行完/行内续段都回 REQ 重算
                    end else begin
                        pf_bcnt <= pf_bcnt + 7'd1;
                    end
                end
            end
            default: pf_state <= PF_IDLE;
            endcase
        end
    end
"""
s = rep("""    wire [31:0] act_addr = act_base + local_tile * plane_in + iy * cfg_W + ix;
""",
        """    wire [31:0] act_addr = act_base + local_tile * plane_in + iy * cfg_W + ix;
""" + BLOCK, "A3")

# A4: lbuf 写地址双源
s = rep("""    wire       lbuf_we    = (state == CL_FILL_CAP) && mem_ack_m;
    wire [8:0] lbuf_waddr = fill_slot + {2'b0, wcnt};""",
        """    wire       lbuf_we    = (state == CL_FILL_CAP) && mem_ack_m;
    wire [9:0] lbuf_waddr = (wr_half ? 10'd288 : 10'd0) + {1'b0, fill_slot} + {3'b0, wcnt};   // 串行填→wr_half
    wire       pf_we      = (pf_state == PF_CAP) && mem_ack_p;
    wire [9:0] pf_waddr   = (wr_half ? 10'd288 : 10'd0) + {1'b0, pf_slot} + {3'b0, pf_wcnt};  // 预取→wr_half""", "A4")

# A5: lbuf 写口双源（互斥：pf 仅存活于 MAC 窗，串行填仅存活于 LDW 后/job 首段）
s = rep("""        if (lbuf_we) lbuf[lbuf_waddr] <= mem_rdata;""",
        """        if (lbuf_we)     lbuf[lbuf_waddr] <= mem_rdata;   // 杠杆 G：串行填/预取互斥
        else if (pf_we)  lbuf[pf_waddr]   <= mem_rdata;""", "A5")

# A6: CT_FEED 读 mac_half 半区
s = rep("""                    mac_act   <= in_bounds ? lbuf[laddr] : 256'd0;""",
        """                    mac_act   <= in_bounds ? lbuf[(mac_half ? 10'd288 : 10'd0) + {1'b0, laddr}] : 256'd0;   // 杠杆 G：读 mac_half 半区""", "A6")

# A7: 每拍默认清 pf_kick/pf_kill
s = rep("""            mq_blen  <= 0;            // 单拍脉冲（同 mem_req）：非 LDW 事务恒单字""",
        """            mq_blen  <= 0;            // 单拍脉冲（同 mem_req）：非 LDW 事务恒单字
            pf_kick  <= 0;
            pf_kill  <= 0;""", "A7")

# A8: start 分支半区复位
s = rep("""                    fcnt <= 0; wcnt <= 0; rmw_i <= 0;""",
        """                    fcnt <= 0; wcnt <= 0; rmw_i <= 0;
                    mac_half <= 0; wr_half <= 0;               // 杠杆 G：首段串行填半区 0""", "A8")

# A9: LDW 整组读完 → 杀残存预取再串行填
s = rep("""                        if (og == n_active - 1) begin          // 整组读完 → CT（1b-2：先填行缓冲）
                            og    <= 0;
                            fcnt  <= 0;
                            wcnt  <= 0;
                            state <= rowbuf_mode ? CL_FILL_REQ : CT_REQ;""",
        """                        if (og == n_active - 1) begin          // 整组读完 → CT（1b-2：先填行缓冲）
                            og    <= 0;
                            fcnt  <= 0;
                            wcnt  <= 0;
                            pf_kill <= 1'b1;                   // 杠杆 G：ot 组边界杀残存预取（在飞 ack 丢弃；其半区将被串行重填）
                            state <= rowbuf_mode ? CL_FILL_REQ : CT_REQ;""", "A9")

# A10: 串行填完 → 交割半区 + kick 后继段
s = rep("""                if (fcnt >= ((cfg_k == 1) ? 3'd1 : 3'd3)) begin
                    fcnt  <= 0;
                    state <= CT_FEED;        // 填完进 tap 流（tap=0 由上游保证）
                end""",
        """                if (fcnt >= ((cfg_k == 1) ? 3'd1 : 3'd3)) begin
                    fcnt     <= 0;
                    mac_half <= wr_half;     // 杠杆 G：串行填完交割半区，kick 后继段预取
                    wr_half  <= ~wr_half;
                    pf_kick  <= has_next;
                    pf_noy   <= next_oy;
                    pf_nit   <= next_it;
                    state    <= CT_FEED;     // 填完进 tap 流（tap=0 由上游保证）
                end""", "A10")

# A11: C_ACC_RMW it 边界 → CL_FILL_WAIT
s = rep("""                        end else begin                 // 下一 it：填新 3 行
                            it    <= it + 1;
                            fcnt  <= 0;
                            wcnt  <= 0;
                            state <= CL_FILL_REQ;
                        end""",
        """                        end else begin                 // 下一 it：预取在飞/已完 → CL_FILL_WAIT 交割
                            it    <= it + 1;
                            fcnt  <= 0;
                            wcnt  <= 0;
                            state <= CL_FILL_WAIT;
                        end""", "A11")

# A12: C_WR_NEXT oy 边界 → CL_FILL_WAIT
s = rep("""                            end else begin
                                oy    <= oy + 1;
                                fcnt  <= 0;
                                wcnt  <= 0;
                                state <= CL_FILL_REQ;
                            end""",
        """                            end else begin
                                oy    <= oy + 1;
                                fcnt  <= 0;
                                wcnt  <= 0;
                                state <= CL_FILL_WAIT;   // 杠杆 G：下一 oy 段等预取交割
                            end""", "A12")

# A13: 新状态 CL_FILL_WAIT
s = rep("""            default: state <= E_IDLE;""",
        """            CL_FILL_WAIT: begin            // 杠杆 G：等本段预取收尾（mac_safe 含本态防死锁）
                if (pf_done) begin
                    mac_half <= wr_half;
                    wr_half  <= ~wr_half;
                    pf_kick  <= has_next;    // 无下段则不 kick（末段后走写回/LDW，不经本态）
                    pf_noy   <= next_oy;
                    pf_nit   <= next_it;
                    state    <= CT_FEED;
                end
            end
            default: state <= E_IDLE;""", "A13")

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("OK: all 13 edits applied")
