`timescale 1ns/1ps
module tb;
  localparam LAT = 29;
  reg clk = 0, rst_n = 0;
  always #10 clk = ~clk;
  reg next_frame = 0;
  wire rd_start; wire [31:0] rd_addr; wire [31:0] rd_len;
  reg rd_ready = 1, rd_done = 0, rd_fifo_we = 0;
  reg [127:0] rd_fifo_data = 0;
  wire [127:0] line_wr_data; wire line_wr_en;
  reg line_fifo_full = 0; wire [11:0] line_fifo_count;
  reg [7:0] topup_guard = 48;
  wire [2:0] dbg_state; wire [5:0] dbg_kick_dly; wire [7:0] dbg_guard_cnt;
  wire [8:0] line_cnt;
  frame_reader dut (.ui_clk(clk), .ui_rst_n(rst_n), .next_line_req(1'b0),
    .rd_ready(rd_ready), .rd_start(rd_start), .rd_addr(rd_addr), .rd_len(rd_len),
    .rd_done(rd_done), .rd_fifo_we(rd_fifo_we), .rd_fifo_data(rd_fifo_data),
    .line_wr_data(line_wr_data), .line_wr_en(line_wr_en),
    .line_fifo_full(line_fifo_full), .line_fifo_count(line_fifo_count),
    .topup_guard(topup_guard), .dbg_state(dbg_state), .dbg_kick_dly(dbg_kick_dly),
    .dbg_guard_cnt(dbg_guard_cnt), .display_bank(2'd0), .line_cnt(line_cnt),
    .rd_disable(1'b0), .frame_ready(1'b1), .next_frame(next_frame));
  integer tick = -1;
  always @(posedge clk) begin tick <= tick + 1; if (next_frame) tick <= 0; end
  integer lat_cnt = -1, beat_out = 0; reg busy = 0;
  reg [11:0] cnt = 0; assign line_fifo_count = cnt;
  always @(posedge clk) begin
    if (next_frame) cnt <= 0; else if (line_wr_en) cnt <= cnt + 1;
  end
  always @(posedge clk) begin
    rd_done <= 0;
    if (rd_start) begin
      busy <= 1; lat_cnt <= 0; beat_out <= 0;
      $display("t=%0d rd_start addr=%h state=%0d kick_dly=%0d guard=%0d", tick, rd_addr, dbg_state, dbg_kick_dly, dbg_guard_cnt);
    end
    if (busy) begin
      if (lat_cnt < LAT) lat_cnt <= lat_cnt + 1;
      else if (beat_out < 80) begin rd_fifo_we <= 1; beat_out <= beat_out + 1; end
      else begin rd_fifo_we <= 0; rd_done <= 1; busy <= 0;
        $display("t=%0d rd_done, cnt=%0d line_cnt=%0d", tick, cnt, line_cnt); end
    end
    if (rd_fifo_we && beat_out >= 80) rd_fifo_we <= 0;
  end
  always @(posedge clk) if (next_frame)
    $display("t=%0d NEXT_FRAME", tick);
  initial begin
    rst_n = 0; repeat (5) @(posedge clk); #1 rst_n = 1; repeat (5) @(posedge clk); #1;
    next_frame = 1; @(posedge clk); #1 next_frame = 0;
    repeat (400) @(posedge clk);
    $finish;
  end
endmodule
