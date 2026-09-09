// =============================================================================
// udp_rx_top.v
// 功能: 裁剪自 37eth_udp_loopback1 例程，仅保留 RGMII RX + ARP + UDP RXD
// 删除所有 TX 回环逻辑，只输出 UDP payload 数据
// 适用: Kintex7_BaseC_FMC 开发板, RTL8211E-VL PHY, ETH1
// =============================================================================
module udp_rx_top (
    input              clk,          // 50MHz 系统时钟
    input              rst_n,
    // RGMII 接口 (ETH1)
    input              phy_rxc,      // 125MHz RX clock (PHY 提供)
    input              phy_rx_ctrl,
    input       [3:0]  phy_rxd,
    output             phy_txc,      // 需要保持 PHY 的某些信号
    output             phy_tx_ctrl,
    output      [3:0]  phy_txd,
    output             phy_rstn,
    output      [1:0]  linkspeed,
    output             mdc,
    inout              mdio,
    // UDP RX 输出 (gmii_rxc 域, 125MHz)
    output             rxd_pkt_done,
    output             rxd_wr_en,
    output      [31:0] rxd_wr_data,
    output      [15:0] rxd_wr_byte_num,
    output      [15:0] rxd_dst_port,
    // GVCP 控制状态输出
    output             gvcp_ready,
    // 诊断输出 (gmii_rxc 域, 供 ILA 观测)
    output      [4:0]  dbg_gvcp_state,
    output      [2:0]  dbg_gvcp_step,
    output  reg        rx_seen,
    // 包级统计 (gmii_rxc 域)
    output  reg [15:0] dbg_last_dport,
    output  reg [7:0]  dbg_pkt_total,
    output  reg [7:0]  dbg_pkt_gvcp,
    output  reg [7:0]  dbg_pkt_gvsp,
    output  reg        dbg_tx_seen,
    output             dbg_cam_valid,
    // 最近一包来历 (gmii_rxc 域, 调试观测)
    output      [31:0] dbg_last_sip,
    output      [15:0] dbg_last_sport,
    output      [31:0] dbg_last_dip,
    // 产品化①-B：GVSP 流静默看门狗踢入（clk_50 域电平，gvcp_controller 内同步）
    input              wd_kick,
    // §33 必修②：GVSP 帧起始脉冲（gvsp_parser，gmii_rxc 同域）→ gvcp 空心 RUNNING 兜底
    input              frame_start
);

// 板卡 MAC / IP 配置
parameter  MY_MAC = 48'h12_34_56_78_90_ab;
parameter  MY_IP  = {8'd192,8'd168,8'd8,8'd10};      // FPGA 自身 IP
parameter  DEST_MAC = 48'hff_ff_ff_ff_ff_ff;
parameter  DEST_IP  = {8'd192,8'd168,8'd8,8'd100};    // 摄像头 IP (已手动配置)

wire          mdio_clk;
wire          iodelay_ref_clk;  // 200MHz for IDELAY

// GMII 接口
wire          gmii_rxc;
wire          gmii_rxdv;
wire  [7:0]   gmii_rxd;
wire          gmii_txc;

// ARP 信号
wire          arp_gmii_txen;
wire  [7:0]   arp_gmii_txd;
wire          arp_rx_done;
wire          arp_rx_type;
wire  [47:0]  source_mac;
wire  [31:0]  source_ip;
wire          arp_tx_en;
wire          arp_tx_type;
wire  [47:0]  destination_mac;
wire  [31:0]  desination_ip;
wire          arp_tx_done;

// UDP 信号 (RX)
wire          rxd_pkt_done;
wire          rxd_wr_en;
wire  [31:0]  rxd_wr_data;
wire  [15:0]  rxd_wr_byte_num;
wire  [15:0]  rxd_dst_port;

// GVCP TX 信号
wire          gvcp_gmii_txen;
wire  [7:0]   gvcp_gmii_txd;
wire          gvcp_tx_request;
wire  [31:0]  gvcp_tx_data;
wire          gvcp_tx_start;
wire  [15:0]  gvcp_tx_byte_num;   // 必须显式 16bit! 隐式 1bit 会截断包长(8/12→0)
wire          gvcp_tx_done;
wire          gvcp_crc_en;
wire          gvcp_crc_clear;
wire  [31:0]  gvcp_crc_data;
wire  [31:0]  gvcp_crc_next;
wire  [7:0]   gvcp_crc_d8;
wire  [15:0]  gvcp_tx_src_port;
wire  [15:0]  gvcp_tx_dst_port;
wire  [47:0]  gvcp_dest_mac;
wire  [31:0]  gvcp_dest_ip;

// GVCP 控制器信号
wire          gvcp_ready;
wire          gvcp_arp_tx_en;
wire          gvcp_arp_tx_type;
wire  [47:0]  gvcp_arp_dest_mac;
wire  [31:0]  gvcp_arp_dest_ip;
wire  [47:0]  cam_mac;
wire  [31:0]  cam_ip;

assign phy_rstn = rst_n;
assign gmii_txc = gmii_rxc;  // TX 时钟 = RX 时钟
assign gvcp_crc_d8 = gvcp_gmii_txd;

// =====================================================================
// TX 仲裁: ARP 优先 > GVCP
// 当 ARP 正在发送时（被动应答），GVCP 被阻塞
// =====================================================================
wire tx_active_arp = arp_gmii_txen;
wire tx_active_gvcp = gvcp_gmii_txen && !arp_gmii_txen;

// 组合仲裁输出
wire        arb_gmii_txen = tx_active_arp ? arp_gmii_txen : gvcp_gmii_txen;
wire [7:0]  arb_gmii_txd  = tx_active_arp ? arp_gmii_txd  : gvcp_gmii_txd;

// =====================================================================
// 被动 ARP 应答逻辑
// 当收到 ARP 请求 (arp_rx_type=0) 时，自动发送 ARP 应答
// 这需要外部控制 arp_top 的 tx_en 和 tx_type
// =====================================================================
reg arp_reply_active;
reg arp_reply_type;

always @(posedge gmii_rxc or negedge rst_n) begin
    if (!rst_n) begin
        arp_reply_active <= 1'b0;
    end else begin
        if (arp_rx_done && !arp_rx_type) begin
            // 收到 ARP 请求，开始应答
            arp_reply_active <= 1'b1;
            arp_reply_type <= 1'b1;  // 应答
        end else if (arp_tx_done) begin
            arp_reply_active <= 1'b0;
        end
    end
end

// ARP TX 仲裁: 被动应答 > 主动请求
assign arp_tx_en   = arp_reply_active ? arp_reply_active : gvcp_arp_tx_en;
assign arp_tx_type = arp_reply_active ? arp_reply_type   : gvcp_arp_tx_type;

// 目的地址: 被动应答用请求方地址，主动请求用 GVCP 控制器指定的地址
assign destination_mac = arp_reply_active ? source_mac : gvcp_arp_dest_mac;
assign desination_ip   = arp_reply_active ? source_ip  : gvcp_arp_dest_ip;

// 回环连接（原设计保留，但 tx_start_en 和 tx_byte_num 不再用于 GVCP）
// 注意: udp_txd 的回环连接已移除，因为 GVCP 使用新的 udp_txd_gvcp
// 以下保留的 assign 是为了兼容性，但不再驱动任何模块
// assign tx_start_en = rxd_pkt_done;  // 已移除
// assign tx_byte_num = rxd_wr_byte_num;  // 已移除

// =====================================================================
// 时钟生成: 50MHz → 200MHz (IDELAY ref) + 50MHz (MDIO)
// =====================================================================
clk_wiz clk_wiz_inst (
    .clk_in1  (clk),
    .clk_out1 (iodelay_ref_clk),  // 200MHz
    .clk_out2 (mdio_clk),         // 50MHz
    .resetn   (rst_n)
);

// =====================================================================
// MDIO 驱动: PHY 寄存器读写 (用于链路状态检测)
// =====================================================================
wire          mdio_triger;
wire          write_read;
wire  [4:0]   phy_reg_addr;
wire  [15:0]  write_data;
wire          done;
wire  [15:0]  read_data;
wire          read_ack;
wire          mdio_divid_clk;

mdio_driver mdio_driver_inst (
    .clk         (mdio_clk),
    .rst_n       (rst_n),
    .mdio_triger (mdio_triger),
    .write_read  (write_read),
    .reg_addr    (phy_reg_addr),
    .write_data  (write_data),
    .done        (done),
    .read_data   (read_data),
    .read_ack    (read_ack),
    .divid_clk   (mdio_divid_clk),
    .phy_mdc     (mdc),
    .phy_mdio    (mdio)
);

mdio_read_write mdio_rw_inst (
    .clk         (mdio_clk),
    .rst_n       (rst_n),
    .rst_trig    (1'b0),
    .done        (done),
    .read_data   (read_data),
    .read_ack    (read_ack),
    .mdio_triger (mdio_triger),
    .write_read  (write_read),
    .reg_addr    (phy_reg_addr),
    .write_data  (write_data),
    .state_led   (linkspeed)
);

// =====================================================================
// RGMII ↔ GMII 转换
// =====================================================================
gmii_to_rgmii gmii_to_rgmii_inst (
    .refclk_200m   (iodelay_ref_clk),
    .gmii_rxc      (gmii_rxc),
    .gmii_rxdv     (gmii_rxdv),
    .gmii_rxd      (gmii_rxd),
    .gmii_txc      (gmii_txc),
    .gmii_txen     (arb_gmii_txen),  // 仲裁后的 TX 使能
    .gmii_txd      (arb_gmii_txd),   // 仲裁后的 TX 数据
    .rgmii_rxc     (phy_rxc),
    .rgmii_rx_ctrl (phy_rx_ctrl),
    .rgmii_rxd     (phy_rxd),
    .rgmii_txc     (phy_txc),
    .rgmii_tx_ctrl (phy_tx_ctrl),
    .rgmii_txd     (phy_txd)
);

assign gmii_txc = gmii_rxc;  // TX 时钟 = RX 时钟

// =====================================================================
// ARP 顶层: 必须保留, 否则 PC 无法通过 ARP 获取 FPGA MAC 地址
// 注意: 必须显式传 MY_MAC/MY_IP! arp_top 默认 192.168.1.10 (正点原子遗产),
//       与本工程 192.168.8.10 不符时, 相机/PC 的 ARP 请求会被判为"非本机"
//       而静默丢弃 — 真相机单播 Discovery ACK 因此发不出来 (根因3)。
// =====================================================================
arp_top #(
    .MY_MAC (MY_MAC),
    .MY_IP  (MY_IP)
) arp_top_inst (
    .rst_n           (rst_n),
    .gmii_rxc        (gmii_rxc),
    .gmii_rxdv       (gmii_rxdv),
    .gmii_rxd        (gmii_rxd),
    .gmii_txc        (gmii_txc),
    .gmii_txen       (arp_gmii_txen),
    .gmii_txd        (arp_gmii_txd),
    .arp_rx_done     (arp_rx_done),
    .arp_rx_type     (arp_rx_type),
    .source_mac      (source_mac),
    .source_ip       (source_ip),
    .arp_tx_en       (arp_tx_en),
    .arp_tx_type     (arp_tx_type),
    .destination_mac (destination_mac),
    .desination_ip   (desination_ip),
    .tx_done         (arp_tx_done)
);

// =====================================================================
// UDP RX 模块: 只保留 RX 侧
// =====================================================================
udp_rxd
    #(
    .MY_MAC (MY_MAC),
    .MY_IP  (MY_IP)
    )
    udp_rx_inst (
    .clk             (gmii_rxc),
    .rst_n           (rst_n),
    .gmii_rxdv       (gmii_rxdv),
    .gmii_rxd        (gmii_rxd),
    .rxd_pkt_done    (rxd_pkt_done),
    .rxd_wr_en       (rxd_wr_en),
    .rxd_wr_data     (rxd_wr_data),
    .rxd_wr_byte_num (rxd_wr_byte_num),
    .rxd_dst_port    (rxd_dst_port),
    .rxd_src_ip      (dbg_last_sip),
    .rxd_src_port    (dbg_last_sport),
    .rxd_dst_ip      (dbg_last_dip)
);

// =====================================================================
// UDP TX 模块 (GVCP 专用): 发送 GVCP 控制命令
// =====================================================================
udp_txd_gvcp
    #(
    .MY_MAC    (MY_MAC),
    .MY_IP     (MY_IP),
    .DEST_MAC  (DEST_MAC),
    .DEST_IP   (DEST_IP),
    .SRC_PORT  (16'd1234),
    .DST_PORT  (16'd3956)    // GVCP 标准端口
    )
    udp_tx_gvcp_inst (
    .clk             (gmii_txc),
    .rst_n           (rst_n),
    .tx_start_en     (gvcp_tx_start),
    .tx_data         (gvcp_tx_data),
    .tx_byte_num     (gvcp_tx_byte_num),
    .destination_mac (gvcp_dest_mac),   // 控制器驱动: Discovery=广播, 之后=相机
    .destination_ip  (gvcp_dest_ip),
    .src_port_dyn    (gvcp_tx_src_port),// 激活包源端口=SCP 5000
    .dst_port_dyn    (gvcp_tx_dst_port),// 激活包目的端口=3959
    .crc_data        (gvcp_crc_data),
    .crc_next        (gvcp_crc_next[31:24]),
    .tx_done         (gvcp_tx_done),
    .tx_request      (gvcp_tx_request),
    .gmii_txen       (gvcp_gmii_txen),
    .gmii_txd        (gvcp_gmii_txd),
    .crc_en          (gvcp_crc_en),
    .crc_clear       (gvcp_crc_clear)
);

// =====================================================================
// CRC32 模块 (GVCP TX 用)
// =====================================================================
crc32 gvcp_crc32_inst (
    .clk        (gmii_txc),
    .rst_n      (rst_n),
    .data_in    (gvcp_crc_d8),
    .crc_en     (gvcp_crc_en),
    .crc_clear  (gvcp_crc_clear),
    .crc_data   (gvcp_crc_data),
    .crc_next   (gvcp_crc_next)
);

// =====================================================================
// GVCP 控制器: 最小 GVCP 控制状态机
// =====================================================================
gvcp_controller
    #(
    .MY_MAC                (MY_MAC),
    .MY_IP                 (MY_IP),
    .FPGA_GVSP_PORT        (16'd5000)
    )
    gvcp_ctrl_inst (
    .clk              (gmii_rxc),
    .rst_n            (rst_n),
    // ARP 接口
    .arp_rx_done      (arp_rx_done),
    .arp_rx_type      (arp_rx_type),
    .arp_source_mac   (source_mac),
    .arp_source_ip    (source_ip),
    .arp_tx_en        (gvcp_arp_tx_en),
    .arp_tx_type      (gvcp_arp_tx_type),
    .arp_dest_mac     (gvcp_arp_dest_mac),
    .arp_dest_ip      (gvcp_arp_dest_ip),
    .arp_tx_done      (arp_tx_done),
    // UDP RX 接口
    .rxd_pkt_done     (rxd_pkt_done),
    .rxd_wr_en        (rxd_wr_en),
    .rxd_wr_data      (rxd_wr_data),
    .rxd_wr_byte_num  (rxd_wr_byte_num),
    .rxd_dst_port     (rxd_dst_port),
    // GVCP TX 接口
    .gvcp_tx_start    (gvcp_tx_start),
    .gvcp_tx_byte_num (gvcp_tx_byte_num),
    .gvcp_tx_data     (gvcp_tx_data),
    .gvcp_tx_request  (gvcp_tx_request),
    .gvcp_tx_done     (gvcp_tx_done),
    .gvcp_tx_src_port (gvcp_tx_src_port),
    .gvcp_tx_dst_port (gvcp_tx_dst_port),
    .gvcp_dest_mac    (gvcp_dest_mac),
    .gvcp_dest_ip     (gvcp_dest_ip),
    // 状态输出
    .gvcp_ready       (gvcp_ready),
    .dbg_state        (dbg_gvcp_state),
    .dbg_wr_step      (dbg_gvcp_step),
    .cam_mac          (cam_mac),
    .cam_ip           (cam_ip),
    .cam_valid        (dbg_cam_valid),
    .dbg_cmd_retry    (),
    .dbg_hb_fail      (),
    .wd_kick          (wd_kick),
    .frame_start      (frame_start)
);

// =====================================================================
// 粘滞标志: 上电后 GMII RX 见过任何包 (PHY 链路活动的最直接证据)
// =====================================================================
always @(posedge gmii_rxc or negedge rst_n) begin
    if (!rst_n)
        rx_seen <= 1'b0;
    else if (gmii_rxdv)
        rx_seen <= 1'b1;
end

// =====================================================================
// 包级统计: 按 UDP 目的端口分类计数 + TX 活动粘滞标志
//   dbg_pkt_gvcp>0 → 相机 GVCP ACK 确实到达且通过 MAC/IP/端口过滤
//   dbg_pkt_gvsp>0 → 相机仍在向 5000 推流 (陈旧 SCDA)
//   dbg_tx_seen=1  → 控制器确实发起过 GVCP 发送
// =====================================================================
always @(posedge gmii_rxc or negedge rst_n) begin
    if (!rst_n) begin
        dbg_pkt_total  <= 8'd0;
        dbg_pkt_gvcp   <= 8'd0;
        dbg_pkt_gvsp   <= 8'd0;
        dbg_last_dport <= 16'd0;
        dbg_tx_seen    <= 1'b0;
    end else begin
        if (rxd_pkt_done) begin
            dbg_pkt_total  <= dbg_pkt_total + 1'b1;
            dbg_last_dport <= rxd_dst_port;
            if (rxd_dst_port == 16'd1234)
                dbg_pkt_gvcp <= dbg_pkt_gvcp + 1'b1;
            if (rxd_dst_port == 16'd5000)
                dbg_pkt_gvsp <= dbg_pkt_gvsp + 1'b1;
        end
        if (gvcp_tx_request)
            dbg_tx_seen <= 1'b1;
    end
end

endmodule
