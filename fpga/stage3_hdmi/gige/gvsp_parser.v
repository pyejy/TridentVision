// =============================================================================
// gvsp_parser.v
// GigE Vision Streaming Protocol (GVSP) 轻量级解析器
// 版本: GVSP 2.0, EI=0 (16-bit block_id, 24-bit packet_id, 8-byte header)
// 时钟: gmii_rxc (125MHz)
// 输入: UDP payload, 32-bit 宽, rxd_wr_en 有效时数据有效
// 输出: 8-bit 像素流, pixel_valid 每拍一个像素
// 策略:
//   - 只解析 GVSP Header 的 packet_format 字段
//   - Leader(0x01): 提取元数据, 输出 frame_start
//   - Payload: 跳过 8-byte header, 后续所有字节作为像素输出
//   - Trailer(0x02): 输出 frame_done (在 S_HDR_B0 检测到时单拍脉冲)
//   - 不做重传/重排/乱序恢复, 丢包时标记 pkt_lost 继续运行
// =============================================================================
module gvsp_parser (
    input  wire        clk,             // gmii_rxc = 125MHz
    input  wire        rst_n,
    // 来自 udp_rxd (UDP payload, 32-bit 宽, 大端序)
    input  wire        rxd_pkt_done,   // UDP 包接收完成脉冲
    input  wire        rxd_wr_en,      // UDP payload 写使能
    input  wire [31:0] rxd_wr_data,    // UDP payload 数据
    input  wire [15:0] rxd_wr_byte_num,// UDP payload 字节数
    input  wire [15:0] rxd_dst_port,   // UDP 目的端口 (包级锁存)
    // 输出像素流 (每拍最多1个像素)
    output reg  [7:0]  pixel_data,     // 像素数据 (Mono8/Bayer8)
    output reg         pixel_valid,    // 像素有效
    output reg         frame_start,    // 新帧开始脉冲 (Leader 检测)
    output reg         frame_done,     // 帧完成脉冲 (Trailer/计数满)
    // Leader 提取的元数据
    output reg  [31:0] leader_pixel_format,
    output reg         pixel_format_valid,   // Leader 解析完成, pixel_format 有效
    output reg         format_mismatch,      // 收到的格式不是预期 (BayerGR8)
    output reg  [31:0] leader_size_x,
    output reg  [31:0] leader_size_y,
    output reg  [15:0] block_id,
    // 调试
    output reg  [15:0] payload_pkt_cnt,
    output reg         pkt_lost,
    // P4-O4: 帧级丢包粘滞（frame_start 清零，pkt_lost 置位，eth1_rxc 域 level）
    // 供 g2d 适配器整帧作废判据；packet_id 不连续即置位，下一帧 Leader 自清。
    output reg         frame_lost,
    output reg  [3:0]  dbg_state
);

// GVSP packet_format 定义 (实测确认: Leader=0x01, Trailer=0x02, Payload=0x03)
localparam FMT_LEADER  = 8'h01;
localparam FMT_TRAILER = 8'h02;  // 16字节帧尾包
localparam FMT_PAYLOAD = 8'h03;  // 图像数据包

// GVSP 流目的端口 (SCP 寄存器 0x0D00 配置值)
// GVCP ACK (port 1234) 与 GVSP 共用 udp_rxd 接口, 入口门控防止误解析
localparam GVSP_PORT = 16'd5000;

// 期望参数 (用于验证)
localparam EXP_SIZE_X = 32'd640;
localparam EXP_SIZE_Y = 32'd480;
localparam EXP_PIXCNT = 32'd307200;  // 640*480

// GVSP Pixel Format 定义 (常用)
localparam PF_MONO8    = 32'h01080001;  // Mono 8-bit
localparam PF_BAYGR8   = 32'h01080008;  // Bayer GR 8-bit (摄像头实际格式)
localparam PF_BAYRG8   = 32'h01080009;  // Bayer RG 8-bit
localparam PF_BAYGB8   = 32'h0108000A;  // Bayer GB 8-bit
localparam PF_BAYBG8   = 32'h0108000B;  // Bayer BG 8-bit

// 支持的像素格式列表 (1 byte/pixel)
localparam PF_1BYTE_MASK = 32'hFF000000;
localparam PF_1BYTE_MONO = 32'h01000000;  // Mono
localparam PF_1BYTE_BAYER= 32'h01000000;  // Bayer (same color flag as Mono)

// =========================================================================
// 状态机
// =========================================================================
localparam S_IDLE        = 4'd0;   // 等待 UDP 包
localparam S_HDR_B0      = 4'd1;   // 读取 status + block_id
localparam S_HDR_B1      = 4'd2;   // 读取 format + packet_id
localparam S_LEADER      = 4'd3;   // Leader payload 解析
localparam S_PAYLOAD     = 4'd4;   // Payload 像素输出
localparam S_TRAILER     = 4'd5;   // Trailer 处理
localparam S_DRAIN       = 4'd6;   // 排空剩余数据

(* INIT = "4'b0000" *) reg [3:0] state;

// GVSP Header 字段
reg [15:0] rx_status;
reg [15:0] rx_block_id;
reg [7:0]  rx_format;
reg [23:0] rx_packet_id;
reg [23:0] prev_packet_id;

// 字节级输出缓冲 (将 32-bit 输入拆分为逐字节输出)
reg [7:0]  byte_buf [0:3];
reg [2:0]  byte_cnt;       // 缓冲区内有效字节数 (0~4)
reg [2:0]  byte_rd_idx;    // 当前读索引
reg        has_new_data;   // 本拍有新 32-bit 数据

// Leader 解析
reg [4:0]  leader_beat_cnt;     // Leader payload 内 32-bit beat 计数
reg        leader_fmt_valid;

// 像素计数
reg [18:0] frame_pixel_cnt;     // 本帧已输出像素数

// 包内总字节数跟踪
reg [15:0] pkt_byte_cnt;

// 初始状态
initial state = S_IDLE;

// =========================================================================
// 字节缓冲管理
// 输入: 32-bit 大端数据 (b0=MSB, b3=LSB)
// 输出: 逐字节, 每拍 1 字节
// =========================================================================
wire [7:0] din_b0 = rxd_wr_data[31:24];
wire [7:0] din_b1 = rxd_wr_data[23:16];
wire [7:0] din_b2 = rxd_wr_data[15:8];
wire [7:0] din_b3 = rxd_wr_data[7:0];

// 从缓冲区读取当前字节
wire [7:0] cur_byte = byte_buf[byte_rd_idx];

// =========================================================================
// 组合逻辑: 决定下一状态的像素输出
// =========================================================================
wire        buf_empty = (byte_cnt == 3'd0);
wire        buf_avail = (byte_cnt > 3'd0);

// 新数据到来时缓冲区更新
wire [2:0]  byte_cnt_next = buf_avail ? (has_new_data ? byte_cnt + 3'd3 : byte_cnt - 3'd1)
                                        : (has_new_data ? 3'd3 : 3'd0);
// 注意: 如果本拍既读又写, net change = +4 -1 = +3
// 如果本拍只读不写, net change = -1
// 如果本拍只写不读, net change = +4 (从空开始)
// 但如果 buf_avail 且 has_new_data, 读一个(+0) 写4个(+4) 然后 rd_idx 推进 -> +3

// =========================================================================
// 主状态机 (同步时序)
// =========================================================================
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state            <= S_IDLE;
        pixel_data       <= 8'd0;
        pixel_valid      <= 1'b0;
        frame_start      <= 1'b0;
        frame_done       <= 1'b0;
        block_id         <= 16'd0;
        leader_pixel_format <= 32'd0;
        leader_size_x    <= 32'd0;
        leader_size_y    <= 32'd0;
        payload_pkt_cnt  <= 16'd0;
        pkt_lost         <= 1'b0;
        pixel_format_valid <= 1'b0;
        format_mismatch  <= 1'b0;
        rx_status        <= 16'd0;
        rx_block_id      <= 16'd0;
        rx_format        <= 8'd0;
        rx_packet_id     <= 24'd0;
        prev_packet_id   <= 24'hFF_FFFF;
        byte_cnt         <= 3'd0;
        byte_rd_idx      <= 3'd0;
        has_new_data     <= 1'b0;
        leader_beat_cnt  <= 5'd0;
        leader_fmt_valid <= 1'b0;
        frame_pixel_cnt  <= 19'd0;
        pkt_byte_cnt     <= 16'd0;
        dbg_state        <= 4'd0;
    end else begin
        // 默认脉冲
        pixel_valid <= 1'b0;
        frame_start <= 1'b0;
        frame_done  <= 1'b0;
        dbg_state   <= state;
        has_new_data <= rxd_wr_en;

        // 缓冲区管理 (通用)
        if (rxd_wr_en) begin
            byte_buf[0] <= din_b0;
            byte_buf[1] <= din_b1;
            byte_buf[2] <= din_b2;
            byte_buf[3] <= din_b3;
        end

        case (state)
            // ---------------------------------------------------------------
            // S_IDLE: 等待 UDP payload 开始
            // ---------------------------------------------------------------
            S_IDLE: begin
                byte_cnt     <= 3'd0;
                byte_rd_idx  <= 3'd0;
                pkt_byte_cnt <= 16'd0;
                leader_beat_cnt <= 5'd0;
                leader_fmt_valid <= 1'b0;

                if (rxd_wr_en && rxd_dst_port == GVSP_PORT) begin
                    // 收到第一拍 32-bit = GVSP Header bytes 0-3
                    // (端口门控: 非 GVSP 端口的包如 GVCP ACK 直接忽略)
                    rx_status   <= {din_b0, din_b1};
                    rx_block_id <= {din_b2, din_b3};
                    pkt_byte_cnt <= 16'd4;
                    state        <= S_HDR_B0;
                end
            end

            // ---------------------------------------------------------------
            // S_HDR_B0: 已读 bytes 0-3, 等待 bytes 4-7
            // 注意: bytes 4 = format, bytes 5-7 = packet_id
            // ---------------------------------------------------------------
            S_HDR_B0: begin
                if (rxd_wr_en) begin
                    rx_format        <= din_b0;
                    rx_packet_id[23:16] <= din_b1;
                    rx_packet_id[15:8]  <= din_b2;
                    rx_packet_id[7:0]   <= din_b3;
                    pkt_byte_cnt     <= pkt_byte_cnt + 16'd4;

                    // 丢包检测: Payload 的 packet_id 应 = 前一 Payload + 1 (Leader 记 0)
                    if (din_b0 == FMT_PAYLOAD) begin
                        if (prev_packet_id != 24'hFF_FFFF &&
                            {din_b1, din_b2, din_b3} != prev_packet_id + 24'd1)
                            pkt_lost <= 1'b1;
                        prev_packet_id <= {din_b1, din_b2, din_b3};
                    end else if (din_b0 == FMT_LEADER) begin
                        prev_packet_id <= 24'd0;
                    end

                    // 根据 format 跳转
                    case (din_b0)
                        FMT_LEADER: begin
                            state       <= S_LEADER;
                            // 新帧检测
                            if (rx_block_id != block_id) begin
                                block_id    <= rx_block_id;
                                frame_start <= 1'b1;
                                payload_pkt_cnt <= 16'd0;
                                frame_pixel_cnt <= 19'd0;
                                pkt_lost    <= 1'b0;
                            end
                        end
                        FMT_TRAILER: begin
                            state       <= S_TRAILER;
                            frame_done  <= 1'b1;   // 帧完成脉冲 (单拍)
                        end
                        default: begin  // Payload (实测 type=0x03)
                            payload_pkt_cnt <= payload_pkt_cnt + 1'b1;
                            state           <= S_PAYLOAD;
                        end
                    endcase
                end else if (rxd_pkt_done) begin
                    // 异常: 包太短, 回 IDLE
                    state <= S_IDLE;
                end
            end

            // ---------------------------------------------------------------
            // S_LEADER: 解析 Leader payload (实测布局, 44字节包)
            // 8字节GVSP头之后, 每拍4字节:
            //   beat 0 (bytes 8-11):  reserved(2) + payload_type(2)=0x0001
            //   beat 1 (bytes 12-15): timestamp[63:32]
            //   beat 2 (bytes 16-19): timestamp[31:0]
            //   beat 3 (bytes 20-23): pixel_format[31:0] = 0x01080009 (BayerRG8)
            //   beat 4 (bytes 24-27): size_x = 640
            //   beat 5 (bytes 28-31): size_y = 480
            //   beat 6 (bytes 32-35): offset_x = 0
            //   beat 7 (bytes 36-39): offset_y = 0
            //   beat 8 (bytes 40-43): padding_x + padding_y
            // ---------------------------------------------------------------
            S_LEADER: begin
                if (rxd_wr_en) begin
                    leader_beat_cnt <= leader_beat_cnt + 1'b1;
                    pkt_byte_cnt    <= pkt_byte_cnt + 16'd4;

                    case (leader_beat_cnt)
                        5'd3: begin
                            // bytes 20-23: pixel_format 全字
                            leader_pixel_format <= {din_b0, din_b1, din_b2, din_b3};
                            leader_fmt_valid    <= 1'b1;
                        end
                        5'd4: leader_size_x <= {din_b0, din_b1, din_b2, din_b3};
                        5'd5: leader_size_y <= {din_b0, din_b1, din_b2, din_b3};
                    endcase

                    // Leader 共 9 个 payload beat (0..8), 读完或包结束
                    if (rxd_pkt_done || leader_beat_cnt >= 5'd8) begin
                        state <= S_IDLE;
                        // Leader 解析完成, pixel_format 有效
                        pixel_format_valid <= 1'b1;
                        // 实测格式 BayerRG8=0x01080009 (兼容 Mono8)
                        if (leader_pixel_format != PF_BAYRG8 &&
                            leader_pixel_format != PF_MONO8) begin
                            format_mismatch <= 1'b1;
                        end
                    end
                end else if (rxd_pkt_done) begin
                    state <= S_IDLE;
                end
            end

            // ---------------------------------------------------------------
            // S_PAYLOAD: 输出像素数据
            // GVSP header 已消耗 8 字节, 当前 rxd_wr_data 就是像素
            // 但注意: 进入 S_PAYLOAD 时, S_HDR_B0 刚读完 format, 
            // 下一拍 rxd_wr_en 来的是像素数据
            //
            // 策略: 使用 byte 缓冲, 尽可能每拍输出 1 像素
            // 当 rxd_wr_en 来: 加载 4 字节到缓冲
            // 每拍: 如果有缓冲数据, 输出 1 像素
            // ---------------------------------------------------------------
            S_PAYLOAD: begin
                // 像素输出 (只要有缓冲数据)
                if (byte_cnt > 3'd0) begin
                    pixel_data  <= cur_byte;
                    pixel_valid <= 1'b1;
                    frame_pixel_cnt <= frame_pixel_cnt + 19'd1;
                    byte_rd_idx <= (byte_rd_idx + 1'b1) & 3'd3;  // 环形回卷, 防越界
                    byte_cnt    <= byte_cnt - 3'd1;
                end

                // 加载新数据
                if (rxd_wr_en) begin
                    // 写 4 字节到缓冲 (从 rd_idx 之后的位置)
                    // 由于前面可能还有未读数据, 需要 careful indexing
                    // 简化: 使用环形缓冲, 但 4-byte 深度很小
                    // 这里用一种更简单的方式:
                    // 如果 byte_cnt==0, 直接加载并准备输出
                    // 否则, 加载到末尾
                    case (byte_cnt)
                        3'd0: begin
                            byte_buf[0] <= din_b0;
                            byte_buf[1] <= din_b1;
                            byte_buf[2] <= din_b2;
                            byte_buf[3] <= din_b3;
                            byte_rd_idx <= 3'd0;
                            byte_cnt    <= 3'd4;
                            pkt_byte_cnt <= pkt_byte_cnt + 16'd4;
                        end
                        3'd1: begin  // 还剩1个未读, 在 rd_idx 位置
                            // rd_idx 指向未读字节, 下一个可写位置是 rd_idx+1
                            byte_buf[(byte_rd_idx + 1) & 3'd3] <= din_b0;
                            byte_buf[(byte_rd_idx + 2) & 3'd3] <= din_b1;
                            byte_buf[(byte_rd_idx + 3) & 3'd3] <= din_b2;
                            byte_buf[(byte_rd_idx + 0) & 3'd3] <= din_b3;  // 覆盖已读位置
                            byte_cnt <= byte_cnt + 3'd3;  // +4 -1(已读) = +3
                            pkt_byte_cnt <= pkt_byte_cnt + 16'd4;
                        end
                        3'd2: begin
                            byte_buf[(byte_rd_idx + 0) & 3'd3] <= din_b0;  // 覆盖
                            byte_buf[(byte_rd_idx + 1) & 3'd3] <= din_b1;
                            byte_buf[(byte_rd_idx + 2) & 3'd3] <= din_b2;
                            byte_buf[(byte_rd_idx + 3) & 3'd3] <= din_b3;
                            byte_cnt <= byte_cnt + 3'd2;  // +4 -2 = +2
                            pkt_byte_cnt <= pkt_byte_cnt + 16'd4;
                        end
                        3'd3: begin
                            byte_buf[(byte_rd_idx + 1) & 3'd3] <= din_b0;
                            byte_buf[(byte_rd_idx + 2) & 3'd3] <= din_b1;
                            byte_buf[(byte_rd_idx + 3) & 3'd3] <= din_b2;
                            byte_buf[(byte_rd_idx + 0) & 3'd3] <= din_b3;  // 覆盖
                            byte_cnt <= byte_cnt + 3'd1;  // +4 -3 = +1
                            pkt_byte_cnt <= pkt_byte_cnt + 16'd4;
                        end
                        default: begin  // 3'd4 shouldn't happen if we read one
                            // 如果 byte_cnt==4 且我们没读(前面if没满足), 加载新数据
                            // 但如果 byte_cnt==4, 前面 pixel_valid 应该已经读了1个
                        end
                    endcase
                end

                // frame_done 仅由 Trailer 产生 (S_HDR_B0), 计数仅用于调试

                // 包结束: udp_rxd 的 pkt_done 与最后一拍 wr_en 同拍出现,
                // 必须转 S_DRAIN 排空缓冲(含刚载入的最后一拍), 由 S_DRAIN 自行回 IDLE
                if (rxd_pkt_done) begin
                    state <= S_DRAIN;
                end
            end

            // ---------------------------------------------------------------
            // S_DRAIN: 排空缓冲区中剩余像素
            // ---------------------------------------------------------------
            S_DRAIN: begin
                if (byte_cnt > 3'd0) begin
                    pixel_data  <= cur_byte;
                    pixel_valid <= 1'b1;
                    frame_pixel_cnt <= frame_pixel_cnt + 19'd1;
                    byte_rd_idx <= (byte_rd_idx + 1'b1) & 3'd3;  // 环形回卷, 防越界
                    byte_cnt    <= byte_cnt - 3'd1;
                end else begin
                    state <= S_IDLE;
                end
            end

            // ---------------------------------------------------------------
            // S_TRAILER: Trailer 包, 排空剩余数据
            // frame_done 已在 S_HDR_B0 检测到时单拍输出
            // ---------------------------------------------------------------
            S_TRAILER: begin
                frame_pixel_cnt <= 19'd0;
                if (rxd_pkt_done) begin
                    state <= S_IDLE;
                end else if (rxd_wr_en) begin
                    pkt_byte_cnt <= pkt_byte_cnt + 16'd4;
                end
            end

            default: state <= S_IDLE;
        endcase
    end
end

// P4-O4: 帧级丢包粘滞——新帧 Leader（frame_start）清零，帧内任何 packet_id 跳号
// （pkt_lost）置位并保持到下一帧。level 信号，供 ui_clk 域 2 级同步采样。
always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        frame_lost <= 1'b0;
    else if (frame_start)
        frame_lost <= 1'b0;
    else if (pkt_lost)
        frame_lost <= 1'b1;
end

endmodule
