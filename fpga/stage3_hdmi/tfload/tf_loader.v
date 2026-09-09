// ============================================================================
// tf_loader.v — M5d-TFLOAD：TF 卡上电自举加载器（M4C 产品化）
// 功能：上电自动从 TF 卡（SPI 模式, SDHC 块寻址）加载权重/rom blob 到 DDR：
//   LBA0 超级块("TRIDENT3"+fmt_ver+区段五元组{lba,sectors,bytes,dst,crc32})
//   → 逐区段 CMD17 扇区读 → 字节流拼 32b 字 → AXI4 单字写 DDR
//   → 区段流式 CRC32 比对（zlib.crc32 同口径: IEEE 反射, 初值/终值 FFFFFFFF）
// 时钟域：clk_wiz_sys 75M 全域单时钟（SD SPI = 75M/(2*(1+1)) = 18.75MHz）
// 防呆：magic/fmt_ver/super_crc 三重 → 区段 CRC → 失败自动重试×3(间隔1s)
//   → 挂起后每 30s 后台重试；kick 脉冲随时强制重来（同时撤 ld_done 扣回 MB）
// 观测：state_o/err_code/retry_cnt/prog_sec 同域直读（挂 axil_cfg 0x90）
// 布局常量：仅 SUPER_LBA=0 硬编码；区段参数全部从超级块解析（改布局只重做镜像）
// ============================================================================
module tf_loader #(
    parameter INIT_TIMEOUT = 32'd750_000_000,  // 10 s @75M（init 看门狗, 含重试裕量）
    parameter READ_TIMEOUT = 32'd150_000_000,  // 2  s @75M（CMD17→read_end 上界）
    parameter RETRY_WAIT   = 32'd75_000_000,   // 1  s @75M（自动重试间隔）
    parameter HOLD_WAIT    = 32'd2_250_000_000 // 30 s @75M（挂起后后台重试）
)(
    input  wire        clk,            // 75M (clk_wiz_sys/clk_out1, 顶层 clk_50)
    input  wire        rst_n,          // rst_50_n（低有效，同步释放）
    // ---- SD 物理口（SPI 模式） ----
    output wire        sd_cs,
    output wire        sd_clk,
    output wire        sd_mosi,
    input  wire        sd_miso,
    // ---- AXI4 写主（32b 单字 INCR；读通道顶层 tie 0） ----
    output reg  [31:0] M_AXI_AWADDR,
    output wire [7:0]  M_AXI_AWLEN,
    output wire [2:0]  M_AXI_AWSIZE,
    output wire [1:0]  M_AXI_AWBURST,
    output reg         M_AXI_AWVALID,
    input  wire        M_AXI_AWREADY,
    output reg  [31:0] M_AXI_WDATA,
    output wire [3:0]  M_AXI_WSTRB,
    output wire        M_AXI_WLAST,
    output reg         M_AXI_WVALID,
    input  wire        M_AXI_WREADY,
    input  wire [1:0]  M_AXI_BRESP,
    input  wire        M_AXI_BVALID,
    output wire        M_AXI_BREADY,
    // ---- 控制/状态（同域 75M，挂 axil_cfg 0x90/0x94） ----
    input  wire        kick,           // 1 拍脉冲：清状态强制重载
    input  wire        bypass,         // 电平：JTAG 开发旁路（顶层 tf_ok=ld_done|bypass）
    output reg         ld_done,        // 电平：全部区段加载+CRC 通过
    output reg         ld_err,         // 电平：失败 sticky（重试中不清，供观测）
    output reg  [3:0]  err_code,
    output reg  [3:0]  state_o,
    output reg  [3:0]  retry_cnt,
    output reg  [19:0] prog_sec        // 全局已写扇区计数（0..63408）
);
    // ---------------- 常量 ----------------
    localparam SUPER_LBA = 32'd0;
    // 超级块字索引（小端拼字：先到的字节在低字节）
    localparam MAGIC_W0 = 32'h4449_5254;   // "TRID"  ('T','R','I','D')
    localparam MAGIC_W1 = 32'h3354_4E45;   // "ENT3"  ('E','N','T','3')
    localparam FMT_VER  = 32'd1;
    // 状态码
    localparam S_RESET     = 4'd0;
    localparam S_SD_RST    = 4'd1;
    localparam S_WAIT_INIT = 4'd2;
    localparam S_RD_SUPER  = 4'd3;
    localparam S_CHK_SUPER = 4'd4;
    localparam S_RD_SEG    = 4'd5;
    localparam S_CHK_SEG   = 4'd6;
    localparam S_DONE      = 4'd7;
    localparam S_FAIL_WAIT = 4'd8;         // 1s 后自动重试（retry<3）
    localparam S_FAIL_HOLD = 4'd9;         // 挂起：30s 后台重试 / kick
    // err_code：1=super 2=wt_crc 3=rom_crc 4=init_timeout 5=read_timeout
    //           6=axi_bresp 7=fifo_overflow

    assign M_AXI_AWLEN   = 8'd0;
    assign M_AXI_AWSIZE  = 3'b010;
    assign M_AXI_AWBURST = 2'b01;
    assign M_AXI_WSTRB   = 4'b1111;
    assign M_AXI_WLAST   = 1'b1;
    assign M_AXI_BREADY  = 1'b1;

    // ---------------- CRC32（IEEE 反射，zlib 同口径） ----------------
    function [31:0] crc32_8;
        input [31:0] crc;
        input [7:0]  data;
        integer i;
        reg [31:0] c;
        begin
            c = crc ^ {24'b0, data};
            for (i = 0; i < 8; i = i + 1)
                c = c[0] ? (c >> 1) ^ 32'hEDB8_8320 : (c >> 1);
            crc32_8 = c;
        end
    endfunction

    // ---------------- SD 子模块 ----------------
    reg         sd_rst;              // 高有效，送 sd_card_top
    reg         sd_read;
    reg  [31:0] sd_read_addr;
    wire [7:0]  sd_rdata;
    wire        sd_rvalid;
    wire        sd_rend;
    wire        sd_init_done;

    sd_card_top u_sd (
        .clk                     (clk),
        .rst                     (sd_rst),
        .sd_cs                   (sd_cs),
        .sd_clk                  (sd_clk),
        .sd_mosi                 (sd_mosi),
        .sd_miso                 (sd_miso),
        .sd_init_done            (sd_init_done),
        .sd_card_read            (sd_read),
        .sd_card_read_addr       (sd_read_addr),
        .sd_card_read_data       (sd_rdata),
        .sd_card_read_data_valid (sd_rvalid),
        .sd_card_read_end        (sd_rend),
        .sd_card_write           (1'b0),
        .sd_card_write_addr      (32'd0),
        .sd_card_write_data      (8'd0),
        .sd_card_write_data_req  (),
        .sd_card_write_end       ()
    );

    // ---------------- 超级块字段寄存器 ----------------
    reg [31:0] f_wt_lba,  f_wt_secs, f_wt_bytes, f_wt_dst, f_wt_crc;
    reg [31:0] f_rom_lba, f_rom_secs, f_rom_bytes, f_rom_dst, f_rom_crc;
    reg [31:0] f_total, f_super_crc;
    reg        magic_ok, ver_ok;

    // ---------------- 区段工作寄存器 ----------------
    reg        seg_id;               // 0=weights 1=rom
    reg [31:0] cur_lba, cur_secs, cur_bytes, cur_dst, cur_crc;

    // ---------------- 主状态机寄存器 ----------------
    reg [3:0]  state;
    reg [31:0] tmr;                  // 通用超时/等待计数
    reg [2:0]  rd_ph;                // 读扇区相位：0=间隔 1=发起 2=收字节
    reg [2:0]  gap_cnt;
    reg [31:0] sec_left;             // 本区剩余扇区
    reg [31:0] byte_left;            // 本区剩余有效字节（末扇区截断）
    reg [9:0]  off_cnt;              // super 扇区内字节偏移
    reg [1:0]  nib_cnt;              // 拼字 0..3
    reg [23:0] wshift;               // 拼字移位（先到在低字节）
    reg [31:0] crc_r;
    reg        got_first;            // 本扇区首字节（撤 sd_read 用）
    reg [31:0] waddr;                // DDR 写指针

    // ---------------- 64 字 skid FIFO（SPI 不可反压；MIG 拥塞吸收） ----------------
    // v3（2026-07-29 硅上 err7 实证）：深度 8 时 weights RD_SEG 在 prog_sec≈8214（4.2MB）
    // 固定溢出——HDMI 显示读+自写下 MIG/SmartConnect 写响应长停顿超 8 字缓冲；
    // 加深 8→64（同步 wp/rp 3→6bit、fifo_n 4→7bit），余量×8。
    reg [31:0] fifo [0:63];
    reg [5:0]  fifo_wp, fifo_rp;
    reg [6:0]  fifo_n;               // 0..64
    wire       fifo_full  = (fifo_n == 7'd64);
    wire       fifo_empty = (fifo_n == 7'd0);
    reg        fifo_push, fifo_pop;
    reg [31:0] fifo_din;

    // ---------------- AXI 写通道 ----------------
    reg        aw_done, w_done;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_RESET;  state_o <= S_RESET;
            sd_rst <= 1'b1;  sd_read <= 1'b0;  sd_read_addr <= 32'd0;
            ld_done <= 1'b0;  ld_err <= 1'b0;  err_code <= 4'd0;
            retry_cnt <= 4'd0;  prog_sec <= 20'd0;
            seg_id <= 1'b0;
            cur_lba <= 0;  cur_secs <= 0;  cur_bytes <= 0;  cur_dst <= 0;  cur_crc <= 0;
            f_wt_lba <= 0;  f_wt_secs <= 0;  f_wt_bytes <= 0;  f_wt_dst <= 0;  f_wt_crc <= 0;
            f_rom_lba <= 0;  f_rom_secs <= 0;  f_rom_bytes <= 0;  f_rom_dst <= 0;  f_rom_crc <= 0;
            f_total <= 0;  f_super_crc <= 0;  magic_ok <= 0;  ver_ok <= 0;
            tmr <= 0;  rd_ph <= 0;  gap_cnt <= 0;
            sec_left <= 0;  byte_left <= 0;  off_cnt <= 0;
            nib_cnt <= 0;  wshift <= 0;  crc_r <= 32'hFFFF_FFFF;
            got_first <= 0;  waddr <= 0;
            fifo_wp <= 0;  fifo_rp <= 0;  fifo_n <= 0;
            fifo_push <= 0;  fifo_pop <= 0;  fifo_din <= 0;
            M_AXI_AWADDR <= 0;  M_AXI_AWVALID <= 0;
            M_AXI_WDATA <= 0;  M_AXI_WVALID <= 0;
            aw_done <= 0;  w_done <= 0;
        end else begin
            // 默认脉冲归位
            fifo_push <= 1'b0;
            fifo_pop <= 1'b0;

            // ============ AXI 写通道（全程独立运行，从 FIFO 取水） ============
            if (M_AXI_AWVALID && M_AXI_AWREADY) begin
                M_AXI_AWVALID <= 1'b0;  aw_done <= 1'b1;
            end
            if (M_AXI_WVALID && M_AXI_WREADY) begin
                M_AXI_WVALID <= 1'b0;  w_done <= 1'b1;
            end
            if (aw_done && w_done) begin
                if (M_AXI_BVALID) begin
                    aw_done <= 1'b0;  w_done <= 1'b0;
                    waddr <= waddr + 32'd4;
                    if (M_AXI_BRESP != 2'b00 && state != S_FAIL_WAIT && state != S_FAIL_HOLD) begin
                        state <= S_FAIL_WAIT;  state_o <= S_FAIL_WAIT;
                        err_code <= 4'd6;  ld_err <= 1'b1;  tmr <= RETRY_WAIT;
                        sd_rst <= 1'b1;
                    end
                end
            end else if (!M_AXI_AWVALID && !M_AXI_WVALID && !aw_done && !w_done
                         && !fifo_empty && state != S_FAIL_WAIT && state != S_FAIL_HOLD) begin
                M_AXI_AWADDR  <= waddr;
                M_AXI_WDATA   <= fifo[fifo_rp];
                M_AXI_AWVALID <= 1'b1;
                M_AXI_WVALID  <= 1'b1;
                fifo_pop      <= 1'b1;
            end

            // FIFO 指针/计数
            if (fifo_push && !fifo_full) begin
                fifo[fifo_wp] <= fifo_din;
                fifo_wp <= fifo_wp + 6'd1;
            end
            if (fifo_pop && !fifo_empty)
                fifo_rp <= fifo_rp + 6'd1;
            case ({fifo_push && !fifo_full, fifo_pop && !fifo_empty})
                2'b10: fifo_n <= fifo_n + 7'd1;
                2'b01: fifo_n <= fifo_n - 7'd1;
                default: fifo_n <= fifo_n;
            endcase
            if (fifo_push && fifo_full && state != S_FAIL_WAIT && state != S_FAIL_HOLD) begin
                state <= S_FAIL_WAIT;  state_o <= S_FAIL_WAIT;
                err_code <= 4'd7;  ld_err <= 1'b1;  tmr <= RETRY_WAIT;
                sd_rst <= 1'b1;
            end

            // ============ kick：任意状态强制重来（撤 done 扣回 MB） ============
            if (kick) begin
                state <= S_SD_RST;  state_o <= S_SD_RST;
                sd_rst <= 1'b1;  tmr <= 32'd150;   // 2 µs 复位脉冲
                ld_done <= 1'b0;  ld_err <= 1'b0;  err_code <= 4'd0;
                retry_cnt <= 4'd0;  prog_sec <= 20'd0;
                fifo_n <= 7'd0;  fifo_wp <= 0;  fifo_rp <= 0;
                aw_done <= 1'b0;  w_done <= 1'b0;
                M_AXI_AWVALID <= 1'b0;  M_AXI_WVALID <= 1'b0;
            end else begin
                case (state)
                    // ---------------- 上电入口 ----------------
                    S_RESET: begin
                        state <= S_SD_RST;  state_o <= S_SD_RST;
                        sd_rst <= 1'b1;  tmr <= 32'd150;
                        prog_sec <= 20'd0;
                    end
                    S_SD_RST: begin
                        sd_rst <= 1'b1;
                        if (tmr > 0) tmr <= tmr - 1;
                        else begin
                            sd_rst <= 1'b0;
                            state <= S_WAIT_INIT;  state_o <= S_WAIT_INIT;
                            tmr <= INIT_TIMEOUT;
                        end
                    end
                    S_WAIT_INIT: begin
                        if (sd_init_done) begin
                            state <= S_RD_SUPER;  state_o <= S_RD_SUPER;
                            rd_ph <= 3'd0;  gap_cnt <= 3'd4;
                            crc_r <= 32'hFFFF_FFFF;  off_cnt <= 10'd0;
                            nib_cnt <= 2'd0;  wshift <= 24'd0;
                            magic_ok <= 1'b0;  ver_ok <= 1'b0;
                            tmr <= READ_TIMEOUT;
                        end else if (tmr > 0) tmr <= tmr - 1;
                        else begin
                            state <= S_FAIL_WAIT;  state_o <= S_FAIL_WAIT;
                            err_code <= 4'd4;  ld_err <= 1'b1;  tmr <= RETRY_WAIT;
                            sd_rst <= 1'b1;
                        end
                    end
                    // ---------------- 超级块（LBA0） ----------------
                    S_RD_SUPER: begin
                        if (tmr == 0) begin                          // 超时（与 read_end 互斥）
                            state <= S_FAIL_WAIT;  state_o <= S_FAIL_WAIT;
                            err_code <= 4'd5;  ld_err <= 1'b1;  tmr <= RETRY_WAIT;
                            sd_rst <= 1'b1;
                        end else begin
                            tmr <= tmr - 1;
                            case (rd_ph)
                            3'd0: begin          // 间隔后发起（确保 sd 已回 WAIT 态）
                                if (gap_cnt > 0) gap_cnt <= gap_cnt - 1;
                                else begin
                                    sd_read <= 1'b1;  sd_read_addr <= SUPER_LBA;
                                    got_first <= 1'b0;
                                    rd_ph <= 3'd2;
                                end
                            end
                            3'd2: begin
                                if (sd_rvalid) begin
                                    if (!got_first) begin
                                        got_first <= 1'b1;  sd_read <= 1'b0;
                                    end
                                    // super CRC 口径：偏移 56..59（super_crc 字段）按 0 代入
                                    crc_r <= crc32_8(crc_r,
                                        (off_cnt >= 10'd56 && off_cnt <= 10'd59) ? 8'h00 : sd_rdata);
                                    // 拼字 + 字段锁存（小端：先到在低字节）
                                    if (off_cnt[1:0] == 2'd3) begin
                                        case (off_cnt[8:2])
                                            6'd0:  magic_ok <= ({sd_rdata, wshift} == MAGIC_W0);
                                            6'd1:  magic_ok <= magic_ok && ({sd_rdata, wshift} == MAGIC_W1);
                                            6'd2:  ver_ok   <= ({sd_rdata, wshift} == FMT_VER);
                                            6'd3:  f_total     <= {sd_rdata, wshift};
                                            6'd4:  f_wt_lba    <= {sd_rdata, wshift};
                                            6'd5:  f_wt_secs   <= {sd_rdata, wshift};
                                            6'd6:  f_wt_bytes  <= {sd_rdata, wshift};
                                            6'd7:  f_wt_dst    <= {sd_rdata, wshift};
                                            6'd8:  f_wt_crc    <= {sd_rdata, wshift};
                                            6'd9:  f_rom_lba   <= {sd_rdata, wshift};
                                            6'd10: f_rom_secs  <= {sd_rdata, wshift};
                                            6'd11: f_rom_bytes <= {sd_rdata, wshift};
                                            6'd12: f_rom_dst   <= {sd_rdata, wshift};
                                            6'd13: f_rom_crc   <= {sd_rdata, wshift};
                                            6'd14: f_super_crc <= {sd_rdata, wshift};
                                            default: ;
                                        endcase
                                        nib_cnt <= 2'd0;  wshift <= 24'd0;
                                    end else begin
                                        wshift <= {sd_rdata, wshift[23:8]};
                                        nib_cnt <= nib_cnt + 2'd1;
                                    end
                                    off_cnt <= off_cnt + 10'd1;
                                end
                                if (sd_rend) begin
                                    sd_read <= 1'b0;
                                    state <= S_CHK_SUPER;  state_o <= S_CHK_SUPER;
                                end
                            end
                            default: rd_ph <= 3'd0;
                        endcase
                        end
                    end
                    S_CHK_SUPER: begin
                        if (magic_ok && ver_ok && (~crc_r == f_super_crc)) begin
                            seg_id   <= 1'b0;
                            cur_lba  <= f_wt_lba;   cur_secs  <= f_wt_secs;
                            cur_bytes<= f_wt_bytes; cur_dst   <= f_wt_dst;
                            cur_crc  <= f_wt_crc;
                            sec_left <= f_wt_secs;                // 区段进度初始化（每区一次）
                            byte_left<= f_wt_bytes;
                            waddr    <= f_wt_dst;
                            state <= S_RD_SEG;  state_o <= S_RD_SEG;
                            rd_ph <= 3'd0;  gap_cnt <= 3'd4;
                            crc_r <= 32'hFFFF_FFFF;
                            nib_cnt <= 2'd0;  wshift <= 24'd0;
                            tmr <= READ_TIMEOUT;
                        end else begin
                            state <= S_FAIL_WAIT;  state_o <= S_FAIL_WAIT;
                            err_code <= 4'd1;  ld_err <= 1'b1;  tmr <= RETRY_WAIT;
                            sd_rst <= 1'b1;
                        end
                    end
                    // ---------------- 区段读（weights/rom 共用，seg_id 区分） ----------------
                    S_RD_SEG: begin
                        if (tmr == 0) begin                          // 看门狗超时（与 read_end 互斥）
                            state <= S_FAIL_WAIT;  state_o <= S_FAIL_WAIT;
                            err_code <= 4'd5;  ld_err <= 1'b1;  tmr <= RETRY_WAIT;
                            sd_rst <= 1'b1;
                        end else begin
                            tmr <= tmr - 1;
                            case (rd_ph)
                                3'd0: begin      // 间隔后发起（区段参数已在切换点初始化，此处只发命令）
                                    if (gap_cnt > 0) gap_cnt <= gap_cnt - 1;
                                    else begin
                                        sd_read <= 1'b1;  sd_read_addr <= cur_lba;
                                        got_first <= 1'b0;
                                        rd_ph <= 3'd2;
                                    end
                                end
                                3'd2: begin
                                    if (sd_rvalid) begin
                                        if (!got_first) begin
                                            got_first <= 1'b1;  sd_read <= 1'b0;
                                        end
                                        if (byte_left > 0) begin
                                            crc_r <= crc32_8(crc_r, sd_rdata);
                                            byte_left <= byte_left - 1;
                                            if (nib_cnt == 2'd3) begin
                                                fifo_push <= 1'b1;
                                                fifo_din  <= {sd_rdata, wshift};
                                                nib_cnt <= 2'd0;  wshift <= 24'd0;
                                            end else begin
                                                wshift <= {sd_rdata, wshift[23:8]};
                                                nib_cnt <= nib_cnt + 2'd1;
                                            end
                                        end
                                    end
                                    if (sd_rend) begin
                                        sd_read <= 1'b0;
                                        sec_left <= sec_left - 1;
                                        cur_lba  <= cur_lba + 1;
                                        prog_sec <= prog_sec + 20'd1;
                                        tmr <= READ_TIMEOUT;             // 进展重载看门狗
                                        if (sec_left == 32'd1) begin       // 本拍是末扇区
                                            state <= S_CHK_SEG;  state_o <= S_CHK_SEG;
                                        end else begin
                                            rd_ph <= 3'd0;  gap_cnt <= 3'd4;
                                        end
                                    end
                                end
                                default: rd_ph <= 3'd0;
                            endcase
                        end
                    end
                    S_CHK_SEG: begin
                        // 等 AXI 写通道排空（FIFO 空且无悬置事务）后比 CRC
                        if (fifo_empty && !M_AXI_AWVALID && !M_AXI_WVALID && !aw_done && !w_done) begin
                            if (~crc_r == cur_crc) begin
                                if (seg_id == 1'b0) begin            // weights 完 → rom
                                    seg_id   <= 1'b1;
                                    cur_lba  <= f_rom_lba;   cur_secs  <= f_rom_secs;
                                    cur_bytes<= f_rom_bytes; cur_dst   <= f_rom_dst;
                                    cur_crc  <= f_rom_crc;
                                    sec_left <= f_rom_secs;            // 区段进度初始化（每区一次）
                                    byte_left<= f_rom_bytes;
                                    waddr    <= f_rom_dst;
                                    state <= S_RD_SEG;  state_o <= S_RD_SEG;
                                    rd_ph <= 3'd0;  gap_cnt <= 3'd4;
                                    crc_r <= 32'hFFFF_FFFF;
                                    nib_cnt <= 2'd0;  wshift <= 24'd0;
                                    tmr <= READ_TIMEOUT;
                                end else begin
                                    state <= S_DONE;  state_o <= S_DONE;
                                    ld_done <= 1'b1;  ld_err <= 1'b0;  err_code <= 4'd0;
                                end
                            end else begin
                                state <= S_FAIL_WAIT;  state_o <= S_FAIL_WAIT;
                                err_code <= seg_id ? 4'd3 : 4'd2;
                                ld_err <= 1'b1;  tmr <= RETRY_WAIT;
                                sd_rst <= 1'b1;
                            end
                        end
                    end
                    // ---------------- 完成/失败 ----------------
                    S_DONE: ;                                        // 常驻（kick 可撤）
                    S_FAIL_WAIT: begin
                        if (tmr > 0) tmr <= tmr - 1;
                        else if (retry_cnt < 4'd3) begin
                            retry_cnt <= retry_cnt + 4'd1;
                            state <= S_SD_RST;  state_o <= S_SD_RST;
                            tmr <= 32'd150;
                            prog_sec <= 20'd0;
                            fifo_n <= 7'd0;  fifo_wp <= 0;  fifo_rp <= 0;
                            aw_done <= 1'b0;  w_done <= 1'b0;
                            M_AXI_AWVALID <= 1'b0;  M_AXI_WVALID <= 1'b0;
                        end else begin
                            state <= S_FAIL_HOLD;  state_o <= S_FAIL_HOLD;
                            tmr <= HOLD_WAIT;
                        end
                    end
                    S_FAIL_HOLD: begin                               // 挂起：30s 后台重试
                        if (tmr > 0) tmr <= tmr - 1;
                        else begin
                            retry_cnt <= 4'd0;                       // 新一轮 3 次配额
                            ld_err <= 1'b0;
                            state <= S_SD_RST;  state_o <= S_SD_RST;
                            tmr <= 32'd150;
                            prog_sec <= 20'd0;
                            fifo_n <= 7'd0;  fifo_wp <= 0;  fifo_rp <= 0;
                            aw_done <= 1'b0;  w_done <= 1'b0;
                            M_AXI_AWVALID <= 1'b0;  M_AXI_WVALID <= 1'b0;
                        end
                    end
                    default: begin state <= S_RESET;  state_o <= S_RESET; end
                endcase
            end
        end
    end
endmodule
