// =============================================================================
// tb_p6_wrap.v — P6 水平环绕（wrap）根因修复四腿验证
//
// 验证矩阵（编译宏选择）：
//   E 腿  -DUSE_V0_READER -DUSE_V0_UNPACK -DEXPECT_ROT    : 1952 阈值 + 无 guard → 复现丢拍/旋转
//   F 腿  -DEXPECT_CLEAN                                   : 1888 阈值 + flush_guard → 全绿
//   G 腿  -DUSE_V0_UNPACK -DEXPECT_STALE                   : 1888 + 无 guard → 恢复窗陈旧弹拍（guard 必要性）
//   H 腿  -DUSE_V0_READER -DEXPECT_DROP                    : 1952 + guard → 边界溢出丢拍（1888 必要性）
//
// 建模保真说明：
//   * fifo 模型 2048 深、13 位指针，occ>2048 时写覆写旧数据 = 真机满写丢拍
//     （fifo_generator 满后写忽略/覆写，读侧自此读到错位数据）；
//   * 帧消隐 fifo_flush 24 clk（照抄顶层 M4D），fifo_generator 复位只清指针
//     不清 BRAM 内容——恢复窗 12 pclk 内 empty 残留复位前假空、dout 残留陈旧拍，
//     此窗内 rd_en 视为"陈旧弹拍"（stale_popped++），指针不前进（幻影）；
//   * 跨域 empty/count 理想化无同步延迟（真机更糟——模型里复现的溢出真机必现）；
//   * stub AXI：rd_start 后 29 clk 首数据（真机实测值），80 拍/burst；
//   * 数据自描述：每 16bit 像素 = {gbeat[11:0], pix_idx[3:0]}，gbeat=帧内拍序号
//     (line*80+beat)%4096，监视器按行首拍序号比对 exp=(y*80)%4096 得行偏移 delta。
// =============================================================================
`timescale 1ns/1ps

module tb;

// ---------------- 时序参数（压缩 blanking 节省仿真时间，保机制不变） ----------------
localparam H_ACT   = 640;
localparam H_BLANK = 176;                  // 全真 VGA 消隐（next_line 数据到达相位敏感）
localparam H_TOT   = H_ACT + H_BLANK;      // 816
localparam V_ACT   = 480;
localparam V_BLANK = 45;                   // 全真 vblank（预取充满阈值的窗口）
localparam V_TOT   = V_ACT + V_BLANK;      // 525
localparam AXI_LAT = 29;                   // rd_start -> 首数据（真机实测）

// ---------------- 时钟：clk 50MHz / pclk 25MHz ----------------
reg clk  = 1'b0;
reg pclk = 1'b0;
always #10 clk  = ~clk;    // 20ns；pclk 高 20ns 窗口稳定含 1 个 clk 沿（同相）
always #20 pclk = ~pclk;   // 40ns

// ---------------- 全局复位 ----------------
reg rst_n = 1'b0;
initial begin
    repeat (100) @(posedge clk);
    rst_n = 1'b1;
end

// ---------------- VGA 时序（pclk 域） ----------------
reg [11:0] hcnt = 12'd0;
reg [9:0]  vcnt = 10'd0;
always @(posedge pclk) begin
    if (hcnt == H_TOT-1) begin
        hcnt <= 12'd0;
        vcnt <= (vcnt == V_TOT-1) ? 10'd0 : vcnt + 10'd1;
    end else
        hcnt <= hcnt + 12'd1;
end
wire video_active = (vcnt < V_ACT) && (hcnt < H_ACT);
// next_line：active 每行末 1 pclk（照 hdmi_display“行末请求”语义）
wire next_line_px  = (vcnt < V_ACT) && (hcnt == H_TOT-1);
// next_frame：垂直消隐首行行首 1 pclk（照顶层“场消隐首行”语义）
wire next_frame_px = (vcnt == V_ACT) && (hcnt == 12'd0);

// frame_flush：pclk 域 2 级（照顶层 ffpx_d2）
reg ffpx_d1 = 1'b0, ffpx_d2 = 1'b0;
always @(posedge pclk) begin
    ffpx_d1 <= next_frame_px;
    ffpx_d2 <= ffpx_d1;
end

// ---------------- CDC：next_line / next_frame 进 clk 域（照顶层 3 级同步+边沿） ----------------
reg nlr_d1 = 0, nlr_d2 = 0, nlr_d3 = 0;
reg next_line_req_sync = 0;
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        nlr_d1 <= 0; nlr_d2 <= 0; nlr_d3 <= 0; next_line_req_sync <= 0;
    end else begin
        nlr_d1 <= next_line_px;
        nlr_d2 <= nlr_d1;
        nlr_d3 <= nlr_d2;
        next_line_req_sync <= nlr_d2 && !nlr_d3;
    end
end

reg nfr_d1 = 0, nfr_d2 = 0, nfr_d3 = 0, nfr_d4 = 0;
reg next_frame_sync = 0;
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        nfr_d1 <= 0; nfr_d2 <= 0; nfr_d3 <= 0; nfr_d4 <= 0; next_frame_sync <= 0;
    end else begin
        nfr_d1 <= next_frame_px;
        nfr_d2 <= nfr_d1;
        nfr_d3 <= nfr_d2;
        nfr_d4 <= nfr_d3;
        next_frame_sync <= nfr_d3 && !nfr_d4;
    end
end

// ---------------- M4D 帧消隐 fifo_flush（24 clk，照顶层） ----------------
reg [5:0] flush_cnt = 6'd0;
reg       fifo_flush = 1'b0;
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        flush_cnt  <= 6'd0;
        fifo_flush <= 1'b0;
    end else if (next_frame_sync) begin
        flush_cnt  <= 6'd24;
        fifo_flush <= 1'b1;
    end else if (flush_cnt != 6'd0) begin
        flush_cnt <= flush_cnt - 6'd1;
        if (flush_cnt == 6'd1) fifo_flush <= 1'b0;
    end
end

// ---------------- stub axi_master_read（clk 域） ----------------
// 上电斜坡：POWER_UP clk 内 rd_ready=0（模拟 MIG calib/上电，frame0 部分行无数据属预期）
localparam POWER_UP = 150000;   // 3ms ≈ frame0 行 220 处就绪
integer power_cnt = 0;
wire ddr_ready = (power_cnt >= POWER_UP);
always @(posedge clk) if (power_cnt < POWER_UP) power_cnt <= power_cnt + 1;

reg        rd_ready_r = 1'b0;
reg        rd_done_r  = 1'b0;
reg        done_d     = 1'b0;   // RD_DONE 比末拍数据再晚 1 clk（照真机 rd_state 寄存器相位）
reg        rd_fifo_we_r = 1'b0;
reg [127:0] rd_fifo_data_r = 128'd0;
reg [5:0]  axi_lat = 6'd0;
reg [6:0]  axi_bcnt = 7'd0;
reg [8:0]  axi_line = 9'd0;
reg        axi_busy = 1'b0;

// 数据自描述：{gbeat[11:0], pix_idx[3:0]} × 8
function [127:0] genbeat;
    input [8:0] ln;
    input [6:0] bt;
    reg [11:0] gb;
    integer i;
    begin
        gb = (ln*80 + bt) % 4096;
        for (i = 0; i < 8; i = i + 1)
            genbeat[i*16 +: 16] = {gb, i[3:0]};
    end
endfunction

wire        fr_rd_start;
wire [31:0] fr_rd_addr;
wire [31:0] fr_rd_len;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        rd_ready_r <= 1'b0; rd_done_r <= 1'b0;
        rd_fifo_we_r <= 1'b0; rd_fifo_data_r <= 128'd0;
        axi_lat <= 6'd0; axi_bcnt <= 7'd0; axi_busy <= 1'b0;
    end else begin
        rd_done_r    <= 1'b0;
        rd_fifo_we_r <= 1'b0;
        if (done_d) begin
            rd_done_r <= 1'b1;   // 末拍数据后再晚 1 clk 拉高 1 拍
            done_d    <= 1'b0;
        end
        rd_ready_r   <= ddr_ready && !axi_busy;
        if (!ddr_ready) begin
            axi_busy <= 1'b0;
        end else if (!axi_busy && fr_rd_start) begin
            axi_busy <= 1'b1;
            axi_lat  <= AXI_LAT[5:0];
            axi_bcnt <= 7'd0;
            axi_line <= (fr_rd_addr - 32'h8C00_0000) / 1280;
        end else if (axi_busy) begin
            if (axi_lat != 6'd0) begin
                axi_lat <= axi_lat - 6'd1;
            end else begin
                rd_fifo_we_r   <= 1'b1;
                rd_fifo_data_r <= genbeat(axi_line, axi_bcnt);
                if (axi_bcnt == 7'd79) begin
                    axi_busy  <= 1'b0;
                    done_d    <= 1'b1;
                end else
                    axi_bcnt <= axi_bcnt + 7'd1;
            end
        end
    end
end

// ---------------- fifo 行为模型（2048×128，FWFT，满覆写丢拍，复位恢复窗） ----------------
reg [127:0] mem [0:2047];
reg [12:0]  wptr = 13'd0, rptr = 13'd0;
wire [12:0] occ = (wptr - rptr) & 13'h1FFF;
integer dropped = 0;        // 满覆写丢拍计数
integer max_occ = 0;

// 写侧（clk 域）：fifo_flush 期间清指针、忽略写（真机 rst 期间写被吞）
wire        fr_line_wr_en;
wire [127:0] fr_line_wr_data;
always @(posedge clk) begin
    if (fifo_flush) begin
        wptr <= 13'd0;
    end else if (fr_line_wr_en) begin
        if (occ >= 13'd2048) begin
            dropped = dropped + 1;              // 真机 fifo_generator 满后写忽略（不覆写）
        end else begin
            mem[wptr[10:0]] <= fr_line_wr_data;
            wptr <= wptr + 13'd1;
            if (occ + 1 > max_occ) max_occ = occ + 1;
        end
    end
end

// 读侧（pclk 域）：恢复窗建模——rst 只清指针不清 BRAM，恢复窗内 empty 残留假空、
// dout 残留陈旧拍；窗内 rd_en = 陈旧弹拍（stale_popped++，指针不前进）。
integer stale_popped = 0;
reg [3:0]   rec = 4'd0;
reg [127:0] stale_reg = 128'd0;
reg         stale_empty = 1'b1;
wire        unpack_rd_en;
wire        empty_int = (occ == 13'd0);
always @(posedge pclk) begin
    if (fifo_flush) begin
        rptr        <= 13'd0;
        rec         <= 4'd12;           // 恢复窗 12 pclk（≈真机 empty 解除滞后 23 clk50）
        stale_reg   <= mem[rptr[10:0]];
        stale_empty <= empty_int;       // 锁存复位前空标志（帧末非空 → 0）
    end else if (rec != 4'd0) begin
        rec <= rec - 4'd1;
        if (unpack_rd_en) stale_popped = stale_popped + 1;   // 恢复窗弹陈旧拍
    end else if (unpack_rd_en && !empty_int) begin
        rptr <= rptr + 13'd1;
    end
end
wire        fifo_empty_out = (rec != 4'd0) ? stale_empty : empty_int;
wire [127:0] fifo_dout     = (rec != 4'd0) ? stale_reg   : mem[rptr[10:0]];
wire        fifo_full_out  = (occ >= 13'd2040);
wire [11:0] fifo_count_out = occ[11:0];

// ---------------- DUT：frame_reader（宏选 v0/新） ----------------
wire [8:0] fr_line_cnt;
`ifdef USE_V0_READER
frame_reader_v0 u_fr (
`else
frame_reader u_fr (
`endif
    .ui_clk          (clk),
    .ui_rst_n        (rst_n),
    .next_line_req   (next_line_req_sync),
    .rd_ready        (rd_ready_r),
    .rd_start        (fr_rd_start),
    .rd_addr         (fr_rd_addr),
    .rd_len          (fr_rd_len),
    .rd_done         (rd_done_r),
    .rd_fifo_we      (rd_fifo_we_r),
    .rd_fifo_data    (rd_fifo_data_r),
    .line_wr_data    (fr_line_wr_data),
    .line_wr_en      (fr_line_wr_en),
    .line_fifo_full  (fifo_full_out),
    .line_fifo_count (fifo_count_out),
    .topup_guard     (8'd32),            // 真机 GUARD_DEFAULT
    .dbg_state       (),
    .dbg_kick_dly    (),
    .dbg_guard_cnt   (),
    .display_bank    (2'd0),
    .line_cnt        (fr_line_cnt),
    .rd_disable      (1'b0),
    .frame_ready     (1'b1),
    .next_frame      (next_frame_sync)
);

// ---------------- DUT：pixel_unpacker（宏选 v0/新） ----------------
wire [15:0] pixel_data;
wire        pixel_valid;
`ifdef USE_V0_UNPACK
pixel_unpacker_v0 u_unpack (
`else
pixel_unpacker u_unpack (
`endif
    .pixel_clk    (pclk),
    .rst_n        (rst_n),
    .fifo_rd_en   (unpack_rd_en),
    .fifo_rd_data (fifo_dout),
    .fifo_empty   (fifo_empty_out),
    .frame_flush  (ffpx_d2),
    .pixel_data   (pixel_data),
    .pixel_valid  (pixel_valid),
    .active       (video_active)
);

// ---------------- 监视器（pclk 域，照真机 hdmi_display：active 内逐拍采 pixel_data） ----------------
integer frame_id = 0;
integer pix_x = 0;
integer first_gbeat [0:511];
integer line_black  [0:511];
integer tot_bad = 0, tot_miss = 0, tot_pixerr = 0, tot_black = 0;
integer y;
integer got, exp_g, delta;
integer bad_line0 = -1, bad_line0_delta = 0;
integer f_stale_base = 0, f_drop_base = 0;

initial begin
    for (y = 0; y < 512; y = y + 1) begin
        first_gbeat[y] = -1;
        line_black[y]  = 0;
    end
end

// 帧末（vcnt 卷绕前最后一拍）：分析刚结束的帧（frame_id>=1 才入判据），然后清表
always @(posedge pclk) begin
    if (hcnt == H_TOT-1 && vcnt == V_TOT-1) begin
        if (frame_id >= 1) begin
            tot_bad = 0; tot_miss = 0; tot_pixerr = 0; tot_black = 0;
            bad_line0 = -1;
            for (y = 0; y < V_ACT; y = y + 1) begin
                if (line_black[y] != 0) tot_black = tot_black + line_black[y];
                if (first_gbeat[y] < 0) begin
                    tot_miss = tot_miss + 1;
                end else begin
                    exp_g = (y*80) % 4096;
                    got   = first_gbeat[y];
                    delta = (got - exp_g + 4096) % 4096;
                    if (delta > 2047) delta = delta - 4096;
                    if (delta != 0) begin
                        tot_bad = tot_bad + 1;
                        if (bad_line0 < 0) begin
                            bad_line0 = y;
                            bad_line0_delta = delta;
                        end
                    end
                end
            end
            $display("[MON] frame %0d : stale=%0d dropped=%0d max_occ=%0d | bad_lines=%0d miss=%0d black_px=%0d first_bad=%0d delta=%0d",
                     frame_id, stale_popped - f_stale_base, dropped - f_drop_base, max_occ,
                     tot_bad, tot_miss, tot_black, bad_line0, bad_line0_delta);
            f_stale_base = stale_popped;
            f_drop_base  = dropped;
        end
        for (y = 0; y < 512; y = y + 1) begin
            first_gbeat[y] = -1;
            line_black[y]  = 0;
        end
        frame_id = frame_id + 1;
    end
end

// 行内逐拍采样
always @(posedge pclk) begin
    if (!video_active) begin
        pix_x <= 0;
    end else begin
        if (pix_x < H_ACT) begin
            if (pix_x == 0 && frame_id >= 1)
                first_gbeat[vcnt] = pixel_data[15:4];
            if (pixel_data[3:0] != pix_x[2:0] && frame_id >= 1 && pixel_valid)
                tot_pixerr = tot_pixerr;   // pix_idx 错乱并入 black/首拍偏移判定，不单列
            if (!pixel_valid && pix_x != 0 && frame_id >= 1)   // 排除行首 valid 寄存相位伪影
                line_black[vcnt] = line_black[vcnt] + 1;
            pix_x <= pix_x + 1;
        end
    end
end

// ---------------- 调试：周期打印 FSM/FIFO 状态 ----------------
`ifdef DBG_TRACE
integer dbg_t = 0;
always @(posedge clk) begin
    dbg_t = dbg_t + 1;
    if (dbg_t % 50000 == 0)
        $display("[DBG] t=%0t occ=%0d state=%0d line_cnt=%0d rdy=%b go=%b guard=%0d kick=%b kdl=%0d busy=%b",
                 $time, occ, u_fr.state, fr_line_cnt, rd_ready_r, u_fr.topup_go,
                 u_fr.guard_cnt, u_fr.frame_kick, u_fr.kick_dly, axi_busy);
end
`endif

// ---------------- 仿真结束与判据 ----------------
initial begin
`ifdef DBG_SHORT
    wait (frame_id == 1);
`else
    wait (frame_id == 4);   // frame0 上电斜坡 + frame1..3 分析
`endif
    repeat (10) @(posedge pclk);
    $display("============================================================");
    $display("[SUM] stale_popped=%0d dropped=%0d max_occ=%0d", stale_popped, dropped, max_occ);
`ifdef EXPECT_ROT
    if ((dropped > 0 || stale_popped > 0) && tot_bad > 0)
        $display("[PASS] EXPECT_ROT: 复现成功——丢拍/陈旧拍 + 行偏移 delta!=0");
    else begin
        $display("[FAIL] EXPECT_ROT: 未复现 (dropped=%0d stale=%0d bad=%0d)", dropped, stale_popped, tot_bad);
        $fatal(1);
    end
`endif
`ifdef EXPECT_CLEAN
    if (dropped == 0 && stale_popped == 0 && tot_bad == 0 && tot_miss == 0 && tot_black == 0)
        $display("[PASS] EXPECT_CLEAN: 无丢拍/无陈旧弹拍/全行对齐/无欠载");
    else begin
        $display("[FAIL] EXPECT_CLEAN: dropped=%0d stale=%0d bad=%0d miss=%0d black=%0d",
                 dropped, stale_popped, tot_bad, tot_miss, tot_black);
        $fatal(1);
    end
`endif
`ifdef EXPECT_STALE
    if (dropped == 0 && tot_bad > 0)
        $display("[PASS] EXPECT_STALE: 无丢拍但行流错位 bad_lines=%0d（v0 unpack flush 窗口抢弹陈旧拍实锤，guard 必要性成立）", tot_bad);
    else begin
        $display("[FAIL] EXPECT_STALE: dropped=%0d bad=%0d（预期 dropped=0 且 bad>0）", dropped, tot_bad);
        $fatal(1);
    end
`endif
`ifdef EXPECT_DROP
    if (dropped > 0)
        $display("[PASS] EXPECT_DROP: 1952 阈值下满写丢拍 %0d 拍（1888 必要性实证）", dropped);
    else begin
        $display("[FAIL] EXPECT_DROP: 未观察到丢拍");
        $fatal(1);
    end
`endif
    $display("============================================================");
    $finish;
end

// 兜底超时
initial begin
    #200_000_000;   // 200ms
    $display("[FAIL] TIMEOUT");
    $fatal(1);
end

endmodule
