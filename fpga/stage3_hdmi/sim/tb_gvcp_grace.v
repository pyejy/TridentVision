// ============================================================================
// tb_gvcp_grace.v — §33 gvcp_controller 新行为单元验证
//   ① kick 宽限：S_RUNNING 进入后 KICK_GRACE 内 wd_kick 不踢（画面一）
//   ② 宽限结束后 wd_kick（电平仍高）立即踢 → S_ERROR
//   ③ 宽限内短暂拉高、宽限前撤除 → 不 latch，宽限后也不踢
//   ④ frame_start 周期性到达 → fs_sil_cnt 反复清零，超 FRAME_SILENCE_MAX
//     总时长也不踢（正常出流永不被误踢）
//   ⑤ 持续无 frame_start（心跳活但无帧，空心 RUNNING）→ FRAME_SILENCE_MAX
//     到点主动踢 S_ERROR（不依赖外部看门狗）
//   ⑥ 空心兜底在 S_HB_WAIT 簇内同样生效
//   ⑦ 空心踢出后走完整重初始化序列（S_ERROR→S_IDLE→S_WAIT_LINK→DISCOVERY），
//     且 run_grace_cnt/fs_sil_cnt 在 S_IDLE 清零
// 加速：defparam 全部时间参数缩到百/千拍级；HB_PERIOD 钉大避免心跳干扰
//   （⑥单独 force 进 S_HB_WAIT 验证簇内行为）
// ============================================================================
`timescale 1ns/1ps
module tb_gvcp_grace;
    reg rxc = 0, rst_n = 0;
    always #4 rxc = ~rxc;           // 125MHz

    integer errs = 0, i;

    reg wd_kick, frame_start;
    wire [4:0] gvcp_st;
    wire       gvcp_ready;

    gvcp_controller u_gvcp (
        .clk(rxc), .rst_n(rst_n),
        .arp_rx_done(1'b0), .arp_rx_type(1'b0), .arp_source_mac(48'd0), .arp_source_ip(32'd0),
        .arp_tx_en(), .arp_tx_type(), .arp_dest_mac(), .arp_dest_ip(), .arp_tx_done(1'b0),
        .rxd_pkt_done(1'b0), .rxd_wr_en(1'b0), .rxd_wr_data(32'd0),
        .rxd_wr_byte_num(16'd0), .rxd_dst_port(16'd0),
        .gvcp_tx_start(), .gvcp_tx_byte_num(), .gvcp_tx_data(),
        .gvcp_tx_request(1'b1), .gvcp_tx_done(1'b0),
        .gvcp_tx_src_port(), .gvcp_tx_dst_port(), .gvcp_dest_mac(), .gvcp_dest_ip(),
        .gvcp_ready(gvcp_ready), .dbg_state(gvcp_st), .dbg_wr_step(),
        .cam_mac(), .cam_ip(), .cam_valid(), .dbg_cmd_retry(), .dbg_hb_fail(),
        .wd_kick(wd_kick),
        .frame_start(frame_start)
    );
    defparam u_gvcp.ERROR_WAIT        = 32'd200;
    defparam u_gvcp.LINK_WAIT         = 32'd300;
    defparam u_gvcp.CMD_TIMEOUT       = 32'd150;
    defparam u_gvcp.HB_PERIOD         = 32'd100_000_000;  // 远大于仿真时长，隔离心跳
    defparam u_gvcp.KICK_GRACE        = 32'd1000;
    defparam u_gvcp.FRAME_SILENCE_MAX = 32'd2000;

    localparam ST_RUN = 5'd8, ST_HBS = 5'd9, ST_HBW = 5'd10, ST_ERR = 5'd11, ST_IDLE = 5'd0;

    task check(input cond, input [255:0] name); begin
        if (!cond) begin $display("FAIL: %0s (t=%0t)", name, $time); errs = errs + 1; end
        else       begin $display("pass: %0s", name); end
    end endtask

    // force 注入 S_RUNNING，钉住全部相关计数器（防自由跑状态抢先转移）
    task force_running; begin
        force u_gvcp.state = ST_RUN;
        force u_gvcp.hb_cnt = 32'd0;
        force u_gvcp.timeout_cnt = 32'd0;
        force u_gvcp.hb_fail_cnt = 3'd0;
        force u_gvcp.run_grace_cnt = 32'd0;
        force u_gvcp.fs_sil_cnt = 32'd0;
        @(posedge rxc);
        release u_gvcp.state; release u_gvcp.hb_cnt; release u_gvcp.timeout_cnt;
        release u_gvcp.hb_fail_cnt; release u_gvcp.run_grace_cnt; release u_gvcp.fs_sil_cnt;
        repeat (4) @(posedge rxc);
    end endtask

    // 单拍 frame_start 脉冲
    task pulse_fs; begin
        @(posedge rxc); frame_start <= 1'b1;
        @(posedge rxc); frame_start <= 1'b0;
    end endtask

    initial begin
        wd_kick = 0; frame_start = 0;
        repeat (20) @(posedge rxc);
        rst_n <= 1;
        repeat (10) @(posedge rxc);

        // ==================== ① 宽限期内 kick 不踢 ====================
        force_running;
        check(gvcp_st == ST_RUN, "setup: forced S_RUNNING");
        wd_kick <= 1;
        // 宽限 1000 拍内轮询：任何时刻进 S_ERROR 都算失败
        i = 0;
        repeat (900) begin @(posedge rxc); if (gvcp_st == ST_ERR) i = i + 1; end
        check(i == 0, "grace: wd_kick inside KICK_GRACE does NOT kick");
        check(gvcp_st == ST_RUN, "grace: still S_RUNNING before grace expiry");

        // ==================== ② 宽限结束后 kick 立即踢 ====================
        // kick 仍拉高，等宽限到点（run_grace_cnt 已过 1000）
        repeat (200) @(posedge rxc);   // 累计 ~1100 拍 > 1000
        i = 0; while (gvcp_st != ST_ERR && i < 20) begin @(posedge rxc); i = i + 1; end
        check(gvcp_st == ST_ERR, "post-grace: wd_kick kicks to S_ERROR");
        wd_kick <= 0;
        // 等重初始化走完 ERROR_WAIT → S_IDLE（顺带验计数器清零）
        i = 0; while (gvcp_st != ST_IDLE && i < 300) begin @(posedge rxc); i = i + 1; end
        check(gvcp_st == ST_IDLE, "post-grace: S_ERROR -> S_IDLE");
        check(u_gvcp.run_grace_cnt == 0 && u_gvcp.fs_sil_cnt == 0,
              "post-grace: grace/sil counters cleared in S_IDLE");

        // ==================== ③ 宽限内短暂 kick 不 latch ====================
        force_running;
        wd_kick <= 1;
        repeat (500) @(posedge rxc);   // 宽限前半段拉高
        wd_kick <= 0;                  // 宽限到点前撤除
        repeat (700) @(posedge rxc);   // 累计 1200 > 1000，宽限已过
        repeat (50) @(posedge rxc);
        check(gvcp_st == ST_RUN, "no-latch: kick pulse inside grace forgotten after expiry");
        // 宽限后再拉高 → 应立即踢（对照：不是"永不踢"）
        wd_kick <= 1;
        i = 0; while (gvcp_st != ST_ERR && i < 20) begin @(posedge rxc); i = i + 1; end
        check(gvcp_st == ST_ERR, "no-latch: re-assert after grace kicks");
        wd_kick <= 0;
        i = 0; while (gvcp_st != ST_IDLE && i < 300) begin @(posedge rxc); i = i + 1; end

        // ==================== ④ 周期 frame_start 永不误踢 ====================
        force_running;
        // 每 500 拍一帧（< 2000 静默阈值），总跑 6000 拍 = 3×FRAME_SILENCE_MAX
        repeat (12) begin
            pulse_fs;
            repeat (498) @(posedge rxc);
            if (gvcp_st == ST_ERR) begin
                $display("FAIL: live-stream: kicked despite periodic frame_start (t=%0t)", $time);
                errs = errs + 1;
            end
        end
        check(gvcp_st == ST_RUN, "live-stream: periodic frame_start never kicked over 3xSILENCE_MAX");
        check(u_gvcp.fs_sil_cnt < 32'd600, "live-stream: fs_sil_cnt kept small by frame_start");

        // ==================== ⑤ 空心 RUNNING：静默到点主动踢 ====================
        // 不再给 frame_start，从当前 fs_sil_cnt(~500) 起到 2000 应踢
        i = 0; while (gvcp_st != ST_ERR && i < 2200) begin @(posedge rxc); i = i + 1; end
        check(gvcp_st == ST_ERR, "hollow: FRAME_SILENCE_MAX without frame_start -> S_ERROR");
        // 确认这回没有 wd_kick（纯内部兜底）
        check(wd_kick == 1'b0, "hollow: kick-free (internal backstop only)");

        // ==================== ⑥ S_HB_WAIT 簇内空心兜底 ====================
        i = 0; while (gvcp_st != ST_IDLE && i < 300) begin @(posedge rxc); i = i + 1; end
        force u_gvcp.state = ST_HBW;
        force u_gvcp.timeout_cnt = 32'd0;
        force u_gvcp.hb_fail_cnt = 3'd0;
        force u_gvcp.run_grace_cnt = 32'd1000;             // 宽限早已过
        force u_gvcp.fs_sil_cnt = 32'd1990;                // 距阈值 10 拍
        @(posedge rxc);
        release u_gvcp.state; release u_gvcp.timeout_cnt; release u_gvcp.hb_fail_cnt;
        release u_gvcp.run_grace_cnt; release u_gvcp.fs_sil_cnt;
        i = 0; while (gvcp_st != ST_ERR && i < 30) begin @(posedge rxc); i = i + 1; end
        check(gvcp_st == ST_ERR, "hollow-HBW: silence backstop fires inside S_HB_WAIT");

        // ==================== ⑦ 空心踢出后走完整重初始化序列 ====================
        i = 0; while (gvcp_st != 5'd1 && i < 300) begin @(posedge rxc); i = i + 1; end
        check(gvcp_st == 5'd1, "reinit: S_ERROR -> S_WAIT_LINK");
        i = 0; while (!(gvcp_st == 5'd2 || gvcp_st == 5'd3) && i < 400) begin @(posedge rxc); i = i + 1; end
        check(gvcp_st == 5'd3 || gvcp_st == 5'd2, "reinit: reaches DISCOVERY");
        check(gvcp_ready == 1'b0, "reinit: gvcp_ready dropped");

        if (errs == 0) $display("==== TB_GVCP_GRACE ALL PASS ====");
        else           $display("==== TB_GVCP_GRACE FAILS=%0d ====", errs);
        $finish;
    end

    // 全局超时保护
    initial begin
        #5_000_000;
        $display("FATAL: tb timeout"); $finish;
    end
endmodule
