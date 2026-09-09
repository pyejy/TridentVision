// =============================================================================
// hdmi_display.v
// 阶段1 HDMI 显示顶层
// 功能：整合 640x480 VGA 时序、像素拆包、异步 FIFO 读取、rgb2dvi 输出
// 注意：rgb2dvi 是源码形式，需确保已在工程中
// 注意：FIFO 必须配置为 FWFT 模式
// =============================================================================
module hdmi_display (
    // 像素时钟域 (25.175MHz)
    input  wire        pixel_clk,
    input  wire        pixel_rst_n,
    // 串行时钟 (5x pixel_clk = 125.875MHz)
    input  wire        serial_clk,
    // HDMI TMDS 输出
    output wire [2:0]  TMDS_DATA_P,
    output wire [2:0]  TMDS_DATA_N,
    output wire        TMDS_CLK_P,
    output wire        TMDS_CLK_N,
    output wire        HDMI_OUT_EN,
    // 到 ui_clk 域的下一行请求（提前于行开始发出）
    output wire        next_line_req,
    // 到 ui_clk 域的帧同步脉冲（每帧开始时发出）
    output wire        next_frame,
    // 帧消隐冲刷（pixel_clk 域，来自顶层，与 FIFO rst 同源）
    input  wire        frame_flush,
    // 来自异步 FIFO 的像素接口 (128-bit)
    output wire        fifo_rd_en,
    input  wire [127:0] fifo_rd_data,
    input  wire        fifo_empty,
    // ---- 调试输出：HDMI 视频时序信号 (用于 ILA 验证) ----
    output wire        dbg_active,    // [0:0] 1-bit: 视频数据有效期
    output wire        dbg_hsync,      // [0:0] 1-bit: 行同步
    output wire        dbg_vsync       // [0:0] 1-bit: 场同步
);

// VGA 时序生成
wire        hsync;
wire        vsync;
wire        active;
wire [9:0]  x;       // 0-639
wire [9:0]  y;       // 0-479
wire        vga_next_line;
wire        vga_next_frame;

vga_sync_640x480 u_vga_sync (
    .clk        (pixel_clk),
    .rst_n      (pixel_rst_n),
    .hsync      (hsync),
    .vsync      (vsync),
    .active     (active),
    .x          (x),
    .y          (y),
    .next_line  (vga_next_line),    // 在行结束前提前发出
    .next_frame (vga_next_frame)
);

// 调试输出：直接引出内部视频时序信号
assign dbg_active = active;
assign dbg_hsync  = hsync;
assign dbg_vsync  = vsync;

// 下一行请求直接输出到 ui_clk 域
// 注意：该信号需要跨时钟域同步（在 frame_reader 中已处理）
assign next_line_req = vga_next_line;
assign next_frame    = vga_next_frame;

// 像素拆包：128-bit -> 16-bit RGB565 逐像素
wire [15:0] pixel_rgb565;
wire        pixel_valid;

pixel_unpacker u_pixel_unpack (
    .pixel_clk    (pixel_clk),
    .rst_n        (pixel_rst_n),
    .frame_flush  (frame_flush),
    .fifo_rd_en   (fifo_rd_en),
    .fifo_rd_data (fifo_rd_data),
    .fifo_empty   (fifo_empty),
    .pixel_data   (pixel_rgb565),
    .pixel_valid  (pixel_valid),
    .active       (active)
);

// RGB565 转 24-bit（高位填充）
wire [7:0] r = {pixel_rgb565[15:11], pixel_rgb565[15:13]};
wire [7:0] g = {pixel_rgb565[10:5],  pixel_rgb565[10:9]};
wire [7:0] b = {pixel_rgb565[4:0],   pixel_rgb565[4:2]};

// 注意：rgb2dvi_0 IP 的 vid_pData 顺序根据例程09是 {Red, Blue, Green}
// 请确认你的 rgb2dvi IP 配置与例程一致
wire [23:0] vid_pData = {r, b, g};

// rgb2dvi 模块例化（源码形式，模块名是 rgb2dvi）
// 使用外部 serial_clk（由 clk_wiz_video 提供），关闭内部 ClockGen 生成
rgb2dvi #(
    .kGenerateSerialClk(1'b0)  // false: 使用外部 SerialClk，不内部生成
) u_rgb2dvi (
    .TMDS_Clk_p  (TMDS_CLK_P),
    .TMDS_Clk_n  (TMDS_CLK_N),
    .TMDS_Data_p (TMDS_DATA_P),
    .TMDS_Data_n (TMDS_DATA_N),
    .aRst        (1'b0),           // 不复位
    .vid_pData   (vid_pData),      // {R, B, G}
    .vid_pVDE    (active),         // 视频数据有效
    .vid_pHSync  (hsync),
    .vid_pVSync  (vsync),
    .PixelClk    (pixel_clk),      // 25.175MHz
    .SerialClk   (serial_clk)      // 125.875MHz (外部提供)
);

assign HDMI_OUT_EN = 1'b1;

endmodule
