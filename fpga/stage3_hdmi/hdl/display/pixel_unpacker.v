// =============================================================================
// pixel_unpacker.v
// 功能：在 pixel_clk 域将 128-bit FIFO 数据拆包为 8 个 16-bit RGB565 像素
// 要求：FIFO 配置为 FWFT (First Word Fall Through) 模式，确保 fifo_rd_data 立即可用
// 配合：异步 FIFO (128-bit 宽, ui_clk 写, pixel_clk 读)
//
// 2026-07-23 M4D 显示链路修复（水平环绕 +438px 根因链之一）：
//   旧版在 active 上升沿才弹第一拍，pixel_data 寄存器输出滞后 VDE 2 拍，
//   且行末丢弃残余 buffer——每行丢 6~8 像素并右移 2px。
//   新版：消隐期预载（preload）——active 到来前把该行 beat0 的 pix0 装入
//   pixel_data，x=0 与 VDE 严格对齐；每行精确消费 80 拍、输出 640 像素，
//   不丢不重。欠载兜底：FIFO 空时输出黑并保持拍位，数据到达后继续
//   （该行右移数像素，帧级 flush 下一帧自愈）。
// =============================================================================
module pixel_unpacker (
    input  wire        pixel_clk,
    input  wire        rst_n,
    // 异步 FIFO 读接口 (128-bit, FWFT 模式)
    output reg         fifo_rd_en,       // FIFO 读使能（消耗当前数据）
    input  wire [127:0] fifo_rd_data,    // FIFO 读数据（FWFT 模式下立即可用）
    input  wire        fifo_empty,       // FIFO 空（高有效）
    // 帧消隐冲刷（pixel_clk 域，与 FIFO rst 同源）：清空预载缓冲，
    // 否则 FIFO 被清空后 unpacker 残留一拍旧数据，每帧错位 8px
    input  wire        frame_flush,
    // 像素输出 (RGB565)
    output reg  [15:0] pixel_data,       // 当前像素
    output reg         pixel_valid,      // 像素有效（仅供观测；VDE 用 active）
    input  wire        active            // VGA active 区域
);

// 当前缓冲区中第 pix_cnt+1 个像素（组合选择）
reg [127:0] pix_buf;       // 当前 128-bit 缓冲区
reg [2:0]   pix_cnt;       // 当前 pixel_data 中像素在 pix_buf 的序号 0-7
reg         buf_valid;     // 缓冲区持有有效数据
// P6: 帧消隐后复位恢复窗内禁止预载弹拍。frame_flush 清 buf_valid 后 1-2 拍内
// 消隐分支必弹一拍——但此时 fifo_generator 异步复位恢复未结束（empty 未置位、
// 旧数据仍可见），恢复期内弹陈旧拍是非法读，污染读指针同步链 → wr_data_count
// 系统性偏低 → topup 过填溢出丢拍（行流缺拍 → wrap 根因，实测恒缺 16 拍）。
reg [4:0]   flush_guard;   // frame_flush 后倒数，归零前禁止任何弹拍

wire [15:0] next_in_buf;
assign next_in_buf = (pix_cnt == 0) ? pix_buf[31:16]  :
                     (pix_cnt == 1) ? pix_buf[47:32]  :
                     (pix_cnt == 2) ? pix_buf[63:48]  :
                     (pix_cnt == 3) ? pix_buf[79:64]  :
                     (pix_cnt == 4) ? pix_buf[95:80]  :
                     (pix_cnt == 5) ? pix_buf[111:96] :
                                      pix_buf[127:112];

always @(posedge pixel_clk or negedge rst_n) begin
    if (!rst_n) begin
        pix_buf     <= 128'd0;
        pix_cnt     <= 3'd0;
        buf_valid   <= 1'b0;
        fifo_rd_en  <= 1'b0;
        pixel_data  <= 16'd0;
        pixel_valid <= 1'b0;
        flush_guard <= 5'd0;
    end else begin
        fifo_rd_en <= 1'b0;  // 默认

        if (flush_guard != 5'd0)
            flush_guard <= flush_guard - 1'b1;   // P6: 恢复窗倒数

        if (frame_flush) begin
            // 帧消隐冲刷：丢弃任何预载/残余，等 FIFO 重新灌入后重新预载
            buf_valid   <= 1'b0;
            pix_cnt     <= 3'd0;
            pixel_valid <= 1'b0;
            flush_guard <= 5'd31;                // P6: 装载复位恢复窗（31 pclk ≫ fifo 恢复 ~12 pclk=23 clk50）
        end else if (!active) begin
            // ---- 消隐期：丢弃行末残余拍，预载下一行 beat0，使 x=0 与 VDE 对齐 ----
            // 不变式：进入消隐时 buf 要么已被行末 x=639 弹拍换成下一行 beat0
            // （pix_cnt=0，保留），要么是中线启动/欠载残余（pix_cnt!=0，丢弃），
            // 保证任何初始相位都能在一行之内自恢复。
            pixel_valid <= 1'b0;
            if (buf_valid && (pix_cnt != 3'd0)) begin
                buf_valid <= 1'b0;   // 残余拍丢弃
            end else if (!buf_valid && !fifo_empty && (flush_guard == 5'd0)) begin
                // FWFT：数据已在 fifo_rd_data，弹拍并预载 pix0
                // P6: flush_guard 未归零不弹——恢复窗内弹陈旧拍污染 count（wrap 根因）
                fifo_rd_en  <= 1'b1;
                pix_buf     <= fifo_rd_data;
                pixel_data  <= fifo_rd_data[15:0];  // 预载该行像素 0
                pix_cnt     <= 3'd0;
                buf_valid   <= 1'b1;
            end
            // buf_valid=1 && pix_cnt=0：保持 pixel_data（= 下一行 pix0）直到 active
        end else begin
            // ---- active 期：每拍输出一个像素 ----
            if (buf_valid) begin
                pixel_valid <= 1'b1;
                if (pix_cnt < 7) begin
                    pixel_data <= next_in_buf;
                    pix_cnt    <= pix_cnt + 1'b1;
                end else begin
                    // beat 内 8 像素出完，弹下一拍
                    if (!fifo_empty) begin
                        fifo_rd_en  <= 1'b1;
                        pix_buf     <= fifo_rd_data;
                        pixel_data  <= fifo_rd_data[15:0];
                        pix_cnt     <= 3'd0;
                    end else begin
                        // 欠载兜底：输出黑、保持拍位，等数据到达
                        pixel_data  <= 16'd0;
                        pixel_valid <= 1'b0;
                        buf_valid   <= 1'b0;   // 本拍已空，转由 !active 预载或下一拍重试
                    end
                end
            end else begin
                // 行进中无数据（欠载恢复）：FIFO 一到货立即续传
                if (!fifo_empty) begin
                    fifo_rd_en  <= 1'b1;
                    pix_buf     <= fifo_rd_data;
                    pixel_data  <= fifo_rd_data[15:0];
                    pix_cnt     <= 3'd0;
                    buf_valid   <= 1'b1;
                    pixel_valid <= 1'b1;
                end else begin
                    pixel_data  <= 16'd0;
                    pixel_valid <= 1'b0;
                end
            end
        end
    end
end

endmodule
