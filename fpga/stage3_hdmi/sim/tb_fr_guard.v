// =============================================================================
// tb_fr_guard.v — P5 topup 复位恢复窗口门控验证（v2，绝对时间记账）
//   A: GUARD=0,  SW=47 → 复现 P4 bug：topup 立即发起、首行写入被吞
//   B: GUARD=48, SW=47 → 窗内仅 kick 一读（nf+50），全部行 80/80 落地
//   C: GUARD=64, SW=47 → kick 不受门控仍在 nf+50；topup 不在窗内发起
//   D: GUARD=48, SW=0  → 无吞写时行为与地址顺序不变（门控不伤正常路径）
// =============================================================================
`timescale 1ns/1ps

module tb;
  localparam LAT = 29;          // rd_start → 首数据拍数（M4D 实测）
  localparam BEATS = 80;

  reg clk = 0, rst_n = 0;
  always #10 clk = ~clk;

  wire        rd_start;
  wire [31:0] rd_addr;
  wire [31:0] rd_len;
  reg         rd_ready = 1;
  reg         rd_done = 0;
  reg         rd_fifo_we = 0;
  reg  [127:0] rd_fifo_data = 0;
  wire [127:0] line_wr_data;
  wire        line_wr_en;
  reg         line_fifo_full = 0;
  wire [11:0] line_fifo_count;
  reg  [7:0]  topup_guard = 0;
  wire [2:0]  dbg_state;
  wire [5:0]  dbg_kick_dly;
  wire [7:0]  dbg_guard_cnt;
  wire [8:0]  line_cnt;
  reg         next_frame = 0;

  frame_reader dut (
    .ui_clk(clk), .ui_rst_n(rst_n),
    .next_line_req(1'b0),
    .rd_ready(rd_ready), .rd_start(rd_start), .rd_addr(rd_addr), .rd_len(rd_len),
    .rd_done(rd_done), .rd_fifo_we(rd_fifo_we), .rd_fifo_data(rd_fifo_data),
    .line_wr_data(line_wr_data), .line_wr_en(line_wr_en),
    .line_fifo_full(line_fifo_full), .line_fifo_count(line_fifo_count),
    .topup_guard(topup_guard),
    .dbg_state(dbg_state), .dbg_kick_dly(dbg_kick_dly), .dbg_guard_cnt(dbg_guard_cnt),
    .display_bank(2'd0), .line_cnt(line_cnt),
    .rd_disable(1'b0), .frame_ready(1'b1), .next_frame(next_frame)
  );

  // ---- 绝对时间记账 ----
  integer nf_time = 0;          // 最近一次 next_frame 的 $time
  integer cur_rd = -1;          // 当前读序号
  integer n_start = 0;
  integer st_tick  [0:63];      // rd_start 相对 nf 的拍
  integer st_addr  [0:63];
  integer land     [0:63];
  integer lost_total = 0;
  integer swallow_end = -1;     // 相对 nf 的恢复窗末拍（含），<0 不吞
  integer k;
  initial for (k = 0; k < 64; k = k + 1) land[k] = 0;

  // ---- AXI 读 stub + FIFO 吞写模型（同一块内，免跨块竞态） ----
  integer lat_cnt = -1, beat_out = 0;
  reg busy = 0;
  reg [11:0] cnt = 0;
  assign line_fifo_count = cnt;
  integer rel;                  // 当前拍相对 nf 的拍数

  always @(posedge clk) begin
    rel = ($time - nf_time) / 20;
    rd_done <= 0;
    // -- 记录 next_frame --
    if (next_frame) begin
      nf_time = $time;
      cnt <= 0;
    end else if (line_wr_en) begin
      if (swallow_end >= 0 && rel <= swallow_end)
        lost_total = lost_total + 1;                 // 恢复窗内写入被吞
      else begin
        cnt <= cnt + 1;
        if (cur_rd >= 0) land[cur_rd] = land[cur_rd] + 1;
      end
    end
    // -- 读发起 --
    if (rd_start && !busy) begin
      busy <= 1; lat_cnt <= 0; beat_out <= 0;
      cur_rd = cur_rd + 1;
      st_tick[n_start] = rel; st_addr[n_start] = rd_addr; n_start = n_start + 1;
    end
    // -- 数据吐送 --
    if (busy) begin
      if (lat_cnt < LAT) lat_cnt <= lat_cnt + 1;
      else if (beat_out < BEATS) begin
        rd_fifo_we   <= 1;
        rd_fifo_data <= {96'd0, cur_rd[15:0], beat_out[15:0]};
        beat_out     <= beat_out + 1;
      end else begin
        rd_fifo_we <= 0; rd_done <= 1; busy <= 0;
      end
    end
    if (rd_fifo_we && beat_out >= BEATS) rd_fifo_we <= 0;
  end

  integer errors = 0;
  task check(input cond, input [639:0] name);
    begin
      if (cond) $display("  PASS: %0s", name);
      else begin $display("  FAIL: %0s", name); errors = errors + 1; end
    end
  endtask

  task do_reset;
    integer j;
    begin
      rst_n = 0; next_frame = 0; busy = 0; lat_cnt = -1; beat_out = 0; rd_fifo_we = 0;
      cnt = 0; n_start = 0; cur_rd = -1; lost_total = 0; swallow_end = -1; nf_time = 0;
      for (j = 0; j < 64; j = j + 1) land[j] = 0;
      repeat (5) @(posedge clk); #1 rst_n = 1;
    end
  endtask

  task pulse_nf;
    begin
      @(posedge clk); #1 next_frame = 1;
      @(posedge clk); #1 next_frame = 0; nf_time = $time;
    end
  endtask

  integer i, v, bad;
  initial begin
    // ================= A：GUARD=0，SW=47（复现 P4 bug） =================
    $display("=== A: GUARD=0, swallow=47 (bug repro) ===");
    do_reset; topup_guard = 0; pulse_nf; swallow_end = 47;
    repeat (400) @(posedge clk);
    check(n_start >= 1, "A: read issued");
    check(st_tick[0] <= 8, "A: first read immediate (tick<=8, topup ungated)");
    check(lost_total > 0, "A: writes swallowed (corruption repro)");
    $display("  info A: first=%0d land0=%0d lost=%0d", st_tick[0], land[0], lost_total);

    // ================= B：GUARD=48，SW=47（修复验证） =================
    $display("=== B: GUARD=48, swallow=47 (fix) ===");
    do_reset; topup_guard = 8'd48; pulse_nf; swallow_end = 47;
    repeat (700) @(posedge clk);
    check(n_start >= 2, "B: kick + topup reads issued");
    check(st_tick[0] >= 46 && st_tick[0] <= 54, "B: kick first read ~nf+50");
    check(st_addr[0] == 32'h8C00_0000, "B: kick reads line 0 addr");
    v = 0;
    for (i = 1; i < n_start; i = i + 1)
      if (st_tick[i] < 46) v = 1;
    check(v == 0, "B: no non-kick read inside recovery window");
    bad = 0;
    for (i = 0; i < n_start-1; i = i + 1)
      if (land[i] != 80) bad = bad + 1;
    check(bad == 0, "B: all reads land 80/80 (no corruption)");
    check(st_addr[1] == 32'h8C00_0000 + 1280, "B: second read = line 1 addr");
    $display("  info B: starts=%0d t0=%0d t1=%0d land0=%0d land1=%0d lost=%0d",
             n_start, st_tick[0], st_tick[1], land[0], land[1], lost_total);

    // ================= C：GUARD=64，SW=47（kick 独立） =================
    $display("=== C: GUARD=64, swallow=47 (kick independent) ===");
    do_reset; topup_guard = 8'd64; pulse_nf; swallow_end = 47;
    repeat (300) @(posedge clk);
    check(st_tick[0] >= 46 && st_tick[0] <= 54, "C: kick still ~nf+50 (not blocked)");
    v = 0;
    for (i = 1; i < n_start; i = i + 1)
      if (st_tick[i] < 66) v = 1;
    check(v == 0, "C: no topup read before guard opens (tick<66)");
    $display("  info C: starts=%0d t0=%0d t1=%0d", n_start, st_tick[0],
             n_start > 1 ? st_tick[1] : -1);

    // ================= D：GUARD=48，SW=0（正常路径无伤） =================
    $display("=== D: GUARD=48, no swallow (normal path intact) ===");
    do_reset; topup_guard = 8'd48; pulse_nf; swallow_end = -1;
    repeat (700) @(posedge clk);
    bad = 0;
    for (i = 0; i < n_start-1; i = i + 1)
      if (land[i] != 80) bad = bad + 1;
    check(bad == 0, "D: all reads 80/80 without swallow");
    check(st_addr[0] == 32'h8C00_0000 && st_addr[1] == 32'h8C00_0000 + 1280,
          "D: line addresses sequential");
    $display("  info D: starts=%0d t0=%0d t1=%0d", n_start, st_tick[0], st_tick[1]);

    if (errors == 0) $display("TB_RESULT: ALL PASS");
    else             $display("TB_RESULT: %0d FAIL", errors);
    $finish;
  end

  initial begin
    #2000000;
    $display("TB_RESULT: TIMEOUT");
    $finish;
  end
endmodule
