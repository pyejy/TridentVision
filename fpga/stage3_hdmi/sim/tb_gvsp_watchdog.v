// ============================================================================
// tb_gvsp_watchdog.v — 产品化①-B 单元验证
// DUT1 gvsp_watchdog：正常帧流不触发 / 静默超时触发+bad_count / 恢复撤除 /
//                     二次静默再触发 / en=0 屏蔽 / timeout=0 禁用
// DUT2 gvcp_controller：S_RUNNING 内 wd_kick → S_ERROR →（ERROR_WAIT）→
//                     S_IDLE → S_WAIT_LINK → S_DISC_SEND（重初始化序列起点）
// 加速：defparam 看门狗 1"秒"=1000 拍；gvcp ERROR_WAIT/LINK_WAIT 缩到百拍级
// ============================================================================
`timescale 1ns/1ps
module tb_gvsp_watchdog;
    reg clk50 = 0, rxc = 0, rst_n = 0;
    always #8  clk50 = ~clk50;      // ~62.5MHz（仿真节拍，名义 60M）
    always #4  rxc   = ~rxc;        // 125MHz

    integer errs = 0, i;

    // ---------------- DUT1：看门狗 ----------------
    reg        wd_en, fs_tgl;
    reg  [7:0] cfg_to;
    wire       stream_bad;
    wire [7:0] bad_count, cur_sec;
    gvsp_watchdog #(.CLK_FREQ_HZ(32'd1000)) u_wd (
        .clk(clk50), .rst_n(rst_n), .en(wd_en), .fs_tgl(fs_tgl),
        .cfg_timeout_s(cfg_to), .stream_bad(stream_bad),
        .bad_count(bad_count), .cur_sec(cur_sec)
    );
    task tick_fs; begin @(posedge clk50); fs_tgl <= ~fs_tgl; @(posedge clk50); end endtask
    task wait_sec(input integer n); integer i; begin
        for (i = 0; i < n * 1000; i = i + 1) @(posedge clk50);
    end endtask

    // ---------------- DUT2：gvcp_controller（tie-off + force 注入） ----------------
    reg wd_kick;
    wire [4:0] gvcp_st;
    gvcp_controller u_gvcp (
        .clk(rxc), .rst_n(rst_n),
        .arp_rx_done(1'b0), .arp_rx_type(1'b0), .arp_source_mac(48'd0), .arp_source_ip(32'd0),
        .arp_tx_en(), .arp_tx_type(), .arp_dest_mac(), .arp_dest_ip(), .arp_tx_done(1'b0),
        .rxd_pkt_done(1'b0), .rxd_wr_en(1'b0), .rxd_wr_data(32'd0),
        .rxd_wr_byte_num(16'd0), .rxd_dst_port(16'd0),
        .gvcp_tx_start(), .gvcp_tx_byte_num(), .gvcp_tx_data(),
        .gvcp_tx_request(1'b1), .gvcp_tx_done(1'b0),
        .gvcp_tx_src_port(), .gvcp_tx_dst_port(), .gvcp_dest_mac(), .gvcp_dest_ip(),
        .gvcp_ready(), .dbg_state(gvcp_st), .dbg_wr_step(),
        .cam_mac(), .cam_ip(), .cam_valid(), .dbg_cmd_retry(), .dbg_hb_fail(),
        .wd_kick(wd_kick),
        .frame_start(1'b0)      // §33 新端口：本 tb 不验帧静默，钉 0（旧用例语义不变）
    );
    defparam u_gvcp.ERROR_WAIT  = 32'd200;
    defparam u_gvcp.LINK_WAIT   = 32'd300;
    defparam u_gvcp.CMD_TIMEOUT = 32'd150;
    defparam u_gvcp.HB_PERIOD   = 32'd100_000;
    defparam u_gvcp.KICK_GRACE  = 32'd0;   // §33：旧用例语义=无宽限（kick 即踢），由 tb_gvcp_grace 专验宽限

    task check(input cond, input [127:0] name); begin
        if (!cond) begin $display("FAIL: %0s (t=%0t)", name, $time); errs = errs + 1; end
    end endtask

    initial begin
        wd_en = 0; fs_tgl = 0; cfg_to = 8'd3; wd_kick = 0;
        repeat (20) @(posedge clk50);
        rst_n <= 1;
        repeat (10) @(posedge clk50);

        // ============ DUT1 用例 ============
        // ① 正常帧流（每 ~2"秒"一帧）→ 不触发
        wd_en <= 1;
        repeat (4) begin wait_sec(2); tick_fs; end
        check(stream_bad == 0, "WD normal stream no trigger");
        check(bad_count == 0, "WD normal bad_count==0");

        // ② 静默 4"秒"（阈值 3）→ 触发
        wait_sec(4);
        check(stream_bad == 1, "WD silence triggers stream_bad");
        check(bad_count == 1, "WD bad_count==1");
        check(cur_sec >= 3, "WD cur_sec>=3");

        // ③ 事件恢复 → 撤除
        tick_fs; repeat (4) @(posedge clk50);
        check(stream_bad == 0, "WD recover clears stream_bad");
        check(bad_count == 1, "WD bad_count sticky after recover");

        // ④ 二次静默 → 再触发 bad_count=2
        wait_sec(4);
        check(stream_bad == 1 && bad_count == 2, "WD second silence bad_count==2");
        tick_fs; repeat (4) @(posedge clk50);

        // ⑤ en=0 屏蔽 → 清零不触发
        wd_en <= 0; wait_sec(5);
        check(stream_bad == 0 && cur_sec == 0, "WD en=0 masked");

        // ⑥ timeout=0 禁用 → 永不触发
        wd_en <= 1; cfg_to <= 8'd0; wait_sec(5);
        check(stream_bad == 0, "WD timeout=0 disabled");
        cfg_to <= 8'd3;

        // ============ DUT2 用例：S_RUNNING 踢出 → 重初始化序列 ============
        // force 到 S_RUNNING（绕开 Discovery mock）；同时钉 hb_cnt/timeout_cnt/hb_fail_cnt=0
        // （复位后 gvcp 已在自由跑，计数器可能已超过 HB_PERIOD/CMD_TIMEOUT——不钉会被抢先转移）
        force u_gvcp.state = 5'd8; force u_gvcp.hb_cnt = 32'd0;
        force u_gvcp.timeout_cnt = 32'd0; force u_gvcp.hb_fail_cnt = 3'd0;
        @(posedge rxc);
        release u_gvcp.state; release u_gvcp.hb_cnt;
        release u_gvcp.timeout_cnt; release u_gvcp.hb_fail_cnt;
        repeat (4) @(posedge rxc);
        check(gvcp_st == 5'd8, "GVCP forced S_RUNNING");
        // 拉 kick → 轮询 ≤12 拍内到 S_ERROR
        wd_kick <= 1;
        i = 0; while (gvcp_st != 5'd11 && i < 12) begin @(posedge rxc); i = i + 1; end
        check(gvcp_st == 5'd11, "GVCP wd_kick -> S_ERROR");
        wd_kick <= 0;
        // ERROR_WAIT(200 拍) 后 S_IDLE → S_WAIT_LINK
        i = 0; while (gvcp_st != 5'd1 && i < 300) begin @(posedge rxc); i = i + 1; end
        check(gvcp_st == 5'd1, "GVCP S_ERROR -> S_WAIT_LINK");
        // LINK_WAIT(300 拍) 后 S_DISC_SEND → S_DISC_WAIT（重初始化序列起点正确）
        i = 0; while (!(gvcp_st == 5'd2 || gvcp_st == 5'd3) && i < 400) begin @(posedge rxc); i = i + 1; end
        check(gvcp_st == 5'd3 || gvcp_st == 5'd2, "GVCP re-init reaches DISCOVERY");

        // ============ S_HB_WAIT 踢出（同簇复核） ============
        force u_gvcp.state = 5'd10; force u_gvcp.timeout_cnt = 32'd0; force u_gvcp.hb_fail_cnt = 3'd0;
        @(posedge rxc);
        release u_gvcp.state; release u_gvcp.timeout_cnt; release u_gvcp.hb_fail_cnt;
        repeat (4) @(posedge rxc);
        wd_kick <= 1;
        i = 0; while (gvcp_st != 5'd11 && i < 12) begin @(posedge rxc); i = i + 1; end
        check(gvcp_st == 5'd11, "GVCP S_HB_WAIT wd_kick -> S_ERROR");
        wd_kick <= 0;

        if (errs == 0) $display("==== TB_GVSP_WATCHDOG ALL PASS ====");
        else           $display("==== TB_GVSP_WATCHDOG FAILS=%0d ====", errs);
        $finish;
    end
    // 全局超时保护
    initial begin
        #50_000_000;
        $display("FATAL: tb timeout"); $finish;
    end
endmodule
