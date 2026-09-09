// tb_displine.v — M4D 显示链路全链仿真（修复验证）
// vga_sync(25M) + CDC + frame_reader(50M) + 假 AXI(LAT=450 拍) + FIFO 模型(128,FWFT)
// + pixel_unpacker → 检查 2 帧逐位 (y*640+x) 对齐、FIFO 占用峰值、欠载黑洞数。
`timescale 1ns/1ps
module tb_displine;
reg pixel_clk=0, clk_50=0, rst_n=0;
always #20 pixel_clk = ~pixel_clk;
always #10 clk_50    = ~clk_50;

// ---------------- VGA 时序（真实 RTL） ----------------
wire hsync, vsync, active;
wire [9:0] x, y;
wire next_line_px, next_frame_px;
vga_sync_640x480 u_vga (
    .clk(pixel_clk), .rst_n(rst_n),
    .hsync(hsync), .vsync(vsync), .active(active),
    .x(x), .y(y), .next_line(next_line_px), .next_frame(next_frame_px)
);

// ---------------- CDC（复刻顶层） ----------------
reg nlr_d1=0, nlr_d2=0, nlr_d3=0, next_line_req=0;
always @(posedge clk_50 or negedge rst_n) begin
    if (!rst_n) begin nlr_d1<=0; nlr_d2<=0; nlr_d3<=0; next_line_req<=0; end
    else begin
        nlr_d1<=next_line_px; nlr_d2<=nlr_d1; nlr_d3<=nlr_d2;
        next_line_req<=nlr_d2 && !nlr_d3;
    end
end
reg nfr_d1=0, nfr_d2=0, nfr_d3=0, nfr_d4=0, next_frame_sync=0;
always @(posedge clk_50 or negedge rst_n) begin
    if (!rst_n) begin nfr_d1<=0; nfr_d2<=0; nfr_d3<=0; nfr_d4<=0; next_frame_sync<=0; end
    else begin
        nfr_d1<=next_frame_px; nfr_d2<=nfr_d1; nfr_d3<=nfr_d2; nfr_d4<=nfr_d3;
        next_frame_sync<=nfr_d3 && !nfr_d4;
    end
end

// ---------------- FIFO 冲刷（复刻顶层，32→24：避开 AXI 首数据 29 拍交叠吞首拍） ----------------
reg [5:0] flush_cnt=0;
reg       fifo_flush=0;
always @(posedge clk_50 or negedge rst_n) begin
    if (!rst_n) begin flush_cnt<=0; fifo_flush<=0; end
    else if (next_frame_sync) begin flush_cnt<=24; fifo_flush<=1; end
    else if (flush_cnt != 0) begin
        flush_cnt <= flush_cnt - 1;
        if (flush_cnt == 1) fifo_flush <= 0;
    end
end

// ---------------- frame_reader（真实 RTL） ----------------
wire        rd_start, rd_done;
wire [31:0] rd_addr, rd_len;
wire        rd_fifo_we;
wire [127:0] rd_fifo_data;
wire [127:0] line_wr_data;
wire        line_wr_en, line_fifo_full;
wire [8:0]  line_cnt;

frame_reader u_reader (
    .ui_clk(clk_50), .ui_rst_n(rst_n),
    .next_line_req(next_line_req),
    .rd_ready(rd_ready), .rd_start(rd_start), .rd_addr(rd_addr),
    .rd_len(rd_len), .rd_done(rd_done),
    .rd_fifo_we(rd_fifo_we), .rd_fifo_data(rd_fifo_data),
    .line_wr_data(line_wr_data), .line_wr_en(line_wr_en),
    .line_fifo_full(line_fifo_full),
    .display_bank(2'b00), .line_cnt(line_cnt),
    .rd_disable(1'b0), .frame_ready(1'b1), .next_frame(next_frame_sync)
);

// ---------------- 假 axi_master_read：LAT 拍后连发 80 拍 ----------------
`ifdef LATVAL
localparam LAT = `LATVAL;
`else
localparam LAT = 450;
`endif
reg        rd_ready = 1;
reg        rd_done_r = 0;
reg        rd_we = 0;
reg [127:0] rd_data = 0;
reg [31:0]  lat_cnt = 0;
reg [7:0]   beat = 0;
reg [8:0]   cur_line = 0;
integer   k;
assign rd_done = rd_done_r;
assign rd_fifo_we = rd_we;
assign rd_fifo_data = rd_data;

always @(posedge clk_50 or negedge rst_n) begin
    if (!rst_n) begin
        rd_ready<=1; rd_done_r<=0; rd_we<=0; lat_cnt<=0; beat<=0; cur_line<=0;
    end else begin
        rd_done_r <= 0;
        if (rd_ready && rd_start) begin
            rd_ready <= 0; lat_cnt <= LAT; beat <= 0;
            cur_line <= (rd_addr - 32'h8400_0000) / 1280;
        end else if (!rd_ready) begin
            if (lat_cnt != 0) begin
                lat_cnt <= lat_cnt - 1;
                rd_we <= 0;
            end else if (beat < 80) begin
                rd_we <= 1;
                for (k = 0; k < 8; k = k + 1)
                    rd_data[k*16 +: 16] <= (cur_line*640 + beat*8 + k) & 16'hFFFF;
                beat <= beat + 1;
            end else begin
                rd_we <= 0; rd_done_r <= 1; rd_ready <= 1;
            end
        end
    end
end

// ---------------- FIFO 模型（256 深 FWFT，双时钟，带冲刷；M4D:128 顶满吞拍→488px 根因） ----------------
reg [127:0] fq [0:255];
reg [7:0]   fw = 0, fr = 0;
reg [8:0]   fcnt = 0;           // 占用（近似：双时钟同 always 采样）
integer   drops = 0;
integer   maxocc = 0;
wire fifo_empty_m = (fcnt == 0);
wire [127:0] fifo_dout_m = fifo_empty_m ? 128'd0 : fq[fr];
assign line_fifo_full = (fcnt >= 256);

always @(posedge clk_50) begin
    if (fifo_flush || !rst_n) begin
        fw <= 0; fr <= 0; fcnt <= 0;
    end else if (line_wr_en) begin
        if (fcnt >= 256) drops = drops + 1;
        else begin
            fq[fw] <= line_wr_data;
            fw <= fw + 8'd1;
            fcnt <= fcnt + 1;
        end
    end
end

wire fifo_rd_en;
reg fifo_rd_en_d = 0;
always @(posedge pixel_clk) begin
    if (fifo_flush || !rst_n) begin
        // 读侧同被冲刷（同 rst 网络）
    end else begin
        fifo_rd_en_d <= fifo_rd_en;
        if (fifo_rd_en && fcnt != 0) begin
            fr <= fr + 8'd1;
            fcnt <= fcnt - 1;
        end
    end
end
always @(posedge clk_50) if (fcnt > maxocc) maxocc = fcnt;

// ---------------- pixel_unpacker（真实 RTL） ----------------
// frame_flush：复刻顶层 ffpx 同步（fifo_flush 640ns 宽，直接采 2 拍）
reg ffpx_d1 = 0, ffpx_d2 = 0;
always @(posedge pixel_clk) begin
    ffpx_d1 <= fifo_flush;
    ffpx_d2 <= ffpx_d1;
end

wire [15:0] pixel_data;
wire        pixel_valid;
pixel_unpacker u_dut (
    .pixel_clk(pixel_clk), .rst_n(rst_n),
    .fifo_rd_en(fifo_rd_en), .fifo_rd_data(fifo_dout_m), .fifo_empty(fifo_empty_m),
    .frame_flush(ffpx_d2),
    .pixel_data(pixel_data), .pixel_valid(pixel_valid), .active(active)
);

// ---------------- 检查器：第 2 帧起逐位对齐 ----------------
integer errors = 0, checked = 0, holes = 0, warm = 0;
always @(posedge pixel_clk) begin
    if (rst_n) warm = warm + 1;
    if (rst_n && active && warm > 525*800) begin
        checked = checked + 1;
        if (pixel_data !== ((y*640 + x) & 16'hFFFF)) begin
            if (errors < 15)
                $display("MISMATCH y=%0d x=%0d exp=%0d got=%0d", y, x, (y*640+x)&16'hFFFF, pixel_data);
            errors = errors + 1;
        end
        if (!pixel_valid) holes = holes + 1;
    end
end

// 探针：第 2 帧 line 0 前 24 像素
always @(posedge pixel_clk) begin
    if (rst_n && warm > 525*800 && warm < 525*800+800 && active && x < 24)
        $display("DBG x=%0d data=%0d cnt=%0d bv=%b rden=%b fr=%0d fw=%0d fcnt=%0d empty=%b",
                 x, pixel_data, u_dut.pix_cnt, u_dut.buf_valid, fifo_rd_en, fr, fw, fcnt, fifo_empty_m);
end

// 偏移探针：第 3 帧（warm > 2*525*800）在指定 (x,y) 采样显示值反解 fb 坐标
always @(posedge pixel_clk) begin
    if (rst_n && active && warm > 2*525*800) begin
        if ((y == 100 || y == 200 || y == 300) && (x == 0 || x == 320))
            $display("OFFPROBE y=%0d x=%0d disp=%0d -> fb_y=%0d fb_x=%0d",
                     y, x, pixel_data, pixel_data/640, pixel_data%640);
    end
end

initial begin
    repeat (10) @(posedge pixel_clk);
    rst_n = 1;
    repeat (3*525*800) @(posedge pixel_clk);
    $display("CHECKED=%0d ERRORS=%0d HOLES=%0d FIFO_MAX=%0d DROPS=%0d",
             checked, errors, holes, maxocc, drops);
    if (errors == 0 && checked == 2*480*640 && drops == 0) $display("ALL PASS");
    else $display("FAIL");
    $finish;
end
endmodule
