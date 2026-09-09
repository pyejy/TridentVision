// ============================================================================
// tb_dna_license.v — dna_license 自检仿真台（iverilog）
// 用例: C0 指纹读出 / C5 锁定门控 / C2 错 key 拒 / C3 试用解锁+递减+持久化
//       C3z 试用耗尽锁死 / C4 断电恢复续用 / C1 正式 key 解锁且试用计数冻结
//       C6 AW/W 拆拍写通道（v3 pend 修复验证：C6a AW先到 / C6b W先到 /
//          C6c 拆拍错key拒 / C6d 拆拍对key解锁 / C6e B背压 bvalid 保持）
//       —— 对旧同拍 wr_fire 逻辑编译本 tb，C6 各 bvalid 检查全部超时 FAIL，
//          即为写通道死锁复现证据。
// plusargs: +FP=<96h> +FULL=<96h> +TRIAL=<96h>  （由 prf_ref.py 独立生成）
// 注：所有激励在时钟沿后 #1 变更，DUT 沿采样，时序确定无竞争。
// ============================================================================
`timescale 1ns/1ps
module tb_dna_license;
    localparam [56:0] TEST_DNA = 57'h1F123456789ABC;

    reg clk = 0, rstn = 0;
    always #5 clk = ~clk;

    reg  [7:0]  awaddr;  reg awvalid;  wire awready;
    reg  [31:0] wdata;   reg wvalid;   wire wready;
    wire [1:0]  bresp;   wire bvalid;  reg bready;
    reg  [7:0]  araddr;  reg arvalid;  wire arready;
    wire [31:0] rdata;   wire [1:0] rresp; wire rvalid; reg rready;
    reg         frame_done;
    wire        eng_rstn_allow, romdma_go_allow, topk_we_allow;

    dna_license #(.TRIAL_FRAMES(16'd4000)) dut (
        .clk(clk), .rstn(rstn),
        .s_axil_awaddr(awaddr), .s_axil_awvalid(awvalid), .s_axil_awready(awready),
        .s_axil_wdata(wdata), .s_axil_wvalid(wvalid), .s_axil_wready(wready),
        .s_axil_bresp(bresp), .s_axil_bvalid(bvalid), .s_axil_bready(bready),
        .s_axil_araddr(araddr), .s_axil_arvalid(arvalid), .s_axil_arready(arready),
        .s_axil_rdata(rdata), .s_axil_rresp(rresp), .s_axil_rvalid(rvalid), .s_axil_rready(rready),
        .frame_done(frame_done),
        .eng_rstn_allow(eng_rstn_allow), .romdma_go_allow(romdma_go_allow),
        .topk_we_allow(topk_we_allow)
    );
    defparam dut.u_dna.SIM_DNA_VALUE = TEST_DNA;

    reg [95:0] FP, FULLK, TRIALK;
    integer errors = 0;
    reg [31:0] rd;

    task chk; input cond; input [255:0] name;
        begin
            if (cond === 1'b1) $display("PASS: %0s", name);
            else begin $display("FAIL: %0s", name); errors = errors + 1; end
        end
    endtask

    // 写一拍：沿1 fire，沿2 bvalid 清除
    task axi_w; input [7:0] a; input [31:0] d;
        begin
            @(posedge clk); #1; awaddr = a; wdata = d; awvalid = 1; wvalid = 1;
            @(posedge clk); #1; awvalid = 0; wvalid = 0; bready = 1;
            @(posedge clk); #1; bready = 0;
        end
    endtask

    // 读一拍：沿1 捕获，沿2 完成，沿2 后取数
    task axi_r; input [7:0] a;
        begin
            @(posedge clk); #1; araddr = a; arvalid = 1;
            @(posedge clk); #1; arvalid = 0; rready = 1;
            @(posedge clk); #1; rd = rdata; rready = 0;
        end
    endtask

    task fd_pulse; input integer n; integer i;
        begin
            for (i = 0; i < n; i = i + 1) begin
                @(posedge clk); #1; frame_done = 1;
                @(posedge clk); #1; frame_done = 0;
            end
        end
    endtask

    task do_reset;
        begin
            rstn = 0; awvalid = 0; wvalid = 0; bready = 0;
            arvalid = 0; rready = 0; frame_done = 0;
            repeat (4) @(posedge clk); #1;
            rstn = 1;
            repeat (240) @(posedge clk);   // WAIT(32)+READ(1)+SHIFT(58)+PRF迭代(75)+余量
        end
    endtask

    task wr_key; input [95:0] k;
        begin
            axi_w(8'h10, k[95:64]);
            axi_w(8'h14, k[63:32]);
            axi_w(8'h18, k[31:0]);
        end
    endtask

    // ---- v3 拆拍写任务：AW 先到、gap 拍后 W 才到（模拟 axi_interconnect 拆拍） ----
    // bvalid 须在 20 拍内返回；超时即旧逻辑死锁的表现（总线挂死）。
    task axi_w_split_aw; input [7:0] a; input [31:0] d; input integer gap; input [255:0] name;
        integer t; integer to;
        begin
            @(posedge clk); #1; awaddr = a; awvalid = 1;
            @(posedge clk); #1; awvalid = 0;                 // AW 已被吸收（awready=1）
            for (t = 0; t < gap; t = t + 1) @(posedge clk);
            #1; wdata = d; wvalid = 1;
            @(posedge clk); #1; wvalid = 0;                  // 本沿 DUT 应收齐并 fire
            to = 0;
            while (bvalid !== 1'b1 && to < 20) begin @(posedge clk); #1; to = to + 1; end
            chk(bvalid === 1'b1, name);
            if (bvalid === 1'b1) begin bready = 1; @(posedge clk); #1; bready = 0; end
        end
    endtask

    // ---- v3 拆拍写任务：W 先到、gap 拍后 AW 才到 ----
    task axi_w_split_w; input [7:0] a; input [31:0] d; input integer gap; input [255:0] name;
        integer t; integer to;
        begin
            @(posedge clk); #1; wdata = d; wvalid = 1;
            @(posedge clk); #1; wvalid = 0;                  // W 已被吸收（wready=1）
            for (t = 0; t < gap; t = t + 1) @(posedge clk);
            #1; awaddr = a; awvalid = 1;
            @(posedge clk); #1; awvalid = 0;                 // 本沿 DUT 应收齐并 fire
            to = 0;
            while (bvalid !== 1'b1 && to < 20) begin @(posedge clk); #1; to = to + 1; end
            chk(bvalid === 1'b1, name);
            if (bvalid === 1'b1) begin bready = 1; @(posedge clk); #1; bready = 0; end
        end
    endtask

    // ---- v3 B 通道背压：同拍到达但 bready 延迟 stall 拍，期间 bvalid 必须保持 ----
    task axi_w_bstall; input [7:0] a; input [31:0] d; input integer stall; input [255:0] name;
        integer t; integer held;
        begin
            @(posedge clk); #1; awaddr = a; wdata = d; awvalid = 1; wvalid = 1;
            @(posedge clk); #1; awvalid = 0; wvalid = 0;     // 本沿 fire，bvalid 拉起
            held = 1;
            for (t = 0; t < stall; t = t + 1) begin
                @(posedge clk); #1;
                if (bvalid !== 1'b1) held = 0;
            end
            chk(held == 1, name);
            bready = 1; @(posedge clk); #1; bready = 0;
        end
    endtask

    // ---- 拆拍版 key 写入：KEY0/KEY1 AW 先到，KEY2 W 先到（混合路径触发比对） ----
    task wr_key_split; input [95:0] k; input [255:0] tag;
        reg [255:0] nm;
        begin
            nm = {tag, " KEY0 split-aw bvalid"}; axi_w_split_aw(8'h10, k[95:64], 3, nm);
            nm = {tag, " KEY1 split-aw bvalid"}; axi_w_split_aw(8'h14, k[63:32], 1, nm);
            nm = {tag, " KEY2 split-w  bvalid"}; axi_w_split_w (8'h18, k[31:0],  2, nm);
        end
    endtask

    initial begin
        if (!$value$plusargs("FP=%h", FP))       FP = 96'h0;
        if (!$value$plusargs("FULL=%h", FULLK))   FULLK = 96'h0;
        if (!$value$plusargs("TRIAL=%h", TRIALK)) TRIALK = 96'h0;
        $display("TB: FP=%h FULL=%h TRIAL=%h", FP, FULLK, TRIALK);

        do_reset;

        // ---- C0: DNA 读出与指纹 ----
        axi_r(8'h00); chk(rd[0] === 1'b1, "C0 dna_valid");
        axi_r(8'h04); chk(rd === FP[95:64], "C0 FP0");
        axi_r(8'h08); chk(rd === FP[63:32], "C0 FP1");
        axi_r(8'h0C); chk(rd === FP[31:0],  "C0 FP2");

        // ---- C5: 未解锁时门控全关 ----
        chk({eng_rstn_allow, romdma_go_allow, topk_we_allow} === 3'b000, "C5 gated while locked");
        axi_r(8'h00); chk(rd[1] === 1'b0, "C5 unlocked=0");

        // ---- C2: 错 key 拒 ----
        wr_key(FULLK ^ 96'hDEADBEEF);
        axi_r(8'h00); chk(rd[1] === 1'b0, "C2 wrong key rejected");
        chk({eng_rstn_allow, romdma_go_allow, topk_we_allow} === 3'b000, "C2 still gated");

        // ---- C3: 试用 key + 4000 帧额度 ----
        axi_w(8'h1C, 32'd4000);              // TRIAL_LOAD（fw 从 TF 卡读回的额度）
        wr_key(TRIALK);
        axi_r(8'h00);
        chk(rd[1] === 1'b1 && rd[3] === 1'b1, "C3 trial unlocked");
        chk({eng_rstn_allow, romdma_go_allow, topk_we_allow} === 3'b111, "C3 gates open");
        axi_r(8'h20); chk(rd === 32'd4000, "C3 remain=4000");

        // ---- C3p: 20 帧后 remain=3980 且 persist_req 拉起（3984 处），ACK 清除 ----
        fd_pulse(20);
        axi_r(8'h20); chk(rd === 32'd3980, "C3p remain=3980");
        axi_r(8'h00); chk(rd[5] === 1'b1, "C3p persist_req set @3984");
        axi_w(8'h24, 32'd1);
        axi_r(8'h00); chk(rd[5] === 1'b0, "C3p persist_ack clears");

        // ---- C3z: 继续到额度耗尽 → 锁死 ----
        fd_pulse(3980);
        axi_r(8'h20); chk(rd === 32'd0, "C3z remain=0");
        axi_r(8'h00); chk(rd[1] === 1'b0, "C3z trial exhausted locks");
        chk({eng_rstn_allow, romdma_go_allow, topk_we_allow} === 3'b000, "C3z gated");

        // ---- C4: 断电恢复（复位后 fw 从 TF 卡载入 3980 续用） ----
        do_reset;
        axi_r(8'h00); chk(rd[0] === 1'b1 && rd[1] === 1'b0, "C4 relocked after reset");
        axi_w(8'h1C, 32'd3980);
        wr_key(TRIALK);
        axi_r(8'h00); chk(rd[1] === 1'b1, "C4 resume unlocked");
        axi_r(8'h20); chk(rd === 32'd3980, "C4 remain restored=3980");

        // ---- C1: 正式 key 解锁，试用计数冻结 ----
        wr_key(FULLK);
        axi_r(8'h00); chk(rd[1] === 1'b1 && rd[2] === 1'b1, "C1 full unlocked");
        fd_pulse(5);
        axi_r(8'h20); chk(rd === 32'd3980, "C1 trial counter frozen under full key");
        chk({eng_rstn_allow, romdma_go_allow, topk_we_allow} === 3'b111, "C1 gates open");

        // ---- C6: AW/W 拆拍写通道（v3 pend 修复验证；旧同拍逻辑下全部超时=死锁复现） ----
        do_reset;
        axi_r(8'h00); chk(rd[0] === 1'b1 && rd[1] === 1'b0, "C6 relocked after reset");
        // C6a: AW 先到 3 拍、W 后到 → 必须成交通并生效
        axi_w_split_aw(8'h1C, 32'd1234, 3, "C6a AW-first split bvalid returns");
        axi_r(8'h20); chk(rd === 32'd1234, "C6a AW-first split write took effect");
        // C6b: W 先到 2 拍、AW 后到 → 必须成交通并生效
        axi_w_split_w(8'h1C, 32'd5678, 2, "C6b W-first split bvalid returns");
        axi_r(8'h20); chk(rd === 32'd5678, "C6b W-first split write took effect");
        // C6c: 拆拍写错 key → 仍拒绝
        wr_key_split(FULLK ^ 96'hDEADBEEF, "C6c");
        axi_r(8'h00); chk(rd[1] === 1'b0, "C6c split wrong key rejected");
        // C6d: 拆拍写对 TRIAL key → 解锁（remnant=5678 非零，trial 立即可用）
        wr_key_split(TRIALK, "C6d");
        axi_r(8'h00); chk(rd[1] === 1'b1 && rd[3] === 1'b1, "C6d split trial key unlocks");
        chk({eng_rstn_allow, romdma_go_allow, topk_we_allow} === 3'b111, "C6d gates open");
        // C6e: B 背压 4 拍，bvalid 必须保持到 bready
        axi_w_bstall(8'h24, 32'd0, 4, "C6e bvalid held under bready stall");

        if (errors == 0) $display("=== ALL PASS ===");
        else             $display("=== %0d ERRORS ===", errors);
        $finish;
    end

    initial begin
        #3000000;
        $display("TIMEOUT"); $finish;
    end
endmodule
