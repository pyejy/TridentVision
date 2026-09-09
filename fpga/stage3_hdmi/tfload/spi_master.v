//spi master module
module spi_master
(
	input                       sys_clk,
	input                       rst,
	output                      nCS,       //chip select (SPI mode)
	output                      DCLK,      //spi clock
	output                      MOSI,      //spi data output
	input                       MISO,      //spi input
	input                       CPOL,
	input                       CPHA,
	input                       cs_ctrl,
	input[15:0]                 clk_div,
	input                       wr_req,
	output                      wr_STATE_ACK,
	input[7:0]                  data_in,
	output[7:0]                 data_out
);
//define state 
parameter                   STATE_IDLE            = 'd0;
parameter                   STATE_DCLK_EDGE       = 'd1;
parameter                   STATE_DCLK_STATE_IDLE       = 'd2;
parameter                   STATE_ACK             = 'd3;
parameter                   STATE_LAST_HALF_CYCLE = 'd4;
parameter                   STATE_ACK_WAIT        = 'd5;
reg                          DCLK_reg;
reg[7:0]                     MOSI_shift;
reg[7:0]                     MISO_shift;
reg[2:0]                     state;
reg[2:0]                     next_state;
reg [15:0]                   clk_cnt;
reg[4:0]                     clk_edge_cnt;
assign MOSI = MOSI_shift[7];
assign DCLK = DCLK_reg;
assign data_out = MISO_shift;
assign wr_STATE_ACK = (state == STATE_ACK);
assign nCS = cs_ctrl;
always@(posedge sys_clk or posedge rst)
begin
	if(rst)
		state <= STATE_IDLE;
	else
		state <= next_state;
end

always@(*)
begin
	case(state)
		STATE_IDLE:
			if(wr_req == 1'b1)
				next_state <= STATE_DCLK_STATE_IDLE;
			else
				next_state <= STATE_IDLE;
		STATE_DCLK_STATE_IDLE:
			//half a SPI clock cycle produces a clock edge
			if(clk_cnt == clk_div)
				next_state <= STATE_DCLK_EDGE;
			else
				next_state <= STATE_DCLK_STATE_IDLE;
		STATE_DCLK_EDGE:
			//a SPI byte with a total of 16 clock edges
			if(clk_edge_cnt == 5'd15)
				next_state <= STATE_LAST_HALF_CYCLE;
			else
				next_state <= STATE_DCLK_STATE_IDLE;
		//this is the last data edge
		STATE_LAST_HALF_CYCLE:
			if(clk_cnt == clk_div)
				next_state <= STATE_ACK;
			else
				next_state <= STATE_LAST_HALF_CYCLE;
		//send one byte complete
		STATE_ACK:
			next_state <= STATE_ACK_WAIT;
		//wait for one clock cycle, to ensure that the cancel request signal
		STATE_ACK_WAIT:
			next_state <= STATE_IDLE;
		default:
			next_state <= STATE_IDLE;
	endcase
end

always@(posedge sys_clk or posedge rst)
begin
	if(rst)
		DCLK_reg <= 1'b0;
	else if(state == STATE_IDLE)
		DCLK_reg <= CPOL;
	else if(state == STATE_DCLK_EDGE)
		DCLK_reg <= ~DCLK_reg;//SPI clock edge
end
//SPI clock wait counter
always@(posedge sys_clk or posedge rst)
begin
	if(rst)
		clk_cnt <= 16'd0;
	else if(state == STATE_DCLK_STATE_IDLE || state == STATE_LAST_HALF_CYCLE)
		clk_cnt <= clk_cnt + 16'd1;
	else
		clk_cnt <= 16'd0;
end
//SPI clock edge counter
always@(posedge sys_clk or posedge rst)
begin
	if(rst)
		clk_edge_cnt <= 5'd0;
	else if(state == STATE_DCLK_EDGE)
		clk_edge_cnt <= clk_edge_cnt + 5'd1;
	else if(state == STATE_IDLE)
		clk_edge_cnt <= 5'd0;
end
//SPI data output
always@(posedge sys_clk or posedge rst)
begin
	if(rst)
		MOSI_shift <= 8'd0;
	else if(state == STATE_IDLE && wr_req)
		MOSI_shift <= data_in;
	else if(state == STATE_DCLK_EDGE)
		if(CPHA == 1'b0 && clk_edge_cnt[0] == 1'b1)
			MOSI_shift <= {MOSI_shift[6:0],MOSI_shift[7]};
		else if(CPHA == 1'b1 && (clk_edge_cnt != 5'd0 && clk_edge_cnt[0] == 1'b0))
			MOSI_shift <= {MOSI_shift[6:0],MOSI_shift[7]};
end
//SPI data input
always@(posedge sys_clk or posedge rst)
begin
	if(rst)
		MISO_shift <= 8'd0;
	else if(state == STATE_IDLE && wr_req)
		MISO_shift <= 8'h00;
	else if(state == STATE_DCLK_EDGE)
		if(CPHA == 1'b0 && clk_edge_cnt[0] == 1'b0)
			MISO_shift <= {MISO_shift[6:0],MISO};
		else if(CPHA == 1'b1 && (clk_edge_cnt[0] == 1'b1))
			MISO_shift <= {MISO_shift[6:0],MISO};
end
endmodule