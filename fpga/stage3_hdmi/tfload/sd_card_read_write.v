// sd card read write operation
module sd_card_read_write
(
	input            clk,
	input            rst,
	output reg       sd_init_done,
	input            sd_card_read,
	input[31:0]      sd_card_read_addr,
	output[7:0]      sd_card_read_data,
	output           sd_card_read_data_valid,
	output           sd_card_read_end,
	input            sd_card_write,
	input[31:0]      sd_card_write_addr,
	input[7:0]       sd_card_write_data,
	output           sd_card_write_data_req,
	output           sd_card_write_end,

	output reg[15:0] spi_clk_div,
	output reg       cmd_req,
	input            cmd_req_STATE_ACK,
	input            cmd_req_error,
	output reg[47:0] cmd,
	output reg[7:0]  cmd_r1,
	output reg[15:0] cmd_data_len,
	output reg       block_read_req,
	input            block_read_valid,
	input[7:0]       block_read_data,
	input            block_read_req_STATE_ACK,
	output reg       block_write_req,
	output[7:0]      block_write_data,
	input            block_write_data_rd,
	input            block_write_req_STATE_ACK
);

//spi clock = clk speed /((SPI_*_SPEED_DIV + 1) * 2 )  [spi_master: 半周期=clk_div+1拍]
//M5d-TFLOAD: 域改 clk_wiz_sys 75M——LOW: 75M/(2*249)=150.6kHz(合规100-400k)
//            HIGH=1: 18.75MHz(合规<25M); HIGH=0: 37.5MHz(超规范, 硅上验证后再启用)
parameter  SPI_LOW_SPEED_DIV = 248;
parameter  SPI_HIGH_SPEED_DIV = 1 ;
reg[7:0] read_data;
reg[31:0] timer;

parameter STATE_STATE_STATE_IDLE           = 'd0;
parameter STATE_CMD0               = 'd1;
parameter STATE_CMD8               = 'd2;
parameter STATE_CMD55              = 'd3;
parameter STATE_CMD41              = 'd4;
parameter STATE_CMD17              = 'd5;
parameter STATE_READ           = 'd6;
parameter STATE_CMD24              = 'd7;
parameter STATE_WRITE          = 'd8;
parameter STATE_ERR                = 'd14;
parameter STATE_WRITE_END      = 'd15;
parameter STATE_READ_END       = 'd16;
parameter STATE_WAIT_READ_WRITE    = 'd17;
parameter STATE_CMD16              = 'd18;

reg[4:0]                       state;
reg[31:0]                      sec_addr;
assign sd_card_read_data_valid = (state == STATE_READ) && block_read_valid;
assign sd_card_read_data = block_read_data;
assign sd_card_read_end = (state == STATE_READ_END);
assign sd_card_write_data_req = (state == STATE_WRITE) && block_write_data_rd;
assign block_write_data = sd_card_write_data;
assign sd_card_write_end = (state == STATE_WRITE_END);

always@(posedge clk or posedge rst)
begin
	if(rst == 1'b1)
	begin
		state <= STATE_STATE_STATE_IDLE;
		cmd_req <= 1'b0;
		cmd_data_len <= 16'd0;
		cmd_r1 <= 8'd0;
		cmd <= 48'd0;
		spi_clk_div <= SPI_LOW_SPEED_DIV[15:0];
		block_write_req <= 1'b0;
		block_read_req <= 1'b0;
		sec_addr <= 32'd0;
		sd_init_done <= 1'b0;
	end
	else
		case(state)
			STATE_STATE_STATE_IDLE:
			begin
				state <= STATE_CMD0;
				sd_init_done <= 1'b0;
				spi_clk_div <= SPI_LOW_SPEED_DIV[15:0];
			end
			STATE_CMD0:
			begin
				if(cmd_req_STATE_ACK & ~cmd_req_error)
				begin
					state <= STATE_CMD8;
					cmd_req <= 1'b0;
				end
				else
				begin
					cmd_req <= 1'b1;
					cmd_data_len <= 16'd0;
					cmd_r1 <= 8'h01;
					cmd <= {8'd0,8'h00,8'h00,8'h00,8'h00,8'h95};
				end
			end
			STATE_CMD8:
			begin
				if(cmd_req_STATE_ACK & ~cmd_req_error)
				begin
					state <= STATE_CMD55;
					cmd_req <= 1'b0;
				end
				else
				begin
					cmd_req <= 1'b1;
					cmd_data_len <= 16'd4;
					cmd_r1 <= 8'h01;
					cmd <= {8'd8,8'h00,8'h00,8'h01,8'haa,8'h87};
				end
			end
			STATE_CMD55:
			begin
				if(cmd_req_STATE_ACK & ~cmd_req_error)
				begin
					state <= STATE_CMD41;
					cmd_req <= 1'b0;
				end
				else
				begin
					cmd_req <= 1'b1;
					cmd_data_len <= 16'd0;
					cmd_r1 <= 8'h01;
					cmd <= {8'd55,8'h00,8'h00,8'h00,8'h00,8'hff};
				end
			end
			STATE_CMD41:
			begin
				if(cmd_req_STATE_ACK & ~cmd_req_error)
				begin
					state <= STATE_CMD16;
					cmd_req <= 1'b0;
					sd_init_done <= 1'b1;
					spi_clk_div <= SPI_HIGH_SPEED_DIV[15:0];
				end
				else if(cmd_req_STATE_ACK)
				begin
					state <= STATE_CMD55;
				end
				else
				begin
					cmd_req <= 1'b1;
					cmd_data_len <= 16'd0;
					cmd_r1 <= 8'h00;
					cmd <= {8'd41,8'h40,8'h00,8'h00,8'h00,8'hff};
				end
			end
			STATE_CMD16:
			begin
				if(cmd_req_STATE_ACK & ~cmd_req_error)
				begin
					state <= STATE_WAIT_READ_WRITE;
					cmd_req <= 1'b0;
					sd_init_done <= 1'b1;
					spi_clk_div <= SPI_HIGH_SPEED_DIV[15:0];
				end
				else if(cmd_req_STATE_ACK)
				begin
					state <= STATE_CMD55;
				end
				else
				begin
					cmd_req <= 1'b1;
					cmd_data_len <= 16'd0;
					cmd_r1 <= 8'h00;
					cmd <= {8'd16,32'd512,8'hff};
				end
			end			
			STATE_WAIT_READ_WRITE:
			begin
				if(sd_card_write ==  1'b1)
				begin
					state <= STATE_CMD24;
					sec_addr <= sd_card_write_addr;
				end
				else if(sd_card_read == 1'b1)
				begin
					state <= STATE_CMD17;
					sec_addr <= sd_card_read_addr;
				end

				spi_clk_div <= SPI_HIGH_SPEED_DIV[15:0];   // M5d-TFLOAD: 原钉0=全速, 参数化(75M域18.75M)
			end
			STATE_CMD24:
			begin
				if(cmd_req_STATE_ACK & ~cmd_req_error)
				begin
					state <= STATE_WRITE;
					cmd_req <= 1'b0;
				end
				else
				begin
					cmd_req <= 1'b1;
					cmd_data_len <= 16'd0;
					cmd_r1 <= 8'h00;
					cmd <= {8'd24,sec_addr,8'hff};

				end
			end
			STATE_WRITE:
			begin
				if(block_write_req_STATE_ACK == 1'b1)
				begin
					block_write_req <= 1'b0;
					state <= STATE_WRITE_END;
				end
				else
					block_write_req <= 1'b1;
			end
			STATE_CMD17:
			begin
				if(cmd_req_STATE_ACK & ~cmd_req_error)
				begin
					state <= STATE_READ;
					cmd_req <= 1'b0;
				end
				else
				begin
					cmd_req <= 1'b1;
					cmd_data_len <= 16'd0;
					cmd_r1 <= 8'h00;
					cmd <= {8'd17,sec_addr,8'hff};
				end
			end
			STATE_READ:
			begin
				if(block_read_req_STATE_ACK)
				begin
					state <= STATE_READ_END;
					block_read_req <= 1'b0;
				end
				else
				begin
					block_read_req <= 1'b1;
				end
			end
			STATE_WRITE_END:
			begin
				state <= STATE_WAIT_READ_WRITE;
			end
			STATE_READ_END:
			begin
				state <= STATE_WAIT_READ_WRITE;
			end
			default:
				state <= STATE_STATE_STATE_IDLE;
		endcase
end
endmodule