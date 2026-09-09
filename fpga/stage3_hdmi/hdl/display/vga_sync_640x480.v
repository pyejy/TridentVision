// =============================================================================
// vga_sync_640x480.v
// 640x480 @ 60Hz VGA 时序（25.175MHz 像素时钟）
// 基于例程09修改，参数适配640x480
// =============================================================================
module vga_sync_640x480 (
    input  wire       clk,          // 25.175MHz pixel clock
    input  wire       rst_n,
    output reg        hsync,
    output reg        vsync,
    output reg        active,       // 像素有效区
    output wire [9:0] x,            // 0-639，仅在active有效时准确
    output wire [9:0] y,            // 0-479
    output reg        next_line,    // 在行末提前发出，用于触发下一行DMA
    output reg        next_frame    // 帧开始脉冲
);

// 640x480@60Hz standard VGA timing
localparam H_TOTAL       = 10'd800;  // 800 clocks per line
localparam H_ACTIVE      = 10'd640;  // 640 visible
localparam H_FRONT       = 10'd16;   // front porch
localparam H_SYNC        = 10'd96;   // sync width
localparam H_BACK        = 10'd48;   // back porch
localparam H_SYNC_START  = H_ACTIVE + H_FRONT;          // 656
localparam H_SYNC_END    = H_SYNC_START + H_SYNC;       // 752

localparam V_TOTAL       = 10'd525;  // 525 lines per frame
localparam V_ACTIVE      = 10'd480;  // 480 visible
localparam V_FRONT       = 10'd10;   // front porch
localparam V_SYNC        = 10'd2;    // sync width
localparam V_BACK        = 10'd33;   // back porch
localparam V_SYNC_START  = V_ACTIVE + V_FRONT;          // 490
localparam V_SYNC_END    = V_SYNC_START + V_SYNC;       // 492

(* INIT = "10'b0000000000" *) reg [9:0] hcnt;
(* INIT = "10'b0000000000" *) reg [9:0] vcnt;

// 初始状态：确保 FPGA 配置后 hcnt/vcnt 从 0 开始，避免随机初始值导致 active 始终为 0
// 注意：Vivado 可能忽略 initial 块，使用 (* INIT *) 属性更可靠
initial begin
    hcnt = 10'd0;
    vcnt = 10'd0;
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        hcnt <= 10'd0;
        vcnt <= 10'd0;
    end else begin
        if (hcnt < H_TOTAL - 1)
            hcnt <= hcnt + 1'b1;
        else begin
            hcnt <= 10'd0;
            if (vcnt < V_TOTAL - 1)
                vcnt <= vcnt + 1'b1;
            else
                vcnt <= 10'd0;
        end
    end
end

assign x = active ? (hcnt - 10'd0) : 10'd0;  // hcnt 0-639 = active
assign y = active ? (vcnt - 10'd0) : 10'd0;

always @(*) begin
    hsync      = ~((hcnt >= H_SYNC_START) && (hcnt < H_SYNC_END));
    vsync      = ~((vcnt >= V_SYNC_START) && (vcnt < V_SYNC_END));
    active     = (hcnt < H_ACTIVE) && (vcnt < V_ACTIVE);
end

// 提前触发信号：在有效行结束前发出，给ui_clk域充足时间读取DDR
// 关键修复：将组合逻辑改为寄存器输出，消除毛刺；展宽为2个pixel_clk周期，
// 确保100MHz ui_clk域的同步器能100%可靠捕获（79.4ns > 8个ui_clk周期）
reg next_line_r, next_line_r_d1;
reg next_frame_r, next_frame_r_d1, next_frame_r_d2;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        next_line_r    <= 1'b0;
        next_line_r_d1 <= 1'b0;
        next_frame_r   <= 1'b0;
        next_frame_r_d1<= 1'b0;
        next_frame_r_d2<= 1'b0;
        next_line      <= 1'b0;
        next_frame     <= 1'b0;
    end else begin
        // 2026-07-23 M4D 修复：预取点 240px→行首后 64px（领先下一行 736px≈29µs）。
        // 旧值 240px(9.5µs) < clk_50 域实测 AXI 行取延迟(~450px+SmartConnect CDC)，
        // 每行数据迟到 → FIFO 欠载 → 稳态 backlog 冻结为水平环绕(+438px)。
        // 展宽 2 个周期不变，供 clk_50 域同步器可靠捕获。
        next_line_r    <= (hcnt == 10'd64) && (vcnt < V_ACTIVE);
        next_line_r_d1 <= next_line_r;
        // 2026-07-23 M4D 修复：next_frame 移到垂直消隐首行（vcnt=V_ACTIVE，
        // 即 front porch 起点），给 FIFO flush + line0 预取留出 45 行消隐期。
        // 旧值 vcnt==0（首 active 行）会在显示已开始消费时才冲刷，为时已晚。
        next_frame_r   <= (hcnt == 10'd0) && (vcnt == V_ACTIVE);
        next_frame_r_d1<= next_frame_r;
        next_frame_r_d2<= next_frame_r_d1;
        next_line      <= next_line_r || next_line_r_d1;
        next_frame     <= next_frame_r || next_frame_r_d1 || next_frame_r_d2;
    end
end

endmodule
