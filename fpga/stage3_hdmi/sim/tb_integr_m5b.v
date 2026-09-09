// =============================================================================
// tb_integr_m5b.v — M5b 线 2 移植版 g2d 闭环回归
// 相对 tb_integr.v（阶段 2）的差异：
//   1. ui_clk 100MHz → 200MHz（与线 2 MIG ui_clk 一致）
//   2. MAXPKTS 240 → 900（4 帧，覆盖三 bank 轮转 0→1→2→0 回卷）
//   3. 新增帧首 bank 基址检查：期望 0x8C00_0000 + (frame_idx%3)*0x100000
//   4. 新增 capture_bank 序列检查：第 n 帧完成时 capture_bank == (n-1)%3
//   5. beats 转储 beats_m5b.txt —— 与阶段 2 版（tb_integr → beats_hex.txt）逐位 diff，
//      像素通路必须零差异（移植未动 Debayer/聚合/FIFO）
// =============================================================================
`timescale 1ns/1ps
module tb_integr_m5b;

reg pixel_clk = 0;
reg ui_clk = 0;
reg rst_n = 0;
always #4   pixel_clk = ~pixel_clk;   // 125MHz
always #2.5 ui_clk = ~ui_clk;         // 200MHz（线 2 MIG ui_clk）

// ---- parser 接口 ----
reg         rxd_pkt_done = 0;
reg         rxd_wr_en = 0;
reg  [31:0] rxd_wr_data = 0;
reg  [15:0] rxd_wr_byte_num = 0;
reg  [15:0] rxd_dst_port = 16'd5000;

wire [7:0]  pixel_data;
wire        pixel_valid;
wire        frame_start;
wire        frame_done;
wire [31:0] leader_pixel_format;
wire        pixel_format_valid;

gvsp_parser dut_parser (
    .clk               (pixel_clk),
    .rst_n             (rst_n),
    .rxd_pkt_done      (rxd_pkt_done),
    .rxd_wr_en         (rxd_wr_en),
    .rxd_wr_data       (rxd_wr_data),
    .rxd_wr_byte_num   (rxd_wr_byte_num),
    .rxd_dst_port      (rxd_dst_port),
    .pixel_data        (pixel_data),
    .pixel_valid       (pixel_valid),
    .frame_start       (frame_start),
    .frame_done        (frame_done),
    .leader_pixel_format(leader_pixel_format),
    .pixel_format_valid(pixel_format_valid),
    .format_mismatch   (),
    .leader_size_x     (),
    .leader_size_y     (),
    .block_id          (),
    .payload_pkt_cnt   (),
    .pkt_lost          (),
    .dbg_state         ()
);

// ---- adapter 接口 ----
wire        wr_start;
wire [31:0] wr_addr;
wire [31:0] wr_len;
wire [127:0] wr_fifo_data;
wire [1:0]  capture_bank;
wire        frame_done_out;
wire        rd_disable;
wire        frame_ready;
wire [18:0] dbg_pixel_cnt;
wire [8:0]  dbg_line_cnt;
wire        dbg_fifo_full;

reg         wr_fifo_re = 0;

gvsp_to_ddr_adapter dut_adapter (
    .pixel_clk         (pixel_clk),
    .pixel_rst_n       (rst_n),
    .pixel_data        (pixel_data),
    .pixel_valid       (pixel_valid),
    .frame_start       (frame_start),
    .frame_done        (frame_done),
    .pixel_format      (leader_pixel_format),
    .pixel_format_valid(pixel_format_valid),
    .ui_clk            (ui_clk),
    .ui_rst_n          (rst_n),
    .wr_idle           (1'b1),
    .wr_start          (wr_start),
    .wr_addr           (wr_addr),
    .wr_len            (wr_len),
    .wr_fifo_re        (wr_fifo_re),
    .wr_fifo_data      (wr_fifo_data),
    .capture_bank      (capture_bank),
    .frame_done_out    (frame_done_out),
    .rd_disable        (rd_disable),
    .frame_ready       (frame_ready),
    .frame_lost        (1'b0),   // P4-O4 端口（tb 早于该特性，钉 0=不丢包）
    .lost_frames       (),
    .dbg_pixel_cnt     (dbg_pixel_cnt),
    .dbg_line_cnt      (dbg_line_cnt),
    .dbg_fifo_full     (dbg_fifo_full),
    .dbg_state         (),
    .dbg_wr_data       ()
);

// =========================================================================
// AXI 写 stub（与 tb_integr 同）+ M5b bank 基址/轮转检查
// =========================================================================
integer stub_cnt = 0;
reg     stub_active = 0;
integer line_write_cnt = 0;
integer frame0_beat_cnt = 0;
integer beat_fd;
integer overflow_cnt = 0;
reg [31:0] prev_addr = 32'hFFFF_FFFF;
integer addr_err_cnt = 0;
integer base_err_cnt = 0;
integer bank_err_cnt = 0;
integer cur_frame_writes = 0;
integer frame_done_cnt = 0;
integer frame_idx = 0;          // 当前正在写的帧序号（0 起）
reg [31:0] expect_base;

always @(posedge ui_clk) begin
    wr_fifo_re <= 1'b0;
    if (dbg_fifo_full) overflow_cnt = overflow_cnt + 1;

    if (wr_start) begin
        if (cur_frame_writes == 0) begin
            // 帧首：检查 bank 基址 = 0x8C00_0000 + (frame_idx%3)*0x100000
            expect_base = 32'h8C00_0000 + ((frame_idx % 3) << 20);
            if (wr_addr != expect_base) begin
                $display("BASE_ERR frame=%0d addr=%08h expect=%08h",
                         frame_idx, wr_addr, expect_base);
                base_err_cnt = base_err_cnt + 1;
            end
        end else if (wr_addr != prev_addr + 32'd1280) begin
            $display("ADDR_ERR frame=%0d line=%0d addr=%08h prev=%08h",
                     frame_idx, cur_frame_writes, wr_addr, prev_addr);
            addr_err_cnt = addr_err_cnt + 1;
        end
        prev_addr <= wr_addr;
        cur_frame_writes = cur_frame_writes + 1;
        line_write_cnt = line_write_cnt + 1;
        stub_active <= 1'b1;
        stub_cnt <= 0;
        if (cur_frame_writes == 1 || cur_frame_writes == 480) begin
            $display("WR_START frame=%0d line=%0d addr=%08h len=%0d t=%0t",
                     frame_idx, cur_frame_writes - 1, wr_addr, wr_len, $time);
            $fflush;
        end
    end else if (stub_active) begin
        wr_fifo_re <= 1'b1;
        if (stub_cnt == 79)
            stub_active <= 1'b0;
        else
            stub_cnt <= stub_cnt + 1;
    end

    // 转储第0帧 (前 38400 个 beat)
    if (wr_fifo_re && frame0_beat_cnt < 38400 && line_write_cnt <= 480) begin
        $fwrite(beat_fd, "%032x\n", wr_fifo_data);
        frame0_beat_cnt = frame0_beat_cnt + 1;
    end
end

// frame_done_out / bank 序列监视：第 n 帧完成时 capture_bank 应 == (n-1)%3
always @(posedge ui_clk) begin
    if (frame_done_out) begin
        frame_done_cnt = frame_done_cnt + 1;
        if (capture_bank !== ((frame_done_cnt - 1) % 3)) begin
            $display("BANK_ERR done#%0d capture_bank=%0d expect=%0d",
                     frame_done_cnt, capture_bank, (frame_done_cnt - 1) % 3);
            bank_err_cnt = bank_err_cnt + 1;
        end
        $display("FRAME_DONE_OUT #%0d capture_bank=%0d lines_this_frame=%0d ovfl=%0d t=%0t",
                 frame_done_cnt, capture_bank, cur_frame_writes, overflow_cnt, $time);
        $fflush;
        cur_frame_writes = 0;
        frame_idx = frame_idx + 1;
    end
end

// FIFO full 诊断 (pixel_clk 域)
integer drop_cnt = 0;
integer full_events = 0;
reg full_d1 = 0;
always @(posedge pixel_clk) begin
    full_d1 <= dbg_fifo_full;
    if (pixel_valid && dbg_fifo_full) drop_cnt = drop_cnt + 1;
    if (dbg_fifo_full && !full_d1) begin
        full_events = full_events + 1;
        if (full_events <= 5)
            $display("FIFO_FULL_EDGE #%0d t=%0t", full_events, $time);
    end
end

// =========================================================================
// 激励: 真实 GVSP 包, 900 包 ≈ 4 帧 (223 包/帧), 包间隔 1200 拍
// =========================================================================
localparam MAXW = 2600000;
localparam MAXP = 9000;
reg [31:0] words [0:MAXW-1];
reg [15:0] pktw  [0:MAXP-1];

integer MAXPKTS = 900;
integer wi, pi, wcnt;

initial begin
    $readmemh("tb_words.mem", words);
    $readmemh("tb_pkts.mem", pktw);
    beat_fd = $fopen("beats_m5b.txt", "w");

    rst_n = 0;
    repeat (20) @(negedge pixel_clk);
    rst_n = 1;
    repeat (20) @(negedge pixel_clk);

    wi = 0;
    for (pi = 0; pi < MAXPKTS; pi = pi + 1) begin
        for (wcnt = 0; wcnt < pktw[pi]; wcnt = wcnt + 1) begin
            @(negedge pixel_clk);
            rxd_wr_en   = 1;
            rxd_wr_data = words[wi];
            if (wcnt == pktw[pi] - 1) begin
                rxd_pkt_done    = 1;
                rxd_wr_byte_num = pktw[pi] * 4;
            end
            @(negedge pixel_clk);
            rxd_wr_en   = 0;
            rxd_pkt_done = 0;
            rxd_wr_data = 0;
            repeat (2) @(negedge pixel_clk);
            wi = wi + 1;
        end
        repeat (1200) @(negedge pixel_clk);
    end

    // 等待最后一帧写完
    repeat (100000) @(negedge ui_clk);

    $display("SIM_END line_writes=%0d frame_dones=%0d beats_dumped=%0d ovfl=%0d addr_errs=%0d base_errs=%0d bank_errs=%0d drops=%0d full_events=%0d",
             line_write_cnt, frame_done_cnt, frame0_beat_cnt, overflow_cnt,
             addr_err_cnt, base_err_cnt, bank_err_cnt, drop_cnt, full_events);
    $fclose(beat_fd);
    $finish;
end

// 看门狗
initial begin
    #200_000_000;
    $display("SIM_WATCHDOG_TIMEOUT line_writes=%0d frame_dones=%0d beats=%0d ovfl=%0d",
             line_write_cnt, frame_done_cnt, frame0_beat_cnt, overflow_cnt);
    $finish;
end

endmodule
