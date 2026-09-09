// ============================================================================
// pool_feed.v — P3a：相机帧→96×96 池化→引擎输入区 直灌引擎（M5_DESIGN P3.2）
//   语义逐位等价 fw crop_step（stage3_hdmi/fw/src/main.c，P1-V2 终态）：
//     源：RGB565 u16，CAM_BASE+BANK*STRIDE，行距 1280B（640×2）
//     窗：输出像素(oy,ox) ← 源 5 行(by0=oy*5) × 5 列(sx0=80+ox*5) 共 25 px
//     累加：sr=Σ(px>>11)&31 ≤775；sg=Σ(px>>5)&63 ≤1575；sb=Σpx&31 ≤775
//     均值：(sum+12)/25 —— PL 用 (sum+12)*1311>>15（0..2047 穷举与除法全等，§16.2）
//     扩展：r8=(r5<<3)|(r5>>2)；g8=(g6<<2)|(g6>>4)；b8=(b5<<3)|(b5>>2)
//     字局：256b/像素，lane0=r8 lane1=g8 lane2=b8（i16 零扩），lane3-15=0；
//           行 oy 写 DST_BASE+oy*3072（96 字×32B），共 96 行
//   AXI：定长 8 拍(64B)突发、64B 对齐——64|4096，构造性不跨 4KB。
//   源行暂存：列 0..575（字节 0..1151，18 突发×64B），窗列 80..559 全覆盖。
//   AXI-Lite 寄存器：
//     0x00 CTRL  W:bit0 start(事件)  R:bit0 busy bit1 done_sticky bit2 err_sticky
//     0x04 BANK(rw,d=0) 0x08 CAM_BASE(rw,d=0x8C000000) 0x0C DST_BASE(rw,d=0x80000000)
//     0x10 BANK_STRIDE(rw,d=0x100000) 0x14 OY(r,0..96) 0x18 CYC(r,busy 拍计数,计时探针)
// ============================================================================
`timescale 1ns/1ps

module pool_feed (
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
    output wire [7:0]  M_AXI_ARLEN,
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
    output wire [7:0]  M_AXI_AWLEN,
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
    assign M_AXI_ARLEN   = 8'd7;
    assign M_AXI_ARSIZE  = 3'd3;
    assign M_AXI_ARBURST = 2'b01;
    assign M_AXI_RREADY  = 1'b1;
    assign M_AXI_AWLEN   = 8'd7;
    assign M_AXI_AWSIZE  = 3'd3;
    assign M_AXI_AWBURST = 2'b01;
    assign M_AXI_WSTRB   = 8'hFF;
    assign M_AXI_BREADY  = 1'b1;

    // ================= AXI-Lite =================
    reg        aw_hs, w_hs;                  // 写地址/数据握手锁存
    reg [2:0]  aw_idx;
    reg        bvalid_r;
    reg        arready_r, rvalid_r;
    reg [31:0] rdata_r;
    reg        start_pulse;
    reg        busy, done_sticky, err_sticky;
    reg [31:0] reg_bank, reg_cam_base, reg_dst_base, reg_stride;
    reg [6:0]  oy_q;
    reg [31:0] cyc_q;

    assign S_AXI_AWREADY = aw_hs;
    assign S_AXI_WREADY  = w_hs;
    assign S_AXI_BRESP   = 2'b00;
    assign S_AXI_BVALID  = bvalid_r;
    assign S_AXI_ARREADY = arready_r;
    assign S_AXI_RDATA   = rdata_r;
    assign S_AXI_RRESP   = 2'b00;
    assign S_AXI_RVALID  = rvalid_r;

    // 写：AW 与 W 各自握手锁存，齐后同拍写寄存器+给 B
    reg [31:0] w_data_r;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            aw_hs <= 0; w_hs <= 0; aw_idx <= 0; bvalid_r <= 0;
            w_data_r <= 0;
            arready_r <= 0; rvalid_r <= 0; rdata_r <= 0;
            start_pulse <= 0;
            reg_bank <= 32'd0; reg_cam_base <= 32'h8C00_0000;
            reg_dst_base <= 32'h8000_0000; reg_stride <= 32'h0010_0000;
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
                    3'd1: reg_bank     <= w_data_r;
                    3'd2: reg_cam_base <= w_data_r;
                    3'd3: reg_dst_base <= w_data_r;
                    3'd4: reg_stride   <= w_data_r;
                    default: ;
                endcase
                bvalid_r <= 1;
                aw_hs <= 0; w_hs <= 0;
            end
            if (bvalid_r && S_AXI_BREADY) bvalid_r <= 0;
            // 读
            if (S_AXI_ARVALID && !arready_r && !rvalid_r) begin
                arready_r <= 1;
                case (S_AXI_ARADDR[4:2])
                    3'd0: rdata_r <= {29'd0, err_sticky, done_sticky, busy};
                    3'd1: rdata_r <= reg_bank;
                    3'd2: rdata_r <= reg_cam_base;
                    3'd3: rdata_r <= reg_dst_base;
                    3'd4: rdata_r <= reg_stride;
                    3'd5: rdata_r <= {25'd0, oy_q};
                    3'd6: rdata_r <= cyc_q;
                    default: rdata_r <= 32'hDEAD_BEEF;
                endcase
                rvalid_r <= 1;
            end else begin
                arready_r <= 0;
                if (rvalid_r && S_AXI_RREADY) rvalid_r <= 0;
            end
        end
    end

    // ================= 行缓冲 5×(144×64b) =================
    reg [63:0] lb0 [0:143];
    reg [63:0] lb1 [0:143];
    reg [63:0] lb2 [0:143];
    reg [63:0] lb3 [0:143];
    reg [63:0] lb4 [0:143];
    reg  [7:0] lb_raddr;
    reg [63:0] lb_rd0, lb_rd1, lb_rd2, lb_rd3, lb_rd4;
    wire       lb_wr_en;                   // R 通道 beat 落缓冲
    wire [2:0] lb_wr_row;
    wire [7:0] lb_wr_idx;
    always @(posedge clk) begin
        if (lb_wr_en) begin
            case (lb_wr_row)
                3'd0: lb0[lb_wr_idx] <= M_AXI_RDATA;
                3'd1: lb1[lb_wr_idx] <= M_AXI_RDATA;
                3'd2: lb2[lb_wr_idx] <= M_AXI_RDATA;
                3'd3: lb3[lb_wr_idx] <= M_AXI_RDATA;
                3'd4: lb4[lb_wr_idx] <= M_AXI_RDATA;
                default: ;
            endcase
        end
        lb_rd0 <= lb0[lb_raddr];
        lb_rd1 <= lb1[lb_raddr];
        lb_rd2 <= lb2[lb_raddr];
        lb_rd3 <= lb3[lb_raddr];
        lb_rd4 <= lb4[lb_raddr];
    end

    // ================= 出行缓冲 96×256b =================
    reg [255:0] ob_ram [0:95];
    reg  [6:0]  ob_raddr;
    reg  [255:0] ob_rdata;
    reg          ob_we;
    reg  [6:0]   ob_waddr;
    reg  [255:0] ob_wdata;
    always @(posedge clk) begin
        if (ob_we) ob_ram[ob_waddr] <= ob_wdata;
        ob_rdata <= ob_ram[ob_raddr];
    end

    // ================= 池化部分和函数 =================
    // cat={whi,wlo} 128b=8×u16；从第 sel 个 u16 起取 5 个
    function [9:0] sum5_r;
        input [127:0] cat; input [1:0] sel;
        integer d; reg [15:0] px;
        begin
            sum5_r = 10'd0;
            for (d = 0; d < 5; d = d + 1) begin
                px = cat[(sel*16 + d*16) +: 16];
                sum5_r = sum5_r + {5'd0, px[15:11]};
            end
        end
    endfunction
    function [10:0] sum5_g;
        input [127:0] cat; input [1:0] sel;
        integer d; reg [15:0] px;
        begin
            sum5_g = 11'd0;
            for (d = 0; d < 5; d = d + 1) begin
                px = cat[(sel*16 + d*16) +: 16];
                sum5_g = sum5_g + {5'd0, px[10:5]};
            end
        end
    endfunction
    function [9:0] sum5_b;
        input [127:0] cat; input [1:0] sel;
        integer d; reg [15:0] px;
        begin
            sum5_b = 10'd0;
            for (d = 0; d < 5; d = d + 1) begin
                px = cat[(sel*16 + d*16) +: 16];
                sum5_b = sum5_b + {6'd0, px[4:0]};
            end
        end
    endfunction

    // ================= 主 FSM =================
    localparam S_IDLE=0, S_RD_AR=1, S_RD_DATA=2, S_CMP0=3, S_CMP1=4, S_CMP2=5,
               S_CMP3=6, S_CMP4=7, S_CMP5=8, S_CMP6=14, S_WR_AW=9, S_WR_WAIT=13,
               S_WR_DATA=10, S_WR_B=11, S_FIN=12;
    reg [3:0]  st;
    reg [6:0]  oy;                       // 0..95
    reg [2:0]  dy;                       // 0..4
    reg [4:0]  rd_burst;                 // 0..17
    reg [2:0]  rd_beat;                  // 0..7
    reg [6:0]  ox;                       // 0..95
    reg [5:0]  wr_burst;                 // 0..47
    reg [2:0]  wr_beat;                  // 0..7
    reg [31:0] src_base;
    reg [63:0] wlo0,wlo1,wlo2,wlo3,wlo4;
    reg [63:0] whi0,whi1,whi2,whi3,whi4;
    reg [1:0]  wsel;
    reg [9:0]  rs0,rs1,rs2,rs3,rs4;
    reg [10:0] gs0,gs1,gs2,gs3,gs4;
    reg [9:0]  bs0,bs1,bs2,bs3,bs4;
    reg [23:0] pr, pg, pb;

    assign lb_wr_en  = (st == S_RD_DATA) && M_AXI_RVALID;
    assign lb_wr_row = dy;
    assign lb_wr_idx = {rd_burst, rd_beat};

    wire [31:0] cur_row      = {25'd0, oy}*32'd5 + {29'd0, dy};
    wire [31:0] rd_addr      = src_base + cur_row*32'd1280 + {25'd0, rd_burst, 6'd0};
    wire [31:0] dst_row_base = reg_dst_base + {25'd0, oy}*32'd3072;
    wire [31:0] wst_addr     = dst_row_base + {24'd0, wr_burst, 6'd0};
    wire [9:0]  i0           = 10'd80 + {3'd0, ox}*10'd5;
    wire [7:0]  wi           = {2'b00, i0[9:2]};

    // 总和（组合）
    wire [10:0] sr_t = {1'b0,rs0}+{1'b0,rs1}+{1'b0,rs2}+{1'b0,rs3}+{1'b0,rs4};
    wire [11:0] sg_t = {1'b0,gs0}+{1'b0,gs1}+{1'b0,gs2}+{1'b0,gs3}+{1'b0,gs4};
    wire [10:0] sb_t = {1'b0,bs0}+{1'b0,bs1}+{1'b0,bs2}+{1'b0,bs3}+{1'b0,bs4};

    // S_CMP5 用：>>15 取商 + 5/6→8 扩展（显式位宽，杜绝拼位错位）
    wire [5:0]  r5q = pr[20:15];                 // ≤31
    wire [5:0]  g6q = pg[20:15];                 // ≤63
    wire [5:0]  b5q = pb[20:15];                 // ≤31
    wire [7:0]  r8w = {r5q[4:0],3'b000} | {5'b00000, r5q[4:2]};   // (r5<<3)|(r5>>2)
    wire [7:0]  g8w = {g6q[5:0],2'b00}  | {6'b000000, g6q[5:4]};  // (g6<<2)|(g6>>4)
    wire [7:0]  b8w = {b5q[4:0],3'b000} | {5'b00000, b5q[4:2]};   // (b5<<3)|(b5>>2)

    // W 通道组合驱动
    reg [63:0] wdata_mux;
    always @(*) begin
        case (wr_beat[1:0])
            2'd0: wdata_mux = ob_rdata[63:0];
            2'd1: wdata_mux = ob_rdata[127:64];
            2'd2: wdata_mux = ob_rdata[191:128];
            default: wdata_mux = ob_rdata[255:192];
        endcase
    end
    assign M_AXI_WDATA = wdata_mux;
    assign M_AXI_WLAST = (st == S_WR_DATA) && (wr_beat == 3'd7);
    assign M_AXI_WVALID = (st == S_WR_DATA);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; busy <= 0; done_sticky <= 0; err_sticky <= 0;
            oy <= 0; dy <= 0; rd_burst <= 0; rd_beat <= 0; ox <= 0;
            wr_burst <= 0; wr_beat <= 0; src_base <= 0;
            M_AXI_ARADDR <= 0; M_AXI_ARVALID <= 0;
            M_AXI_AWADDR <= 0; M_AXI_AWVALID <= 0;
            lb_raddr <= 0; ob_we <= 0; ob_waddr <= 0; ob_wdata <= 0; ob_raddr <= 0;
            oy_q <= 0; cyc_q <= 0; wsel <= 0;
            wlo0<=0;wlo1<=0;wlo2<=0;wlo3<=0;wlo4<=0;
            whi0<=0;whi1<=0;whi2<=0;whi3<=0;whi4<=0;
            rs0<=0;rs1<=0;rs2<=0;rs3<=0;rs4<=0;
            gs0<=0;gs1<=0;gs2<=0;gs3<=0;gs4<=0;
            bs0<=0;bs1<=0;bs2<=0;bs3<=0;bs4<=0;
            pr<=0;pg<=0;pb<=0;
        end else begin
            ob_we <= 0;
            if (busy) cyc_q <= cyc_q + 32'd1;
            case (st)
            S_IDLE: if (start_pulse) begin
                busy <= 1; done_sticky <= 0; err_sticky <= 0;
                cyc_q <= 0; oy <= 0; oy_q <= 0; dy <= 0; rd_burst <= 0;
                src_base <= reg_cam_base + reg_bank*reg_stride;
                st <= S_RD_AR;
            end
            // ---------------- 源行读：5 行×18 突发×8 拍 ----------------
            S_RD_AR: begin
                M_AXI_ARADDR  <= rd_addr;
                M_AXI_ARVALID <= 1;
                rd_beat <= 0;
                if (M_AXI_ARVALID && M_AXI_ARREADY) begin
                    M_AXI_ARVALID <= 0;
                    st <= S_RD_DATA;
                end
            end
            S_RD_DATA: begin
                if (M_AXI_RVALID) begin
                    if (M_AXI_RRESP != 2'b00) err_sticky <= 1;
                    if (rd_beat == 3'd7) begin
                        if (rd_burst == 5'd17) begin
                            rd_burst <= 0;
                            if (dy == 3'd4) begin
                                dy <= 0; ox <= 0;
                                st <= S_CMP0;
                            end else begin
                                dy <= dy + 3'd1;
                                st <= S_RD_AR;
                            end
                        end else begin
                            rd_burst <= rd_burst + 5'd1;
                            st <= S_RD_AR;
                        end
                    end else rd_beat <= rd_beat + 3'd1;
                end
            end
            // ---------------- 池化：96px×7 拍 ----------------
            // 时序铁律（lb 为寄存器读：本拍末 lb_rd<=ram[lb_raddr]）：
            //   CMP0 发 wi → CMP1 发 wi+1（末拍 lb_rd=ram[wi]）
            //   → CMP2 锁 wlo=ram[wi]（末拍 lb_rd=ram[wi+1]）
            //   → CMP3 锁 whi=ram[wi+1] → CMP4 部分和 → CMP5 乘 → CMP6 拼字
            //   历史无关：wlo/whi 不再依赖上一像素残留的 lb_raddr。
            S_CMP0: begin
                lb_raddr <= wi;
                wsel <= i0[1:0];
                st <= S_CMP1;
            end
            S_CMP1: begin
                lb_raddr <= wi + 8'd1;
                st <= S_CMP2;
            end
            S_CMP2: begin                          // 本拍 lb_rd* = ram[wi]
                wlo0<=lb_rd0; wlo1<=lb_rd1; wlo2<=lb_rd2; wlo3<=lb_rd3; wlo4<=lb_rd4;
                st <= S_CMP3;
            end
            S_CMP3: begin                          // 本拍 lb_rd* = ram[wi+1]
                whi0<=lb_rd0; whi1<=lb_rd1; whi2<=lb_rd2; whi3<=lb_rd3; whi4<=lb_rd4;
                st <= S_CMP4;
            end
            S_CMP4: begin                          // 每行 5px 部分和
                rs0<=sum5_r({whi0,wlo0},wsel); gs0<=sum5_g({whi0,wlo0},wsel); bs0<=sum5_b({whi0,wlo0},wsel);
                rs1<=sum5_r({whi1,wlo1},wsel); gs1<=sum5_g({whi1,wlo1},wsel); bs1<=sum5_b({whi1,wlo1},wsel);
                rs2<=sum5_r({whi2,wlo2},wsel); gs2<=sum5_g({whi2,wlo2},wsel); bs2<=sum5_b({whi2,wlo2},wsel);
                rs3<=sum5_r({whi3,wlo3},wsel); gs3<=sum5_g({whi3,wlo3},wsel); bs3<=sum5_b({whi3,wlo3},wsel);
                rs4<=sum5_r({whi4,wlo4},wsel); gs4<=sum5_g({whi4,wlo4},wsel); bs4<=sum5_b({whi4,wlo4},wsel);
                st <= S_CMP5;
            end
            S_CMP5: begin                          // (sum+12)×1311
                pr <= ({13'd0,sr_t} + 24'd12) * 24'd1311;
                pg <= ({12'd0,sg_t} + 24'd12) * 24'd1311;
                pb <= ({13'd0,sb_t} + 24'd12) * 24'd1311;
                st <= S_CMP6;
            end
            S_CMP6: begin                          // >>15、8b 扩展、拼 256b 字
                // 字局：lane0=r8 lane1=g8 lane2=b8（i16 零扩），用 L267-273 显式线网
                ob_wdata <= {208'd0, {8'd0, b8w}, {8'd0, g8w}, {8'd0, r8w}};
                ob_waddr <= ox;
                ob_we    <= 1;
                if (ox == 7'd95) begin
                    wr_burst <= 0;
                    st <= S_WR_AW;
                end else begin
                    ox <= ox + 7'd1;
                    st <= S_CMP0;
                end
            end
            // ---------------- 行写：48 突发×8 拍（64B） ----------------
            S_WR_AW: begin
                M_AXI_AWADDR  <= wst_addr;
                M_AXI_AWVALID <= 1;
                wr_beat <= 0;
                ob_raddr <= {wr_burst, 1'b0};       // 突发覆盖 2 个 256b 字
                if (M_AXI_AWVALID && M_AXI_AWREADY) begin
                    M_AXI_AWVALID <= 0;
                    st <= S_WR_WAIT;                // 气泡拍：ob_rdata 稳定窗
                end
            end
            S_WR_WAIT: begin
                st <= S_WR_DATA;                    // ob_rdata 本拍起=word[wr_burst*2]
            end
            S_WR_DATA: begin
                if (M_AXI_WVALID && M_AXI_WREADY) begin
                    if (wr_beat == 3'd2) ob_raddr <= ob_raddr + 7'd1;    // 提前一拍：beat4 用下一字（仅 beat2，beat6[1:0]=2 会误触）
                    if (wr_beat == 3'd7) begin
                        if (wr_burst == 6'd47) begin
                            st <= S_WR_B;
                        end else begin
                            wr_burst <= wr_burst + 6'd1;
                            st <= S_WR_AW;
                        end
                    end else wr_beat <= wr_beat + 3'd1;
                end
            end
            S_WR_B: begin
                if (M_AXI_BVALID) begin
                    if (M_AXI_BRESP != 2'b00) err_sticky <= 1;
                    if (oy == 7'd95) begin
                        oy_q <= 7'd96;
                        st <= S_FIN;
                    end else begin
                        oy <= oy + 7'd1;
                        oy_q <= oy_q + 7'd1;
                        dy <= 0; rd_burst <= 0;
                        st <= S_RD_AR;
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
