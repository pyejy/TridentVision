// =============================================================================
// gvsp_to_ddr_adapter.v
// 功能: GVSP 像素流 → DDR3 帧缓冲写入控制器
// 架构:
//   1. async FIFO_8bit: pixel_clk(125MHz) → ui_clk(~100MHz)
//   2. Mono8→RGB565 转换器
//   3. beat_aggregator: 8×16-bit → 128-bit beat
//   4. line_fifo: 128-bit 宽, 缓存整行 beats (80 beats/行)
//   5. axi_write_ctrl: 从 line_fifo 突发写一整行到 DDR
// 特性:
//   - 双缓冲: bank 0/1 自动切换
//   - 行对齐: 每行 80 beats = 1280 bytes
//   - frame_ready 信号: 帧写完后拉高, 供 frame_reader 使用
// =============================================================================
module gvsp_to_ddr_adapter (
    // 像素输入域 (125MHz)
    input  wire        pixel_clk,
    input  wire        pixel_rst_n,
    input  wire [7:0]  pixel_data,
    input  wire        pixel_valid,
    input  wire        frame_start,
    input  wire        frame_done,
    input  wire [31:0] pixel_format,       // 来自 GVSP Leader (pixel_clk域)
    input  wire        pixel_format_valid, // pixel_format 有效脉冲

    // AXI/MIG 域 (~100MHz)
    input  wire        ui_clk,
    input  wire        ui_rst_n,

    // AXI Master Write 控制
    input  wire        wr_idle,
    output reg         wr_start,
    output reg  [31:0] wr_addr,
    output reg  [31:0] wr_len,

    // AXI Master Write FIFO 数据
    input  wire        wr_fifo_re,
    output wire [127:0] wr_fifo_data,

    // 帧管理
    output reg  [1:0]  capture_bank,
    output reg         frame_done_out,
    output reg         rd_disable,
    output reg         frame_ready,

    // P4-O4: 帧级丢包粘滞（gvsp_parser，pixel_clk 域 level，整帧稳定）
    input  wire        frame_lost,
    // P4-O4: 丢包作废帧计数（ui_clk 域，供 dbg 读出）
    output reg  [7:0]  lost_frames,

    // 调试
    output reg  [18:0] dbg_pixel_cnt,
    output reg  [8:0]  dbg_line_cnt,
    output wire        dbg_fifo_full,
    output reg  [3:0]  dbg_state,
    output wire [31:0] dbg_wr_data
);

// =========================================================================
// 帧参数
// =========================================================================
localparam FRAME_W         = 640;
localparam FRAME_H         = 480;
localparam BYTES_PER_PIXEL = 2;           // RGB565
localparam PIXELS_PER_BEAT = 8;           // 128-bit / 16-bit
localparam BEATS_PER_LINE  = 80;          // 640 / 8
localparam BYTES_PER_LINE  = FRAME_W * BYTES_PER_PIXEL;
localparam BEATS_PER_FRAME = FRAME_H * BEATS_PER_LINE;  // 38400
// M5b 线 2 移植：bank 基址搬到 MB 地址地图的相机区（0x8C00_0000 起，1MB 间隔）
// 三 bank 轮转：相机写 k / 显示读 k-1 / MB 画框+裁剪喂引擎 k-1（见 accel/M5_DESIGN.md）
localparam FRAME0_ADDR     = 32'h8C00_0000;
localparam FRAME1_ADDR     = 32'h8C10_0000;
localparam FRAME2_ADDR     = 32'h8C20_0000;

// =========================================================================
// 跨时钟域: frame_start/frame_done (pixel_clk → ui_clk)
// 脉冲在 125MHz 域仅 8ns, ui_clk(~100MHz) 直接采样可能整拍漏采,
// 采用 toggle 法: 快域脉冲翻转电平, 慢域同步后异或边沿检测 — 任意宽度不丢
// =========================================================================
reg fs_tog_pix, fd_tog_pix;
always @(posedge pixel_clk or negedge pixel_rst_n) begin
    if (!pixel_rst_n) begin
        fs_tog_pix <= 1'b0;
        fd_tog_pix <= 1'b0;
    end else begin
        if (frame_start) fs_tog_pix <= ~fs_tog_pix;
        if (frame_done)  fd_tog_pix <= ~fd_tog_pix;
    end
end

reg fs_d1, fs_d2, fs_d3;
reg fd_d1, fd_d2, fd_d3;
always @(posedge ui_clk or negedge ui_rst_n) begin
    if (!ui_rst_n) begin
        fs_d1 <= 1'b0; fs_d2 <= 1'b0; fs_d3 <= 1'b0;
        fd_d1 <= 1'b0; fd_d2 <= 1'b0; fd_d3 <= 1'b0;
    end else begin
        fs_d1 <= fs_tog_pix; fs_d2 <= fs_d1; fs_d3 <= fs_d2;
        fd_d1 <= fd_tog_pix; fd_d2 <= fd_d1; fd_d3 <= fd_d2;
    end
end
wire frame_start_sync = fs_d2 ^ fs_d3;
wire frame_done_sync  = fd_d2 ^ fd_d3;

// P4-O4: frame_lost (pixel_clk 域 level，整帧稳定) → ui_clk 2 级同步。
// level 信号且帧时长 >> 同步延迟，S_DONE 采样时必然已稳定，无需 toggle。
reg fl_d1, fl_d2;
always @(posedge ui_clk or negedge ui_rst_n) begin
    if (!ui_rst_n) begin fl_d1 <= 1'b0; fl_d2 <= 1'b0; end
    else begin fl_d1 <= frame_lost; fl_d2 <= fl_d1; end
end

// pixel_format 跨时钟域同步 (pixel_clk → ui_clk)
// pixel_format 是 32-bit, 用 2级同步 + valid 脉冲
reg [31:0] pixel_format_sync;
reg        pf_valid_d1, pf_valid_d2, pf_valid_d3;
always @(posedge ui_clk or negedge ui_rst_n) begin
    if (!ui_rst_n) begin
        pixel_format_sync <= 32'd0;
        pf_valid_d1 <= 1'b0; pf_valid_d2 <= 1'b0; pf_valid_d3 <= 1'b0;
    end else begin
        pf_valid_d1 <= pixel_format_valid;
        pf_valid_d2 <= pf_valid_d1;
        pf_valid_d3 <= pf_valid_d2;
        if (pf_valid_d2 && !pf_valid_d3) begin
            pixel_format_sync <= pixel_format;
        end
    end
end
wire pixel_format_valid_sync = pf_valid_d2 && !pf_valid_d3;

// GVSP Pixel Format 定义
localparam PF_MONO8    = 32'h01080001;
localparam PF_BAYGR8   = 32'h01080008;
localparam PF_BAYRG8   = 32'h01080009;  // Bayer RG 8-bit (摄像头实际格式, 已实测确认)
localparam PF_BAYGB8   = 32'h0108000A;
localparam PF_BAYBG8   = 32'h0108000B;

// =========================================================================
// 第一段: 像素异步 FIFO (8-bit, pixel_clk → ui_clk)
// 标准 Gray 码双时钟 FIFO (async_fifo.v), §33 改同步读（标准读语义）:
//   rd_en 弹出后下一拍 dout 有效，消费侧用 pop_d1 流水配对（见下）。
// 深度 1024: 单包突发峰值占用 ~273B (8ns填入/读出更快), 裕量充足
// =========================================================================
wire [7:0]  pfifo_dout;
wire        pfifo_empty;
wire        pfifo_full;
reg         pfifo_rd_en;

async_fifo #(
    .DW (8),
    .AW (10)
) u_pixel_fifo (
    .wr_clk  (pixel_clk),
    .wr_rst_n(pixel_rst_n),
    .wr_en   (pixel_valid),
    .din     (pixel_data),
    .full    (pfifo_full),
    .rd_clk  (ui_clk),
    .rd_rst_n(ui_rst_n),
    .rd_en   (pfifo_rd_en),
    .dout    (pfifo_dout),
    .empty   (pfifo_empty)
);

assign dbg_fifo_full = pfifo_full;

// =========================================================================
// 第二段: ui_clk 域 — Bayer Debayer(去马赛克) + beat 聚合 + line_fifo
// 2026-07-19 阶段3: 替换原灰度直通。算法与 PC 端 grab_one_frame.py 盒式去马赛克一致:
//   每对相邻像素 (2k,2k+1) 共享一个 RGB, 水平 2 倍复制, 垂直每行与上一行配对。
//   行缓存 640x8 分布式 RAM 存上一行 Bayer。
// 相位注意: Leader 声明 BayerRG8(0x01080009), 但上板实测红色物体呈青色
//   (偶数行出蓝+奇数行出绿的隔行混合特征) —— 相机疑似开了垂直翻转,
//   有效相位为 GBRG (line0=GBGB, line1=RGRG), 公式按 GBRG 实现。
//   若后续验证仍有偏差, 备选相位: GRBG(水平翻转)/BGGR(双翻转), 改 db_r8/db_b8 即可。
// 状态机 3 拍一轮: SA 收偶数列(不输出) → SB 收奇数列+算RGB+出第一份 → SC 出第二份。
// 峰值吞吐 2像素/3拍 ≈ 66Mpx/s @100MHz, 相机满帧率 265fps 仅 81Mpx/s 以下, 裕量足够。
// =========================================================================

// 当前像素格式寄存器 (ui_clk 域, 保留供观测/未来格式分支)
reg [31:0] cur_pixel_format;

// ---- Debayer 引擎 ----
localparam DB_SA = 2'd0;   // 收偶数列像素
localparam DB_SB = 2'd1;   // 收奇数列像素, 计算并出第一份 RGB
localparam DB_SC = 2'd2;   // 不出不取, 发第二份 RGB

reg [7:0]  line_buf [0:639];  // 上一行 Bayer 行缓存 (分布式RAM, 异步读)
reg [9:0]  db_x;              // 当前列 0..639
reg        db_line_odd;       // 行奇偶: 0=偶数行(RG), 1=奇数行(GB)
reg [7:0]  db_v_d1;           // P(x-1, y)   上一列当前行像素
reg [7:0]  db_pv_d1;          // P(x-1, y-1) 上一列上一行像素
reg [1:0]  db_state;
reg [15:0] db_pair_rgb;       // SB 算出的 RGB565, SC 再发一次
reg [15:0] db_out_pix;
reg        db_out_valid;

// P(x, y-1): 行缓存异步读 (同拍可得, 分布式 RAM)
// §33：地址改用 pop_x（弹出当拍锁存的列），与 T+1 到达的像素严格配对
wire [7:0] db_pv_p = line_buf[pop_x];

// §33 弹出现场锁存：pop 当拍（T）锁存上下文，数据 T+1 到达后按现场配对
reg        pop_d1;        // T 拍有弹出
reg [1:0]  pop_state;     // 弹出时的 Debayer 状态 (SA/SB)
reg [9:0]  pop_x;         // 弹出时的列
reg        pop_odd;       // 弹出时的行奇偶
reg        sc_emit_d1;    // SB 捕获后一拍发第二份拷贝

// GBRG 盒式合成 (仅 SB 捕获拍使用; 上下文一律取 pop_* 弹出现场):
//   偶数行(GBGB): R=P(x-1,y-1), G=(P(x-1,y)+P(x,y-1))/2, B=P(x,y)
//   奇数行(RGRG): R=P(x-1,y),   G=(P(x,y)+P(x-1,y-1))/2, B=P(x,y-1)
wire [8:0] db_g_sum = pop_odd ? (pfifo_dout + db_pv_d1) : (db_v_d1 + db_pv_p);
wire [7:0] db_r8    = pop_odd ? db_v_d1  : db_pv_d1;
wire [7:0] db_g8    = db_g_sum[8:1];
wire [7:0] db_b8    = pop_odd ? db_pv_p  : pfifo_dout;
wire [15:0] db_rgb565 = {db_r8[7:3], db_g8[7:2], db_b8[7:3]};

// 同拍弹出: 弹出条件组合驱动 rd_en, SC 拍不取数（§33 同步读后数据 T+1 有效）
wire db_pop = !pfifo_empty && !line_fifo_full && (db_state != DB_SC);
always @(*) pfifo_rd_en = db_pop;

// 聚合器状态
reg [15:0] agg_shift [0:7];
reg [2:0]  agg_idx;
reg        agg_beat_ready;
reg [127:0] agg_beat_data;

// line_fifo: 128-bit 宽, 深度 128 (足够 2 行)
// 使用 Block RAM 实现
reg [127:0] line_mem [0:127];
reg [6:0]   line_wr_ptr, line_rd_ptr;
reg [7:0]   line_cnt_fifo;
wire        line_fifo_full  = (line_cnt_fifo >= 8'd120);  // 留 margin
wire        line_fifo_empty = (line_cnt_fifo == 8'd0);
wire [127:0] line_fifo_dout = line_mem[line_rd_ptr];

assign wr_fifo_data = line_fifo_dout;
// 观测写入 DDR 的实际数据内容 (每 beat 前 2 个像素, 供 ILA 探针)
assign dbg_wr_data  = line_fifo_dout[31:0];

// 聚合 + 写入 line_fifo
always @(posedge ui_clk or negedge ui_rst_n) begin
    if (!ui_rst_n) begin
        agg_idx      <= 3'd0;
        agg_beat_ready <= 1'b0;
        line_wr_ptr  <= 7'd0;
        line_rd_ptr  <= 7'd0;
        line_cnt_fifo<= 8'd0;
        dbg_pixel_cnt<= 19'd0;
        db_x         <= 10'd0;
        db_line_odd  <= 1'b0;
        db_v_d1      <= 8'd0;
        db_pv_d1     <= 8'd0;
        db_state     <= DB_SA;
        db_pair_rgb  <= 16'd0;
        db_out_pix   <= 16'd0;
        db_out_valid <= 1'b0;
        pop_d1       <= 1'b0;   // §33
        pop_state    <= DB_SA;  // §33
        pop_x        <= 10'd0;  // §33
        pop_odd      <= 1'b0;   // §33
        sc_emit_d1   <= 1'b0;   // §33
    end else begin
        agg_beat_ready <= 1'b0;
        db_out_valid   <= 1'b0;
        pop_d1         <= 1'b0;
        sc_emit_d1     <= 1'b0;

        // frame_start 复位 + pixel_format 更新
        if (frame_start_sync) begin
            dbg_pixel_cnt <= 19'd0;
            agg_idx       <= 3'd0;
            db_x          <= 10'd0;
            db_line_odd   <= 1'b0;
            db_state      <= DB_SA;
            pop_d1        <= 1'b0;   // §33：清弹出流水，防上帧残弹污染新帧首列
            sc_emit_d1    <= 1'b0;
        end
        if (pixel_format_valid_sync) begin
            cur_pixel_format <= pixel_format_sync;
        end

        // ---- Debayer 控制面（弹出当拍推进，与 FWFT 版逐拍一致） ----
        // SA: 收偶数列 → SB: 收奇数列 → SC: 不取数；弹出节奏 2/3 拍不变
        if (db_pop) begin
            if (db_state == DB_SA) begin
                db_x     <= db_x + 1'b1;
                db_state <= DB_SB;
            end else begin // DB_SB (DB_SC 时 db_pop=0 不会进入)
                if (db_x == 10'd639) begin      // 行尾: 回卷列, 翻转行奇偶
                    db_x        <= 10'd0;
                    db_line_odd <= ~db_line_odd;
                end else begin
                    db_x <= db_x + 1'b1;
                end
                db_state <= DB_SC;
            end
        end else if (db_state == DB_SC) begin
            db_state <= DB_SA;
        end

        // ---- §33 弹出现场锁存（T 拍弹出 → T+1 数据到达后按现场配对） ----
        if (db_pop) begin
            pop_d1    <= 1'b1;
            pop_state <= db_state;
            pop_x     <= db_x;
            pop_odd   <= db_line_odd;
        end
        if (pop_d1 && pop_state == DB_SB)
            sc_emit_d1 <= 1'b1;

        // ---- §33 数据面（pop_d1 拍：pfifo_dout 此刻为被弹字，BRAM 同步读） ----
        if (pop_d1) begin
            dbg_pixel_cnt      <= dbg_pixel_cnt + 1'b1;
            line_buf[pop_x]    <= pfifo_dout;   // 写行缓存供下一行读（同边沿读旧值，与原语义一致）
            if (pop_state == DB_SA) begin
                db_v_d1  <= pfifo_dout;
                db_pv_d1 <= db_pv_p;
            end else begin // DB_SB
                db_pair_rgb  <= db_rgb565;
                db_out_pix   <= db_rgb565;
                db_out_valid <= 1'b1;
            end
        end
        // SC 第二份拷贝：原 SC 拍发，§33 顺延一拍（db_pair_rgb 上一拍才寄存）
        if (sc_emit_d1) begin
            db_out_pix   <= db_pair_rgb;
            db_out_valid <= 1'b1;
        end

        // ---- 聚合 debayer 输出的 RGB565 像素 → 128-bit beat ----
        if (db_out_valid) begin
            agg_shift[agg_idx] <= db_out_pix;
            agg_idx <= agg_idx + 1'b1;
            if (agg_idx == 3'd7) begin
                agg_beat_data <= {
                    db_out_pix,
                    agg_shift[6], agg_shift[5], agg_shift[4],
                    agg_shift[3], agg_shift[2], agg_shift[1], agg_shift[0]
                };
                agg_beat_ready <= 1'b1;
                agg_idx <= 3'd0;
            end
        end

        // beat 写入 line_fifo (计数见下方净额结算)
        if (agg_beat_ready) begin
            line_mem[line_wr_ptr] <= agg_beat_data;
            line_wr_ptr <= line_wr_ptr + 1'b1;
        end

        // AXI 读 line_fifo (计数见下方净额结算)
        if (wr_fifo_re && !line_fifo_empty) begin
            line_rd_ptr <= line_rd_ptr + 1'b1;
        end

        // line_cnt_fifo 净额结算: 同拍读写时计数不变,
        // 拆成两个自增/自减会被后赋值覆盖导致计数漂移 (致命 bug 已修复)
        case ({agg_beat_ready, (wr_fifo_re && !line_fifo_empty)})
            2'b10:   line_cnt_fifo <= line_cnt_fifo + 1'b1;
            2'b01:   line_cnt_fifo <= line_cnt_fifo - 1'b1;
            default: line_cnt_fifo <= line_cnt_fifo;
        endcase
    end
end

// =========================================================================
// 第三段: AXI Master Write 控制状态机
// =========================================================================

localparam S_IDLE     = 3'd0;
localparam S_WAIT_LINE= 3'd1;  // 等待 line_fifo 有一行数据
localparam S_TRIG     = 3'd2;  // 发起 wr_start
localparam S_WRITING  = 3'd3;  // AXI 正在写
localparam S_CHECK    = 3'd4;  // 检查帧完成
localparam S_DONE     = 3'd5;  // 帧完成
localparam S_PAUSE    = 3'd6;  // 帧间等待

(* INIT = "3'b000" *) reg [2:0] wstate;
reg [6:0]  line_beat_cnt;   // 当前行已写 beat 数
reg [8:0]  cur_line;        // 当前行号 0-479
reg [1:0]  cur_bank;        // 当前写入缓冲
reg [15:0] done_cnt;        // 帧间等待计数器

initial wstate = S_IDLE;

always @(posedge ui_clk or negedge ui_rst_n) begin
    if (!ui_rst_n) begin
        wstate        <= S_IDLE;
        wr_start      <= 1'b0;
        wr_addr       <= 32'd0;
        wr_len        <= 32'd0;
        capture_bank  <= 2'd0;
        frame_done_out<= 1'b0;
        rd_disable    <= 1'b0;
        frame_ready   <= 1'b0;
        line_beat_cnt <= 7'd0;
        cur_line      <= 9'd0;
        cur_bank      <= 2'd0;
        done_cnt      <= 16'd0;
        lost_frames   <= 8'd0;
        dbg_line_cnt  <= 9'd0;
        dbg_state     <= 4'd0;
    end else begin
        wr_start       <= 1'b0;
        frame_done_out <= 1'b0;
        dbg_state      <= {1'b0, wstate};

        case (wstate)
            S_IDLE: begin
                cur_line     <= 9'd0;
                line_beat_cnt<= 7'd0;
                rd_disable   <= 1'b1;   // 写期间禁止读
                frame_ready  <= 1'b0;
                done_cnt     <= 16'd0;
                if (frame_start_sync) begin
                    wstate <= S_WAIT_LINE;
                end
            end

            S_WAIT_LINE: begin
                rd_disable <= 1'b1;
                // 等待 line_fifo 中有足够数据 (>= BEATS_PER_LINE)
                // 或者 frame_done 到来
                if (frame_done_sync) begin
                    wstate <= S_DONE;
                end else if (line_cnt_fifo >= BEATS_PER_LINE) begin
                    wstate <= S_TRIG;
                end
            end

            S_TRIG: begin
                rd_disable <= 1'b1;
                if (wr_idle) begin
                    wr_start <= 1'b1;
                    wr_addr  <= (cur_bank == 2'd0) ? FRAME0_ADDR + (cur_line * BYTES_PER_LINE) :
                                (cur_bank == 2'd1) ? FRAME1_ADDR + (cur_line * BYTES_PER_LINE)
                                                   : FRAME2_ADDR + (cur_line * BYTES_PER_LINE);
                    wr_len   <= BEATS_PER_LINE;
                    wstate   <= S_WRITING;
                end
            end

            S_WRITING: begin
                rd_disable <= 1'b1;
                // 等待 AXI 写完成
                // 简化: 使用 line_beat_cnt 计数 wr_fifo_re
                if (wr_fifo_re) begin
                    line_beat_cnt <= line_beat_cnt + 1'b1;
                    if (line_beat_cnt == BEATS_PER_LINE - 1) begin
                        wstate <= S_CHECK;
                    end
                end
            end

            S_CHECK: begin
                rd_disable <= 1'b1;
                if (cur_line < FRAME_H - 1) begin
                    cur_line <= cur_line + 1'b1;
                    line_beat_cnt <= 7'd0;
                    wstate <= S_WAIT_LINE;
                end else begin
                    wstate <= S_DONE;
                end
            end

            S_DONE: begin
                // P4-O4：本帧有 GVSP 丢包（fl_d2）→ 整帧作废：不翻 capture_bank
                // （显示停留上一好帧）、不推进 cur_bank（下一帧重写本 bank 自愈）、
                // 不上报 frame_done_out；lost_frames 计数供 JTAG 读出。
                if (!fl_d2) begin
                    capture_bank   <= cur_bank;
                    frame_done_out <= 1'b1;
                    // M5b：2 bank ping-pong → 3 bank 轮转（0→1→2→0）
                    cur_bank       <= (cur_bank == 2'd2) ? 2'd0 : cur_bank + 2'd1;
                end else begin
                    lost_frames    <= lost_frames + 1'b1;
                end
                frame_ready    <= 1'b1;
                rd_disable     <= 1'b0;
                wstate         <= S_PAUSE;
            end

            S_PAUSE: begin
                rd_disable  <= 1'b0;
                frame_ready <= 1'b1;
                done_cnt    <= done_cnt + 1'b1;
                // 等待下一帧开始; 行号必须归零 (否则新帧从 cur_line=479 开始,
                // 首行地址错且当帧即"完成" — 实测仿真发现此 bug)
                if (frame_start_sync) begin
                    cur_line      <= 9'd0;
                    line_beat_cnt <= 7'd0;
                    wstate <= S_WAIT_LINE;
                end
            end

            default: wstate <= S_IDLE;
        endcase

        dbg_line_cnt <= cur_line;
    end
end

endmodule
