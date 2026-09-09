// =============================================================================
// pixel_unpacker_v0.v — P6 补丁前原始版本（复现腿用，勿删）
// 与 hdl/display/pixel_unpacker.v 的差异 = P6 flush_guard 三处改动
// =============================================================================
module pixel_unpacker_v0 (
    input  wire        pixel_clk,
    input  wire        rst_n,
    output reg         fifo_rd_en,
    input  wire [127:0] fifo_rd_data,
    input  wire        fifo_empty,
    input  wire        frame_flush,
    output reg  [15:0] pixel_data,
    output reg         pixel_valid,
    input  wire        active
);

reg [127:0] pix_buf;
reg [2:0]   pix_cnt;
reg         buf_valid;

wire [15:0] next_in_buf;
assign next_in_buf = (pix_cnt == 0) ? pix_buf[31:16]  :
                     (pix_cnt == 1) ? pix_buf[47:32]  :
                     (pix_cnt == 2) ? pix_buf[63:48]  :
                     (pix_cnt == 3) ? pix_buf[79:64]  :
                     (pix_cnt == 4) ? pix_buf[95:80]  :
                     (pix_cnt == 5) ? pix_buf[111:96] :
                                      pix_buf[127:112];

always @(posedge pixel_clk or negedge rst_n) begin
    if (!rst_n) begin
        pix_buf     <= 128'd0;
        pix_cnt     <= 3'd0;
        buf_valid   <= 1'b0;
        fifo_rd_en  <= 1'b0;
        pixel_data  <= 16'd0;
        pixel_valid <= 1'b0;
    end else begin
        fifo_rd_en <= 1'b0;

        if (frame_flush) begin
            buf_valid   <= 1'b0;
            pix_cnt     <= 3'd0;
            pixel_valid <= 1'b0;
        end else if (!active) begin
            pixel_valid <= 1'b0;
            if (buf_valid && (pix_cnt != 3'd0)) begin
                buf_valid <= 1'b0;
            end else if (!buf_valid && !fifo_empty) begin
                fifo_rd_en  <= 1'b1;
                pix_buf     <= fifo_rd_data;
                pixel_data  <= fifo_rd_data[15:0];
                pix_cnt     <= 3'd0;
                buf_valid   <= 1'b1;
            end
        end else begin
            if (buf_valid) begin
                pixel_valid <= 1'b1;
                if (pix_cnt < 7) begin
                    pixel_data <= next_in_buf;
                    pix_cnt    <= pix_cnt + 1'b1;
                end else begin
                    if (!fifo_empty) begin
                        fifo_rd_en  <= 1'b1;
                        pix_buf     <= fifo_rd_data;
                        pixel_data  <= fifo_rd_data[15:0];
                        pix_cnt     <= 3'd0;
                    end else begin
                        pixel_data  <= 16'd0;
                        pixel_valid <= 1'b0;
                        buf_valid   <= 1'b0;
                    end
                end
            end else begin
                if (!fifo_empty) begin
                    fifo_rd_en  <= 1'b1;
                    pix_buf     <= fifo_rd_data;
                    pixel_data  <= fifo_rd_data[15:0];
                    pix_cnt     <= 3'd0;
                    buf_valid   <= 1'b1;
                    pixel_valid <= 1'b1;
                end else begin
                    pixel_data  <= 16'd0;
                    pixel_valid <= 1'b0;
                end
            end
        end
    end
end

endmodule
