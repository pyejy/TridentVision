// =============================================================================
// gvcp_controller.v
// GVCP 控制状态机 (FPGA 端) — 2026-07 按海泰相机实测抓包序列完整重写
//
// 实测取流序列 (wireshark_pca.pcapng + 原始socket实测确认):
//   1. DISCOVERY 广播 (42,11,cmd=0x0002,len=0) → ACK 为广播包,
//      提取相机 IP (payload beat11) 与 MAC (beat4/5)
//   2. WRITEREG 0x0A00 = 2        CCP 控制权
//   3. WRITEREG 0x0D00 = 5000     SCP  流通道端口 (FPGA侧接收端口)
//   4. WRITEREG 0x0D04 = 1400     SCPS 流包大小
//   5. WRITEREG 0x0D18 = MY_IP    SCDA 流目的地址
//   6. WRITEREG 0x0D08 = 0        SCPD 包间延迟
//   7. WRITEREG 0x0938 = 15000    心跳超时 (ms)
//   8. 1字节 0x00 → 相机:3959     流激活 (源端口=SCP 5000, 无ACK)
//   9. WRITEREG 0x10000018 = 1    海泰自定义: 使能 (写0报0x8002)
//  10. WRITEREG 0x10000014 = 1    海泰自定义: 触发 → 开始出图
//
// 关键修正 (相对旧版):
//   - GVCP ACK 没有 0x42 前缀! 前2字节直接是 status (旧版要求首字节0x42,
//     status=0 时首字节是 0x00, 所有 ACK 都被误判丢弃 — 致命 bug)
//   - REG_SCP 真实地址是 0x0D00 (旧版用 0x0D1C)
//   - 触发寄存器是 0x10000014 (旧版用 0x00030204)
//   - ACK 解析由 rxd_dst_port==GVCP_SRC_PORT 门控, 避免 GVSP 流误触发
//   - 相机 IP/MAC 来自 DISCOVERY, 不再硬编码
// 时钟: gmii_rxc (125MHz)
// =============================================================================
module gvcp_controller (
    input wire clk,              // gmii_rxc = 125MHz
    input wire rst_n,

    // ARP 接口（保留用于上层被动应答; 本控制器不再主动 ARP ——
    // 相机 MAC 直接从 DISCOVERY ACK 提取）
    input wire arp_rx_done,
    input wire arp_rx_type,
    input wire [47:0] arp_source_mac,
    input wire [31:0] arp_source_ip,
    output reg arp_tx_en,
    output reg arp_tx_type,
    output reg [47:0] arp_dest_mac,
    output reg [31:0] arp_dest_ip,
    input wire arp_tx_done,

    // UDP RX 接口（来自 udp_rxd，用于接收 GVCP ACK）
    input wire rxd_pkt_done,
    input wire rxd_wr_en,
    input wire [31:0] rxd_wr_data,
    input wire [15:0] rxd_wr_byte_num,
    input wire [15:0] rxd_dst_port,    // UDP目的端口 (包级锁存)

    // GVCP TX 接口（连接到 udp_txd_gvcp）
    output reg gvcp_tx_start,
    output reg [15:0] gvcp_tx_byte_num,
    output reg [31:0] gvcp_tx_data,
    input wire gvcp_tx_request,
    input wire gvcp_tx_done,
    output reg [15:0] gvcp_tx_src_port,  // 动态源端口 (激活包=5000)
    output reg [15:0] gvcp_tx_dst_port,  // 动态目的端口 (激活包=3959)
    output reg [47:0] gvcp_dest_mac,     // 目的MAC (Discovery=广播)
    output reg [31:0] gvcp_dest_ip,      // 目的IP  (Discovery=广播)

    // 状态输出
    output reg gvcp_ready,
    output reg [4:0]  dbg_state,
    output reg [2:0]  dbg_wr_step,       // 当前 WRITEREG 步骤 (0~7)
    output reg [47:0] cam_mac,
    output reg [31:0] cam_ip,
    output reg cam_valid,
    output reg [2:0]  dbg_cmd_retry,
    output reg [2:0]  dbg_hb_fail,

    // 产品化①-B：GVSP 流静默看门狗踢入（clk_50 域电平，本模块内双拍同步）
    // S_RUNNING/S_HB_SEND/S_HB_WAIT（流应开簇）内有效 → 踢 S_ERROR 全量重初始化
    input  wire        wd_kick,

    // §33 必修②：GVSP 帧起始脉冲（gvsp_parser，与本模块同 125MHz eth1_rxc 域，免 CDC）
    // 用于"心跳活但无帧"空心 RUNNING 检测：N 秒无 frame_start → 主动重初始化
    input  wire        frame_start
);

// =========================================================================
// 参数
// =========================================================================
parameter MY_MAC = 48'h12_34_56_78_90_ab;
parameter MY_IP  = {8'd192, 8'd168, 8'd8, 8'd10};
parameter FPGA_GVSP_PORT = 16'd5000;    // SCP: FPGA 接收 GVSP 的端口
parameter GVCP_SRC_PORT  = 16'd1234;    // GVCP 命令源端口 (ACK 回到这里)
parameter CAM_GVCP_PORT  = 16'd3956;    // 相机 GVCP 端口
parameter CAM_GVSP_PORT  = 16'd3959;    // 相机 GVSP 端口 (激活包目标)

// 超时计数（125MHz, 仿真可用参数覆盖）
parameter CMD_TIMEOUT = 32'd25_000_000;   // 200ms 命令应答超时
parameter LINK_WAIT   = 32'd250_000_000;  // 2s 上电链路等待
parameter ERROR_WAIT  = 32'd625_000_000;  // 5s 错误后重启
parameter HB_PERIOD   = 32'd625_000_000;  // 5s 心跳周期 (< 相机15s超时)
parameter ACT_GAP     = 32'd1_250_000;    // 10ms 激活包后间隔

parameter CMD_RETRY_MAX = 3'd3;
parameter HB_FAIL_MAX   = 3'd3;

// §33 必修①：kick 宽限期——进 S_RUNNING 后此窗口内不理 wd_kick
// （原则：kick 只能踢"持续静默且已给足首帧时间"的情形；500ms ≥ 2 帧周期@16fps 含裕量）
parameter KICK_GRACE        = 32'd62_500_000;    // 500ms @125MHz
// §33 必修②：空心 RUNNING 兜底——流应开簇内持续无 frame_start 达此值 → 主动 S_ERROR 重初始化
// （覆盖 eth1_rxc 冻结-续跑分叉与心跳活但不出流；10s > 看门狗 3s+宽限，外部门狗仍为主防线）
parameter FRAME_SILENCE_MAX = 32'd1_250_000_000; // 10s @125MHz

// 提前声明: wr_table 函数引用该寄存器
reg [3:0]  wr_step_r;

// =========================================================================
// WRITEREG 序列表: step → {寄存器地址, 值}
// 步骤 0~5 在激活包之前, 6~9 在激活包之后
// 步骤 6~9 (使能→曝光→增益→触发) 为 2026-07-19 新增/调序:
//   相机 Flash 中的曝光残值可能极小, 导致链路正常但画面近黑 (实测像素仅 2~15/255)。
//   顺序严格匹配 PC 实测脚本 grab_one_frame.py: 先写 0x10000018 使能, 再写曝光/增益, 最后触发。
//   曝光诊断结论 (2026-07-19): 1000ms 档实测屏幕每秒刷新一次且过曝,
//   证明曝光写通路正常; 100ms 偏暗/1000ms 过曝, 折中取 300ms (~3.3fps)。
//   0x10000130 单位=100ns, 帧周期≈曝光+2.6ms。
//   0x10000138 为 IEEE754 float (8.0 = 0x41000000)。
// =========================================================================
function [63:0] wr_table(input [3:0] step);
    case (step)
        4'd0: wr_table = {32'h0000_0A00, 32'd2};      // CCP = ControlAccess
        4'd1: wr_table = {32'h0000_0D00, {16'd0, FPGA_GVSP_PORT}}; // SCP
        4'd2: wr_table = {32'h0000_0D04, 32'd1400};   // SCPS 包大小
        4'd3: wr_table = {32'h0000_0D18, MY_IP};      // SCDA 流目的IP
        4'd4: wr_table = {32'h0000_0D08, 32'd0};      // SCPD 包延迟
        4'd5: wr_table = {32'h0000_0938, 32'd15000};  // 心跳超时 ms
        4'd6: wr_table = {32'h1000_0018, 32'd1};      // 海泰: 使能 (必须先于曝光!)
        4'd7: wr_table = {32'h1000_0130, 32'd600000};  // 曝光 60ms (100ns 单位, ~16fps)
                                                      // 2026-07-24 标定: 3ms 实测 mean=4.6(线性不饱和),
                                                      // 目标 mean~90 → 3ms×90/4.6≈59ms 取 60ms;
                                                      // (300ms 过曝 mean 213 含削顶, 真实线性 ~400-500)
        4'd8: wr_table = {32'h1000_0138, 32'h4100_0000}; // 模拟增益 8.0 (float)
        4'd9: wr_table = {32'h1000_0014, 32'd1};      // 海泰: 触发
        default: wr_table = 64'd0;
    endcase
endfunction

wire [63:0] wr_entry = wr_table(wr_step_r);
wire [31:0] wr_addr  = wr_entry[63:32];
wire [31:0] wr_value = wr_entry[31:0];

// =========================================================================
// 状态机
// =========================================================================
localparam S_IDLE      = 5'd0;
localparam S_WAIT_LINK = 5'd1;
localparam S_DISC_SEND = 5'd2;   // 发 DISCOVERY 广播
localparam S_DISC_WAIT = 5'd3;   // 等 DISCOVERY ACK (提取相机IP/MAC)
localparam S_WR_SEND   = 5'd4;   // 发 WRITEREG[wr_step]
localparam S_WR_WAIT   = 5'd5;   // 等 WRITEREG ACK
localparam S_ACT_SEND  = 5'd6;   // 发 1 字节激活包 → 相机:3959
localparam S_ACT_GAP   = 5'd7;   // 激活后间隔 (无ACK)
localparam S_RUNNING   = 5'd8;   // 取流运行中
localparam S_HB_SEND   = 5'd9;   // 发心跳 READREG(CCP)
localparam S_HB_WAIT   = 5'd10;  // 等心跳 ACK
localparam S_ERROR     = 5'd11;

reg [4:0]  state;
reg [31:0] timeout_cnt;
reg [31:0] hb_cnt;
reg [31:0] wait_cnt;
reg [2:0]  cmd_retry_cnt;
reg [2:0]  hb_fail_cnt;
reg [15:0] req_id;
// §33 必修①/②计数器
reg [31:0] run_grace_cnt;   // S_RUNNING 进入后的 kick 宽限计时（饱和 KICK_GRACE）
reg [31:0] fs_sil_cnt;      // 流应开簇内无 frame_start 计时（饱和 FRAME_SILENCE_MAX）

// TX 数据缓冲区 (WRITEREG 最大 16 字节 = 4 字)
reg [31:0] tx_buffer [0:3];
reg [2:0]  tx_buf_ptr;

// ACK 解析
reg [6:0]  rxd_beat_cnt;
reg        pkt_hdr_ok;      // 本包 status==0
reg [15:0] ack_cmd;
reg [15:0] ack_reqid;
reg        ack_valid;       // WRITEREG/READREG ACK 有效 (单拍)
reg [47:0] disc_mac;
reg [31:0] disc_ip;
reg        disc_valid;      // DISCOVERY ACK 的 IP/MAC 提取完成 (单拍)

wire rx_port_match = (rxd_dst_port == GVCP_SRC_PORT);

// =========================================================================
// 组合逻辑：GVCP TX 数据输出
// =========================================================================
always @(*) begin
    case (tx_buf_ptr)
        3'd0: gvcp_tx_data = tx_buffer[0];
        3'd1: gvcp_tx_data = tx_buffer[1];
        3'd2: gvcp_tx_data = tx_buffer[2];
        3'd3: gvcp_tx_data = tx_buffer[3];
        default: gvcp_tx_data = 32'h0;
    endcase
end

// =========================================================================
// 时序：TX 缓冲区指针
// =========================================================================
// 注意: udp_txd_gvcp 在 IP/UDP 头发送末尾会提前拉一次 gvcp_tx_request
// (其设计假设对端是 RAM/FIFO, 读使能后下一拍才出数)。
// 若此处从 0 开始计数, 该提前请求会把指针推到 1, 导致 tx_buffer[0]
// (GVCP 头: 42 11 00 02) 整字被跳过 — 实测上板发出 00000001_00000000。
// 故起始值取 3'd7 (等效 -1), 提前请求后恰好回到 0, 后续逐字对齐。
always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        tx_buf_ptr <= 3'd7;
    else begin
        if (gvcp_tx_start)
            tx_buf_ptr <= 3'd7;
        else if (gvcp_tx_request)
            tx_buf_ptr <= tx_buf_ptr + 1'b1;
    end
end

// =========================================================================
// UDP RX 解析：GVCP ACK (实测格式 — 无 0x42 前缀!)
//   beat 0: {status[15:0], ack_cmd[15:0]}
//   beat 1: {length[15:0], req_id[15:0]}
//   DISCOVERY ACK (len=248, 共64拍): beat4[15:0]=MAC[47:32], beat5=MAC[31:0],
//                                    beat11=当前IP  (MAC字段=2保留+6字节)
// 端口门控: 只解析 dst_port==GVCP_SRC_PORT 的包 (GVSP 流走 5000, 天然隔离)
// =========================================================================
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        rxd_beat_cnt <= 7'd0;
        pkt_hdr_ok   <= 1'b0;
        ack_cmd      <= 16'd0;
        ack_reqid    <= 16'd0;
        ack_valid    <= 1'b0;
        disc_mac     <= 48'd0;
        disc_ip      <= 32'd0;
        disc_valid   <= 1'b0;
    end else begin
        ack_valid  <= 1'b0;
        disc_valid <= 1'b0;

        if (rxd_wr_en && rx_port_match) begin
            case (rxd_beat_cnt)
                7'd0: begin
                    // 前2字节直接是 status — 无 0x42 前缀!
                    pkt_hdr_ok <= (rxd_wr_data[31:16] == 16'h0000);
                    ack_cmd    <= rxd_wr_data[15:0];
                end
                7'd1: begin
                    ack_reqid <= rxd_wr_data[15:0];
                    ack_valid <= pkt_hdr_ok;   // status==0 才认为 ACK 有效
                end
                7'd4:  if (pkt_hdr_ok) disc_mac[47:32] <= rxd_wr_data[15:0];
                7'd5:  if (pkt_hdr_ok) disc_mac[31:0]  <= rxd_wr_data;
                // MAC 字段为 8 字节: 2 字节保留(0) + 6 字节 MAC
                // beat4[15:0]=MAC[47:32], beat5[31:0]=MAC[31:0]
                // (实测真相机 dc:a5:01:be:29:31; 曾错取 beat4 全量导致
                //  cam_mac=00:00:dc:a5:01:be, 单播 WRITEREG 被相机网卡丢弃)
                7'd11: if (pkt_hdr_ok && ack_cmd == 16'h0003) begin
                    disc_ip    <= rxd_wr_data;
                    disc_valid <= 1'b1;
                end
                default: ;
            endcase
            rxd_beat_cnt <= rxd_beat_cnt + 7'd1;
        end
        // pkt_done 与末拍 wr_en 同拍 — 必须先处理完本拍数据再归零,
        // 不能用 if/else 优先级 (否则 2 拍短 ACK 的 beat1 被吞掉)
        if (rxd_pkt_done) begin
            rxd_beat_cnt <= 7'd0;
            pkt_hdr_ok   <= 1'b0;
        end
    end
end

// =========================================================================
// 看门狗踢入同步（clk_50 域 wd_kick 电平 → 本域双拍；流应开簇内有效）
// =========================================================================
reg wd_kick_m, wd_kick_s;
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin wd_kick_m <= 1'b0; wd_kick_s <= 1'b0; end
    else        begin wd_kick_m <= wd_kick; wd_kick_s <= wd_kick_m; end
end

// =========================================================================
// 主状态机
// =========================================================================
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state <= S_IDLE;
        gvcp_ready <= 1'b0;
        gvcp_tx_start <= 1'b0;
        gvcp_tx_byte_num <= 16'd0;
        gvcp_tx_src_port <= GVCP_SRC_PORT;
        gvcp_tx_dst_port <= CAM_GVCP_PORT;
        gvcp_dest_mac <= 48'hff_ff_ff_ff_ff_ff;
        gvcp_dest_ip  <= 32'hff_ff_ff_ff;
        arp_tx_en <= 1'b0;
        arp_tx_type <= 1'b0;
        arp_dest_mac <= 48'h0;
        arp_dest_ip <= 32'h0;
        cam_mac <= 48'h0;
        cam_ip <= 32'h0;
        cam_valid <= 1'b0;
        wr_step_r <= 3'd0;
        timeout_cnt <= 32'd0;
        hb_cnt <= 32'd0;
        wait_cnt <= 32'd0;
        cmd_retry_cnt <= 3'd0;
        hb_fail_cnt <= 3'd0;
        req_id <= 16'd1;
        run_grace_cnt <= 32'd0;
        fs_sil_cnt <= 32'd0;
        tx_buffer[0] <= 32'h0;
        tx_buffer[1] <= 32'h0;
        tx_buffer[2] <= 32'h0;
        tx_buffer[3] <= 32'h0;
    end else begin
        gvcp_tx_start <= 1'b0;   // 单拍脉冲
        arp_tx_en <= 1'b0;       // 主动 ARP 不再使用

        case (state)
            // ---------------------------------------------------------------
            S_IDLE: begin
                gvcp_ready <= 1'b0;
                cam_valid <= 1'b0;
                wr_step_r <= 3'd0;
                cmd_retry_cnt <= 3'd0;
                hb_fail_cnt <= 3'd0;
                req_id <= 16'd1;
                wait_cnt <= 32'd0;
                run_grace_cnt <= 32'd0;   // §33 ①：每轮全新初始化重置宽限
                fs_sil_cnt <= 32'd0;      // §33 ②：重置静默计时
                state <= S_WAIT_LINK;
            end

            // ---------------------------------------------------------------
            S_WAIT_LINK: begin
                if (wait_cnt >= LINK_WAIT) begin
                    wait_cnt <= 32'd0;
                    state <= S_DISC_SEND;
                end else
                    wait_cnt <= wait_cnt + 1'b1;
            end

            // ---------------------------------------------------------------
            // 步骤1: DISCOVERY 广播 → 提取相机 IP/MAC
            // ---------------------------------------------------------------
            S_DISC_SEND: begin
                tx_buffer[0] <= {8'h42, 8'h11, 16'h0002}; // key, flags=0x11, DISCOVERY
                tx_buffer[1] <= {16'h0000, req_id};        // length=0
                gvcp_tx_byte_num <= 16'd8;
                gvcp_dest_mac <= 48'hff_ff_ff_ff_ff_ff;    // 广播
                gvcp_dest_ip  <= 32'hff_ff_ff_ff;
                gvcp_tx_src_port <= GVCP_SRC_PORT;
                gvcp_tx_dst_port <= CAM_GVCP_PORT;
                gvcp_tx_start <= 1'b1;
                cmd_retry_cnt <= cmd_retry_cnt + 1'b1;
                timeout_cnt <= 32'd0;
                state <= S_DISC_WAIT;
            end

            S_DISC_WAIT: begin
                if (disc_valid && ack_reqid == req_id) begin
                    cam_ip <= disc_ip;
                    cam_mac <= disc_mac;
                    cam_valid <= 1'b1;
                    req_id <= req_id + 1'b1;
                    cmd_retry_cnt <= 3'd0;
                    wr_step_r <= 3'd0;
                    state <= S_WR_SEND;
                end else if (timeout_cnt >= CMD_TIMEOUT) begin
                    if (cmd_retry_cnt >= CMD_RETRY_MAX)
                        state <= S_ERROR;
                    else
                        state <= S_DISC_SEND;
                end else
                    timeout_cnt <= timeout_cnt + 1'b1;
            end

            // ---------------------------------------------------------------
            // 步骤2~7, 9~10: WRITEREG 序列 (wr_table 查表)
            // ---------------------------------------------------------------
            S_WR_SEND: begin
                tx_buffer[0] <= {8'h42, 8'h01, 16'h0082}; // key, flags=0x01, WRITEREG
                tx_buffer[1] <= {16'h0008, req_id};        // length=8
                tx_buffer[2] <= wr_addr;
                tx_buffer[3] <= wr_value;
                gvcp_tx_byte_num <= 16'd16;
                gvcp_dest_mac <= cam_mac;
                gvcp_dest_ip  <= cam_ip;
                gvcp_tx_src_port <= GVCP_SRC_PORT;
                gvcp_tx_dst_port <= CAM_GVCP_PORT;
                gvcp_tx_start <= 1'b1;
                cmd_retry_cnt <= cmd_retry_cnt + 1'b1;
                timeout_cnt <= 32'd0;
                state <= S_WR_WAIT;
            end

            S_WR_WAIT: begin
                if (ack_valid && ack_reqid == req_id && ack_cmd == 16'h0083) begin
                    req_id <= req_id + 1'b1;
                    cmd_retry_cnt <= 3'd0;
                    if (wr_step_r == 3'd5) begin
                        // 前6步完成 → 发激活包
                        state <= S_ACT_SEND;
                    end else if (wr_step_r == 4'd9) begin
                        // 触发完成 → 相机开始出图
                        state <= S_RUNNING;
                        gvcp_ready <= 1'b1;
                        hb_cnt <= 32'd0;
                        run_grace_cnt <= 32'd0;   // §33 ①：RUNNING 进入即起算宽限
                        fs_sil_cnt <= 32'd0;      // §33 ②：起算无帧静默
                    end else begin
                        wr_step_r <= wr_step_r + 1'b1;
                        state <= S_WR_SEND;
                    end
                end else if (timeout_cnt >= CMD_TIMEOUT) begin
                    if (cmd_retry_cnt >= CMD_RETRY_MAX)
                        state <= S_ERROR;
                    else
                        state <= S_WR_SEND;   // 同 req_id 重发
                end else
                    timeout_cnt <= timeout_cnt + 1'b1;
            end

            // ---------------------------------------------------------------
            // 步骤8: 1字节 0x00 → 相机:3959 (源端口=SCP 5000, 无ACK)
            // ---------------------------------------------------------------
            S_ACT_SEND: begin
                tx_buffer[0] <= 32'h0000_0000;   // 1 字节 0x00 (发高字节)
                gvcp_tx_byte_num <= 16'd1;
                gvcp_dest_mac <= cam_mac;
                gvcp_dest_ip  <= cam_ip;
                gvcp_tx_src_port <= FPGA_GVSP_PORT;  // 源端口 = SCP
                gvcp_tx_dst_port <= CAM_GVSP_PORT;   // 目的 = 3959
                gvcp_tx_start <= 1'b1;
                wait_cnt <= 32'd0;
                state <= S_ACT_GAP;
            end

            S_ACT_GAP: begin
                // UDP 无 ACK, 等 10ms 让相机完成流通道激活
                if (wait_cnt >= ACT_GAP) begin
                    wr_step_r <= 3'd6;          // 继续使能+触发
                    cmd_retry_cnt <= 3'd0;
                    state <= S_WR_SEND;
                end else
                    wait_cnt <= wait_cnt + 1'b1;
            end

            // ---------------------------------------------------------------
            S_RUNNING: begin
                gvcp_ready <= 1'b1;
                // §33 ①：宽限计时（饱和）；②：无帧静默计时（frame_start 即清）
                if (run_grace_cnt < KICK_GRACE)
                    run_grace_cnt <= run_grace_cnt + 1'b1;
                if (frame_start)
                    fs_sil_cnt <= 32'd0;
                else if (fs_sil_cnt < FRAME_SILENCE_MAX)
                    fs_sil_cnt <= fs_sil_cnt + 1'b1;
                if (wd_kick_s && run_grace_cnt >= KICK_GRACE) begin
                    state <= S_ERROR;        // 看门狗：宽限期后仍持续静默，全量重初始化
                end else if (fs_sil_cnt >= FRAME_SILENCE_MAX) begin
                    state <= S_ERROR;        // §33 ②：心跳活但 N 秒无帧（空心 RUNNING）→ 主动重初始化
                end else if (hb_cnt >= HB_PERIOD) begin
                    hb_cnt <= 32'd0;
                    state <= S_HB_SEND;
                end else
                    hb_cnt <= hb_cnt + 1'b1;
            end

            // ---------------------------------------------------------------
            // 心跳: READREG(CCP), 周期 5s << 相机 15s 超时
            // ---------------------------------------------------------------
            S_HB_SEND: begin
                if (run_grace_cnt < KICK_GRACE)
                    run_grace_cnt <= run_grace_cnt + 1'b1;
                if (frame_start)
                    fs_sil_cnt <= 32'd0;
                else if (fs_sil_cnt < FRAME_SILENCE_MAX)
                    fs_sil_cnt <= fs_sil_cnt + 1'b1;
                if (wd_kick_s && run_grace_cnt >= KICK_GRACE) begin
                    state <= S_ERROR;        // 看门狗：宽限期后仍持续静默，全量重初始化
                end else if (fs_sil_cnt >= FRAME_SILENCE_MAX) begin
                    state <= S_ERROR;        // §33 ②：空心 RUNNING 兜底
                end else begin
                tx_buffer[0] <= {8'h42, 8'h01, 16'h0080}; // READREG
                tx_buffer[1] <= {16'h0004, req_id};        // length=4
                tx_buffer[2] <= 32'h0000_0A00;             // CCP
                gvcp_tx_byte_num <= 16'd12;
                gvcp_dest_mac <= cam_mac;
                gvcp_dest_ip  <= cam_ip;
                gvcp_tx_src_port <= GVCP_SRC_PORT;
                gvcp_tx_dst_port <= CAM_GVCP_PORT;
                gvcp_tx_start <= 1'b1;
                timeout_cnt <= 32'd0;
                state <= S_HB_WAIT;
                end
            end

            S_HB_WAIT: begin
                if (run_grace_cnt < KICK_GRACE)
                    run_grace_cnt <= run_grace_cnt + 1'b1;
                if (frame_start)
                    fs_sil_cnt <= 32'd0;
                else if (fs_sil_cnt < FRAME_SILENCE_MAX)
                    fs_sil_cnt <= fs_sil_cnt + 1'b1;
                if (wd_kick_s && run_grace_cnt >= KICK_GRACE) begin
                    state <= S_ERROR;        // 看门狗：宽限期后仍持续静默，全量重初始化
                end else if (fs_sil_cnt >= FRAME_SILENCE_MAX) begin
                    state <= S_ERROR;        // §33 ②：空心 RUNNING 兜底
                end else if (ack_valid && ack_reqid == req_id && ack_cmd == 16'h0081) begin
                    req_id <= req_id + 1'b1;
                    hb_fail_cnt <= 3'd0;
                    state <= S_RUNNING;
                end else if (timeout_cnt >= CMD_TIMEOUT) begin
                    hb_fail_cnt <= hb_fail_cnt + 1'b1;
                    if (hb_fail_cnt >= HB_FAIL_MAX - 1'b1)
                        state <= S_ERROR;      // 连续失败, 全量重初始化
                    else
                        state <= S_HB_SEND;    // 立即重试 (远小于15s超时)
                end else
                    timeout_cnt <= timeout_cnt + 1'b1;
            end

            // ---------------------------------------------------------------
            S_ERROR: begin
                gvcp_ready <= 1'b0;
                if (wait_cnt >= ERROR_WAIT) begin
                    wait_cnt <= 32'd0;
                    state <= S_IDLE;           // 含 Discovery 全量重来
                end else
                    wait_cnt <= wait_cnt + 1'b1;
            end

            default: state <= S_IDLE;
        endcase

        dbg_state <= state;
        // wr_step_r 已扩到 4bit（10 步），dbg 探针仍是 3bit：饱和显示，避免 8/9 回卷成 0/1 误读
        dbg_wr_step <= (wr_step_r > 4'd7) ? 3'd7 : wr_step_r[2:0];
        dbg_cmd_retry <= cmd_retry_cnt;
        dbg_hb_fail <= hb_fail_cnt;
    end
end

endmodule
