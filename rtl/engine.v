// ============================================================================
// engine.v — TridentVision 卷积引擎 v2（M3）
// 模式（cfg_mode）：
//   0 CONV/DW：ICH tile × OCH tile 循环，K=1/3，S=1/2，2 输入区（concat 零拷贝），
//     ≤2 尺度组（split = g0 的 ich tile 数）；dw 靠对角化权重走标准路径。
//     激活/输出 tile-major 打包：addr = base + tile*H*W + y*W + x。
//   1 ADD：两区逐像素 sat(RHU(a*multA,shA)+RHU(b*multB,shB))。
//   2 UPSAMPLE：2×2 最近邻复制（写侧）。
//   3 POOL5：5×5 maxpool s1 p2（-32768 填充），内嵌 maxpool5x5。
//   4 ATTN：C2PSA 注意力（M3c）。in0=qkv 区(2C ch，头块 128ch：q[0:kd]k[kd:2kd]v[2kd:2kd+hd])，
//     in1=pe 区(2C ch，v 位有效)，out=peadd(C=heads*hd ch)。
//     QK^T int48 → Aq=rhu80(A*multQK,shQK)(Q8.8) → 行 max 减 → exp LUT(Q0.16)
//     → inv=floor(2^32/Σe)(33 拍 restoring) → attn=(e*inv)>>16 → PV int48
//     → peadd=sat8±127(rhu80(pv*multPV,shPV)+rhu80(pe*multPE,shPE))。
//     参数 attn_rom[0:8]=(heads,hd,kd,multQK,shQK,multPV,shPV,multPE,shPE) 由 tb 预载，
//     exp 表 exp_y/exp_dy(128 段,域[-64,0] Q8.8→Q0.16) 由 tb 预载。N=H*W≤16。
// 时序约定与 v1 相同：REQ 拍发请求，CAP 拍等 ack；mac/rq 控制信号同拍寄存。
// Phase 1a（OT 合并，2026-07-24）：WGROUP 参数化。
//   WGROUP=4：ot 组（≤4 tile）最外层——整组权重 burst LDW 进 wbuf[0..WGROUP*cit*taps-1]，
//     每激活字 mac 连发 WGROUP 拍（组内 ot 交错流水，acc 各组独立驻留，整数结合律
//     保证与原 ot 串行循环 bit-exact），RQ/WR 组内 ot 串行；激活重读 ÷WGROUP。
//     LDW 走 burst（mem_blen>0，16 字/事务，尾 burst 与 4KB 边界截断）。
//   WGROUP=1（默认）：逐位退化为原行为（mem_blen 恒 0，n_active=1，og/rg 恒 0），
//     两线共享本文件——线 1 工程按 WGROUP=1 重建过 134。
// ============================================================================
module engine #(
    parameter WGROUP = 1
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    output reg         done,
    output reg         err,
    input  wire [2:0]  cfg_mode,
    input  wire [1:0]  cfg_k,
    input  wire [1:0]  cfg_s,
    input  wire [1:0]  cfg_pad,
    input  wire [9:0]  cfg_H,
    input  wire [9:0]  cfg_W,
    input  wire [9:0]  cfg_Ho,
    input  wire [9:0]  cfg_Wo,
    input  wire [6:0]  cfg_cit,
    input  wire [6:0]  cfg_cot,
    input  wire [6:0]  cfg_split,
    input  wire [5:0]  cfg_shM0,
    input  wire [5:0]  cfg_shM1,
    input  wire [5:0]  cfg_shY,
    input  wire [31:0] cfg_multY,
    input  wire        cfg_act,
    input  wire        cfg_bits16,
    input  wire [6:0]  cfg_tiles,
    input  wire [5:0]  cfg_shA,
    input  wire [5:0]  cfg_shB,
    input  wire [31:0] cfg_multA,
    input  wire [31:0] cfg_multB,
    input  wire [31:0] cfg_in0,
    input  wire [31:0] cfg_in1,
    input  wire [31:0] cfg_wb,
    input  wire [31:0] cfg_out,
    // ---- 配置写口（v3 综合化：ROM 加载走端口，替代 tb 层级 poke） ----
    // cfg_waddr：0..2047 multm_rom；2048..3071 bias_rom；3072..3080 attn_rom
    input  wire        cfg_we,
    input  wire [11:0] cfg_waddr,
    input  wire [31:0] cfg_wdata,
    output wire mem_req,
    output wire mem_we,
    output wire [31:0] mem_addr,
    output wire [7:0]  mem_blen, // burst 长度-1（0=单字；WGROUP=4 LDW 用 ≤15）
    output wire [255:0] mem_wdata,
    input  wire [255:0] mem_rdata,
    input  wire        mem_ack,    // burst 时连续 blen+1 拍，每拍一字
    // ---- Phase 1a 验证门④：busy-cycle 统计（fw 经 AXI-Lite 0x4C/0x50 读） ----
    output reg  [31:0] cyc_mac,    // mac_valid 拍数（MAC 阵列实际发射拍）
    output reg  [31:0] cyc_tot,    // start→done 总拍数
    // ---- §17.1 挂死狩猎调试读出（纯 assign 只读镜像，数据路径零改动） ----
    output wire [5:0]   dbg_state,
    output wire [6:0]   dbg_at_h,
    output wire [6:0]   dbg_at_n,
    output wire [6:0]   dbg_at_m,
    output wire [6:0]   dbg_at_d,
    output wire [11:0]  dbg_ld_i,
    output wire [287:0] dbg_attn    // {attn_rom[8],...,attn_rom[0]}
);
    // ---------------- 尺度 ROM（配置写口加载；仿真由 tb 驱动，产品上板由主机写） ----------------
    reg signed [31:0] multm_rom [0:2047];   // [group*1024 + och]
    reg signed [31:0] bias_rom  [0:1023];
    always @(posedge clk) begin
        if (cfg_we) begin
            if (cfg_waddr < 12'd2048)      multm_rom[cfg_waddr[10:0]] <= cfg_wdata;
            else if (cfg_waddr < 12'd3072) bias_rom[cfg_waddr[9:0]]   <= cfg_wdata;
            else if (cfg_waddr < 12'd3081) attn_rom[cfg_waddr[3:0]]   <= cfg_wdata;
        end
    end

    // ---------------- 权重缓冲（BRAM：wfill 拼 2048b 整字后同步写；同步读） ----------------
    (* ram_style = "block" *) reg [2047:0] wbuf [0:576*WGROUP-1];   // OT4：组内 WGROUP tile 平铺
    reg [2047:0] wfill;       // LDW 拼字寄存（FF 向量，非 RAM）
    reg [2047:0] wbuf_q;      // wbuf 同步读输出（与 mac 控制打拍对齐）

    // ---------------- Phase 1b-2：三行缓冲 + acc 外置（循环重排 oy→it→ox→tap） ----------------
    (* ram_style = "block" *) reg [255:0] lbuf [0:575];          // 杠杆 G：双半区×(3 行×96 字)，半区基 = half?288:0
    (* ram_style = "block" *) reg [767:0] acc_ram [0:767];       // g0/g1 双区×4ot×Wo(≤96)，字=16lane×48b
    reg [767:0] acc_q;             // acc_ram 同步读输出（RMW/RQ 共用）
    reg [767:0] acc_w0, acc_w1;    // RQ 锁存：g0/g1 区各一字（非 ng2 仅用 w0；P9-A4 起仅生产者写）
    reg [767:0] acc_qcap [0:3];    // P9-A5：RMW 旧值预读捕获（本 (ox,it) 末 tap 的 mg 拍发射读，写回不等 mac S3 全齐）
    reg         macrd_d;           // P9-A5：预读有效延迟 1 拍（与 acc_q 对齐）
    reg  [1:0]  macrd_g_d;         // P9-A5：预读组号同拍延迟
    reg [2:0]  fcnt;               // 填行 ky 索引（k=3：0..2；k=1：0）
    reg [6:0]  wcnt;               // 填行行内字计数（0..cfg_W-1）
    reg [3:0]  rmw_i;              // RMW 流水计数
    wire       rowbuf_mode = (WGROUP > 1) && (cfg_mode == 3'd0);   // M_CONV=0：k=1/3 CONV 全走行缓冲
    // 行缓冲读地址（组合）：槽(iy)*96 + ix；iy/ix 为现成 tap 组合坐标
    wire [8:0] laddr  = (iy % 3) * 9'd96 + ix[6:0];
    // 填行坐标（oy,fcnt→ky 行）：k=1 单行，k=3 三行
    wire [1:0]  fky = (cfg_k == 1) ? 2'd0 : fcnt[1:0];
    wire signed [11:0] fiy = $signed({2'b0, oy}) * cfg_s + fky - cfg_pad;
    wire        fiy_in = (fiy >= 0) && (fiy < cfg_H);
    wire [8:0]  fill_slot = (fiy % 3) * 9'd96;
    wire [31:0] fill_addr = act_base + local_tile * plane_in + fiy * cfg_W + {25'b0, wcnt};
    wire [6:0]  fill_room = 7'd64 - {1'b0, fill_addr[5:0]};       // P9-A3：64 字对齐段余量（同 LDW 4KB 约束）
    wire [7:0]  fill_rem  = {1'b0, cfg_W[7:0]} - {1'b0, wcnt};  // 行内剩余字数
    wire [6:0]  fill_blen = (fill_rem < {1'b0, fill_room}) ? fill_rem[6:0] : fill_room;   // P9-A3：7bit（≤64）
    // acc_ram 通路：g 区基址 + rg*96 + ox；RMW 双口流水（读 g_i/算 g_{i-1}/写 g_{i-2}）
    wire [9:0]  acc_gbase  = g1 ? 10'd384 : 10'd0;
    wire        acc_first  = (it == 0) || (ng2 && (it == cfg_split));
    wire [2:0]  rmw_wg     = rmw_i - 4'd1;                     // P9-A5：写组号（rmw_i=1..4 写 g0..g3，沉降实测 beat i+1）
    wire [767:0] mac_cur   = mac_acc_flat[rmw_wg[1:0]*768 +: 768];
    reg  [767:0] acc_sum;
    wire         acc_we    = (state == C_ACC_RMW) && (rmw_i >= 4'd1) && (rmw_i <= 4'd4);   // P9-A5：写窗口 1..4（旧值已预读）
    wire [9:0]   acc_waddr = acc_gbase + rmw_wg[1:0] * 10'd96 + {3'b0, ox};
    integer      ai;
    always @(*) begin
        for (ai = 0; ai < 16; ai = ai + 1)
            acc_sum[ai*48 +: 48] = $signed(acc_qcap[rmw_wg[1:0]][ai*48 +: 48]) + $signed(mac_cur[ai*48 +: 48]);   // P9-A5：旧值取预读捕获
    end

    // ---------------- 状态 ----------------
    localparam M_CONV = 0, M_ADD = 1, M_UPS = 2, M_POOL = 3, M_ATTN = 4;
    localparam E_IDLE = 0,
               CW_LDW_REQ = 1,  CW_LDW_CAP = 2,
               CT_REQ = 3,      CT_CAP = 4,
               C_ACCSAVE = 5,   C_ACCSAVE2 = 6,
               C_ACCWAIT = 7,
               C_RQ = 8,        C_RQ_DRAIN = 9,
               C_WR_REQ = 10,   C_WR_WAIT = 11,
               E_DONE = 12,
               A_REQ_A = 13,    A_CAP_A = 14,
               A_REQ_B = 15,    A_CAP_B = 16,
               A_WR_REQ = 17,   A_WR_WAIT = 18,
               U_RD_REQ = 19,   U_RD_CAP = 20,
               U_WR_REQ = 21,   U_WR_WAIT = 22,
               P_RD_REQ = 23,   P_RD_CAP = 24,
               P_HOLD = 25,     P_WR_REQ = 26,
               P_WR_WAIT = 27,
               AT_LD_REQ = 28,  AT_LD_CAP = 29,
               AT_QK = 30,      AT_RQ = 31,
               AT_EXP = 32,     AT_INV = 33,
               AT_NORM = 34,    AT_PV = 35,
               AT_WR_REQ = 36,  AT_WR_WAIT = 37,
               C_ACCSAVE3 = 38,                 // BRAM 化后 acc 存储再延一拍
               AT_PV_HOLD = 39,                 // PV 发射停一拍等消费侧 lane15 落位
               AT_RQ_DR   = 40,                 // RQ 发射→EXP 之间排一拍水等消费侧 row_max 落位
               C_ACCSAVE4 = 41, C_ACCSAVE5 = 42,// v5：mac psum 3 级流水，acc 存储再延两拍
               C_RQ_WAIT  = 43, C_RQ_WAIT2 = 44,// v5：RQ 首拍窗口再等 mac_acc 两拍
               P_HOLD2    = 45, P_HOLD3    = 46,// v6：pool max 树流水 3 拍，写回再等两拍
               CT_MAC4    = 47,                 // Phase 1a：OT4 mac 组内连发（WGROUP 拍）
               CT_BST_CAP = 48,                 // Phase 1b-1：kx burst 3 字捕获
               CT_FEED    = 49,                 // Phase 1b-1：burst 模式 tap 首拍锁存
               CL_FILL_REQ = 50,                // Phase 1b-2：行填充 burst 请求（ky 逐行）
               CL_FILL_CAP = 51,                // Phase 1b-2：行填充捕获写 lbuf
               C_ACC_RMW  = 52,                 // Phase 1b-2：(ox,it) 末 acc 读改写
               C_RQ_LD    = 53,                 // Phase 1b-2：行批量 RQ 前锁存 acc 字
               C_WR_NEXT  = 54,                 // P8-A3：写回推进（从 C_WR_WAIT 拆出，burst 化）
               C_WR_POP   = 55,                 // P9-A4：消费者弹字（生产者 P_LD/P_FEED 并行喂）
               CL_FILL_WAIT = 56;                // 杠杆 G：等下一段预取完成（pf_done）后交割半区
    reg [5:0]  state;
    reg [6:0]  ot, it, tile;
    reg [9:0]  oy, ox;
    reg [12:0] cnt;
    reg [3:0]  tap;
    reg        kx_burst;               // Phase 1b-1：本 (it,oy,ox) 处于 kx burst 模式
    reg [255:0] act3 [0:2];            // Phase 1b-1：kx burst 3 字缓冲
    reg [5:0]  fc;
    reg [4:0]  rq_odx;
    reg        rq_active;
    reg [255:0] out_word, word_a, word_b;   // P7: word_b 本地化 B 字（原组合直读 mem_rdata 跨模块）

    // ---------------- P7 R5：mem_addr 地址算术累加器化（75MHz 定点打拍） ----------------
    // 病根：job 内稳定量（ld_qn/ld_pn、tile*plane、oy*cfg_W、ph*8*atN）每拍组合重算，
    //   attn_rom→两级乘法→比较→mux→乘加 串成 clk_wiz_sys 域 worst（-1.773）。
    // 手法：job 稳定量 start 装载一次；扫描基址改累加器（每行 += cfg_W，值逐位等价）。
    reg  [11:0] ld_qn_r, ld_pn_r;      // start 装载（原 354/355 行组合两级乘法）
    reg  [31:0] pdt_base, ph_base;     // AT_LD pe 区：(ph*8+pdt)*atN 分拆累加；常数 4*atN 走 (atN<<2)
    reg  [31:0] ad_tile_base, ad_row_base;  // ADD 段 tile*plane_out / oy*cfg_W 双分量（无恒等式依赖）
    reg  [31:0] u_tile_base, u_row_base;    // U 段 tile*plane_in / oy*cfg_W（写地址=(base<<2)+…推导）
    reg  [31:0] p_base;                // POOL 读 (oy-2)*cfg_W（初值 -2*cfg_W；越界期 scan_in=0 不发 req）
    reg  [31:0] p_tile_ib, p_tile_ob;  // POOL tile*plane_in / tile*plane_out（写地址 wr_y*cfg_W=p_base-(cfg_W<<1) 推导）
    reg  [11:0] cit_taps_r;            // P7 R6：cfg_cit*taps start 装载（原 wbuf_waddr 两级乘法串= R5 worst）
    reg  [13:0] wjob_r;                // P7 R6：cfg_cit*taps*8 start 装载（cnt 比较路径）
    reg [767:0] acc_g0 [0:WGROUP-1];   // ng2 组 1 部分和（OT4：组内每 ot 一份）
    reg [1:0]  sub;
    reg [9:0]  wr_y, wr_x;

    wire [7:0] taps = (cfg_k == 1) ? 8'd1 : 8'd9;
    wire       ng2  = (cfg_split < cfg_cit);
    wire [19:0] plane_in = cfg_H * cfg_W;
    wire [19:0] plane_out = cfg_Ho * cfg_Wo;
    wire [13:0] wjob = cfg_cit * taps * 8;        // 每 OCH tile 的权重 256b 字数
    wire [31:0] wot  = (ot + og) * wjob;          // LDW 当前 ot（组基址+组内）权重偏移
    // ---- Phase 1a OT4：组内有效 ot 数（尾组截断）与 burst 长度 ----
    localparam [2:0] WG = WGROUP;
    wire [2:0] n_active = (cfg_cot - ot >= {4'b0, WG}) ? WG : (cfg_cot - ot);
    wire [31:0] ldw_addr = cfg_wb + wot + cnt;
    // P8-A2：LDW 长 burst 16→64 字（2KB 对齐段，段内不跨 4KB；事务数 ÷4，砍互联/CDC 固定开销）
    wire [6:0] burst_room = 7'd64 - {1'b0, ldw_addr[5:0]};  // 64 字对齐段内余量（1..64）
    wire [13:0] wjob_rem  = wjob - cnt;                     // 本 tile 剩余字数
    wire [6:0]  blen      = (wjob_rem < {7'b0, burst_room}) ? wjob_rem[6:0]
                                                            : burst_room;   // 本 burst 字数（1..64）

    wire [1:0] ky = (tap >= 6) ? 2'd2 : (tap >= 3) ? 2'd1 : 2'd0;
    wire [1:0] kx = tap - {ky, 1'b0} - ky;
    wire signed [11:0] iy = $signed({2'b0, oy}) * cfg_s + ((cfg_k == 1) ? 2'd0 : ky) - cfg_pad;
    wire signed [11:0] ix = $signed({2'b0, ox}) * cfg_s + ((cfg_k == 1) ? 2'd0 : kx) - cfg_pad;
    wire in_bounds = (iy >= 0) && (iy < cfg_H) && (ix >= 0) && (ix < cfg_W);
    // Phase 1b-1：kx burst——kx=0 且 kx=0..2 三字全在界内（ix+2 不越右界）时一次 3 字 burst。
    // act_addr 对 kx 线性（act_addr+1/+2），任一字越界即回退逐字路径，bit-exact 不变。
    wire kx_burst_ok = (WGROUP > 1) && (cfg_k == 3) && in_bounds
                       && (kx == 2'd0) && (ix + 12'sd2 < cfg_W);
    wire        g1 = (it >= cfg_split);
    wire [6:0]  local_tile = g1 ? (it - cfg_split) : it;
    wire [31:0] act_base = g1 ? cfg_in1 : cfg_in0;
    wire [31:0] act_addr = act_base + local_tile * plane_in + iy * cfg_W + ix;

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

    // ---------------- mac_array ----------------
    reg  [255:0] mac_act;
    reg          mac_valid, mac_first;
    reg  [11:0]  mac_wsel;             // OT4：wbuf 深度 576×WGROUP
    reg  [1:0]   mac_group;            // 本拍 mac 累加目标组（WGROUP=1 时恒 0）
    reg  [2:0]   og;                   // LDW 组内 ot（0..n_active-1）
    reg  [2:0]   rg;                   // RQ/WR 组内 ot
    reg  [2:0]   mg;                   // CT mac 发射计数（0..WGROUP-1）
    reg  [6:0]   bcnt;                 // burst 内已收字数（P8-A2：≤64）
    reg  [6:0]   lblen;                // 本 burst 字数（REQ 时锁存——CAP 期间 cnt 变，组合 blen 不可用）
    integer      gi;                   // acc_g0 组循环（C_ACCSAVE5）
    // BRAM 读延迟 1 拍：wbuf 写/读收进同一 always（推断要求），mac 控制/数据打拍对齐
    reg  [255:0] mac_act_r;
    reg          mac_valid_r, mac_first_r;
    reg  [1:0]   mac_group_r;
    wire         wbuf_we = (state == CW_LDW_CAP) && mem_ack_m && (cnt[2:0] == 3'd7);
    wire [11:0]  wbuf_waddr = og * cit_taps_r + cnt[12:3];   // OT4：组内 tile 基址 + 组内线性（P7 R6：cfg_cit*taps→cit_taps_r 装载）
    wire [WGROUP*768-1:0] mac_acc_flat;                            // NGROUP×768 扁平总线
    always @(posedge clk) begin
        if (wbuf_we) wbuf[wbuf_waddr] <= {mem_rdata, wfill[1791:0]};
        wbuf_q      <= wbuf[mac_wsel];
        mac_valid_r <= mac_valid;
        mac_first_r <= mac_first;
        mac_group_r <= mac_group;
        mac_act_r   <= mac_act;
    end
    // ---- Phase 1b-2：lbuf 写口（填行）+ acc_ram 1R1W（SDP） ----
    wire       lbuf_we    = (state == CL_FILL_CAP) && mem_ack_m;
    wire [9:0] lbuf_waddr = (wr_half ? 10'd288 : 10'd0) + {1'b0, fill_slot} + {3'b0, wcnt};   // 串行填→wr_half
    wire       pf_we      = (pf_state == PF_CAP) && mem_ack_p;
    wire [9:0] pf_waddr   = (wr_half ? 10'd288 : 10'd0) + {1'b0, pf_slot} + {3'b0, pf_wcnt};  // 预取→wr_half
    // P9-A5：本 (ox,it) 末 tap 的 mg 拍预读 g0..g3（旧值不依赖 mac，读口在 MAC 期间空闲）
    wire       mac_rmw_rd = rowbuf_mode && (state == CT_MAC4) && (tap == taps - 1);
    wire [9:0] acc_raddr  = (p_state == P_LD)                                        // P9-A4：生产者 LD 读
                            ? (((ng2 && (p_ld_i == 2'd1)) ? 10'd384 : 10'd0) + p_rg * 10'd96 + p_ox)
                            : (state == C_RQ_LD)
                            ? (((ng2 && rmw_i[0]) ? 10'd384 : 10'd0) + rg * 10'd96 + {3'b0, ox})
                            : mac_rmw_rd
                            ? (acc_gbase + mg * 10'd96 + {3'b0, ox})
                            : (acc_gbase + (rmw_i - 4'd4) * 10'd96 + {3'b0, ox});
    always @(posedge clk) begin
        if (lbuf_we)     lbuf[lbuf_waddr] <= mem_rdata;   // 杠杆 G：串行填/预取互斥
        else if (pf_we)  lbuf[pf_waddr]   <= mem_rdata;
        if (acc_we)  acc_ram[acc_waddr] <= acc_first ? mac_cur : acc_sum;
        acc_q <= acc_ram[acc_raddr];
        macrd_d   <= mac_rmw_rd;                       // P9-A5：组号随 q 延迟一拍对齐
        macrd_g_d <= mg[1:0];
        if (macrd_d) acc_qcap[macrd_g_d] <= acc_q;
    end
`ifdef KX_DBG
    always @(posedge clk) if (mac_valid_r) $display("KV grp=%0d act=%x w=%x f=%b", mac_group_r, mac_act_r[31:0], wbuf_q[31:0], mac_first_r);
`endif
    mac_array #(.OCH(16), .ICH(16), .NGROUP(WGROUP)) u_mac (
        .clk(clk), .rst_n(rst_n),
        .in_valid(mac_valid_r), .in_first(mac_first_r), .in_group(mac_group_r),
        .in_act(mac_act_r), .in_w(wbuf_q),
        .out_acc(mac_acc_flat), .out_valid()
    );

    // ---------------- requant_pipe ----------------
    reg          rq_valid, rq_first, rq_last, rq_g;
    reg  [3:0]   rq_ch;
    wire         rq_out_valid;
    wire signed [15:0] rq_out_data;
    // ---------------- P9-A4：RQ 跨像素流水（行缓冲路径） ----------------
    // 生产者 P_LD(锁 acc 2~3 拍)→P_FEED(连喂 16/32) 逐 (rg,ox) 连续推进——不再每点 DRAIN 16 拍死等，
    // 也不再每点 RQ_WAIT 两拍（acc_w0/w1 锁存后首拍即稳）；输出经 4 深字 FIFO 解耦，
    // 消费者（C_WR_POP→WR burst16）按同序弹字，rg/ox 影子计数与生产者天然同序对齐。
    localparam P_OFF = 2'd0, P_LD = 2'd1, P_FEED = 2'd2;
    reg  [1:0]  p_state;
    reg  [2:0]  p_rg;                  // 生产者 rg（跑在消费者前）
    reg  [9:0]  p_ox;
    reg  [5:0]  p_fc;
    reg  [1:0]  p_ld_i;                // LD 拍计数：0=发 g0 址，1=锁 w0(+ng2 发 g1 址)，2=锁 w1
    reg  [9:0]  asm_left;              // 本行待装配输出字数（起跑=n_active*Wo，逐字递减）
    reg  [3:0]  asm_idx;               // 装配中字的通道计数
    reg  [1:0]  fifo_wptr;             // FIFO 写指（生产者 always 独有）
    reg  [1:0]  fifo_rptr;             // FIFO 读指（主 FSM 独有）
    reg  [2:0]  fifo_cnt;              // FIFO 占用（push/pop 同拍合并）
    reg  [255:0] rq_fifo [0:3];        // 输出字 FIFO（通道直写入槽，末通道同拍推指针）
    reg         rp_valid, rp_first, rp_last, rp_g;
    reg  [3:0]  rp_ch;
    reg  [6:0]  rp_ot;                 // 喂侧 ot（与 rp_* 同拍寄存：p_rg 在 p_fc==15 拍已推进，组合 ot+p_rg 会晚一拍错组）
    wire        rq_row_start = (state == C_ACC_RMW) && (rmw_i == 4'd5)
                               && (ox == cfg_Wo - 1) && (it == cfg_cit - 1);   // 行末触发（1 拍，A5 六拍窗口推进拍）
    wire        asm_fire = (asm_left != 10'd0) && rq_out_valid;
    wire        asm_push = asm_fire && (asm_idx == 4'd15);
    wire        pop_fire = (state == C_WR_POP) && (fifo_cnt != 3'd0);
    wire [6:0]   rq_ot  = ot + rg;                                  // RQ/WR 当前全局 ot（OT4：组基址+组内）
    // P8-A3：写回 burst 攒字（16×256b FF 阵列；同行 16 字对齐段满或行尾触发发送，恒不跨 4KB）
    reg  [255:0] out_buf [0:15];
    reg  [3:0]   wb_n;                       // 本 burst 已攒末字索引（=burst 字数-1）
    reg  [3:0]   wb_i;                       // 发送指针（W beat ack 逐拍 +1）
    wire [31:0]  wr_addr_w = cfg_out + rq_ot * plane_out + oy * cfg_Wo + ox;
    wire         wr_segf_w = (wr_addr_w[3:0] == 4'd15);   // 落在 16 字对齐段末 → 段满发整包
    wire         wr_eol_w  = (ox == cfg_Wo - 1);          // 行尾 → 强制发短包（不跨行攒）
    // 写回连续性：行缓冲模式 C_WR_NEXT 已重排为 ox 内层/rg 外层（同 (rg,oy) 行内地址连续 → 可攒）；
    // 非行缓冲 OT4 仍 rg 内层（逐像素 plane_out 跨步，不可攒）→ 强制单字发送（旧行为逐拍一致）。
    wire         wr_lane_ok = rowbuf_mode || (WGROUP == 1);
    // P9-A4：喂侧 mux——行缓冲取生产者（跨像素连续流），非行缓冲取旧 C_RQ 路径（逐位不变）
    wire         rq_v_f  = rowbuf_mode ? rp_valid : rq_valid;
    wire         rq_f_f  = rowbuf_mode ? rp_first : rq_first;
    wire         rq_l_f  = rowbuf_mode ? rp_last  : rq_last;
    wire         rq_g_f  = rowbuf_mode ? rp_g     : rq_g;
    wire [3:0]   rq_ch_f = rowbuf_mode ? rp_ch    : rq_ch;
    wire [6:0]   rq_ot_f = rowbuf_mode ? rp_ot : rq_ot;   // P9-A4：寄存化（NBA 对齐 rp_valid，采样拍不受 p_rg 推进影响）
    wire [767:0] acc_src = rowbuf_mode ? (rq_g_f ? acc_w1 : acc_w0)        // 1b-2：acc_ram 锁存字（P9-A4 生产者锁存）
                                       : ((ng2 && !rq_g_f) ? acc_g0[rg] : mac_acc_flat[rg*768 +: 768]);
    wire signed [47:0] rq_acc = $signed(acc_src[rq_ch_f*48 +: 48]);
    wire [10:0]  midx = {rq_g_f, rq_ot_f[5:0], rq_ch_f};  // group*1024 + ot*16 + ch（P9-A4：生产侧 ot）
    requant_pipe u_rq (
        .clk(clk), .rst_n(rst_n),
        .in_valid(rq_v_f), .in_first(rq_f_f), .in_last(rq_l_f),
        .in_acc(rq_acc),
        .in_multM(multm_rom[midx]),
        .in_shiftM(rq_g_f ? cfg_shM1 : cfg_shM0),
        .in_bias_q13(bias_rom[{rq_ot_f[5:0], rq_ch_f}]),
        .in_multY(cfg_multY),
        .in_shiftY(cfg_shY),
        .in_bits16(cfg_bits16), .in_act(cfg_act),
        .out_valid(rq_out_valid), .out_data(rq_out_data)
    );

    // ---------------- maxpool5x5（POOL 模式） ----------------
    reg          pool_valid_in;
    reg  [255:0] pool_in;
    wire [255:0] pool_out;
    wire         pool_valid_out;
    reg          p_wrote;   // P_WR_REQ 已发写事务 → P_WR_WAIT 必须等 mem_ack_m
                          // （2026-07-23 硅上破案：原判据 pool_valid_out 只 1 拍，
                          //  到 P_WR_WAIT 必已落 → 写 fire-and-forget，AXI 忙时
                          //  下一读 req 被丢/写 req 被丢 → SPPF 输出留旧 DDR 数据）
    maxpool5x5 #(.WIDTH(132), .NCH(16)) u_pool (
        .clk(clk), .rst_n(rst_n),
        .in_valid(pool_valid_in), .in_pix(pool_in),
        .len(cfg_W + 10'd4),
        .out_pix(pool_out), .out_valid(pool_valid_out)
    );

    // ---------------- ATTN 资源（mode 4） ----------------
    reg  [31:0] attn_rom [0:8];       // heads,hd,kd,multQK,shQK,multPV,shPV,multPE,shPE（配置写口加载）
    reg  [15:0] exp_y  [0:127];       // exp LUT：y（Q0.16 u16）
    reg signed [15:0] exp_dy [0:127]; // exp LUT：段斜率
    // LUT 自举初始化：Vivado 综合按 ROM 初始化处理（自动定义 SYNTHESIS 宏，
    // 相对文件名，build.tcl 内 cd 至 vivado 工程目录）；仿真走 net/ 相对路径。
`ifdef SYNTHESIS
    initial begin
        $readmemh("lut_exp_y.mem", exp_y);
        $readmemh("lut_exp_dy.mem", exp_dy);
    end
`else
    initial begin
        $readmemh("net/lut_exp_y.mem", exp_y);
        $readmemh("net/lut_exp_dy.mem", exp_dy);
    end
`endif
    // ---- ATTN 大数组全部 BRAM 化（单 always 1W1R/1W2R 模板，读延迟 1 拍） ----
    (* ram_style = "block" *) reg  [255:0] qkv_ram [0:511];  // TDP：A=LD写/QK读q，B=QK读k/PV读v
    (* ram_style = "block" *) reg  [255:0] pe_ram  [0:255];  // SDP：LD写 / PV读
    (* ram_style = "block" *) reg signed [47:0] a_ram  [0:1023]; // SDP：QK消费写 / RQ读
    (* ram_style = "block" *) reg  [16:0] at_ram [0:1023];   // SDP：NORM写 / PV读
    reg  [255:0] qkv_q_a, qkv_q_b, pe_q;  // 同步读输出
    reg signed [47:0] a_q;
    reg  [16:0] at_q;
    // 发射侧位置打拍：消费侧以 d1_* 对齐 RAM 读延迟
    reg  [5:0] d1_state;
    reg  [6:0] d1_h, d1_n, d1_m, d1_d;
    // V2 时序根治（§17.0）：peadd 链打一拍——d2 拍寄存 peadd_sum，out_word 落位后移一拍。
    // 52 级组合链（BRAM→乘→桶移→加→饱和→lane 选）在 peadd_sum 处断开；数据语义逐位不变。
    // §18.1 二级管线（100MHz 前置）：断点加深为两级三段——d2=两乘积（80×32 mul）、
    //   d3=桶移+加和、次拍饱和落 lane；attn_rom job 内稳定，shift/mult 量无需打拍。
    reg        d2_pv_wr;            // d2 拍：PV 行末乘积有效
    reg  [6:0] d2_d;
    reg signed [79:0] d2_p_pv, d2_p_pe;
    reg        d3_pv_wr;            // d3 拍：加和有效（本拍执行 lane 落位）
    reg  [6:0] d3_d;
    reg signed [79:0] d3_peadd_sum;
    reg signed [47:0] aq_row [0:15];  // 当前行 Aq（Q8.8 域，不饱和）
    reg  [15:0] e_row  [0:15];        // 当前行 exp 结果
    reg  [6:0]  at_h, at_n, at_m, at_d;
    reg signed [47:0] at_acc;         // QK / PV 通用累加器
    reg  [11:0] ld_i;                 // 加载线性计数（qkv 段 + pe 段）
    reg  [3:0]  ph, pdt, pn;          // pe 段 (h,dt,n) 计数
    reg signed [47:0] row_max;
    reg  [19:0] sume;
    reg  [32:0] dvd, quo;
    reg  [21:0] rem;
    reg  [32:0] at_inv;

    wire [7:0]  at_heads = attn_rom[0][7:0];
    wire [7:0]  at_hd    = attn_rom[1][7:0];
    wire [7:0]  at_kd    = attn_rom[2][7:0];
    wire [9:0]  atN      = plane_in[9:0];                    // N = H*W
    wire [11:0] ld_qn    = (at_heads * at_hd >> 3) * atN;    // qkv 字数（32N）
    wire [11:0] ld_pn    = (at_heads * at_hd >> 4) * atN;    // pe 字数（16N）
    wire [3:0]  dt_max   = (at_hd >> 4) - 4'd1;              // 每头 v/pe tile 数-1

    // ---- BRAM 地址（发射侧组合；q/k 在头内 tile 0/1、2/3，v 在 4..7） ----
    wire [8:0] qkv_addr_q = (at_h*8 + {3'b0, at_d[5:4]})       * atN + at_n;
    wire [8:0] qkv_addr_k = (at_h*8 + 7'd2 + {3'b0, at_d[5:4]}) * atN + at_m;
    wire [8:0] qkv_addr_v = (at_h*8 + 7'd4 + {3'b0, at_d[5:4]}) * atN + at_m;
    wire [7:0] pe_raddr   = (at_h*4 + {2'b0, at_d[5:4]}) * atN + at_n;
    wire [9:0] mat_raddr  = (at_h*atN + at_n)*atN + at_m;  // a_ram(RQ)/at_ram(NORM写/PV读) 共用
    // 写使能（相位分离，无冲突）
    wire       qkv_we = (state == AT_LD_CAP) && mem_ack_m && (ld_i <  ld_qn_r);   // P7 R5：_r 装载值
    wire       pe_we  = (state == AT_LD_CAP) && mem_ack_m && (ld_i >= ld_qn_r);
    wire [8:0] qkv_addr_a = qkv_we ? ld_i[8:0] : qkv_addr_q;
    wire [8:0] qkv_addr_b = (state == AT_PV) ? qkv_addr_v : qkv_addr_k;
    // QK 消费侧写 a_ram（d1 对齐）
    wire               a_we    = (d1_state == AT_QK) && (d1_d == at_kd - 1);
    wire [9:0]         a_waddr = (d1_h*atN + d1_n)*atN + d1_m;
    // 消费侧乘积（RAM 输出寄存器组合乘，lane 由 d1_d 选择）
    wire signed [31:0] qk_prod = $signed(qkv_q_a[d1_d[3:0]*16 +: 16]) *
                                 $signed(qkv_q_b[d1_d[3:0]*16 +: 16]);
    wire signed [33:0] pv_prod = $signed({17'b0, at_q}) *
                                 $signed(qkv_q_b[d1_d[3:0]*16 +: 16]);
    wire signed [47:0] a_wdata = at_acc + qk_prod;
    // ---- 四个 RAM：各自单 always，读同步（READ_FIRST） ----
    always @(posedge clk) begin
        if (qkv_we) qkv_ram[ld_i[8:0]] <= mem_rdata;
        qkv_q_a <= qkv_ram[qkv_addr_a];
        qkv_q_b <= qkv_ram[qkv_addr_b];
    end
    always @(posedge clk) begin
        if (pe_we) pe_ram[ld_i - ld_qn_r] <= mem_rdata;
        pe_q <= pe_ram[pe_raddr];
    end
    always @(posedge clk) begin
        if (a_we) a_ram[a_waddr] <= a_wdata;
        a_q <= a_ram[mat_raddr];
    end
    always @(posedge clk) begin
        if (state == AT_NORM) at_ram[mat_raddr] <= nm_prod[33:16];
        at_q <= at_ram[mat_raddr];
    end

    // 80bit RHU（multQK/multPV/multPE 路径）
    function signed [79:0] rhu80;
        input signed [79:0] a;
        input [5:0] sh;
        begin
            if (sh == 0) rhu80 = a;
            else         rhu80 = (a + (80'sd1 <<< (sh - 1))) >>> sh;
        end
    endfunction
    // exp LUT（Q8.8 ≤0 → Q0.16）：clip[-16384,0] → +16384 min 16383 → idx/frac
    function [15:0] exp_lut;
        input signed [47:0] d;
        reg signed [47:0] c;
        reg [14:0] off;
        reg signed [23:0] prod;   // 127×dy(≤25786)≈2^21.7，16bit 上下文会截断
        begin
            c = (d < -48'sd16384) ? -48'sd16384 : d;
            off = c[14:0] + 15'd16384;   // c∈[-16384,0] → off∈[0,16384]（15bit 回绕即加）
            if (off > 15'd16383) off = 15'd16383;
            prod = off[6:0] * exp_dy[off[13:7]];
            exp_lut = exp_y[off[13:7]] + (prod >>> 7);
        end
    endfunction
    // peadd 饱和（int8 点 → ±127，与 C clip_q(val,8) 对齐；原 ±32767 系根因 #3：实况单元素
    // val=-138 时 C 钳 -127 / RTL 直通 -138，经 proj 扩散。仅 rail 外值受影响，合成向量不触发）
    function signed [15:0] sat_peadd;
        input signed [79:0] v;
        begin
            if (v > 80'sd127)       sat_peadd = 16'sd127;
            else if (v < -80'sd127) sat_peadd = -16'sd127;
            else                    sat_peadd = v[15:0];
        end
    endfunction
    // 除法器组合级（restoring 1bit/拍）
    wire [21:0] rem_sh  = {rem[20:0], dvd[32]};
    wire [22:0] rem_sub = {1'b0, rem_sh} - {3'b0, sume};
    wire        dv_take = ~rem_sub[22];
    // AT_RQ 消费：Aq = rhu80(a_q×multQK, shQK)（a_q 为 a_ram 同步读输出，80bit 上下文防截断）
    wire signed [79:0] a_ext   = a_q;
    wire signed [79:0] mqk_ext = {48'b0, attn_rom[3]};
    wire signed [79:0] aq_v    = rhu80(a_ext * mqk_ext, attn_rom[4][5:0]);
    wire signed [47:0] aq_v48  = aq_v[47:0];   // 有符号视图（row_max 比较必须用 signed）
    // AT_EXP（aq_row 为 FF 数组，发射侧直读）
    wire [15:0] exp_v = exp_lut(aq_row[at_m] - row_max);
    // AT_NORM：(e×inv)>>16
    wire [47:0] nm_prod = e_row[at_m] * at_inv[31:0];
    // AT_PV 消费末拍：peadd = sat(rhu80(pv×multPV,shPV) + rhu80(pe×multPE,shPE))
    // §18.1：表达式拆两段——本拍只出两乘积（d2 寄存），rhu80+加和移到 d3 拍
    wire signed [79:0] pv_ext = at_acc + pv_prod;
    wire signed [79:0] mpv_ext = {48'b0, attn_rom[5]};
    wire signed [79:0] mpe_ext = {48'b0, attn_rom[7]};
    wire signed [15:0] pe_lane = pe_q[d1_d[3:0]*16 +: 16];
    wire signed [79:0] pe_ext  = pe_lane;
    wire signed [79:0] peadd_p_pv = pv_ext * mpv_ext;   // d2 拍寄存（断点一）
    wire signed [79:0] peadd_p_pe = pe_ext * mpe_ext;

    // ---------------- ADD 逐通道组合计算 ----------------
    function signed [63:0] rhu64;
        input signed [63:0] a;
        input [5:0] sh;
        begin
            if (sh == 0) rhu64 = a;
            else         rhu64 = (a + (64'sd1 <<< (sh - 1))) >>> sh;
        end
    endfunction
    integer li;
    reg signed [15:0] la, lb;
    reg signed [63:0] s64;
    reg [255:0] add_word;
    always @(*) begin
        for (li = 0; li < 16; li = li + 1) begin
            la = word_a[li*16 +: 16];
            lb = word_b[li*16 +: 16];        // P7 定点打拍：A_CAP_B 寄存，切断 axim→DSP 跨模块组合
            s64 = rhu64(la * $signed(cfg_multA), cfg_shA) +
                  rhu64(lb * $signed(cfg_multB), cfg_shB);
            if (cfg_bits16) begin
                if (s64 > 32767)       add_word[li*16 +: 16] = 16'sd32767;
                else if (s64 < -32767) add_word[li*16 +: 16] = -16'sd32767;
                else                   add_word[li*16 +: 16] = s64[15:0];
            end else begin
                if (s64 > 127)         add_word[li*16 +: 16] = 16'sd127;
                else if (s64 < -127)   add_word[li*16 +: 16] = -16'sd127;
                else                   add_word[li*16 +: 16] = s64[15:0];
            end
        end
    end

    // POOL 扫描范围（oy/ox 存 fy+2/fx+2，fy/fx ∈ [-2, H+1]）
    wire scan_in = (oy >= 2) && (oy < cfg_H + 2) && (ox >= 2) && (ox < cfg_W + 2);
    wire wr_in_range = (wr_y < cfg_H) && (wr_x < cfg_W);

    // ---------------- 主 FSM ----------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= E_IDLE; done <= 0; err <= 0;
            mq_req <= 0; mq_we <= 0; mq_addr <= 0; mq_wdata <= 0;
            ot <= 0; it <= 0; tile <= 0; oy <= 0; ox <= 0; cnt <= 0;
            tap <= 0; fc <= 0; rq_odx <= 0; rq_active <= 0; sub <= 0;
            mac_valid <= 0; mac_act <= 0; mac_first <= 0; mac_wsel <= 0;
            mac_group <= 0; og <= 0; rg <= 0; mg <= 0; bcnt <= 0; mq_blen <= 0;
            wb_n <= 0; wb_i <= 0;
            kx_burst <= 0;
            fifo_rptr <= 0;                       // P9-A4
            rq_valid <= 0; rq_first <= 0; rq_last <= 0; rq_g <= 0; rq_ch <= 0;
            out_word <= 0; word_a <= 0; word_b <= 0;
            pool_valid_in <= 0; pool_in <= 0; wr_y <= 0; wr_x <= 0; p_wrote <= 0;
            at_h <= 0; at_n <= 0; at_m <= 0; at_d <= 0; at_acc <= 0;
            ld_i <= 0; ph <= 0; pdt <= 0; pn <= 0;
            row_max <= 0; sume <= 0; dvd <= 0; quo <= 0; rem <= 0; at_inv <= 0;
            d1_state <= 0; d1_h <= 0; d1_n <= 0; d1_m <= 0; d1_d <= 0;
            d2_pv_wr <= 0; d2_d <= 0; d2_p_pv <= 0; d2_p_pe <= 0;
            d3_pv_wr <= 0; d3_d <= 0; d3_peadd_sum <= 0;
            cyc_mac <= 0; cyc_tot <= 0;
            ld_qn_r <= 0; ld_pn_r <= 0; pdt_base <= 0; ph_base <= 0;
            cit_taps_r <= 0; wjob_r <= 0;
            ad_tile_base <= 0; ad_row_base <= 0; u_tile_base <= 0; u_row_base <= 0;
            p_base <= 0; p_tile_ib <= 0; p_tile_ob <= 0;
        end else begin
            mac_valid <= 0;
            rq_valid  <= 0;
            mq_req   <= 0;
            mq_we    <= 0;
            mq_blen  <= 0;            // 单拍脉冲（同 mem_req）：非 LDW 事务恒单字
            pf_kick  <= 0;
            pf_kill  <= 0;
            pool_valid_in <= 0;

            // ---- busy-cycle 统计（start 清零，E_IDLE 外累计） ----
            if (state != E_IDLE) cyc_tot <= cyc_tot + 32'd1;
            if (mac_valid)       cyc_mac <= cyc_mac + 32'd1;
            if (state == E_IDLE) fifo_rptr <= 2'd0;      // P9-A4：job 间读指归零（与生产者写指同相）

            if (rq_active && rq_out_valid) begin
                out_word[rq_odx*16 +: 16] <= rq_out_data;
                rq_odx <= rq_odx + 1;
            end
            // POOL 写位置跟踪：pool_valid_in 高时锁存扫描坐标（输出 = oy-4, ox-4）
            if (pool_valid_in) begin
                wr_y <= oy - 4;
                wr_x <= ox - 4;
            end

            // ============ ATTN BRAM 消费侧（d1 对齐，先于 case，冲突时 case 优先） ============
            d1_state <= state; d1_h <= at_h; d1_n <= at_n; d1_m <= at_m; d1_d <= at_d;
            // QK 消费：累加 qk_prod；末拍写 a_ram（a_we/a_wdata）并清零累加器
            if (d1_state == AT_QK) begin
                if (d1_d == at_kd - 1) at_acc <= 0;
                else                   at_acc <= at_acc + qk_prod;
            end
            // RQ 消费：aq_row 落位 + 行 max（signed 比较）
            if (d1_state == AT_RQ) begin
                aq_row[d1_m] <= aq_v48;
                if (d1_m == 0) row_max <= aq_v48;
                else if (aq_v48 > row_max) row_max <= aq_v48;
`ifdef ATT_DBG
                $display("AQ %0d %0d %0d %0d", d1_h, d1_n, d1_m, aq_v[31:0]);
`endif
            end
            // PV 消费：累加 pv_prod；行末拍捕获两乘积（d2 拍，断点一；§18.1 二级管线）
            d2_pv_wr <= 0;
            if (d1_state == AT_PV) begin
                if (d1_m == atN - 1) begin
                    d2_p_pv  <= peadd_p_pv;
                    d2_p_pe  <= peadd_p_pe;
                    d2_d     <= d1_d;
                    d2_pv_wr <= 1;
                    at_acc <= 0;
`ifdef ATT_DBG
                    $display("PVL %0d %0d %0d %0d", d1_h, d1_n, d1_d, pv_ext);
`endif
                end else at_acc <= at_acc + pv_prod;
            end
            // d3 拍：rhu80 桶移 + 加和（断点二；数据语义逐位不变，仅晚两拍）
            d3_pv_wr     <= d2_pv_wr;
            d3_d         <= d2_d;
            d3_peadd_sum <= rhu80(d2_p_pv, attn_rom[6][5:0]) + rhu80(d2_p_pe, attn_rom[8][5:0]);
            // d3 次拍：同一 peadd_sum 值饱和 + lane 落位
            if (d3_pv_wr) out_word[d3_d[3:0]*16 +: 16] <= sat_peadd(d3_peadd_sum);

            case (state)
            E_IDLE: begin
                done <= 0; err <= 0;
                if (start) begin
                    ot <= 0; it <= 0; tile <= 0; oy <= 0; ox <= 0;
                    cnt <= 0; tap <= 0; sub <= 0;
                    og <= 0; rg <= 0; mg <= 0; bcnt <= 0;
                    wb_n <= 0;                       // P8-A3：帧起始攒字计数归零（保险）
                    fcnt <= 0; wcnt <= 0; rmw_i <= 0;
                    mac_half <= 0; wr_half <= 0;               // 杠杆 G：首段串行填半区 0
                    ld_i <= 0; ph <= 0; pdt <= 0; pn <= 0;
                    at_h <= 0; at_n <= 0; at_m <= 0; at_d <= 0; at_acc <= 0;
                    cyc_mac <= 0; cyc_tot <= 0;
                    // P7 R5：job 稳定量装载（cfg/attn_rom start 时已就绪）；
                    // ld_qn/ld_pn 原组合含两级乘法（attn_rom→…→mux 即 R4 worst 路径）
                    ld_qn_r <= (at_heads * at_hd >> 3) * atN;
                    ld_pn_r <= (at_heads * at_hd >> 4) * atN;
                    pdt_base <= 0; ph_base <= 0;
                    cit_taps_r <= cfg_cit * taps;          // P7 R6 装载（消两级乘法串）
                    wjob_r <= cfg_cit * taps * 8;
                    ad_tile_base <= 0; ad_row_base <= 0;
                    u_tile_base <= 0; u_row_base <= 0;
                    p_base <= 32'd0 - {cfg_W, 1'b0};   // (0-2)*cfg_W 补数（P7 R9 修复：原误减两次 2W=-4W，POOL 读/写地址全偏 -2W）
                    p_tile_ib <= 0; p_tile_ob <= 0;
                    case (cfg_mode)
                    M_CONV: state <= CW_LDW_REQ;
                    M_ADD:  state <= A_REQ_A;
                    M_UPS:  state <= U_RD_REQ;
                    M_POOL: state <= P_RD_REQ;
                    M_ATTN: state <= AT_LD_REQ;
                    default: begin err <= 1; state <= E_DONE; end
                    endcase
                end
            end
            E_DONE: begin
                done  <= 1;
                state <= E_IDLE;
            end
            // ==================================================== CONV
            CW_LDW_REQ: begin
                mq_req  <= 1;
                mq_blen <= (WGROUP > 1) ? {1'b0, blen} - 8'd1 : 8'd0;   // OT4 burst（P8-A2：≤63）；WGROUP=1 恒单字
                lblen    <= blen;
                mq_addr <= ldw_addr;
                bcnt     <= 0;
                state    <= CW_LDW_CAP;
            end
            CW_LDW_CAP: begin
                if (mem_ack_m) begin
                    wfill[cnt[2:0]*256 +: 256] <= mem_rdata;   // 拼字；第 8 字由 wbuf_we 整字写 RAM
`ifdef OT4_DBG
                    if (cnt < 20 || cnt > wjob - 4) $display("LDW og=%0d cnt=%0d bcnt=%0d lblen=%0d waddr=%0d rdata=%x", og, cnt, bcnt, lblen, wbuf_waddr, mem_rdata[31:0]);
`endif
                    if (cnt == wjob_r - 1) begin               // 本 ot tile 权重读完（P7 R6：wjob_r 装载值）
                        cnt <= 0; it <= 0; tap <= 0;
                        if (og == n_active - 1) begin          // 整组读完 → CT（1b-2：先填行缓冲）
                            og    <= 0;
                            fcnt  <= 0;
                            wcnt  <= 0;
                            pf_kill <= 1'b1;                   // 杠杆 G：ot 组边界杀残存预取（在飞 ack 丢弃；其半区将被串行重填）
                            state <= rowbuf_mode ? CL_FILL_REQ : CT_REQ;
                        end else begin                         // 组内下一 ot
                            og    <= og + 1;
                            state <= CW_LDW_REQ;
                        end
                    end else begin
                        cnt <= cnt + 1;
                        if (WGROUP > 1 && bcnt != lblen - 1) begin
                            bcnt <= bcnt + 1;                  // burst 内续等下一 ack
                        end else begin
                            bcnt  <= 0;                        // burst 完（或 WGROUP=1 单字）→ 下一事务
                            state <= CW_LDW_REQ;
                        end
                    end
                end
            end
            CT_REQ: begin
                if (kx_burst_ok) begin
                    // Phase 1b-1：kx=0..2 三字 1 次 burst（地址连续），收齐后进 CT_FEED 喂 mac
                    mq_req  <= 1;
                    mq_blen <= 8'd2;
                    mq_addr <= act_addr;
                    bcnt     <= 0;
                    kx_burst <= 1;
                    state    <= CT_BST_CAP;
                end else begin
                    kx_burst <= 0;           // 非 burst tap（ky 越界/尾列回退/k=1）：清标志防残留误入 CT_FEED
                    if (in_bounds) begin
                        mq_req  <= 1;
                        mq_addr <= act_addr;
                    end
                    state <= CT_CAP;
                end
            end
            CT_BST_CAP: begin                // 3 字 ack 依序落 act3[0..2]（ky 越界行不会进这里）
                if (mem_ack_m) begin
                    act3[bcnt[1:0]] <= mem_rdata;
                    if (bcnt == 5'd2) begin
                        bcnt  <= 0;
                        state <= CT_FEED;
                    end else begin
                        bcnt <= bcnt + 5'd1;
                    end
                end
            end
            CT_FEED: begin                   // burst/行缓冲模式 tap 首拍：镜像 CT_CAP 的 WGROUP>1 锁存
                if (rowbuf_mode) begin
                    // 1b-2：lbuf 同步读（1 拍生效，与 act3 寄存器读时序等价）；越界喂零
                    mac_act   <= in_bounds ? lbuf[(mac_half ? 10'd288 : 10'd0) + {1'b0, laddr}] : 256'd0;   // 杠杆 G：读 mac_half 半区
                    mac_first <= (tap == 0);            // it 维累加已移 acc_ram，first 恒在 tap0
                end else begin
                    mac_act   <= act3[kx];
                    mac_first <= (tap == 0) && ((it == 0) || (it == cfg_split));
                end
                mg        <= 0;
                state     <= CT_MAC4;
            end
            CT_CAP: begin
                if (!in_bounds || mem_ack_m) begin
                    if (WGROUP > 1) begin
                        // OT4：锁存激活字/首段标记，转 CT_MAC4 组内连发 WGROUP 拍
                        mac_act   <= in_bounds ? mem_rdata : 256'd0;
                        mac_first <= (tap == 0) && ((it == 0) || (it == cfg_split));
                        mg        <= 0;
                        state     <= CT_MAC4;
                    end else begin
                        mac_valid <= 1;
                        mac_first <= (tap == 0) && ((it == 0) || (it == cfg_split));
                        mac_wsel  <= it * taps + tap;
                        mac_act   <= in_bounds ? mem_rdata : 256'd0;
                        if (tap == taps - 1) begin
                            tap <= 0;
                            if (ng2 && it == cfg_split - 1) begin
                                state <= C_ACCSAVE;
                            end else if (it == cfg_cit - 1) begin
                                state <= C_ACCWAIT;
                            end else begin
                                it    <= it + 1;
                                state <= CT_REQ;
                            end
                        end else begin
                            tap   <= tap + 1;
                            state <= CT_REQ;
                        end
                    end
                end
            end
            CT_MAC4: begin                       // OT4：组内 ot 交错连发（wsel=组基址+it*taps+tap）
                mac_valid <= 1;
                mac_group <= mg[1:0];
                mac_wsel  <= mg * (cfg_cit * taps) + it * taps + tap;
`ifdef OT4_DBG
                if (oy == 0 && ox == 0 && it < 2) $display("MAC oy=0 ox=0 it=%0d tap=%0d mg=%0d wsel=%0d act=%x first=%b", it, tap, mg, mg * (cfg_cit * taps) + it * taps + tap, mac_act[31:0], mac_first);
`endif
                if (mg == WGROUP - 1) begin
                    if (tap == taps - 1) begin
                        tap      <= 0;
                        kx_burst <= 0;           // burst 组喂完，回逐字判定
                        if (rowbuf_mode) begin
                            rmw_i <= 0;          // 1b-2：(ox,it) 末 → acc 读改写
                            state <= C_ACC_RMW;
                        end else if (ng2 && it == cfg_split - 1) begin
                            state <= C_ACCSAVE;
                        end else if (it == cfg_cit - 1) begin
                            state <= C_ACCWAIT;
                        end else begin
                            it    <= it + 1;
                            state <= CT_REQ;
                        end
                    end else begin
                        tap   <= tap + 1;
                        // burst 仅覆盖当前 ky 行 kx=0..2；kx=2 后跨行必须回 CT_REQ 重发 burst
                        // 1b-2 行缓冲全命中，tap 推进恒 CT_FEED
                        state <= rowbuf_mode ? CT_FEED : ((kx_burst && (kx != 2'd2)) ? CT_FEED : CT_REQ);
                    end
                end else begin
                    mg <= mg + 1;
                end
            end
            // ==================== Phase 1b-2：行填充 / acc RMW / RQ 预载 ====================
            CL_FILL_REQ: begin               // 填行 ky=fcnt：pad 行跳过；否则 burst W 字（拆 ≤16 对齐段）
                if (fcnt >= ((cfg_k == 1) ? 3'd1 : 3'd3)) begin
                    fcnt     <= 0;
                    mac_half <= wr_half;     // 杠杆 G：串行填完交割半区，kick 后继段预取
                    wr_half  <= ~wr_half;
                    pf_kick  <= has_next;
                    pf_noy   <= next_oy;
                    pf_nit   <= next_it;
                    state    <= CT_FEED;     // 填完进 tap 流（tap=0 由上游保证）
                end else if (!fiy_in) begin
                    fcnt  <= fcnt + 1;       // pad 行不填（CT_FEED 按 in_bounds 喂零）
                end else begin
                    mq_req  <= 1;
                    mq_blen <= {1'b0, fill_blen} - 8'd1;   // P9-A3：7bit 化（≤64-1）
                    lblen    <= fill_blen;
                    mq_addr <= fill_addr;
                    bcnt     <= 0;
                    state    <= CL_FILL_CAP;
                end
            end
            CL_FILL_CAP: begin
                if (mem_ack_m) begin           // lbuf_we 同拍写 lbuf[fill_slot+wcnt]
                    wcnt <= wcnt + 1;
                    if (bcnt == lblen - 1) begin       // 本对齐段完
                        bcnt <= 0;
                        if (wcnt == cfg_W - 1) begin   // 本行完 → 下一 ky
                            wcnt  <= 0;
                            fcnt  <= fcnt + 1;
                            state <= CL_FILL_REQ;
                        end else begin                 // 行内续段
                            state <= CL_FILL_REQ;
                        end
                    end else begin
                        bcnt <= bcnt + 1;
                    end
                end
            end
            C_ACC_RMW: begin                 // P9-A5：0 等 mac S3；1..4 写 g0..g3（组 i 末样本沉降=beat i+1，iverilog 实测）；5 推进
                rmw_i <= rmw_i + 1;
                if (rmw_i == 5) begin        // 写 g3 次拍推进
                    if (ox == cfg_Wo - 1) begin
                        ox <= 0;
                        if (it == cfg_cit - 1) begin   // 行完 → P9-A4：起生产者，主 FSM 转消费者弹字
                            it    <= 0;
                            rg    <= 0;
                            rmw_i <= 0;
                            state <= C_WR_POP;
                        end else begin                 // 下一 it：预取在飞/已完 → CL_FILL_WAIT 交割
                            it    <= it + 1;
                            fcnt  <= 0;
                            wcnt  <= 0;
                            state <= CL_FILL_WAIT;
                        end
                    end else begin
                        ox    <= ox + 1;
                        state <= CT_FEED;              // tap=0（回卷已清）
                    end
                end
            end
            C_RQ_LD: begin                   // 行批量 RQ 前锁存 (rg,ox) 的 acc 字（ng2 双区 2 拍）
                // P9-A4：acc_w0/w1 锁存移交生产者 always（单写者）；行缓冲路径本态已不可达，保留供遗产流
                rmw_i <= rmw_i + 1;
                if ((!ng2 && rmw_i == 1) || (ng2 && rmw_i == 2)) begin
                    rmw_i     <= 0;
                    fc        <= 0;
                    rq_odx    <= 0;
                    rq_active <= 1;
                    state     <= C_RQ_WAIT;
                end
            end
            C_ACCSAVE: begin        // v5 mac 3 级流水：采样后 out_acc 第 3 拍才有效，四段等待
                state <= C_ACCSAVE2;
            end
            C_ACCSAVE2: begin
                state <= C_ACCSAVE3;
            end
            C_ACCSAVE3: begin
                state <= C_ACCSAVE4;
            end
            C_ACCSAVE4: begin
                state <= C_ACCSAVE5;
            end
            C_ACCSAVE5: begin       // 本拍 mac_acc 已反映最后一拍采样（S3 完成）
                for (gi = 0; gi < WGROUP; gi = gi + 1)           // OT4：组 1 部分和各组独立保存
                    acc_g0[gi] <= mac_acc_flat[gi*768 +: 768];
                it     <= it + 1;
                state  <= CT_REQ;
            end
            C_ACCWAIT: begin        // mac 末拍已发出；v5 流水后 out_acc 再等 2 拍才有效
                fc        <= 0;
                rg        <= 0;     // OT4：RQ/WR 组内 ot 从 0 起
                rq_odx    <= 0;
                rq_active <= 1;
                state     <= C_RQ_WAIT;
            end
            C_RQ_WAIT: begin        // 等 mac S2
                state <= C_RQ_WAIT2;
            end
            C_RQ_WAIT2: begin       // 等 mac S3；次拍 RQ 首拍采样窗口与 mac_acc 同拍对齐
                state <= C_RQ;
            end
            C_RQ: begin
                rq_valid <= 1;
                rq_g     <= ng2 ? fc[0] : 1'b0;
                rq_ch    <= ng2 ? fc[4:1] : fc[3:0];
                rq_first <= ng2 ? ~fc[0] : 1'b1;
                rq_last  <= ng2 ?  fc[0] : 1'b1;
                if (fc == (ng2 ? 6'd31 : 6'd15)) state <= C_RQ_DRAIN;
                fc <= fc + 1;
            end
            C_RQ_DRAIN: begin
                if (rq_odx == 16) begin
                    rq_active <= 0;
                    state     <= C_WR_REQ;
                end
            end
            // P9-A4：消费者弹字——FIFO 有字则弹入 out_word 转 P8 burst 写回；空则停等（生产者跨像素连喂，停等极短）
            C_WR_POP: begin
                if (fifo_cnt != 3'd0) begin
                    out_word  <= rq_fifo[fifo_rptr];
                    fifo_rptr <= fifo_rptr + 2'd1;
                    state     <= C_WR_REQ;
                end
            end
            // P8-A3：同行写回按 16 字对齐段攒 burst（mem_blen=字数-1 ≤15）；
            //   发送点 = 段满（wr_segf_w）或行尾（wr_eol_w）；burst 恒在 16 字段内 → 不跨 4KB。
            //   ack 总数 = wb_n+1（W beat 0..wb_n-1 换字 ack + 末 beat/B 终 ack），与 master/mem_model 对齐。
            C_WR_REQ: begin
                out_buf[wb_n] <= out_word;
                if (!wr_lane_ok || wr_segf_w || wr_eol_w) begin
                    mq_req   <= 1;
                    mq_we    <= 1;
                    mq_addr  <= wr_addr_w - {28'd0, wb_n};   // 本包首字地址（攒字自段首/行首起，低位无下溢）
                    mq_blen  <= {4'b0, wb_n};
                    mq_wdata <= (wb_n == 4'd0) ? out_word : out_buf[0];   // 单字包：out_buf[0] 本拍才锁存，直取 out_word
                    wb_i      <= 4'd0;
                    state     <= C_WR_WAIT;
                end else begin
                    wb_n  <= wb_n + 4'd1;
                    state <= C_WR_NEXT;
                end
            end
            C_WR_WAIT: begin
                if (mem_ack_m) begin
                    if (wb_i == wb_n) begin
                        wb_n  <= 4'd0;            // 本 burst 末 ack → 攒字计数归零，推进像素
                        state <= C_WR_NEXT;
                    end else begin
                        wb_i      <= wb_i + 4'd1; // W beat ack → 换下一字
                        mq_wdata <= out_buf[wb_i + 4'd1];
                    end
                end
            end
            // P8-A3：写回推进（原 C_WR_WAIT 内 if(mem_ack_m) 的推进 case 原样搬入；无条件 1 拍）
            C_WR_NEXT: begin
                it <= 0;                       // 像素/输出 tile 切换：输入 tile 归零
                if (rowbuf_mode) begin
                    // 1b-2 行批量：P8-A3 重排为 ox 内层/rg 外层——同 (rg,oy) 行内写地址连续（+1），
                    // burst 攒字成立；acc_ram 整行驻留（rg*96+ox 索引），RQ 逐点消费顺序与数值无关，
                    // 各 (rq_ot,oy,ox) 写回值与地址集合不变 → 末态内存与原 rg 内层序逐位等价。
                    // P9-A4：rg/ox 退化为消费者影子计数（逐弹出字推进，与生产者同序对齐）；
                    //        rq_active 保持 0（旧装配行自然失效），每字直转 C_WR_POP。
                    if (ox != cfg_Wo - 1) begin
                        ox    <= ox + 1;
                        state <= C_WR_POP;
                    end else begin
                        ox <= 0;
                        if (rg != n_active - 1) begin
                            rg    <= rg + 1;
                            state <= C_WR_POP;
                        end else begin
                            rg <= 0;
                            if (oy == cfg_Ho - 1) begin
                                oy <= 0;
                                if (ot + WGROUP >= cfg_cot) begin
                                    state <= E_DONE;
                                end else begin
                                    ot    <= ot + WGROUP;
                                    cnt   <= 0;
                                    state <= CW_LDW_REQ;
                                end
                            end else begin
                                oy    <= oy + 1;
                                fcnt  <= 0;
                                wcnt  <= 0;
                                state <= CL_FILL_WAIT;   // 杠杆 G：下一 oy 段等预取交割
                            end
                        end
                    end
                end else if (WGROUP > 1 && rg != n_active - 1) begin
                    // OT4：组内下一 ot 的 RQ/DRAIN/WR（mac_acc_flat/acc_g0 驻留，直接可拍）
                    rg        <= rg + 1;
                    fc        <= 0;
                    rq_odx    <= 0;
                    rq_active <= 1;
                    state     <= C_RQ;
                end else begin
                    rg <= 0;
                    if (ox == cfg_Wo - 1) begin
                        ox <= 0;
                        if (oy == cfg_Ho - 1) begin
                            oy <= 0;
                            if (ot + WGROUP >= cfg_cot) begin
                                state <= E_DONE;
                            end else begin
                                ot    <= ot + WGROUP;      // OT4：ot 组步进
                                cnt   <= 0;
                                state <= CW_LDW_REQ;
                            end
                        end else begin
                            oy    <= oy + 1;
                            state <= CT_REQ;
                        end
                    end else begin
                        ox    <= ox + 1;
                        state <= CT_REQ;
                    end
                end
            end
            // ==================================================== ADD
            A_REQ_A: begin
                mq_req  <= 1;
                mq_addr <= cfg_in0 + ad_tile_base + ad_row_base + ox;   // P7 R5 累加器（逐位等价）
                state    <= A_CAP_A;
            end
            A_CAP_A: if (mem_ack_m) begin word_a <= mem_rdata; state <= A_REQ_B; end
            A_REQ_B: begin
                mq_req  <= 1;
                mq_addr <= cfg_in1 + ad_tile_base + ad_row_base + ox;
                state    <= A_CAP_B;
            end
            A_CAP_B: if (mem_ack_m) begin word_b <= mem_rdata; state <= A_WR_REQ; end   // P7 打拍：B 字寄存本地化
            A_WR_REQ: begin
                mq_req   <= 1;
                mq_we    <= 1;
                mq_addr  <= cfg_out + ad_tile_base + ad_row_base + ox;
                mq_wdata <= add_word;
                state     <= A_WR_WAIT;
            end
            A_WR_WAIT: begin
                if (mem_ack_m) begin
                    if (ox == cfg_W - 1) begin
                        ox <= 0;
                        if (oy == cfg_H - 1) begin
                            oy <= 0; ad_row_base <= 0;
                            if (tile == cfg_tiles - 1) state <= E_DONE;
                            else begin tile <= tile + 1; ad_tile_base <= ad_tile_base + plane_out; state <= A_REQ_A; end
                        end else begin oy <= oy + 1; ad_row_base <= ad_row_base + cfg_W; state <= A_REQ_A; end
                    end else begin ox <= ox + 1; state <= A_REQ_A; end
                end
            end
            // ==================================================== UPSAMPLE
            U_RD_REQ: begin
                mq_req  <= 1;
                mq_addr <= cfg_in0 + u_tile_base + u_row_base + ox;   // P7 R5 累加器
                state    <= U_RD_CAP;
            end
            U_RD_CAP: if (mem_ack_m) begin word_a <= mem_rdata; sub <= 0; state <= U_WR_REQ; end
            U_WR_REQ: begin
                mq_req  <= 1;
                mq_we   <= 1;
                // P7 R5：tile*(plane_in*4)+(oy*2+sub1)*(cfg_W*2)+ox*2+sub0
                //       = (u_tile_base+u_row_base)<<2 + (sub1?cfg_W*2:0) + (ox<<1) + sub0（逐位等价）
                mq_addr <= cfg_out + ((u_tile_base + u_row_base) << 2)
                            + (sub[1] ? {cfg_W, 1'b0} : 32'd0) + {ox, 1'b0} + sub[0];
                mq_wdata <= word_a;
                state    <= U_WR_WAIT;
            end
            U_WR_WAIT: begin
                if (mem_ack_m) begin
                    if (sub == 3) begin
                        if (ox == cfg_W - 1) begin
                            ox <= 0;
                            if (oy == cfg_H - 1) begin
                                oy <= 0; u_row_base <= 0;
                                if (tile == cfg_tiles - 1) state <= E_DONE;
                                else begin tile <= tile + 1; u_tile_base <= u_tile_base + plane_in; state <= U_RD_REQ; end
                            end else begin oy <= oy + 1; u_row_base <= u_row_base + cfg_W; state <= U_RD_REQ; end
                        end else begin ox <= ox + 1; state <= U_RD_REQ; end
                    end else begin
                        sub   <= sub + 1;
                        state <= U_WR_REQ;
                    end
                end
            end
            // ==================================================== POOL
            P_RD_REQ: begin
                if (scan_in) begin
                    mq_req  <= 1;
                    // P7 R5：tile*plane_in→p_tile_ib、(oy-2)*cfg_W→p_base（初值-2cfg_W，逐位等价）
                    mq_addr <= cfg_in0 + p_tile_ib + p_base + (ox - 10'd2);
                end
                state <= P_RD_CAP;
            end
            P_RD_CAP: begin
                if (!scan_in || mem_ack_m) begin
                    pool_valid_in <= 1;
                    pool_in <= scan_in ? mem_rdata : {16{16'h8000}};
                    state <= P_HOLD;
                end
            end
            P_HOLD: begin
                // 本拍 pool_valid_in=1，pool 在本拍末采样；
                // v6：max 树流水 3 拍（tA_r/out_pix/out_valid），第三拍 out_valid 有效
                state <= P_HOLD2;
            end
            P_HOLD2: state <= P_HOLD3;
            P_HOLD3: state <= P_WR_REQ;
            P_WR_REQ: begin
                if (pool_valid_out && wr_in_range) begin
                    mq_req   <= 1;
                    mq_we    <= 1;
                    // P7 R5：wr_y*cfg_W=(oy-4)*cfg_W=p_base-2*cfg_W（锁存拍与当前拍 oy 同值）
                    mq_addr  <= cfg_out + p_tile_ob + (p_base - {cfg_W, 1'b0}) + wr_x;
                    mq_wdata <= pool_out;
                    p_wrote   <= 1;
                end else begin
                    p_wrote   <= 0;
                end
                state <= P_WR_WAIT;
            end
            P_WR_WAIT: begin
                // 等本次写真正落 DDR（AXI 单 outstanding，忙时 req 会被丢）；
                // 未发写（pad/越界位）直接推进。原判据 pool_valid_out 到本态必已落，
                // 形同 fire-and-forget——2026-07-23 硅上 SPPF 全错即此因。
                if (!p_wrote || mem_ack_m) begin
                    if (ox == cfg_W + 3) begin
                        ox <= 0;
                        if (oy == cfg_H + 3) begin
                            // P7 R5：tile+1 → 行基重载初值、tile 基累加（R9 修复初值同 start 处）
                            oy <= 0; p_base <= 32'd0 - {cfg_W, 1'b0};
                            if (tile == cfg_tiles - 1) state <= E_DONE;
                            else begin
                                tile <= tile + 1;
                                p_tile_ib <= p_tile_ib + plane_in;
                                p_tile_ob <= p_tile_ob + plane_out;
                                state <= P_RD_REQ;
                            end
                        end else begin oy <= oy + 1; p_base <= p_base + cfg_W; state <= P_RD_REQ; end
                    end else begin ox <= ox + 1; state <= P_RD_REQ; end
                end
            end
            // ==================================================== ATTN
            // ---- 加载 qkv 区（线性）+ pe 区 v 位 tiles ----
            AT_LD_REQ: begin
                mq_req <= 1;
                // P7 R5：比较用 start 装载的 _r（消 attn_rom 两级乘法组合）；
                // pe 地址=ph*8*atN+4*atN+pdt*atN+pn 分拆 ph_base+(atN<<2)+pdt_base+pn（值逐位等价）
                if (ld_i < ld_qn_r) mq_addr <= cfg_in0 + ld_i;
                else mq_addr <= cfg_in1 + ph_base + {20'b0, atN, 2'b0} + pdt_base + pn;
                state <= AT_LD_CAP;
            end
            AT_LD_CAP: begin
                if (mem_ack_m) begin
                    // qkv_ram/pe_ram 写由 qkv_we/pe_we 在各自 RAM always 块完成
                    if (ld_i >= ld_qn_r) begin
                        if (pn == atN - 1) begin
                            pn <= 0;
                            if (pdt == dt_max) begin
                                pdt <= 0; ph <= ph + 1;
                                pdt_base <= 0; ph_base <= ph_base + {atN, 3'b0};   // +=8*atN
                            end else begin
                                pdt <= pdt + 1;
                                pdt_base <= pdt_base + atN;
                            end
                        end else pn <= pn + 1;
                    end
                    if (ld_i == ld_qn_r + ld_pn_r - 1) begin
                        ld_i <= 0; ph <= 0; pdt <= 0; pn <= 0;
                        pdt_base <= 0; ph_base <= 0;
                        at_h <= 0; at_n <= 0; at_m <= 0; at_d <= 0; at_acc <= 0;
                        state <= AT_QK;
                    end else begin
                        ld_i <= ld_i + 1;
                        state <= AT_LD_REQ;
                    end
                end
            end
            // ---- QK^T：A[h,n,m] = Σ_d q·k（发射侧只发地址/走计数，消费侧累加+写 a_ram） ----
            AT_QK: begin
                if (at_d == at_kd - 1) begin
                    at_d <= 0;
                    if (at_m == atN - 1) begin
                        at_m <= 0;
                        if (at_n == atN - 1) begin
                            at_n <= 0;
                            if (at_h == at_heads - 1) begin
                                at_h <= 0; state <= AT_RQ;
                            end else at_h <= at_h + 1;
                        end else at_n <= at_n + 1;
                    end else at_m <= at_m + 1;
                end else at_d <= at_d + 1;
            end
            // ---- 行 RHU：发射侧只发 a_ram 读地址；消费侧（d1）写 aq_row/row_max ----
            AT_RQ: begin
                if (at_m == atN - 1) begin
                    at_m <= 0; sume <= 0; state <= AT_RQ_DR;
                end else at_m <= at_m + 1;
            end
            AT_RQ_DR: begin             // 等消费侧最后元素落 aq_row/row_max
                state <= AT_EXP;
            end
            // ---- exp LUT + 行和 ----
            AT_EXP: begin
                e_row[at_m] <= exp_v;
                sume <= sume + exp_v;
`ifdef ATT_DBG
                $display("EX %0d %0d %0d %0d din=%0d", at_h, at_n, at_m, exp_v,
                         aq_row[at_m] - row_max);
`endif
                if (at_m == atN - 1) begin
                    at_m <= 0; cnt <= 0;
                    dvd <= 33'h100000000; quo <= 0; rem <= 0;
                    state <= AT_INV;
                end else at_m <= at_m + 1;
            end
            // ---- inv = floor(2^32 / sume)：33 拍 restoring ----
            AT_INV: begin
                dvd <= {dvd[31:0], 1'b0};
                quo <= {quo[31:0], dv_take};
                rem <= dv_take ? rem_sub[21:0] : rem_sh;
                if (cnt == 32) begin
                    at_inv <= {quo[31:0], dv_take};
`ifdef ATT_DBG
                    $display("INV %0d %0d %0d %0d", at_h, at_n, sume, {quo[31:0], dv_take});
`endif
                    state <= AT_NORM;
                end
                cnt <= cnt + 1;
            end
            // ---- attn = (e × inv) >> 16（at_ram 写在 RAM always 块完成） ----
            AT_NORM: begin
`ifdef ATT_DBG
                $display("NRM %0d %0d %0d %0d", at_h, at_n, at_m, nm_prod[33:16]);
`endif
                if (at_m == atN - 1) begin
                    at_m <= 0;
                    if (at_n == atN - 1) begin
                        at_n <= 0;
                        if (at_h == at_heads - 1) begin
                            at_h <= 0; at_d <= 0; at_acc <= 0;
                            state <= AT_PV;
                        end else begin
                            at_h <= at_h + 1; state <= AT_RQ;
                        end
                    end else begin
                        at_n <= at_n + 1; state <= AT_RQ;
                    end
                end else at_m <= at_m + 1;
            end
            // ---- PV + peadd：发射侧只发 at_ram/qkv_B/pe_ram 地址；消费侧（d1）合成 ----
            AT_PV: begin
                if (at_m == atN - 1) begin
                    at_m <= 0;
                    if (at_d[3:0] == 15) state <= AT_PV_HOLD;  // 等消费侧 lane15 落位
                    else at_d <= at_d + 1;
                end else at_m <= at_m + 1;
            end
            AT_PV_HOLD: begin
                if (d3_pv_wr && d3_d[3:0] == 4'd15)
                    state <= AT_WR_REQ;   // d3 拍消费侧 out_word[15] 落位（§18.1 二级管线），次拍写 mem
            end
            AT_WR_REQ: begin
                mq_req   <= 1;
                mq_we    <= 1;
                mq_addr  <= cfg_out + (at_h*4 + {2'b0, at_d[5:4]})*atN + at_n;
                mq_wdata <= out_word;
                state <= AT_WR_WAIT;
            end
            AT_WR_WAIT: begin
                if (mem_ack_m) begin
                    if (at_d == at_hd - 1) begin
                        at_d <= 0;
                        if (at_n == atN - 1) begin
                            at_n <= 0;
                            if (at_h == at_heads - 1) state <= E_DONE;
                            else begin at_h <= at_h + 1; state <= AT_PV; end
                        end else begin at_n <= at_n + 1; state <= AT_PV; end
                    end else begin
                        at_d <= at_d + 1; state <= AT_PV;
                    end
                end
            end
            CL_FILL_WAIT: begin            // 杠杆 G：等本段预取收尾（mac_safe 含本态防死锁）
                if (pf_done) begin
                    mac_half <= wr_half;
                    wr_half  <= ~wr_half;
                    pf_kick  <= has_next;    // 无下段则不 kick（末段后走写回/LDW，不经本态）
                    pf_noy   <= next_oy;
                    pf_nit   <= next_it;
                    state    <= CT_FEED;
                end
            end
            default: state <= E_IDLE;
            endcase
        end
    end

    // ---------------- P9-A4：RQ 生产者（行缓冲路径；经 rq_*_f mux 与旧 C_RQ 路径互斥） ----------------
    // P_LD：锁 (p_rg,p_ox) 的 acc 字（g0 共 2 拍，ng2 加 g1 第 3 拍；fifo_cnt>=3 停等，留 1 槽给在飞装配）；
    // P_FEED：连喂 16/32 通道（公式与旧 C_RQ 逐位一致），逐 (p_rg,p_ox) 推进——ox 内层 rg 外层，同消费者写回序；
    // 装配：rq_out_valid 逐通道入 asm_word 影寄存器，asm_idx==15 同拍整字推 FIFO（避免存储器字部分选择）；
    // asm_left 精确=本行输出字数（起跑 n_active*Wo，逐字递减）→ 不多装不漏装，行末 FIFO 必空；
    // E_IDLE 双指/计数归零（主 FSM 侧已归零 fifo_rptr），防跨 job 相位漂移。
    reg [255:0] asm_word;              // P9-A4：装配影寄存器（lane15 本拍才到，与 rq_out_data 直拼整字）
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            p_state <= P_OFF; p_rg <= 0; p_ox <= 0; p_fc <= 0; p_ld_i <= 0;
            asm_left <= 0; asm_idx <= 0; asm_word <= 0;
            fifo_wptr <= 0; fifo_cnt <= 0;
            rp_valid <= 0; rp_first <= 0; rp_last <= 0; rp_g <= 0; rp_ch <= 0;
            rp_ot <= 0;
            acc_w0 <= 0; acc_w1 <= 0;
        end else begin
            rp_valid <= 0;

            // ---- 装配：pipe 出流逐通道入影寄存器；末通道同拍整字推 wptr/cnt+1 ----
            if (asm_fire) asm_word[asm_idx*16 +: 16] <= rq_out_data;
            if (asm_push) begin
                rq_fifo[fifo_wptr] <= {rq_out_data, asm_word[239:0]};   // lane15 本拍才到，直拼
                fifo_wptr          <= fifo_wptr + 2'd1;
                asm_left           <= asm_left - 10'd1;
            end
            if (asm_fire) asm_idx <= asm_push ? 4'd0 : asm_idx + 4'd1;
            case ({asm_push, pop_fire})                                  // 同拍 push+pop 抵消
                2'b10:   fifo_cnt <= fifo_cnt + 3'd1;
                2'b01:   fifo_cnt <= fifo_cnt - 3'd1;
                default: fifo_cnt <= fifo_cnt;
            endcase

            // ---- 遗产镜像：C_RQ_LD 的 acc_w0/w1 锁存（单写者；行缓冲路径已不可达） ----
            if (state == C_RQ_LD) begin
                if (rmw_i == 1)        acc_w0 <= acc_q;
                if (ng2 && rmw_i == 2) acc_w1 <= acc_q;
            end

            // ---- 主序列 ----
            if (state == E_IDLE) begin
                p_state   <= P_OFF;
                asm_left  <= 10'd0;
                asm_idx   <= 4'd0;
                fifo_wptr <= 2'd0;
                fifo_cnt  <= 3'd0;                 // 与主 FSM 侧 fifo_rptr 归零同相
            end else if (rq_row_start && rowbuf_mode) begin
                p_state  <= P_LD;
                p_rg     <= 3'd0;
                p_ox     <= 10'd0;
                p_fc     <= 6'd0;
                p_ld_i   <= 2'd0;
                asm_left <= n_active * cfg_Wo;     // 本行输出字数（≤384，3b×10b 小乘法）
            end else begin
                case (p_state)
                    P_LD: begin
                        if (fifo_cnt < 3'd3) begin
                            if (p_ld_i == 2'd0) begin
                                p_ld_i <= 2'd1;             // 本拍发 g0 址（acc_raddr 走 P_LD 路）
                            end else if (p_ld_i == 2'd1) begin
                                acc_w0 <= acc_q;            // g0 字（RAM 1 拍延迟已到）
                                if (ng2) p_ld_i <= 2'd2;    // 本拍发 g1 址
                                else begin
                                    p_ld_i  <= 2'd0;
                                    p_state <= P_FEED;
                                end
                            end else begin
                                acc_w1  <= acc_q;           // g1 字
                                p_ld_i  <= 2'd0;
                                p_state <= P_FEED;
                            end
                        end
                    end
                    P_FEED: begin
                        rp_valid <= 1'b1;
                        rp_g     <= ng2 ? p_fc[0]   : 1'b0;
                        rp_ch    <= ng2 ? p_fc[4:1] : p_fc[3:0];
                        rp_first <= ng2 ? ~p_fc[0]  : 1'b1;
                        rp_last  <= ng2 ?  p_fc[0]  : 1'b1;
                        rp_ot    <= ot + p_rg;      // NBA：p_fc==15 拍仍取本组 rg（次拍采样对齐）
                        if (p_fc == (ng2 ? 6'd31 : 6'd15)) begin
                            p_fc <= 6'd0;
                            if (p_ox != cfg_Wo - 1) begin          // ox 内层
                                p_ox    <= p_ox + 10'd1;
                                p_state <= P_LD;
                            end else begin
                                p_ox <= 10'd0;
                                if (p_rg != n_active - 1) begin    // rg 外层
                                    p_rg    <= p_rg + 3'd1;
                                    p_state <= P_LD;
                                end else begin                     // 本行喂完
                                    p_rg    <= 3'd0;
                                    p_state <= P_OFF;
                                end
                            end
                        end else begin
                            p_fc <= p_fc + 6'd1;
                        end
                    end
                    default: ;                                     // P_OFF：保持
                endcase
            end
        end
    end

    // ---------------- §17.1 调试读出镜像（组合 assign，无寄存、无数据路径影响） ----------------
    assign dbg_state = state;
    assign dbg_at_h  = at_h;
    assign dbg_at_n  = at_n;
    assign dbg_at_m  = at_m;
    assign dbg_at_d  = at_d;
    assign dbg_ld_i  = ld_i;
    assign dbg_attn  = {attn_rom[8], attn_rom[7], attn_rom[6], attn_rom[5],
                        attn_rom[4], attn_rom[3], attn_rom[2], attn_rom[1], attn_rom[0]};
endmodule
