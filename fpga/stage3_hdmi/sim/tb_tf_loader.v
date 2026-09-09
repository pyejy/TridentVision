// ============================================================================
// tb_tf_loader.v — M5d-TFLOAD iverilog 验证（iverilog -g2005）
// 用例：
//   TC1 正常全流程：迷你镜像(8+2 扇区) → DONE → DDR 内容逐字节比对
//   TC2 super CRC 坏（注入）→ FAIL err=1 → 自动重试 → 撤注入+kick → DONE
//   TC3 weights 首字节坏（注入）→ FAIL err=2
//   TC4 卡缺席（MISO 恒 1）→ init 超时 err=4
//   TC5 AXI bresp=SLVERR 注入 → err=6
// 超时参数全部缩小（defparam 经例化参数传入）。
// ============================================================================
`timescale 1ns/1ps
module tb_tf_loader;
    localparam WT_BYTES  = 4096;
    localparam ROM_BYTES = 1000;

    reg clk = 0, rst_n = 0;
    always #6.667 clk = ~clk;            // 75 MHz

    // ---- DUT 接口线 ----
    wire sd_cs, sd_clk, sd_mosi, sd_miso;
    wire [31:0] m_awaddr;  wire m_awvalid, m_awready;
    wire [31:0] m_wdata;   wire m_wvalid, m_wready;
    wire [1:0]  m_bresp;   wire m_bvalid, m_bready;
    wire [7:0]  m_awlen;   wire [2:0] m_awsize; wire [1:0] m_awburst;
    wire [3:0]  m_wstrb;   wire m_wlast;
    reg  kick = 0, bypass = 0;
    wire ld_done, ld_err;
    wire [3:0] err_code, state_o, retry_cnt;
    wire [19:0] prog_sec;

    // ---- 注入开关 ----
    reg inj_absent = 0, inj_super_bad = 0, inj_wt_bad = 0, inj_berr = 0;

    tf_loader #(
        .INIT_TIMEOUT (32'd2_000_000),  // 26.7 ms（低速150kHz下完整init序列~3ms, 留裕量）
        .READ_TIMEOUT (32'd400_000),    // 5.3 ms（高速18.75M单扇区~250us, 大裕量）
        .RETRY_WAIT   (32'd750),        // 10 us
        .HOLD_WAIT    (32'd7_500)       // 100 us
    ) DUT (
        .clk(clk), .rst_n(rst_n),
        .sd_cs(sd_cs), .sd_clk(sd_clk), .sd_mosi(sd_mosi), .sd_miso(sd_miso),
        .M_AXI_AWADDR(m_awaddr), .M_AXI_AWLEN(m_awlen), .M_AXI_AWSIZE(m_awsize),
        .M_AXI_AWBURST(m_awburst), .M_AXI_AWVALID(m_awvalid), .M_AXI_AWREADY(m_awready),
        .M_AXI_WDATA(m_wdata), .M_AXI_WSTRB(m_wstrb), .M_AXI_WLAST(m_wlast),
        .M_AXI_WVALID(m_wvalid), .M_AXI_WREADY(m_wready),
        .M_AXI_BRESP(m_bresp), .M_AXI_BVALID(m_bvalid), .M_AXI_BREADY(m_bready),
        .kick(kick), .bypass(bypass),
        .ld_done(ld_done), .ld_err(ld_err), .err_code(err_code),
        .state_o(state_o), .retry_cnt(retry_cnt), .prog_sec(prog_sec)
    );

    sd_spi_card_model #(
        .HEX_FILE("tb_tf_image.hex"), .MEM_BYTES(26*512)
    ) CARD (
        .sd_clk(sd_clk), .sd_cs(sd_cs), .sd_mosi(sd_mosi), .sd_miso(sd_miso),
        .inj_absent(inj_absent), .inj_super_bad(inj_super_bad), .inj_wt_bad(inj_wt_bad)
    );

    // ---- AXI slave 模型（DDR 写侧）：awready/wready 恒 1，B 下一拍 ----
    reg [7:0] wt_mem  [0:WT_BYTES-1];
    reg [7:0] rom_mem [0:1023];
    reg bvalid_r = 0; reg [1:0] bresp_r = 2'b00;
    assign m_awready = 1'b1;
    assign m_wready  = 1'b1;
    assign m_bvalid  = bvalid_r;
    assign m_bresp   = bresp_r;
    always @(posedge clk) begin
        bvalid_r <= 1'b0;
        if (m_awvalid && m_awready && m_wvalid && m_wready) begin
            if (m_awaddr >= 32'h8008_0000 && m_awaddr < 32'h8008_0000 + WT_BYTES) begin
                wt_mem[m_awaddr - 32'h8008_0000]       <= m_wdata[7:0];
                wt_mem[m_awaddr - 32'h8008_0000 + 1]   <= m_wdata[15:8];
                wt_mem[m_awaddr - 32'h8008_0000 + 2]   <= m_wdata[23:16];
                wt_mem[m_awaddr - 32'h8008_0000 + 3]   <= m_wdata[31:24];
            end else if (m_awaddr >= 32'h8A04_0000 && m_awaddr < 32'h8A04_0000 + 1024) begin
                rom_mem[m_awaddr - 32'h8A04_0000]      <= m_wdata[7:0];
                rom_mem[m_awaddr - 32'h8A04_0000 + 1]  <= m_wdata[15:8];
                rom_mem[m_awaddr - 32'h8A04_0000 + 2]  <= m_wdata[23:16];
                rom_mem[m_awaddr - 32'h8A04_0000 + 3]  <= m_wdata[31:24];
            end
            bvalid_r <= 1'b1;
            bresp_r  <= inj_berr ? 2'b10 : 2'b00;
        end
    end

    // ---- 期望数据（与 gen_tb_image.py 同源函数） ----
    function [7:0] exp_wt;  input integer i; exp_wt  = (i*7 + (i>>4)*3 + 8'h11) & 8'hFF; endfunction
    function [7:0] exp_rom; input integer i; exp_rom = (i*5 + (i>>3)*7 + 8'h42) & 8'hFF; endfunction

    integer pass_n = 0, fail_n = 0;
    task ok;   input [8*64-1:0] msg; begin pass_n = pass_n + 1; $display("PASS: %0s", msg); end endtask
    task bad;  input [8*64-1:0] msg; begin fail_n = fail_n + 1; $display("FAIL: %0s", msg); end endtask

    // ---- 等待辅助（带上限） ----
    task wait_done; input integer lim; integer c; begin
        c = 0;
        while (!ld_done && c < lim) begin @(posedge clk); c = c + 1; end
        if (ld_done) ok("ld_done 到达"); else bad("ld_done 超时未到");
    end endtask
    task wait_fail; input [3:0] ec; input integer lim; integer c; begin
        c = 0;
        while (!(ld_err && err_code == ec) && c < lim) begin @(posedge clk); c = c + 1; end
        if (ld_err && err_code == ec) ok("预期失败码到达"); else bad("预期失败码未到");
    end endtask

    // ---- DDR 内容比对 ----
    task chk_ddr; integer i, e; begin
        e = 0;
        for (i = 0; i < WT_BYTES; i = i + 1)
            if (wt_mem[i] !== exp_wt(i))  e = e + 1;
        for (i = 0; i < ROM_BYTES; i = i + 1)
            if (rom_mem[i] !== exp_rom(i)) e = e + 1;
        // rom 有效区之外不得被写（末尾 24B 应为初始值 xx → 用另一初始填充检测）
        for (i = ROM_BYTES; i < 1024; i = i + 1)
            if (rom_mem[i] !== 8'hAA) e = e + 1;
        if (e == 0) ok("DDR 内容逐字节一致(含 rom 截断)"); else bad("DDR 内容不一致");
    end endtask

    task do_kick; begin
        @(posedge clk); kick <= 1; @(posedge clk); kick <= 0;
    end endtask

    // ---- SD 线级 probe ----
    always @(sd_cs) $display("[%0t] CS -> %b", $time, sd_cs);
    always @(posedge sd_clk) if (!sd_cs && CARD.rx_n == 3'd7)
        $display("[%0t] CARD rx_byte=%02x cmd_idx=%0d resp_phase=%b", $time,
                 {CARD.rx_sh[6:0], sd_mosi}, CARD.cmd_idx, CARD.resp_phase);

    integer i;
    // ---- 调试跟踪：状态变化打印 ----
    reg [3:0] last_ls = 4'hF; reg [4:0] last_sds = 5'h1F; reg [7:0] last_ck = 8'hFF;
    reg [4:0] last_cmds = 5'h1F;
    always @(posedge clk) begin
        if (DUT.state_o !== last_ls) begin
            $display("[%0t] LOADER state %0d -> %0d err=%0d", $time, last_ls, DUT.state_o, DUT.err_code);
            last_ls <= DUT.state_o;
        end
        if (DUT.u_sd.sd_card_read_write_inst.state !== last_sds) begin
            $display("[%0t]   SD_RW state -> %0d", $time, DUT.u_sd.sd_card_read_write_inst.state);
            last_sds <= DUT.u_sd.sd_card_read_write_inst.state;
        end
        if (DUT.u_sd.sd_card_cmd_inst.state !== last_cmds) begin
            $display("[%0t]   SD_CMD state -> %0d byte_cnt=%0d", $time,
                     DUT.u_sd.sd_card_cmd_inst.state, DUT.u_sd.sd_card_cmd_inst.byte_cnt);
            last_cmds <= DUT.u_sd.sd_card_cmd_inst.state;
        end
        if (CARD.cmd_kind !== last_ck) begin
            $display("[%0t]   CARD cmd_kind -> %0d lba=%0d", $time, CARD.cmd_kind, CARD.cur_lba);
            last_ck <= CARD.cmd_kind;
        end
    end

    initial begin
        for (i = 0; i < WT_BYTES; i = i + 1) wt_mem[i]  = 8'hAA;
        for (i = 0; i < 1024;      i = i + 1) rom_mem[i] = 8'hAA;
        rst_n = 0; repeat (20) @(posedge clk);
        rst_n = 1;

        // ================= TC1：正常全流程 =================
        $display("---- TC1 正常全流程 ----");
        wait_done(3_000_000);
        if (err_code != 0) bad("TC1 err_code 非零"); else ok("TC1 err_code=0");
        chk_ddr;
        if (prog_sec == 10) ok("prog_sec=10(8+2 扇区)"); else bad("prog_sec 计数错");

        // ================= TC2：super CRC 坏 → err1 → 重试 → kick 恢复 =================
        $display("---- TC2 super 坏 + 自动重试 + kick 恢复 ----");
        inj_super_bad = 1;
        do_kick;                                   // 清 done 重来
        wait_fail(4'd1, 3_000_000);                // 首轮 err=1
        // 自动重试×3 后进 HOLD（注入仍在）
        begin : tc2_hold_wait
            integer c; c = 0;
            while (!(state_o == 4'd9 && retry_cnt == 4'd3) && c < 12_000_000) begin
                @(posedge clk); c = c + 1;
            end
            if (state_o == 4'd9 && retry_cnt == 4'd3) ok("重试x3 后 HOLD"); else bad("重试/HOLD 路径错");
        end
        inj_super_bad = 0;                          // 撤注入（模拟换好卡）
        do_kick;
        wait_done(6_000_000);

        // ================= TC3：weights 数据坏 → err2 =================
        $display("---- TC3 weights 坏 → err2 ----");
        inj_wt_bad = 1;
        do_kick;
        wait_fail(4'd2, 3_000_000);
        inj_wt_bad = 0;

        // ================= TC4：卡缺席 → init 超时 err4 =================
        $display("---- TC4 卡缺席 → err4 ----");
        inj_absent = 1;
        do_kick;
        wait_fail(4'd4, 4_000_000);                 // INIT_TIMEOUT=2,000,000 拍 + 裕量
        inj_absent = 0;

        // ================= TC5：AXI bresp=SLVERR → err6 =================
        $display("---- TC5 AXI SLVERR → err6 ----");
        inj_berr = 1;
        do_kick;
        wait_fail(4'd6, 3_000_000);
        inj_berr = 0;

        // ================= 汇总 =================
        do_kick;
        wait_done(6_000_000);                       // 终态回归正常
        $display("==== tb_tf_loader: PASS=%0d FAIL=%0d ====", pass_n, fail_n);
        if (fail_n == 0) $display("ALL PASS"); else $display("HAS FAIL");
        $finish;
    end

    initial begin
        #500_000_000;                               // 全局看门狗 500ms
        $display("GLOBAL TIMEOUT"); $finish;
    end
endmodule
