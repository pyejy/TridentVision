// ============================================================================
// topk_pp.v — P3c：TopK 协处理器（M5_DESIGN P3.4）
//   语义逐位等价 fw pp_finish_step case3/4/5（main.c：填堆→heapify→主循环），
//   遍历序复用 case2 产物（g_am qsort 后的 anchor id 序，fw 预写 DDR amseq）：
//     amseq：189×i32（64b 打包 95 拍，末拍高 32=0 填充），值域 0..188 取低 8b；
//     遍历 t=0..15119：ai=t/80、ci=t%80、a=amseq[ai]、v=g_zall[a*80+ci]（i32 有符号）；
//     t<300：s_top[t]={v,t} 直填；t==299 后 heapify（i=149..0 sift_down）；
//     t≥300：(v>top.v)||(v==top.v && t<top.i) → 换堆顶 + sift_down(0)。
//   ent_worse(a,b) = (a.v<b.v)||(a.v==b.v && a.i>b.i)（小顶堆，堆顶=最差）——
//     sift 选子：m=i；worse(l,m)→m=l；worse(r,m)→m=r；严格劣才换，平手不动，
//     与 fw/Python 逐位一致。
//   sift 实现：move-down（不写回交换对）——父位写较优子，下潜继续；终止时
//     h[final]<=demoted。与全交换逐位等价，写次数减半。
//   堆顶缓存：top_v/top_i 寄存器（hp_we && waddr==0 单点更新），主循环免读堆顶。
//   堆 RAM：300×64b {i[63:32],v[31:0]}，BRAM36×1（ram_style=block，独立块
//     无异步复位读写口——§20.3 溶解教训）；读口同步 1 拍延迟 + 4 深返回 FIFO。
//   写出：s_top 300×8B=2400B → TOP_BASE（2 突发 256+44 拍，WSTRB 全 FF），
//     fw memcpy 2.4KB 进 LMB s_top 后 case6 不变。
//   AXI：读主同 ID 保序（单 outstanding 行读）；AM 段 95 拍单突发；
//     gz 行 40 拍单突发（a*320 字节，320=256+64 移位合成）。
//   AXI-Lite 寄存器：
//     0x00 CTRL  W:bit0 start(事件)  R:bit0 busy bit1 done_sticky bit2 err_sticky
//     0x04 GZ_BASE(rw,d=0；=0 拒绝启动置 err)  0x08 AM_BASE(rw,d=0；=0 拒绝)
//     0x0C TOP_BASE(rw,d=0；=0 拒绝)            0x1C CYC(r,busy 拍计数)
// ============================================================================
`timescale 1ns/1ps

module topk_pp (
    input  wire        clk,
    input  wire        rst_n,
    // ---- AXI4-Lite 从 ----
    input  wire [7:0]  S_AXI_AWADDR,
    input  wire        S_AXI_AWVALID,
    output wire        S_AXI_AWREADY,
    input  wire [31:0] S_AXI_WDATA,
    input  wire [3:0]  S_AXI_WSTRB,
    input  wire        S_AXI_WVALID,
    output wire        S_AXI_WREADY,
    output wire [1:0]  S_AXI_BRESP,
    output wire        S_AXI_BVALID,
    input  wire        S_AXI_BREADY,
    input  wire [7:0]  S_AXI_ARADDR,
    input  wire        S_AXI_ARVALID,
    output wire        S_AXI_ARREADY,
    output wire [31:0] S_AXI_RDATA,
    output wire [1:0]  S_AXI_RRESP,
    output wire        S_AXI_RVALID,
    input  wire        S_AXI_RREADY,
    // ---- AXI4 主（64b） ----
    output reg  [31:0] M_AXI_ARADDR,
    output reg  [7:0]  M_AXI_ARLEN,
    output wire [2:0]  M_AXI_ARSIZE,
    output wire [1:0]  M_AXI_ARBURST,
    output reg         M_AXI_ARVALID,
    input  wire        M_AXI_ARREADY,
    input  wire [63:0] M_AXI_RDATA,
    input  wire [1:0]  M_AXI_RRESP,
    input  wire        M_AXI_RLAST,
    input  wire        M_AXI_RVALID,
    output wire        M_AXI_RREADY,
    output reg  [31:0] M_AXI_AWADDR,
    output reg  [7:0]  M_AXI_AWLEN,
    output wire [2:0]  M_AXI_AWSIZE,
    output wire [1:0]  M_AXI_AWBURST,
    output reg         M_AXI_AWVALID,
    input  wire        M_AXI_AWREADY,
    output wire [63:0] M_AXI_WDATA,
    output wire [7:0]  M_AXI_WSTRB,
    output wire        M_AXI_WLAST,
    output wire        M_AXI_WVALID,
    input  wire        M_AXI_WREADY,
    input  wire [1:0]  M_AXI_BRESP,
    input  wire        M_AXI_BVALID,
    output wire        M_AXI_BREADY
);
    assign M_AXI_ARSIZE  = 3'd3;
    assign M_AXI_ARBURST = 2'b01;
    assign M_AXI_AWSIZE  = 3'd3;
    assign M_AXI_AWBURST = 2'b01;
    assign M_AXI_BREADY  = 1'b1;

    // ================= AXI-Lite =================
    reg        aw_hs, w_hs;
    reg [2:0]  aw_idx;
    reg        bvalid_r;
    reg        arready_r, rvalid_r;
    reg [31:0] rdata_r;
    reg        start_pulse;
    reg        busy, done_sticky, err_sticky;
    reg [31:0] reg_gz, reg_am, reg_top;
    reg [31:0] cyc_q;

    assign S_AXI_AWREADY = aw_hs;
    assign S_AXI_WREADY  = w_hs;
    assign S_AXI_BRESP   = 2'b00;
    assign S_AXI_BVALID  = bvalid_r;
    assign S_AXI_ARREADY = arready_r;
    assign S_AXI_RDATA   = rdata_r;
    assign S_AXI_RRESP   = 2'b00;
    assign S_AXI_RVALID  = rvalid_r;

    reg [31:0] w_data_r;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            aw_hs <= 0; w_hs <= 0; aw_idx <= 0; bvalid_r <= 0;
            w_data_r <= 0;
            arready_r <= 0; rvalid_r <= 0; rdata_r <= 0;
            start_pulse <= 0;
            reg_gz <= 32'd0; reg_am <= 32'd0; reg_top <= 32'd0;
        end else begin
            start_pulse <= 0;
            if (S_AXI_AWVALID && !aw_hs && !bvalid_r) begin
                aw_hs  <= 1;
                aw_idx <= S_AXI_AWADDR[4:2];
            end
            if (S_AXI_WVALID && !w_hs && !bvalid_r) begin
                w_hs     <= 1;
                w_data_r <= S_AXI_WDATA;
            end
            if (aw_hs && w_hs && !bvalid_r) begin
                case (aw_idx)
                    3'd0: if (w_data_r[0] && !busy) start_pulse <= 1;
                    3'd1: reg_gz  <= w_data_r;
                    3'd2: reg_am  <= w_data_r;
                    3'd3: reg_top <= w_data_r;
                    default: ;
                endcase
                bvalid_r <= 1;
                aw_hs <= 0; w_hs <= 0;
            end
            if (bvalid_r && S_AXI_BREADY) bvalid_r <= 0;
            if (S_AXI_ARVALID && !arready_r && !rvalid_r) begin
                arready_r <= 1;
                case (S_AXI_ARADDR[4:2])
                    3'd0: rdata_r <= {29'd0, err_sticky, done_sticky, busy};
                    3'd1: rdata_r <= reg_gz;
                    3'd2: rdata_r <= reg_am;
                    3'd3: rdata_r <= reg_top;
                    default: rdata_r <= cyc_q;               // 0x1C
                endcase
                rvalid_r <= 1;
            end else begin
                arready_r <= 0;
                if (rvalid_r && S_AXI_RREADY) rvalid_r <= 0;
            end
        end
    end

    // ================= 堆/锚 RAM（独立块、无异步复位——Vivado 铁律） =================
    (* ram_style = "block" *) reg [63:0] heap_ram [0:299];
    reg        hp_we;
    reg [8:0]  hp_waddr;
    reg [63:0] hp_wdata;
    reg        hp_re;
    reg [8:0]  hp_raddr;
    reg [63:0] hp_rdata;
    always @(posedge clk) begin
        if (hp_we) heap_ram[hp_waddr] <= hp_wdata;
    end
    always @(posedge clk) begin
        if (hp_re) hp_rdata <= heap_ram[hp_raddr];
    end

    (* ram_style = "distributed" *) reg [7:0] anchor_ram [0:188];
    reg [6:0] am_widx;
    always @(posedge clk) begin
        if (st == S_AM_RD && M_AXI_RVALID) begin
            anchor_ram[{am_widx, 1'b0}] <= M_AXI_RDATA[7:0];
            if (am_widx != 7'd94)
                anchor_ram[{am_widx, 1'b1}] <= M_AXI_RDATA[39:32];
        end
    end

    // ---- 返回 FIFO（4 深；BRAM 同步读 1 拍延迟后入队；浅表，溶 FF 无碍） ----
    reg [63:0] fifo [0:3];
    reg [2:0]  f_wr, f_rd;
    reg        rd_d1_vld;
    wire       f_empty = (f_wr == f_rd);
    // pop 组合生成：所在态满足条件当拍 f_rd 即递增——修复寄生态 pop 慢一拍
    // 导致 S_SFT_C0→C1 连弹同一条目（c1e==c0e，堆条目复制，heapify 186/300 错）
    wire       pop = ((st == S_SFT_C0) && !f_empty) ||
                     ((st == S_SFT_C1) && c1_vld && !f_empty) ||
                     ((st == S_HP_WAIT) && !f_empty);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_d1_vld <= 0; f_wr <= 0; f_rd <= 0;
        end else if (start_pulse) begin
            // 重启清队：写出段 300 次 hp_re 推送不弹，残留条目会在下一跑
            // heapify/主循环被误弹（RUN1 全错+cyc 风暴实锤）
            rd_d1_vld <= 0; f_wr <= 0; f_rd <= 0;
        end else begin
            rd_d1_vld <= hp_re;
            if (rd_d1_vld) begin
                fifo[f_wr[1:0]] <= hp_rdata;
                f_wr <= f_wr + 3'd1;
            end
            if (pop) f_rd <= f_rd + 3'd1;
        end
    end

    // ---- 堆顶缓存（hp_we && waddr==0 单点更新；fill t=0/heapify/替换/终止写全覆盖） ----
    reg [31:0] top_v, top_i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            top_v <= 32'd0; top_i <= 32'd0;
        end else if (hp_we && hp_waddr == 9'd0) begin
            top_v <= hp_wdata[31:0];
            top_i <= hp_wdata[63:32];
        end
    end

    // ================= 比较函数（逐位移植 fw） =================
    // ent_worse：a 比 b 差？（小顶堆：v 小者差；同 v，i 大者差）
    function worse(input [63:0] a, input [63:0] b);
    begin
        worse = ($signed(a[31:0]) < $signed(b[31:0])) ||
                ((a[31:0] == b[31:0]) && (a[63:32] > b[63:32]));
    end
    endfunction

    // ================= 主 FSM =================
    localparam S_IDLE=0, S_AM_AR=1, S_AM_RD=2,
               S_GZ_AR=3, S_GZ_RD=4, S_ELEM=5, S_ADV=6,
               S_HP_LD=7, S_HP_WAIT=8, S_HP_NEXT=9,
               S_SFT_LD=10, S_SFT_LD2=11, S_SFT_C0=12, S_SFT_C1=13,
               S_SFT_P=14, S_SFT_FIN=15,
               S_WR_INIT=16, S_WR_AW=17, S_WR_RD=18, S_WR_W=19, S_WR_B=20,
               S_WR_RD1=21,                      // BRAM 读延迟气泡（写出防陈数据）
               S_FIN=22;
    reg [4:0]  st;
    reg [13:0] t;                          // 全局元素序 0..15119
    reg [7:0]  ai;                         // 遍历序锚 0..188
    reg [5:0]  rb;                         // 行内已收拍 0..40
    reg        half;                       // 拍内半选 0=低 32 1=高 32
    reg [31:0] gv0, gv1;                   // 当前拍两半（v 候选）
    reg        hp_done;                    // heapify 已完成
    reg [7:0]  hp_idx;                     // heapify 序 149..0
    reg        sft_hp;                     // 当前 sift 属 heapify
    reg [8:0]  sift_idx;
    reg [63:0] child;                      // 下沉条目 {i,v}
    reg [63:0] c0e, c1e;                   // 左右子条目
    reg        c0_vld, c1_vld;
    reg [8:0]  wr_idx;                     // 写出堆序 0..299
    reg [7:0]  w_beat;                     // 突发内拍
    reg [7:0]  wr_len;                     // 当前突发 len（255/43）
    reg        burst2;

    wire [7:0]  anch     = anchor_ram[ai];
    wire [31:0] row_addr = reg_gz + {16'd0, anch, 8'd0} + {18'd0, anch, 6'd0}; // a*320
    wire [31:0] cur_v    = half ? gv1 : gv0;
    wire        e_go     = ($signed(cur_v) > $signed(top_v)) ||
                           ((cur_v == top_v) && ({18'd0, t} < top_i));

    // S_SFT_P 最优子选择（组合；严格劣才换，平手保序——与 fw 一致）
    reg [63:0] best_e;
    reg [8:0]  best_pos;
    reg        best_self;
    always @(*) begin
        best_e    = child;
        best_pos  = sift_idx;
        best_self = 1'b1;
        if (c0_vld && worse(c0e, child)) begin
            best_e    = c0e;
            best_pos  = {sift_idx[7:0], 1'b0} + 9'd1;
            best_self = 1'b0;
        end
        if (c1_vld && worse(c1e, best_e)) begin
            best_e    = c1e;
            best_pos  = {sift_idx[7:0], 1'b0} + 9'd2;
            best_self = 1'b0;
        end
    end

    assign M_AXI_WDATA  = hp_rdata;
    assign M_AXI_WSTRB  = 8'hFF;
    assign M_AXI_WLAST  = (st == S_WR_W) && (w_beat == wr_len);
    assign M_AXI_WVALID = (st == S_WR_W);
    // RREADY 只在接收态拉高：元素/堆处理期间对突发施加背压，防流拍丢失
    // （首版常 1 在 S_ELEM/S_ADV 期间丢拍死锁——从机 rvalid 不等人）。
    assign M_AXI_RREADY  = (st == S_AM_RD) || (st == S_GZ_RD);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; busy <= 0; done_sticky <= 0; err_sticky <= 0;
            t <= 0; ai <= 0; rb <= 0; half <= 0; gv0 <= 0; gv1 <= 0;
            hp_done <= 0; hp_idx <= 0; sft_hp <= 0; sift_idx <= 0;
            child <= 0; c0e <= 0; c1e <= 0; c0_vld <= 0; c1_vld <= 0;
            wr_idx <= 0; w_beat <= 0; wr_len <= 0; burst2 <= 0;
            hp_we <= 0; hp_waddr <= 0; hp_wdata <= 0;
            hp_re <= 0; hp_raddr <= 0;
            am_widx <= 0;
            M_AXI_ARADDR <= 0; M_AXI_ARLEN <= 0; M_AXI_ARVALID <= 0;
            M_AXI_AWADDR <= 0; M_AXI_AWLEN <= 0; M_AXI_AWVALID <= 0;
            cyc_q <= 0;
        end else begin
            if (busy) cyc_q <= cyc_q + 32'd1;
            hp_we <= 0; hp_re <= 0;
            case (st)
            S_IDLE: if (start_pulse) begin
                done_sticky <= 0; err_sticky <= 0; cyc_q <= 0;
                if (reg_gz == 32'd0 || reg_am == 32'd0 || reg_top == 32'd0) begin
                    err_sticky <= 1;                         // 基址未下发，拒绝启动
                end else begin
                    busy <= 1;
                    t <= 0; ai <= 0; hp_done <= 0; am_widx <= 0;
                    st <= S_AM_AR;
                end
            end
            // ---------------- amseq 读（95 拍单突发 → anchor_ram） ----------------
            S_AM_AR: begin
                M_AXI_ARADDR  <= reg_am;
                M_AXI_ARLEN   <= 8'd94;
                M_AXI_ARVALID <= 1;
                if (M_AXI_ARVALID && M_AXI_ARREADY) begin
                    M_AXI_ARVALID <= 0;
                    st <= S_AM_RD;
                end
            end
            S_AM_RD: begin
                if (M_AXI_RVALID) begin
                    if (M_AXI_RRESP != 2'b00) err_sticky <= 1;
                    if (am_widx == 7'd94) begin
                        ai <= 0;
                        st <= S_GZ_AR;
                    end else am_widx <= am_widx + 7'd1;
                end
            end
            // ---------------- gz 行读（40 拍 = 80×i32，行基=a*320） ----------------
            S_GZ_AR: begin
                M_AXI_ARADDR  <= row_addr;
                M_AXI_ARLEN   <= 8'd39;
                M_AXI_ARVALID <= 1;
                rb <= 0;
                if (M_AXI_ARVALID && M_AXI_ARREADY) begin
                    M_AXI_ARVALID <= 0;
                    st <= S_GZ_RD;
                end
            end
            S_GZ_RD: begin
                if (M_AXI_RVALID) begin
                    if (M_AXI_RRESP != 2'b00) err_sticky <= 1;
                    gv0  <= M_AXI_RDATA[31:0];
                    gv1  <= M_AXI_RDATA[63:32];
                    half <= 0;
                    rb   <= rb + 6'd1;
                    st   <= S_ELEM;
                end
            end
            // ---------------- 逐元素：填堆 / heapify 触发 / 主循环比较 ----------------
            S_ELEM: begin
                if (t < 14'd300) begin                     // 填堆：s_top[t]={v,t}
                    hp_we    <= 1;
                    hp_waddr <= t[8:0];
                    hp_wdata <= {18'd0, t, cur_v};
                    st <= S_ADV;
                end else if (!hp_done) begin               // t==300：先 heapify
                    hp_done <= 1;
                    hp_idx  <= 8'd149;
                    st <= S_HP_LD;
                end else if (e_go) begin                   // 换堆顶 + sift_down(0)
                    child    <= {18'd0, t, cur_v};
                    sift_idx <= 9'd0;
                    sft_hp   <= 1'b0;
                    st <= S_SFT_LD;
                end else st <= S_ADV;
            end
            S_ADV: begin
                t <= t + 14'd1;
                if (half == 1'b0) begin
                    half <= 1'b1;
                    st <= S_ELEM;
                end else if (rb == 6'd40) begin            // 行末
                    if (ai == 8'd188) st <= S_WR_INIT;     // 全遍历完
                    else begin
                        ai <= ai + 8'd1;
                        st <= S_GZ_AR;
                    end
                end else st <= S_GZ_RD;
            end
            // ---------------- heapify：load h[idx] 作下沉条目 ----------------
            S_HP_LD: begin
                hp_re    <= 1;
                hp_raddr <= {1'b0, hp_idx};
                st <= S_HP_WAIT;
            end
            S_HP_WAIT: begin
                if (!f_empty) begin
                    child    <= fifo[f_rd[1:0]];
                    sift_idx <= {1'b0, hp_idx};
                    sft_hp   <= 1'b1;
                    st <= S_SFT_LD;
                end
            end
            S_HP_NEXT: begin
                if (hp_idx == 8'd0) st <= S_ELEM;          // heapify 毕，续主循环
                else begin
                    hp_idx <= hp_idx - 8'd1;
                    st <= S_HP_LD;
                end
            end
            // ---------------- sift_down（move-down；子读双发流水） ----------------
            S_SFT_LD: begin
                if (sift_idx >= 9'd150) begin              // 叶（2i+1>299）
                    c0_vld <= 0; c1_vld <= 0;
                    st <= S_SFT_P;
                end else begin
                    hp_re    <= 1;
                    hp_raddr <= {sift_idx[7:0], 1'b0} + 9'd1;
                    c0_vld   <= 1;
                    c1_vld   <= ({sift_idx[7:0], 1'b0} + 9'd2) <= 9'd299;
                    st <= S_SFT_LD2;
                end
            end
            S_SFT_LD2: begin
                if (c1_vld) begin
                    hp_re    <= 1;
                    hp_raddr <= {sift_idx[7:0], 1'b0} + 9'd2;
                end
                st <= S_SFT_C0;
            end
            S_SFT_C0: begin
                if (!f_empty) begin
                    c0e <= fifo[f_rd[1:0]];
                    st  <= S_SFT_C1;
                end
            end
            S_SFT_C1: begin
                if (!c1_vld) st <= S_SFT_P;
                else if (!f_empty) begin
                    c1e <= fifo[f_rd[1:0]];
                    st  <= S_SFT_P;
                end
            end
            S_SFT_P: begin
                if (best_self) st <= S_SFT_FIN;            // 终止：h[idx]<=demoted
                else begin
                    hp_we    <= 1;                          // 父位写较优子，下潜
                    hp_waddr <= sift_idx;
                    hp_wdata <= best_e;
                    sift_idx <= best_pos;
                    st <= S_SFT_LD;
                end
            end
            S_SFT_FIN: begin
                hp_we    <= 1;
                hp_waddr <= sift_idx;
                hp_wdata <= child;
                if (sft_hp) st <= S_HP_NEXT;
                else        st <= S_ADV;                    // 替换毕，下一元素
            end
            // ---------------- s_top 写出（300×8B，2 突发 256+44） ----------------
            S_WR_INIT: begin
                wr_idx <= 0; burst2 <= 0;
                st <= S_WR_AW;
            end
            S_WR_AW: begin
                M_AXI_AWADDR  <= reg_top + (burst2 ? 32'd2048 : 32'd0);
                M_AXI_AWLEN   <= burst2 ? 8'd43 : 8'd255;
                M_AXI_AWVALID <= 1;
                wr_len <= burst2 ? 8'd43 : 8'd255;
                w_beat <= 0;
                if (M_AXI_AWVALID && M_AXI_AWREADY) begin
                    M_AXI_AWVALID <= 0;
                    st <= S_WR_RD;
                end
            end
            S_WR_RD: begin
                hp_re    <= 1;
                hp_raddr <= wr_idx;
                st <= S_WR_RD1;
            end
            S_WR_RD1: st <= S_WR_W;                 // hp_rdata 此拍末才新鲜，防 WREADY 快接写陈值
            S_WR_W: begin
                if (M_AXI_WREADY) begin
                    wr_idx <= wr_idx + 9'd1;
                    if (w_beat == wr_len) st <= S_WR_B;
                    else begin
                        w_beat <= w_beat + 8'd1;
                        st <= S_WR_RD;
                    end
                end
            end
            S_WR_B: begin
                if (M_AXI_BVALID) begin
                    if (M_AXI_BRESP != 2'b00) err_sticky <= 1;
                    if (burst2) st <= S_FIN;
                    else begin
                        burst2 <= 1;
                        st <= S_WR_AW;
                    end
                end
            end
            S_FIN: begin
                busy <= 0; done_sticky <= 1;
                st <= S_IDLE;
            end
            default: st <= S_IDLE;
            endcase
        end
    end
endmodule
