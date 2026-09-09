// tb_unpack.v — pixel_unpacker 对齐单测（M4D 修复验证）
// FWFT FIFO 行为模型 + vga_sync 时序，灌 3 行已知图案（行 L 像素 x = L*640+x），
// 检查：x=0 对 VDE 对齐（pixel_data==行像素0）、每行 640 像素无丢无重、行内容正确。
`timescale 1ns/1ps
module tb_unpack;
reg pixel_clk=0, rst_n=0;
always #20 pixel_clk = ~pixel_clk;   // 25MHz

wire hsync, vsync, active;
wire [9:0] x, y;
wire next_line, next_frame;

vga_sync_640x480 u_vga (
    .clk(pixel_clk), .rst_n(rst_n),
    .hsync(hsync), .vsync(vsync), .active(active),
    .x(x), .y(y), .next_line(next_line), .next_frame(next_frame)
);

// ---- FWFT FIFO 行为模型：装 480 行 x 640 像素，按 rd_en 弹拍 ----
reg [127:0] mem [0:80*480-1];
integer wr_ptr, rd_ptr;
reg [127:0] fifo_rd_data;
reg         fifo_empty;
wire        fifo_rd_en;

// 简化：写侧瞬时灌满（本测只验读侧对齐；供水及时性由 frame_reader/vga 改动保证）
integer l, b, p;
initial begin
    for (l = 0; l < 480; l = l + 1)
        for (b = 0; b < 80; b = b + 1)
            for (p = 0; p < 8; p = p + 1)
                mem[l*80+b][p*16 +: 16] = l*640 + b*8 + p;
    wr_ptr = 80*480; rd_ptr = 0;
end
always @(*) begin
    fifo_empty  = 1'b0;   // 循环供数：每帧内容相同，永不空
    fifo_rd_data = mem[rd_ptr % (80*480)];
end
always @(posedge pixel_clk) begin
    if (fifo_rd_en) rd_ptr <= rd_ptr + 1;
end

wire [15:0] pixel_data;
wire        pixel_valid;

pixel_unpacker u_dut (
    .pixel_clk(pixel_clk), .rst_n(rst_n),
    .fifo_rd_en(fifo_rd_en), .fifo_rd_data(fifo_rd_data), .fifo_empty(fifo_empty),
    .frame_flush(1'b0),
    .pixel_data(pixel_data), .pixel_valid(pixel_valid), .active(active)
);

// ---- 检查器：active 期每个时钟采样 pixel_data，应与 (y*640+x) 相等 ----
// 复位在中线释放，首帧用于自恢复（允许错位），从第 2 帧起必须逐位对齐
integer errors = 0;
integer checked = 0;
integer warm = 0;
always @(posedge pixel_clk) begin
    if (rst_n) warm = warm + 1;
    if (rst_n && active && warm > 525*800) begin
        checked = checked + 1;
        if (pixel_data !== ((y*640 + x) & 16'hFFFF)) begin
            if (errors < 20)
                $display("MISMATCH y=%0d x=%0d exp=%0d got=%0d", y, x, (y*640+x) & 16'hFFFF, pixel_data);
            errors = errors + 1;
        end
    end
end

// 调试：打印前 24 个 active 时钟的内部状态
always @(posedge pixel_clk) begin
    if (rst_n && active && y == 0 && x < 24)
        $display("DBG x=%0d data=%0d cnt=%0d bv=%b rden=%b rdptr=%0d",
                 x, pixel_data, u_dut.pix_cnt, u_dut.buf_valid, fifo_rd_en, rd_ptr);
end

initial begin
    repeat (10) @(posedge pixel_clk);
    rst_n = 1;
    // 跑 3 帧
    repeat (3*525*800) @(posedge pixel_clk);
    $display("CHECKED=%0d ERRORS=%0d (exp %0d)", checked, errors, 3*480*640);
    if (errors == 0 && checked == 2*480*640) $display("ALL PASS");
    else $display("FAIL");
    $finish;
end
endmodule
