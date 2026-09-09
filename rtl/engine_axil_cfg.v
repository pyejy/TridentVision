// ============================================================================
// engine_axil_cfg.v — engine 配置口 → AXI4-Lite 从（M4c）
// 功能：
//   1. 30 个 cfg_* 标量 → 寄存器映射（固件逐层写描述符）；
//   2. CTRL.START（自清）→ engine start 单拍脉冲；
//   3. STATUS.DONE/ERR 粘滞位 —— engine 的 done/err 是单拍脉冲（E_DONE→E_IDLE
//      即清），固件轮询必丢，本模块锁存到下一次 START 才清；
//   4. ROM 写口：先写 ROM_ADDR，再写 ROM_DATA → cfg_we 单拍 + 地址自增
//      （2048 条 multm 连写场景友好）。cfg_waddr 空间：0..2047 multm /
//      2048..3071 bias / 3072..3080 attn。
// 寄存器映射（字节地址，32bit）：
//   0x00 CTRL   W: bit0 START(自清)      R: {30'b0, err_sticky, done_sticky}
//   0x04 CFG0   {6'b0,pad[25:24],2'b0,s[21:20],2'b0,k[17:16],13'b0,mode[2:0]}
//   0x08 HW     {6'b0,W[25:16],6'b0,H[9:0]}
//   0x0C HWO    {6'b0,Wo[25:16],6'b0,Ho[9:0]}
//   0x10 TILE   {9'b0,split[22:16],1'b0,cot[14:8],1'b0,cit[6:0]}
//   0x14 SH0    {10'b0,shY[21:16],2'b0,shM1[13:8],2'b0,shM0[5:0]}
//   0x18 MULTY  cfg_multY
//   0x1C FLAG   {17'b0,tiles[14:8],6'b0,bits16[1],act[0]}
//   0x20 SHAB   {18'b0,shB[13:8],2'b0,shA[5:0]}
//   0x24 MULTA / 0x28 MULTB
//   0x2C IN0 / 0x30 IN1 / 0x34 WB / 0x38 OUT（256b 字基址，与 engine 语义一致）
//   0x3C ROM_ADDR（RW，写 ROM_DATA 后自增）
//   0x40 ROM_DATA（W：cfg_we 脉冲，waddr=ROM_ADDR，随后 ROM_ADDR++）
//   0x44 CAM_PWR（M5c-POLFIX：继电器低有效 pin=0=开；bit0 pwr_req 默认1=开 / bit1 pol_inv 默认1=低有效模式，
//        pin = pwr_req ^ pol_inv → 复位默认 pin=0=供电开；on=写3 / off=写2，勿再写 0/1（pol=0 直控态语义反）
//        读回 {30'b0,pol_inv,pwr_req}；xsct mwr 0x44A00044 即可远程重启相机）
// ============================================================================
module engine_axil_cfg #(
    // P5: topup 门控窗口上电默认值（clk_50 拍）。标定过程见 M4C_INTEGRATION §25：
    // 采集卡实测扫描 guard=0 复发 43-47%、guard=12..32 全零（累计 1250 帧），
    // 理论边缘 ≈16（恢复窗 ~47 - 读发起→首写 ~31），取 2× 裕量固化 32
    // （=640ns，对 1430µs 消隐期预取无影响）；JTAG mwr 0x44A00080 仍可调。
    parameter [7:0] GUARD_DEFAULT = 8'd32
) (
    input  wire        clk,
    input  wire        rst_n,
    // ---- AXI4-Lite 从 ----
    input  wire [7:0]  S_AXI_AWADDR,   // 64B 空间，地址[5:2] 译码
    input  wire        S_AXI_AWVALID,
    output wire        S_AXI_AWREADY,
    input  wire [31:0] S_AXI_WDATA,
    input  wire [3:0]  S_AXI_WSTRB,
    input  wire        S_AXI_WVALID,
    output wire        S_AXI_WREADY,
    output wire [1:0]  S_AXI_BRESP,
    output wire        S_AXI_BVALID,
    input  wire        S_AXI_BREADY,
    input  wire [7:0]  S_AXI_ARADDR,
    input  wire        S_AXI_ARVALID,
    output wire        S_AXI_ARREADY,
    output reg  [31:0] S_AXI_RDATA,
    output wire [1:0]  S_AXI_RRESP,
    output wire        S_AXI_RVALID,
    input  wire        S_AXI_RREADY,
    // ---- engine 侧 ----
    output reg         eng_start,
    input  wire        eng_done,
    input  wire        eng_err,
    output reg  [2:0]  cfg_mode,
    output reg  [1:0]  cfg_k,
    output reg  [1:0]  cfg_s,
    output reg  [1:0]  cfg_pad,
    output reg  [9:0]  cfg_H,
    output reg  [9:0]  cfg_W,
    output reg  [9:0]  cfg_Ho,
    output reg  [9:0]  cfg_Wo,
    output reg  [6:0]  cfg_cit,
    output reg  [6:0]  cfg_cot,
    output reg  [6:0]  cfg_split,
    output reg  [5:0]  cfg_shM0,
    output reg  [5:0]  cfg_shM1,
    output reg  [5:0]  cfg_shY,
    output reg  [31:0] cfg_multY,
    output reg         cfg_act,
    output reg         cfg_bits16,
    output reg  [6:0]  cfg_tiles,
    output reg  [5:0]  cfg_shA,
    output reg  [5:0]  cfg_shB,
    output reg  [31:0] cfg_multA,
    output reg  [31:0] cfg_multB,
    output reg  [31:0] cfg_in0,
    output reg  [31:0] cfg_in1,
    output reg  [31:0] cfg_wb,
    output reg  [31:0] cfg_out,
    output reg         cfg_we,
    output reg  [11:0] cfg_waddr,
    output reg  [31:0] cfg_wdata,
    // ---- 状态 ----
    output reg         done_sticky,
    output reg         err_sticky,
    // ---- M5c: 相机电源开关请求（顶层自动上电序列结束后接管 cam_pwr） ----
    output reg         cam_pwr_mb,     // bit0：1=开（默认）
    output reg         cam_pwr_pol,    // bit1：极性翻转（默认 0=高电平开）
    // ---- M5c: GigE 调试总线（只读 0x48 读回；极性/链路现场探测用） ----
    input  wire [31:0] dbg_bus,
    // ---- P4-O4: GVSP 丢包作废帧计数（只读 0x10；ui_clk 域准静态，2 级同步） ----
    input  wire [7:0]  dbg_lost,
    // ---- Phase 1a 验证门④：engine busy-cycle 统计（只读 0x4C=cyc_mac / 0x50=cyc_tot） ----
    input  wire [31:0] cyc_mac,
    input  wire [31:0] cyc_tot,
    // ---- §17.1 挂死狩猎调试读出（只读镜像；0x54/0x58 打包计数器，0x5C..0x7C attn_rom[0..8]） ----
    input  wire [5:0]   dbg_state,
    input  wire [6:0]   dbg_at_h,
    input  wire [6:0]   dbg_at_n,
    input  wire [6:0]   dbg_at_m,
    input  wire [6:0]   dbg_at_d,
    input  wire [11:0]  dbg_ld_i,
    input  wire [287:0] dbg_attn,
    input  wire [2:0]   dbg_mst,
    // ---- P5: topup 门控窗口配置（0x80 RW，复位值=GUARD_DEFAULT）与显示链调试读出 ----
    output reg  [7:0]   cfg_guard,
    // 0x84 只读：{19'b0, line_fifo_full, line_fifo_count[11:0]}（clk_50 同域直读，免 CDC）
    input  wire [12:0]  dbg_linefifo,
    // 0x88 只读：{15'b0, fr_state[2:0], kick_dly[5:0], guard_cnt[7:0]}（同域直读）
    input  wire [16:0]  dbg_fr,
    // ---- 产品化①-B：GVSP 看门狗（clk_50 同域直读免 CDC） ----
    // 0x8C RW：低 8bit 超时阈值秒（0=禁用，复位默认 3）；读回 {7'b0, cur_sec, stream_bad, bad_count, timeout}
    output reg  [7:0]   cfg_wd_timeout,
    input  wire [16:0]  wd_status,          // {cur_sec[7:0], stream_bad, bad_count[7:0]}
    // ---- M5d-TFLOAD：TF 卡自举加载器（clk_50 同域免 CDC） ----
    // 0x90 只读 TF_STAT：{done, err, err_code[3:0], state[3:0], retry[3:0], prog_sec[17:0]}
    // 0x94 TF_BOOT：bit0 kick(W 自清脉冲，强制重载并撤 done 扣回 MB) / bit1 bypass(RW 默认0,
    //        JTAG 开发旁路：tf_ok=ld_done|bypass，预灌流程不受卡影响)
    output reg          tf_kick,
    output reg          tf_bypass,
    input  wire [31:0]  tf_status
);
    // ---------------- AXI-Lite 握手（简单同拍接收模型） ----------------
    // 写：AW 与 W 任一先到都锁存，两者齐后执行写并给 B；读：AR 接收下拍给 R。
    reg        awpend, wpend;
    reg [5:0]  awaddr_r;
    reg [31:0] wdata_r;
    reg        bvalid_r;
    reg        arready_r;
    reg        rvalid_r;
    wire [5:0] awidx = awpend ? awaddr_r : S_AXI_AWADDR[7:2];
    wire       wr_go = (S_AXI_AWVALID || awpend) && (S_AXI_WVALID || wpend);

    assign S_AXI_AWREADY = !awpend;
    assign S_AXI_WREADY  = !wpend;
    assign S_AXI_BRESP   = 2'b00;
    assign S_AXI_BVALID  = bvalid_r;
    assign S_AXI_ARREADY = arready_r;
    assign S_AXI_RRESP   = 2'b00;
    assign S_AXI_RVALID  = rvalid_r;

    reg [11:0] rom_addr;
    wire [31:0] wr_data = wpend ? wdata_r : S_AXI_WDATA;
    // ---- §17.1：dbg_bus 两级同步（GigE 异步域 → clk_50；仅影响 0x48 调试读回） ----
    reg [31:0] dbg_s1, dbg_s2;
    always @(posedge clk) begin dbg_s1 <= dbg_bus; dbg_s2 <= dbg_s1; end
    // ---- P4-O4：dbg_lost 两级同步（ui_clk 准静态计数；debug 口径，多比特中间值可接受） ----
    reg [7:0] lost_s1, lost_s2;
    always @(posedge clk) begin lost_s1 <= dbg_lost; lost_s2 <= lost_s1; end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            awpend <= 0; wpend <= 0; bvalid_r <= 0;
            awaddr_r <= 0; wdata_r <= 0;
            arready_r <= 1; rvalid_r <= 0; S_AXI_RDATA <= 0;
            eng_start <= 0; cfg_we <= 0; cfg_waddr <= 0; cfg_wdata <= 0;
            rom_addr <= 0; done_sticky <= 0; err_sticky <= 0;
            cfg_mode <= 0; cfg_k <= 0; cfg_s <= 0; cfg_pad <= 0;
            cfg_H <= 0; cfg_W <= 0; cfg_Ho <= 0; cfg_Wo <= 0;
            cfg_cit <= 0; cfg_cot <= 0; cfg_split <= 0;
            cfg_shM0 <= 0; cfg_shM1 <= 0; cfg_shY <= 0; cfg_multY <= 0;
            cfg_act <= 0; cfg_bits16 <= 0; cfg_tiles <= 0;
            cfg_shA <= 0; cfg_shB <= 0; cfg_multA <= 0; cfg_multB <= 0;
            cfg_in0 <= 0; cfg_in1 <= 0; cfg_wb <= 0; cfg_out <= 0;
            cam_pwr_mb <= 1'b1; cam_pwr_pol <= 1'b1;   // M5c-POLFIX：继电器低有效（pin=0=开）——复位默认 pol_inv=1，pin=1^1=0=供电开
            cfg_guard <= GUARD_DEFAULT;                 // P5：上电默认窗口（标定固化值）
            cfg_wd_timeout <= 8'd3;                     // 产品化①-B：看门狗默认 3s
            tf_kick <= 1'b0; tf_bypass <= 1'b0;           // M5d-TFLOAD：产品态默认走卡
        end else begin
            // ---- 写地址/数据锁存（仅当本拍不能立即执行时才锁存；
            //      同拍到达且立即执行则不置 pend，防止 bvalid 排空后二次执行） ----
            if (S_AXI_AWVALID && S_AXI_AWREADY && !wr_go) begin
                awpend  <= 1;
                awaddr_r <= S_AXI_AWADDR[7:2];
            end
            if (S_AXI_WVALID && S_AXI_WREADY && !wr_go) begin
                wpend   <= 1;
                wdata_r <= S_AXI_WDATA;
            end
            // ---- 写执行 ----
            eng_start <= 0;
            cfg_we    <= 0;
            tf_kick   <= 0;                        // M5d-TFLOAD：kick 单拍自清
            if (wr_go && !bvalid_r) begin
                awpend <= 0; wpend <= 0;
                bvalid_r <= 1;
                case (awidx)
                6'h00: if (wr_data[0]) begin
                           eng_start   <= 1;
                           done_sticky <= 0;    // START 清粘滞位
                           err_sticky  <= 0;
                       end
                6'h01: begin cfg_pad<=wr_data[25:24]; cfg_s<=wr_data[21:20];
                             cfg_k<=wr_data[17:16];  cfg_mode<=wr_data[2:0]; end
                6'h02: begin cfg_W <=wr_data[25:16]; cfg_H <=wr_data[9:0];   end
                6'h03: begin cfg_Wo<=wr_data[25:16]; cfg_Ho<=wr_data[9:0];   end
                6'h04: begin cfg_split<=wr_data[22:16]; cfg_cot<=wr_data[14:8];
                             cfg_cit<=wr_data[6:0]; end
                6'h05: begin cfg_shY<=wr_data[21:16]; cfg_shM1<=wr_data[13:8];
                             cfg_shM0<=wr_data[5:0]; end
                6'h06: cfg_multY <= wr_data;
                6'h07: begin cfg_tiles<=wr_data[14:8]; cfg_bits16<=wr_data[1];
                             cfg_act<=wr_data[0]; end
                6'h08: begin cfg_shB<=wr_data[13:8]; cfg_shA<=wr_data[5:0];  end
                6'h09: cfg_multA <= wr_data;
                6'h0A: cfg_multB <= wr_data;
                6'h0B: cfg_in0   <= wr_data;
                6'h0C: cfg_in1   <= wr_data;
                6'h0D: cfg_wb    <= wr_data;
                6'h0E: cfg_out   <= wr_data;
                6'h0F: rom_addr  <= wr_data[11:0];
                6'h10: begin                       // ROM_DATA
                           cfg_we    <= 1;
                           cfg_waddr <= rom_addr;
                           cfg_wdata <= wr_data;
                           rom_addr  <= rom_addr + 1;
                       end
                6'h11: begin                       // M5c: CAM_PWR
                           cam_pwr_mb  <= wr_data[0];
                           cam_pwr_pol <= wr_data[1];
                       end
                6'h20: cfg_guard <= wr_data[7:0];  // P5: topup 门控窗口（JTAG 可调）
                6'h23: cfg_wd_timeout <= wr_data[7:0];  // ①-B: GVSP 看门狗超时秒（0=禁用）
                6'h25: begin                       // M5d-TFLOAD: TF_BOOT
                           if (wr_data[0]) tf_kick <= 1'b1;
                           tf_bypass <= wr_data[1];
                       end
                default: ;
                endcase
            end
            if (bvalid_r && S_AXI_BREADY) bvalid_r <= 0;
            // ---- 读 ----
            if (S_AXI_ARVALID && arready_r) begin
                arready_r <= 0;
                rvalid_r  <= 1;
                case (S_AXI_ARADDR[7:2])
                6'h00:   S_AXI_RDATA <= {30'b0, err_sticky, done_sticky};
                6'h01:   S_AXI_RDATA <= {6'b0,cfg_pad,2'b0,cfg_s,2'b0,cfg_k,13'b0,cfg_mode};
                6'h02:   S_AXI_RDATA <= {6'b0,cfg_W,6'b0,cfg_H};
                6'h03:   S_AXI_RDATA <= {6'b0,cfg_Wo,6'b0,cfg_Ho};
                6'h04:   S_AXI_RDATA <= {24'b0, lost_s2};   // P4-O4: GVSP 丢包作废帧计数
                6'h0F:   S_AXI_RDATA <= {20'b0, rom_addr};
                6'h11:   S_AXI_RDATA <= {30'b0, cam_pwr_pol, cam_pwr_mb};
                6'h12:   S_AXI_RDATA <= dbg_s2;   // M5c: GigE 链路/FSM 调试（§17.1 两级同步后）
                6'h13:   S_AXI_RDATA <= cyc_mac;   // Phase 1a: mac_valid 拍数
                6'h14:   S_AXI_RDATA <= cyc_tot;   // Phase 1a: start→done 总拍数
                6'h15:   S_AXI_RDATA <= {9'b0, dbg_mst, dbg_state, dbg_at_m, dbg_at_d};   // §17.1
                6'h16:   S_AXI_RDATA <= {4'b0, dbg_at_h, dbg_at_n, dbg_ld_i};             // §17.1
                6'h17:   S_AXI_RDATA <= dbg_attn[31:0];      // §17.1 attn_rom[0] heads
                6'h18:   S_AXI_RDATA <= dbg_attn[63:32];     // attn_rom[1] hd
                6'h19:   S_AXI_RDATA <= dbg_attn[95:64];     // attn_rom[2] kd
                6'h1A:   S_AXI_RDATA <= dbg_attn[127:96];    // attn_rom[3] multQK
                6'h1B:   S_AXI_RDATA <= dbg_attn[159:128];   // attn_rom[4] shQK
                6'h1C:   S_AXI_RDATA <= dbg_attn[191:160];   // attn_rom[5] multPV
                6'h1D:   S_AXI_RDATA <= dbg_attn[223:192];   // attn_rom[6] shPV
                6'h1E:   S_AXI_RDATA <= dbg_attn[255:224];   // attn_rom[7] multPE
                6'h1F:   S_AXI_RDATA <= dbg_attn[287:256];   // attn_rom[8] shPE
                6'h20:   S_AXI_RDATA <= {24'b0, cfg_guard};  // P5: 门控窗口读回
                6'h21:   S_AXI_RDATA <= {19'b0, dbg_linefifo};   // P5: {full, count[11:0]}
                6'h22:   S_AXI_RDATA <= {15'b0, dbg_fr};         // P5: {fr_st, kick_dly, guard_cnt}
                6'h23:   S_AXI_RDATA <= {7'b0, wd_status, cfg_wd_timeout};  // ①-B: {cur_sec, stream_bad, bad_count, timeout}
                6'h24:   S_AXI_RDATA <= tf_status;         // M5d-TFLOAD: TF_STAT 只读
                6'h25:   S_AXI_RDATA <= {30'b0, tf_bypass, 1'b0};  // M5d-TFLOAD: TF_BOOT 读回
                default: S_AXI_RDATA <= 32'hDEAD_0000 | {26'b0, S_AXI_ARADDR[7:2]};
                endcase
            end
            if (rvalid_r && S_AXI_RREADY) begin
                rvalid_r  <= 0;
                arready_r <= 1;
            end
            // ---- done/err 粘滞锁存（START 清除，上面 case 优先） ----
            if (eng_done && !eng_start) done_sticky <= 1;
            if (eng_err  && !eng_start) err_sticky  <= 1;
        end
    end
endmodule
