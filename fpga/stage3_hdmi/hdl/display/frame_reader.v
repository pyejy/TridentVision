// =============================================================================
// frame_reader.v
// 阶段1: 帧读取控制器 (DDR -> HDMI 行缓冲)
// 功能：在 ui_clk 域响应 pixel_clk 的 next_line_req，驱动 axi_master_read 从 DDR 读取一行到异步 FIFO
// 约束：逐行突发读 80 beats (ARLEN=79)，写入 128-bit 异步 FIFO
// =============================================================================
module frame_reader (
    input  wire        ui_clk,
    input  wire        ui_rst_n,
    // 来自 ui_clk 域的下一行请求
    input  wire        next_line_req,
    // 连接到 axi_master_read 控制侧
    input  wire        rd_ready,
    output reg         rd_start,
    output reg  [31:0] rd_addr,
    output reg  [31:0] rd_len,
    input  wire        rd_done,
    // 连接到 axi_master_read 数据 FIFO 侧
    input  wire        rd_fifo_we,
    input  wire [127:0] rd_fifo_data,
    // 输出到异步 FIFO (写侧)
    output reg  [127:0] line_wr_data,
    output reg         line_wr_en,
    input  wire        line_fifo_full,
    // P4-O1: FIFO 写侧水位（clk_50 同钟，fifo_generator wr_data_count），顶部补水预取用
    input  wire [11:0] line_fifo_count,
    // P5: topup 门控窗口（clk_50 拍数，准静态配置；0=不门控=测量模式）。
    // 帧消隐 fifo_flush 后 fifo_generator 复位恢复期内写入会丢/重拍（M4D-2 实锤），
    // next_frame 起 guard_cnt 倒数到 0 前禁止 topup 发起读；kick 路径不受此门控
    // （kick_dly=48 独立保护），vblank 内无 next_line 脉冲，故只需门 topup 一支。
    input  wire [7:0]  topup_guard,
    // P5: 调试导出（AXI-Lite 0x88 读回）
    output wire [2:0]  dbg_state,
    output wire [5:0]  dbg_kick_dly,
    output wire [7:0]  dbg_guard_cnt,
    // 帧缓冲选择
    input  wire [1:0]  display_bank,
    output reg  [8:0]  line_cnt,
    // 写控制器暂停读信号
    input  wire        rd_disable,      // 当 frame_writer 写时暂停读
    input  wire        frame_ready,     // 当 frame_writer 完成写后置1
    input  wire        next_frame       // ui_clk 域帧同步脉冲（每帧开始时强制 line_cnt=0）
);

// 帧参数
localparam FRAME_W          = 640;
localparam FRAME_H          = 480;
localparam BEATS_PER_LINE   = 80;       // 640 / 8 pixels per beat
localparam BYTES_PER_LINE   = FRAME_W * 2;  // 1280 bytes
// M5b：显示读切换到相机三 bank（0x8C00_0000 起，1MB 间隔）——
// display_bank 跟随 g2d capture_bank（刚写完的帧），相机写 (bank+1)%3，永不撞车。
// 原 M4D 静态 fb @0x8400_0000 保留给固件画框用，显示侧不再直接读。
localparam FRAME0_ADDR      = 32'h8C00_0000;
localparam FRAME1_ADDR      = 32'h8C10_0000;
localparam FRAME2_ADDR      = 32'h8C20_0000;

// 状态机
localparam S_IDLE  = 3'd0;
localparam S_TRIG  = 3'd1;
localparam S_READ  = 3'd2;
localparam S_WAIT  = 3'd3;
localparam S_DONE  = 3'd4;

(* INIT = "3'b000" *) reg [2:0]  state;
reg [6:0]  beat_cnt;       // 0-79
reg        next_line_pending;  // 当 rd_ready=0 或 FSM 忙时保留 next_line_pulse 触发请求
reg        frame_kick;     // 2026-07-23 M4D：帧消隐冲刷后立即预取 line 0
reg  [5:0] kick_dly;       // 2026-07-23 M4D-2：kick 延迟计数——fifo_flush(24 拍) +
                           // fifo_generator 异步复位恢复(~12 拍，empty 解除滞后实测 23 拍)
                           // 内写入会被吞，kick 须延迟 48 拍再启动（ILA 实测 kick 注入
                           // 仅 68/80 拍，欠 12 → 每行预支 12 拍 → 右移 96px 根因）

// P5: topup 门控窗口计数（next_frame 时装载 topup_guard，倒数到 0 前 topup 不发起）。
// 2048 深 FIFO 的实际恢复窗口由采集卡实测扫描标定（见 M4C_INTEGRATION §25），
// 标定值经 engine_axil_cfg GUARD_DEFAULT 固化上电默认，JTAG mwr 0x44A00080 可调。
reg  [7:0] guard_cnt;

// 关键修复：移除冗余的 2 级同步器。
// next_line_req 在 trident_stage1_top 中已完成 3 级同步+边沿检测，
// 本身是 ui_clk 域干净的单周期脉冲。此处只需单级延迟做边沿检测。
reg next_line_req_d1;
wire next_line_pulse;

always @(posedge ui_clk or negedge ui_rst_n) begin
    if (!ui_rst_n) begin
        next_line_req_d1 <= 1'b0;
    end else begin
        next_line_req_d1 <= next_line_req;
    end
end

assign next_line_pulse = next_line_req && !next_line_req_d1;

// P4-O1 顶部补水（top-up prefetch）：FIFO 余量 ≥96 拍（单行 80 + 16 余量）即提前取下一行。
// 推理爆发期 DDR 仲裁停闪 ~10-60µs（实测错位 8-300px），原"行末才来请求"等效仅 ~1 行
// 缓冲；加深至 2048 拍（25.6 行 ≈ 800µs）+ 本补水逻辑后，欠载裕量提升 ~25×。
// 构造性不溢出：水位 ≤1888 才放行一行。P6 实测根因：vblank 预取顶到 occ≈阈值+80，
// active 行 0 的 next_line 边界补水再压一行 +80——阈值+160>2048 即每帧在边界行
// 溢出丢拍（行流缺拍 → 显示自此每行左旋，wrap 实锤）。1888=2048-2×80：
// 预取峰值 ≤1968，边界补水峰值 ≤2045，结构恒不丢拍（余量 3 拍+）。
// 注：仿真实证 1904 仍会在边界行溢出（预取 1984+80>2048），1888 是方程唯一解。
// 行序一致性：line_cnt 仍顺序 0..479 发读、帧消隐 next_frame 归零+flush，跨帧无残留。
wire topup_ok = !line_fifo_full && (line_fifo_count <= 12'd1888);
// P5: FIFO 复位恢复窗口门控——guard_cnt 未归零前 topup 不得发起读
// （窗口内写 fifo_generator 会丢/重拍 → 预取行块流头偏移 → 顶行右旋根因）。
wire topup_go = topup_ok && (guard_cnt == 8'd0);

// 初始状态：确保 FPGA 配置后 state 为 S_IDLE，避免随机初始值导致卡死
// Vivado 会将 initial 块转换为寄存器的 INIT 值
initial begin
    state = S_IDLE;
end

// 状态机
always @(posedge ui_clk or negedge ui_rst_n) begin
    if (!ui_rst_n) begin
        state        <= S_IDLE;
        line_cnt     <= 9'd0;
        beat_cnt     <= 7'd0;
        rd_start     <= 1'b0;
        rd_addr      <= 32'd0;
        next_line_pending <= 1'b0;
        frame_kick   <= 1'b0;
        kick_dly     <= 6'd0;
        guard_cnt    <= 8'd0;
        line_wr_data <= 128'd0;
        line_wr_en   <= 1'b0;
    end else begin
        line_wr_en <= 1'b0;  // 默认
        rd_start   <= 1'b0;  // 默认

        // 2026-07-23 M4D 帧级对齐（水平环绕根因修复）：
        // next_frame（已移至垂直消隐首行）时强制归位——line_cnt=0、清挂起。
        // M4D-2：kick 不再立即置位，延迟 48 拍（> flush 24 + 复位恢复 ~23），
        // 否则 kick 首 12 拍落入 fifo_generator 异步复位恢复期被吞。
        if (next_frame) begin
            state        <= S_IDLE;
            line_cnt     <= 9'd0;
            next_line_pending <= 1'b0;
            frame_kick   <= 1'b0;
            kick_dly     <= 6'd48;
            guard_cnt    <= topup_guard;   // P5：装载门控窗口（0=不门控）
        end else begin
            if (kick_dly != 6'd0) begin
                kick_dly <= kick_dly - 1'b1;
                if (kick_dly == 6'd1)
                    frame_kick <= 1'b1;
            end
            if (guard_cnt != 8'd0)          // P5：窗口倒数
                guard_cnt <= guard_cnt - 1'b1;
            // 行请求挂起：任何状态下都捕获（原仅在 S_IDLE 捕获，FSM 忙时丢脉冲
            // 会永久错位一行，直到下一帧 flush）
            if (next_line_pulse && (state != S_IDLE || !rd_ready))
                next_line_pending <= 1'b1;

            case (state)
            S_IDLE: begin
                beat_cnt <= 7'd0;
                rd_len   <= BEATS_PER_LINE;

                // 优先服务帧预取 kick，其次行请求/顶部补水；FRAME_H 守卫防止越界取数
                if (frame_kick) begin
                    if (rd_ready) begin
                        frame_kick <= 1'b0;
                        state      <= S_TRIG;
                    end
                end else if ((next_line_pulse || next_line_pending || topup_go) && rd_ready) begin
                    next_line_pending <= 1'b0;
                    if (line_cnt < FRAME_H)
                        state <= S_TRIG;
                end
            end

            S_TRIG: begin
                rd_start <= 1'b1;
                rd_addr  <= (display_bank == 2'd0) ? FRAME0_ADDR + (line_cnt * BYTES_PER_LINE) :
                            (display_bank == 2'd1) ? FRAME1_ADDR + (line_cnt * BYTES_PER_LINE)
                                                   : FRAME2_ADDR + (line_cnt * BYTES_PER_LINE);
                // rd_len 已在 S_IDLE 中预加载为 BEATS_PER_LINE，无需再设
                beat_cnt <= 7'd0;
                state    <= S_READ;
            end

            S_READ: begin
                // axi_master_read 通过 RD_FIFO_WE 输出数据
                if (rd_fifo_we) begin
                    line_wr_data <= rd_fifo_data;
                    line_wr_en   <= 1'b1;
                    beat_cnt     <= beat_cnt + 1'b1;
                    if (beat_cnt == BEATS_PER_LINE - 1) begin
                        state <= S_WAIT;
                    end
                end
            end

            S_WAIT: begin
                // 等待 axi_master_read 完成 (RD_DONE)
                if (rd_done) begin
                    state <= S_DONE;
                end
            end

            S_DONE: begin
                // 饱和计数：取完 line 479 后 line_cnt=480 封顶（不再回绕），
                // 配合 S_IDLE 的 FRAME_H 守卫屏蔽 line 479 的多余脉冲；
                // 回绕归零统一由 next_frame（帧消隐）完成。
                if (line_cnt < FRAME_H)
                    line_cnt <= line_cnt + 1'b1;
                state <= S_IDLE;
            end

            default: state <= S_IDLE;
        endcase
        end
    end
end

// P5: 调试导出（AXI-Lite 0x88 打包读回）
assign dbg_state     = state;
assign dbg_kick_dly  = kick_dly;
assign dbg_guard_cnt = guard_cnt;

endmodule
