// tb_engine_rom_dma.v — engine_rom_dma burst 16→64 回归自查（iverilog）
// 用法：vvp tb.vvp +VEC=<dir> +SA=0x.. +NW=.. +RN=.. +BASE=.. +ERR=.. +NGOLD=.. [+STRESS=1]
// 检查：cfg 写序列与 golden 逐位一致 / busy 起落 / err 极性 / AR 不跨 4KB / 最大 burst 打印
`timescale 1ns/1ps
module tb_engine_rom_dma;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;                       // 100MHz 仿真拍（与 75M 无关，行为级）

    // ---- AXI-Lite ----
    reg  [7:0]  awaddr = 0;  reg awvalid = 0;  wire awready;
    reg  [31:0] wdata  = 0;  reg wvalid  = 0;  wire wready;
    wire [1:0]  bresp;       wire bvalid;      reg  bready = 1;
    reg  [7:0]  araddr = 0;  reg arvalid = 0;  wire arready;
    wire [31:0] rdata;       wire [1:0] rresp; wire rvalid; reg rready = 1;
    // ---- AXI master read ----
    wire [31:0] m_araddr; wire [7:0] m_arlen; wire [2:0] m_arsize;
    wire [1:0]  m_arburst; wire m_arvalid; reg m_arready = 0;
    reg  [31:0] m_rdata = 0; reg [1:0] m_rresp = 0; reg m_rlast = 0; reg m_rvalid = 0;
    wire m_rready;
    // ---- cfg 口 ----
    wire dma_we; wire [11:0] dma_waddr; wire [31:0] dma_wdata;
    wire dma_busy, dma_err;

    engine_rom_dma dut (
        .clk(clk), .rst_n(rst_n),
        .S_AXI_AWADDR(awaddr), .S_AXI_AWVALID(awvalid), .S_AXI_AWREADY(awready),
        .S_AXI_WDATA(wdata), .S_AXI_WVALID(wvalid), .S_AXI_WREADY(wready),
        .S_AXI_BRESP(bresp), .S_AXI_BVALID(bvalid), .S_AXI_BREADY(bready),
        .S_AXI_ARADDR(araddr), .S_AXI_ARVALID(arvalid), .S_AXI_ARREADY(arready),
        .S_AXI_RDATA(rdata), .S_AXI_RRESP(rresp), .S_AXI_RVALID(rvalid), .S_AXI_RREADY(rready),
        .M_AXI_ARADDR(m_araddr), .M_AXI_ARLEN(m_arlen), .M_AXI_ARSIZE(m_arsize),
        .M_AXI_ARBURST(m_arburst), .M_AXI_ARVALID(m_arvalid), .M_AXI_ARREADY(m_arready),
        .M_AXI_RDATA(m_rdata), .M_AXI_RRESP(m_rresp), .M_AXI_RLAST(m_rlast),
        .M_AXI_RVALID(m_rvalid), .M_AXI_RREADY(m_rready),
        .dma_we(dma_we), .dma_waddr(dma_waddr), .dma_wdata(dma_wdata),
        .dma_busy(dma_busy), .dma_err(dma_err)
    );

    // ---------------- plusargs / 文件 ----------------
    reg [255:0] vecdir; reg [255:0] f_ddr, f_ga, f_gd;
    integer SA, NW, RN, BASE, EXP_ERR, NGOLD, STRESS;
    initial begin
        if (!$value$plusargs("VEC=%s", vecdir))   begin $display("NO +VEC"); $finish; end
        if (!$value$plusargs("SA=%h", SA))        begin $display("NO +SA");  $finish; end
        if (!$value$plusargs("NW=%d", NW))        begin $display("NO +NW");  $finish; end
        if (!$value$plusargs("RN=%d", RN))        begin $display("NO +RN");  $finish; end
        if (!$value$plusargs("BASE=%d", BASE))    BASE = 0;
        if (!$value$plusargs("ERR=%d", EXP_ERR))  EXP_ERR = 0;
        if (!$value$plusargs("NGOLD=%d", NGOLD))  begin $display("NO +NGOLD"); $finish; end
        if (!$value$plusargs("STRESS=%d", STRESS)) STRESS = 0;
        f_ddr = {vecdir, "/ddr.memh"};
        f_ga  = {vecdir, "/gold_addr.memh"};
        f_gd  = {vecdir, "/gold_data.memh"};
    end

    // ---------------- DDR 镜像 + R 通道模型 ----------------
    reg [31:0] mem [0:65535];
    reg [31:0] gold_addr [0:8191];
    reg [31:0] gold_data [0:8191];
    initial begin
        $readmemh(f_ddr, mem);
        $readmemh(f_ga, gold_addr);
        $readmemh(f_gd, gold_data);
    end

    // AR 接受（争用模式：接受后插 gap 拍才再 ready）
    reg        r_pend = 0;
    reg [31:0] r_addr = 0;
    reg [7:0]  r_beats = 0;        // 剩余 beat-1
    integer    r_lat = 0;
    integer    ar_gap = 0;
    integer    bubble = 0;
    integer    max_arlen = 0;
    integer    ar_count = 0;
    integer    errors = 0;

    // AR 协议检查 + 接受
    reg arvalid_d = 0; reg [31:0] araddr_d = 0;
    always @(posedge clk) begin
        arvalid_d <= m_arvalid; araddr_d <= m_araddr;
        if (arvalid_d && m_arvalid && !m_arready && (m_araddr !== araddr_d)) begin
            $display("FAIL: ARVALID 等待期 ARADDR 变动"); errors = errors + 1;
        end
        if (m_arvalid && m_arready) begin
            ar_count = ar_count + 1;
            if (m_arlen > max_arlen) max_arlen = m_arlen;
            if ({1'b0, m_araddr[11:0]} + ((m_arlen + 1) << 2) > 13'd4096) begin
                $display("FAIL: AR 跨 4KB addr=%h len=%0d", m_araddr, m_arlen + 1);
                errors = errors + 1;
            end
            if (m_arsize !== 3'b010 || m_arburst !== 2'b01) begin
                $display("FAIL: ARSIZE/ARBURST 异常"); errors = errors + 1;
            end
        end
    end

    // ARREADY 生成
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin m_arready <= 0; ar_gap <= 0; end
        else begin
            if (m_arvalid && m_arready) begin
                m_arready <= 0;
                ar_gap <= STRESS ? ((m_araddr[7:0] % 13) + 3) : 0;   // 确定性伪随机 gap
            end else if (!m_arready && !r_pend) begin
                if (ar_gap > 0) ar_gap <= ar_gap - 1;
                else            m_arready <= 1;
            end
        end
    end

    // 请求锁存
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin r_pend <= 0; r_addr <= 0; r_beats <= 0; r_lat <= 0; end
        else if (m_arvalid && m_arready) begin
            r_pend  <= 1;
            r_addr  <= m_araddr;
            r_beats <= m_arlen;
            r_lat   <= STRESS ? ((m_araddr[11:4] % 17) + 5) : 2;      // 首拍 latency
        end
    end

    // R 出数（含 bubble）
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin m_rvalid <= 0; m_rlast <= 0; m_rdata <= 0; bubble <= 0; end
        else if (r_pend) begin
            if (r_lat > 0) r_lat <= r_lat - 1;
            else if (!m_rvalid) begin
                if (bubble > 0) bubble <= bubble - 1;
                else begin
                    m_rvalid <= 1;
                    m_rdata  <= mem[r_addr[15:2]];
                    m_rlast  <= (r_beats == 0);
                end
            end else if (m_rvalid && m_rready) begin
                if (r_beats == 0) begin
                    m_rvalid <= 0; m_rlast <= 0; r_pend <= 0;
                end else begin
                    r_beats <= r_beats - 1;
                    r_addr  <= r_addr + 4;
                    if (STRESS && ((r_addr[5:0] + r_beats) % 7) < 2) begin
                        m_rvalid <= 0;                       // 插 bubble
                        bubble   <= ((r_addr[9:4] % 5) + 1);
                        m_rlast  <= 0;
                    end else begin
                        m_rdata <= mem[(r_addr[15:2]) + 1];
                        m_rlast <= (r_beats - 1 == 0);
                    end
                end
            end
        end
    end

    // busy 下降沿采样 err（DUT 的 err 仅 S_DONE 单拍脉冲，S_IDLE 每拍清 0——既有语义，fw 同理竞读）
    reg busy_d = 0; reg err_at_done = 0;
    always @(posedge clk) begin
        busy_d <= dma_busy;
        if (busy_d && !dma_busy) err_at_done <= dma_err;
    end

    // ---------------- cfg 写监控 ----------------
    integer got = 0;
    always @(posedge clk) if (rst_n && dma_we) begin
        if (got >= NGOLD) begin
            $display("FAIL: cfg 写超量 got=%0d > NGOLD=%0d (waddr=%h)", got + 1, NGOLD, dma_waddr);
            errors = errors + 1;
        end else if (dma_waddr !== gold_addr[got][11:0] || dma_wdata !== gold_data[got]) begin
            $display("FAIL: 写序 mismatch @%0d got(a=%h d=%h) exp(a=%h d=%h)",
                     got, dma_waddr, dma_wdata, gold_addr[got][11:0], gold_data[got]);
            errors = errors + 1;
        end
        got = got + 1;
    end

    // ---------------- AXI-Lite 写任务 ----------------
    task axi_w(input [7:0] a, input [31:0] d);
    begin
        @(posedge clk); awaddr <= a; awvalid <= 1; wdata <= d; wvalid <= 1;
        @(posedge clk); awvalid <= 0; wvalid <= 0;
        wait (bvalid); @(posedge clk);
    end
    endtask

    // ---------------- 主流程 ----------------
    integer to;
    initial begin
        repeat (20) @(posedge clk); rst_n <= 1;
        repeat (5) @(posedge clk);
        axi_w(8'h00, SA);
        axi_w(8'h04, NW);
        axi_w(8'h08, RN);
        axi_w(8'h10, BASE);
        axi_w(8'h0C, 32'h1);                       // GO
        // 等 busy 起
        to = 0;
        while (!dma_busy && to < 2000) begin @(posedge clk); to = to + 1; end
        if (!dma_busy && NW != 0) begin $display("FAIL: busy 未起"); errors = errors + 1; end
        // 等 busy 落
        to = 0;
        while (dma_busy && to < 200000) begin @(posedge clk); to = to + 1; end
        if (dma_busy) begin $display("FAIL: busy 未落（超时）"); errors = errors + 1; end
        repeat (10) @(posedge clk);
        // 终检
        if (got != NGOLD) begin
            $display("FAIL: 写数 got=%0d exp=%0d", got, NGOLD); errors = errors + 1;
        end
        if (err_at_done !== EXP_ERR[0]) begin
            $display("FAIL: err@done=%b exp=%b", err_at_done, EXP_ERR[0]); errors = errors + 1;
        end
        $display("INFO: AR 段数=%0d 最大 burst=%0d", ar_count, max_arlen + 1);
        if (errors == 0) $display("TB_PASS");
        else             $display("TB_FAIL errors=%0d", errors);
        $finish;
    end

    initial begin
        #200000000;
        $display("FAIL: 全局超时"); $finish;
    end
endmodule
