// ============================================================================
// snap_pp.v — P3b：快照协处理器（M5_DESIGN P3.3）
//   语义逐位等价 fw pp_snapshot 的 CLS→sigmoid→g_zall 路径（main.c L319-346）：
//     三尺度 i=0/1/2，锚数 n={144,36,9}（m_off={0,144,180}，共 189）；
//     CLS 源：5 通道面（g=0..4）× n 字（256b），面主锚次，
//       段首字节地址 = CLSi_BASE + g*n*32（fw: (CLS_BASE[i]+g*n+a)*32）；
//     每元素：v=i16 lane → sig=SIGLUT[i][v+32768]（i32，DDR-LUT PL 自取，
//       字节地址 = LUT_BASE + i*256KB + (v+32768)*4，fw: SIGLUT[i*65536+(v+32768)]）；
//     写：g_zall[(m_off+a)*80 + g*16 + l] = sig（每 (g,a) 64B 块，l=0..15）；
//     附带资产：amax[189] = 每锚 80 通道 i32 有符号最大值（预聚合，供 P3c；
//               AMAX_BASE!=0 时整帧末打包写出，=0 跳过——P3b fw 不消费）。
//   BOX 路径（float 换算）留 MB，不在本模块。
//   AXI：CLS 读突发 ≤64B，64B 突发保持 64B 对齐（奇 32B 对齐段先 32B 矫正，
//        构造性不跨 4KB）；LUT 8B 对齐单拍读取半（半选=v 的 bit0，LUT 基址/
//        尺度偏移 bit2 皆 0），同 ID 保序，≤8 outstanding 流水。
//   AXI-Lite 寄存器：
//     0x00 CTRL  W:bit0 start(事件)  R:bit0 busy bit1 done_sticky bit2 err_sticky
//     0x04 GZ_BASE(rw,d=0；=0 拒绝启动置 err)  0x08 AMAX_BASE(rw,d=0；=0 跳过写出)
//     0x0C LUT_BASE(rw,d=0x8A100000)  0x10/14/18 CLS0/1/2_BASE(rw,d=编译期默认)
//     0x1C CYC(r,busy 拍计数,计时探针)
// ============================================================================
`timescale 1ns/1ps

module snap_pp (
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
    assign M_AXI_RREADY  = 1'b1;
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
    reg [31:0] reg_gz, reg_amax, reg_lut, reg_cls0, reg_cls1, reg_cls2;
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
            reg_gz <= 32'd0; reg_amax <= 32'd0; reg_lut <= 32'h8A10_0000;
            reg_cls0 <= 32'h8233_A500; reg_cls1 <= 32'h8235_8F80; reg_cls2 <= 32'h8236_0A20;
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
                    3'd1: reg_gz   <= w_data_r;
                    3'd2: reg_amax <= w_data_r;
                    3'd3: reg_lut  <= w_data_r;
                    3'd4: reg_cls0 <= w_data_r;
                    3'd5: reg_cls1 <= w_data_r;
                    3'd6: reg_cls2 <= w_data_r;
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
                    3'd2: rdata_r <= reg_amax;
                    3'd3: rdata_r <= reg_lut;
                    3'd4: rdata_r <= reg_cls0;
                    3'd5: rdata_r <= reg_cls1;
                    3'd6: rdata_r <= reg_cls2;
                    default: rdata_r <= cyc_q;               // 0x1C
                endcase
                rvalid_r <= 1;
            end else begin
                arready_r <= 0;
                if (rvalid_r && S_AXI_RREADY) rvalid_r <= 0;
            end
        end
    end

    // ================= 参数（结构常量） =================
    localparam N0 = 144, N1 = 36, N2 = 9;
    // ================= CLS 段缓冲 144×256b（block BRAM：同步读，S_A_LATCH 锁存——
    //   首版组合读 144 选 1 被综合成 36.9k FF 寄存器阵+巨锥，clk3 域 WNS +1.664→-0.799） =================
    (* ram_style = "block" *) reg [255:0] cls_ram [0:143];
    reg  [7:0]  cls_waddr;
    reg  [63:0] sh0, sh1, sh2;
    reg  [7:0]  cls_raddr;
    reg [255:0] cls_word_r;

    // ================= amax RAM 189×32b（distributed LUTRAM：异步读/同步写） =================
    (* ram_style = "distributed" *) reg [31:0] amax_ram [0:188];
    reg [7:0]  am_init;

    // ================= 主 FSM =================
    localparam S_IDLE=0, S_AMAX_INIT=1, S_RD_AR=2, S_RD_DATA=3, S_A_ADDR=4,
               S_A_LATCH=5, S_LUT=6, S_GZ_AW=7, S_GZ_W=8, S_GZ_B=9,
               S_AM_AW=10, S_AM_W=11, S_AM_B=12, S_FIN=13;
    reg [3:0]  st;
    reg [1:0]  sc_i;                       // 尺度 0..2
    reg [2:0]  sc_g;                       // 通道面 0..4
    reg [31:0] seg_base;
    reg [12:0] seg_rem;                    // 段内剩余字节（n*32 最大 4608，需 13 位）
    reg        seg_head_pend;              // 段首待发标志（≠seg_rem==0：末突发清零 seg_rem 后
                                           //   FSM 仍在 S_RD_AR 等握手，若凭 seg_rem==0 判段首会误重发）
    reg [3:0]  rd_burst_beats;             // 当前突发拍数（8 或 4）
    reg [3:0]  rd_beat;
    reg [7:0]  an;                         // 段内锚序 0..n-1
    reg [4:0]  lut_iss, lut_rcv;
    reg [7:0]  wr_beat;
    reg [7:0]  am_wbeat;                   // amax 写出拍序 0..94
    reg [3:0]  am_bbeat;                   // 突发内拍 0..7
    reg [3:0]  am_bursts_left;
    reg [511:0] sigpack;                   // 16 lane × i32 sigmoid 拼装（lane l = [32l+:32]）

    wire [7:0] n_cur = (sc_i == 2'd0) ? N0 : (sc_i == 2'd1) ? N1 : N2;
    wire [31:0] cls_base_cur = (sc_i == 2'd0) ? reg_cls0 : (sc_i == 2'd1) ? reg_cls1 : reg_cls2;
    wire [8:0] m_off = (sc_i == 2'd0) ? 9'd0 : (sc_i == 2'd1) ? 9'd144 : 9'd180;
    wire [8:0] ga = m_off + {1'b0, an};    // 全局锚号 0..188

    // 段首字节地址：CLSi_BASE + g*n*32（面主锚次）
    wire [15:0] g_words = {13'd0, sc_g} * {8'd0, n_cur};
    wire [31:0] seg_head = cls_base_cur + {11'd0, g_words, 5'd0};

    // LUT 地址（发射侧，lane=lut_iss）：LUT_BASE + i*256KB + ((v+32768)&0xFFFF)*4
    wire [15:0] v_iss  = cls_word_r[{lut_iss[3:0], 4'b0000} +: 16];
    wire [16:0] vo_iss = {1'b0, v_iss} + 17'd32768;
    wire [31:0] lut_addr = reg_lut + {11'd0, sc_i, 18'd0} + {14'd0, vo_iss[15:0], 2'b00};
    // 半选（接收侧，lane=lut_rcv）：addr bit2 = v 的 bit0（基址/尺度偏移 bit2 皆 0）
    wire [15:0] v_rcv  = cls_word_r[{lut_rcv[3:0], 4'b0000} +: 16];
    wire [31:0] sig_rcv = v_rcv[0] ? M_AXI_RDATA[63:32] : M_AXI_RDATA[31:0];

    // g_zall 写地址：GZ + ga*320 + g*64
    wire [31:0] gz_addr = reg_gz + {23'd0, ga}*32'd320 + {26'd0, sc_g, 6'd0};

    reg [63:0] wdata_mux;
    always @(*) begin
        if (st == S_GZ_W)
            wdata_mux = sigpack[{wr_beat[2:0], 6'b000000} +: 64];
        else begin
            // S_AM_W：每拍两个 amax 项（低半=偶序）
            wdata_mux = {amax_ram[{am_wbeat[6:0], 1'b1}], amax_ram[{am_wbeat[6:0], 1'b0}]};
        end
    end
    assign M_AXI_WDATA  = wdata_mux;
    assign M_AXI_WSTRB  = (st == S_AM_W && am_wbeat == 8'd94) ? 8'h0F : 8'hFF;
    assign M_AXI_WLAST  = (st == S_GZ_W && wr_beat == 3'd7) ||
                         (st == S_AM_W && am_bbeat == ((M_AXI_AWLEN == 8'd6) ? 4'd6 : 4'd7));
    assign M_AXI_WVALID = (st == S_GZ_W) || (st == S_AM_W);

    // ================= RAM 读写口（独立块、无异步复位——Vivado 铁律：
    //   含 negedge rst_n 的 always 块内 RAM 一律溶解成寄存器，reason="sensitive to
    //   asynchronous reset signal"；重建 #1 clk3 域 +1.664→-0.799 翻车实锤） =================
    // cls_ram 写口：S_RD_DATA 每字第 4 拍拼 256b
    always @(posedge clk) begin
        if (st == S_RD_DATA && M_AXI_RVALID && rd_beat[1:0] == 2'd3)
            cls_ram[cls_waddr + {7'd0, rd_beat[2]}] <= {M_AXI_RDATA, sh2, sh1, sh0};
    end
    // cls_ram 读口：BRAM 同步读（S_A_ADDR 发地址 → S_A_LATCH 锁存，一拍延迟）
    always @(posedge clk) begin
        if (st == S_A_LATCH)
            cls_word_r <= cls_ram[cls_raddr];
    end
    // amax_ram 写口：清零段逐拍 0x80000000；S_LUT 接收拍有符号比较更新（异步读比较在同块表达式，distributed 模板）
    always @(posedge clk) begin
        if (st == S_AMAX_INIT)
            amax_ram[am_init] <= 32'h8000_0000;
        else if (st == S_LUT && M_AXI_RVALID && ($signed(sig_rcv) > $signed(amax_ram[ga])))
            amax_ram[ga] <= sig_rcv;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; busy <= 0; done_sticky <= 0; err_sticky <= 0;
            sc_i <= 0; sc_g <= 0; seg_base <= 0; seg_rem <= 0; seg_head_pend <= 0;
            rd_burst_beats <= 0; rd_beat <= 0; cls_waddr <= 0; cls_raddr <= 0;
            sh0 <= 0; sh1 <= 0; sh2 <= 0;
            an <= 0; lut_iss <= 0; lut_rcv <= 0; sigpack <= 512'd0;
            wr_beat <= 0; am_wbeat <= 0; am_bbeat <= 0; am_bursts_left <= 0; am_init <= 0;
            M_AXI_ARADDR <= 0; M_AXI_ARLEN <= 0; M_AXI_ARVALID <= 0;
            M_AXI_AWADDR <= 0; M_AXI_AWLEN <= 0; M_AXI_AWVALID <= 0;
            cyc_q <= 0;
        end else begin
            if (busy) cyc_q <= cyc_q + 32'd1;
            case (st)
            S_IDLE: if (start_pulse) begin
                done_sticky <= 0; err_sticky <= 0; cyc_q <= 0;
                if (reg_gz == 32'd0) begin
                    err_sticky <= 1;                         // GZ_BASE 未下发，拒绝启动
                end else begin
                    busy <= 1; am_init <= 0; st <= S_AMAX_INIT;
                end
            end
            // ---------------- amax 清零（189 拍；RAM 写口在独立块） ----------------
            S_AMAX_INIT: begin
                if (am_init == 8'd188) begin
                    sc_i <= 0; sc_g <= 0; seg_head_pend <= 1;
                    st <= S_RD_AR;
                end else am_init <= am_init + 8'd1;
            end
            // ---------------- CLS 段读（≤64B/64B 对齐突发，不跨 4KB） ----------------
            S_RD_AR: begin
                if (seg_head_pend) begin                    // 段首（一次性，发出即清）
                    cls_waddr  <= 0;
                    seg_head_pend <= 0;
                    if (seg_head[5]) begin                  // 奇 32B 对齐：先 32B 矫正到 64B 对齐
                        M_AXI_ARADDR  <= seg_head;
                        M_AXI_ARLEN   <= 8'd3;
                        rd_burst_beats <= 4'd4;
                        seg_rem  <= {4'd0, n_cur, 5'd0} - 13'd32;
                        seg_base <= seg_head + 32'd32;
                    end else begin
                        M_AXI_ARADDR  <= seg_head;
                        M_AXI_ARLEN   <= 8'd7;
                        rd_burst_beats <= 4'd8;
                        seg_rem  <= {4'd0, n_cur, 5'd0} - 13'd64;
                        seg_base <= seg_head + 32'd64;
                    end
                    M_AXI_ARVALID <= 1;
                    rd_beat <= 0;
                end else if (!M_AXI_ARVALID) begin
                    if (seg_rem >= 13'd64) begin
                        M_AXI_ARADDR  <= seg_base;
                        M_AXI_ARLEN   <= 8'd7;
                        rd_burst_beats <= 4'd8;
                        seg_rem  <= seg_rem - 13'd64;
                        seg_base <= seg_base + 32'd64;
                    end else begin
                        M_AXI_ARADDR  <= seg_base;
                        M_AXI_ARLEN   <= 8'd3;               // 尾 32B
                        rd_burst_beats <= 4'd4;
                        seg_rem  <= 13'd0;
                        seg_base <= seg_base + 32'd32;
                    end
                    M_AXI_ARVALID <= 1;
                    rd_beat <= 0;
                end else if (M_AXI_ARREADY) begin
                    M_AXI_ARVALID <= 0;
                    st <= S_RD_DATA;
                end
            end
            S_RD_DATA: begin
                if (M_AXI_RVALID) begin
                    if (M_AXI_RRESP != 2'b00) err_sticky <= 1;
                    if (rd_beat[1:0] == 2'd0) sh0 <= M_AXI_RDATA;
                    if (rd_beat[1:0] == 2'd1) sh1 <= M_AXI_RDATA;
                    if (rd_beat[1:0] == 2'd2) sh2 <= M_AXI_RDATA;
                    // 拼字写 cls_ram 在独立块（同条件：rd_beat[1:0]==3，字序=cls_waddr+rd_beat[2]）
                    if (rd_beat == rd_burst_beats - 4'd1) begin
                        cls_waddr <= cls_waddr + ((rd_burst_beats == 4'd8) ? 8'd2 : 8'd1);
                        if (seg_rem == 13'd0) begin
                            an <= 0;
                            st <= S_A_ADDR;
                        end else st <= S_RD_AR;
                    end else rd_beat <= rd_beat + 4'd1;
                end
            end
            // ---------------- 逐锚：LUT 16 读 → 64B 写 ----------------
            S_A_ADDR: begin
                cls_raddr <= an;
                st <= S_A_LATCH;
            end
            S_A_LATCH: begin
                // cls_word_r 同步读锁存在独立块（BRAM 推断，一拍延迟）
                lut_iss <= 0; lut_rcv <= 0;
                st <= S_LUT;
            end
            S_LUT: begin
                // 发射（≤8 outstanding，同 ID 保序；地址按 lut_iss lane 组合生成）
                if (lut_iss < 5'd16 && (lut_iss - lut_rcv) < 5'd8 && !M_AXI_ARVALID) begin
                    M_AXI_ARADDR  <= {lut_addr[31:3], 3'b000};
                    M_AXI_ARLEN   <= 8'd0;
                    M_AXI_ARVALID <= 1;
                end else if (M_AXI_ARVALID && M_AXI_ARREADY) begin
                    M_AXI_ARVALID <= 0;
                    lut_iss <= lut_iss + 5'd1;
                end
                // 接收（保序，lut_rcv 即 lane 号；amax 比较更新在独立块）
                if (M_AXI_RVALID) begin
                    if (M_AXI_RRESP != 2'b00) err_sticky <= 1;
                    sigpack[{lut_rcv[3:0], 5'b00000} +: 32] <= sig_rcv;
                    if (lut_rcv == 5'd15) begin
                        wr_beat <= 0;
                        st <= S_GZ_AW;
                    end else lut_rcv <= lut_rcv + 5'd1;
                end
            end
            S_GZ_AW: begin
                M_AXI_AWADDR  <= gz_addr;
                M_AXI_AWLEN   <= 8'd7;
                M_AXI_AWVALID <= 1;
                if (M_AXI_AWVALID && M_AXI_AWREADY) begin
                    M_AXI_AWVALID <= 0;
                    st <= S_GZ_W;
                end
            end
            S_GZ_W: begin
                if (M_AXI_WVALID && M_AXI_WREADY) begin
                    if (wr_beat == 3'd7) st <= S_GZ_B;
                    else wr_beat <= wr_beat + 3'd1;
                end
            end
            S_GZ_B: begin
                if (M_AXI_BVALID) begin
                    if (M_AXI_BRESP != 2'b00) err_sticky <= 1;
                    if (an == n_cur - 8'd1) begin            // 段末
                        if (sc_g == 3'd4) begin              // 尺度末
                            if (sc_i == 2'd2) begin          // 全帧末
                                if (reg_amax != 32'd0) begin
                                    am_wbeat <= 0; am_bbeat <= 0; am_bursts_left <= 4'd12;
                                    st <= S_AM_AW;
                                end else st <= S_FIN;
                            end else begin
                                sc_i <= sc_i + 2'd1; sc_g <= 0; seg_head_pend <= 1;
                                st <= S_RD_AR;
                            end
                        end else begin
                            sc_g <= sc_g + 3'd1; seg_head_pend <= 1;
                            st <= S_RD_AR;
                        end
                    end else begin
                        an <= an + 8'd1;
                        st <= S_A_ADDR;
                    end
                end
            end
            // ---------------- amax 打包写出（95 拍：11×8 + 尾 7，末拍 WSTRB=0x0F） ----------------
            S_AM_AW: begin
                M_AXI_AWADDR  <= reg_amax + {25'd0, am_wbeat, 3'd0};
                M_AXI_AWLEN   <= (am_bursts_left == 4'd1) ? 8'd6 : 8'd7;
                M_AXI_AWVALID <= 1;
                am_bbeat <= 0;
                if (M_AXI_AWVALID && M_AXI_AWREADY) begin
                    M_AXI_AWVALID <= 0;
                    am_bursts_left <= am_bursts_left - 4'd1;
                    st <= S_AM_W;
                end
            end
            S_AM_W: begin
                if (M_AXI_WVALID && M_AXI_WREADY) begin
                    if (am_wbeat == 8'd94) st <= S_AM_B;
                    else begin
                        am_wbeat <= am_wbeat + 8'd1;
                        if (am_bbeat == ((M_AXI_AWLEN == 8'd6) ? 4'd6 : 4'd7)) st <= S_AM_AW;
                        else am_bbeat <= am_bbeat + 4'd1;
                    end
                end
            end
            S_AM_B: begin
                if (M_AXI_BVALID) begin
                    if (M_AXI_BRESP != 2'b00) err_sticky <= 1;
                    st <= S_FIN;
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
