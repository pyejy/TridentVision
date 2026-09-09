// ============================================================================
// gvsp_watchdog.v — GVSP 流静默看门狗（产品化①-B，clk_50 恒在域）
// 原理：frame_start（gmii_rxc 域 toggle，顶层双拍同步进来）为"流活着"事件；
//       超过 cfg_timeout_s 秒无事件 → stream_bad 电平置位（kick GVCP 重初始化）；
//       事件恢复自动撤除。bad_count 粘滞计数触发次数（CFG 0x8C 读出）。
// 时钟域纪律：必须在板载恒在时钟（clk_50）跑——gmii_rxc 在相机断电/拔线时
//       消失会冻结，看门狗放该域等于自残（用户指令）。
// 屏蔽：en=0 时（上电序列未完/相机 boot 期）计数器冻结、stream_bad 保持 0。
// cfg_timeout_s=0 → 看门狗禁用（调试用）。
// ============================================================================
`timescale 1ns/1ps
module gvsp_watchdog #(
    parameter CLK_FREQ_HZ = 32'd60_000_000     // clk_50（P7 后 60MHz 档）
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        en,                // 看门狗使能（顶层 pwr_seq_run）
    input  wire        fs_tgl,            // frame_start toggle（已同步到本域）
    input  wire [7:0]  cfg_timeout_s,     // 超时阈值（秒，0=禁用；默认 3）
    output reg         stream_bad,        // 流静默粘滞电平 → GVCP wd_kick
    output reg  [7:0]  bad_count,         // 触发次数粘滞计数（饱和 255）
    output reg  [7:0]  cur_sec            // 当前无事件秒数（观测，饱和 255）
);
    reg        fs_tgl_d;                  // 沿检测打拍
    wire       fs_evt = (fs_tgl != fs_tgl_d);   // toggle 任意沿 = 一帧

    reg [31:0] sec_cnt;                   // 秒 tick 计数（0..CLK_FREQ_HZ-1）
    reg [31:0] tick;                      // 本秒已计拍（dbg 用不上可综合优化掉）

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fs_tgl_d   <= 1'b0;
            sec_cnt    <= 32'd0;
            tick       <= 32'd0;
            cur_sec    <= 8'd0;
            stream_bad <= 1'b0;
            bad_count  <= 8'd0;
        end else begin
            fs_tgl_d <= fs_tgl;
            if (!en || (cfg_timeout_s == 8'd0)) begin
                // 禁用/屏蔽：全部归零，stream_bad 保持 0
                sec_cnt    <= 32'd0;
                tick       <= 32'd0;
                cur_sec    <= 8'd0;
                stream_bad <= 1'b0;
            end else if (fs_evt) begin
                // 帧事件：清零重计，撤除告警
                sec_cnt    <= 32'd0;
                tick       <= 32'd0;
                cur_sec    <= 8'd0;
                stream_bad <= 1'b0;
            end else if (!stream_bad) begin
                // 正常计数（未告警期）
                if (tick >= CLK_FREQ_HZ - 1) begin
                    tick    <= 32'd0;
                    sec_cnt <= sec_cnt + 32'd1;
                    if (cur_sec != 8'hFF) cur_sec <= cur_sec + 8'd1;
                    if (sec_cnt + 32'd1 >= {24'd0, cfg_timeout_s}) begin
                        stream_bad <= 1'b1;
                        if (bad_count != 8'hFF) bad_count <= bad_count + 8'd1;
                    end
                end else begin
                    tick <= tick + 32'd1;
                end
            end
            // stream_bad=1 且仍无事件：保持（tick/sec 冻结，等事件或 en 撤除）
        end
    end
endmodule
