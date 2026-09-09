//sd card operation cmd 
module sd_card_cmd(
	input                      sys_clk,
	input                      rst,
	input[15:0]                spi_clk_div,                  //SPI module clock division parameter
	input                      cmd_req,                      //SD card command request
	output                     cmd_req_STATE_ACK,                  //SD card command request response
	output reg                 cmd_req_error,                //SD card command request error
	input[47:0]                 cmd,                          //SD card command
	input[7:0]                  cmd_r1,                       //SD card expect response
	input[15:0]                 cmd_data_len,                 //SD card command read data length
	input                       block_read_req,               //SD card sector data read request
	output reg                 block_read_valid,             //SD card sector data read data valid
	output reg[7:0]            block_read_data,              //SD card sector data read data
	output                      block_read_req_STATE_ACK,           //SD card sector data read response
	input                       block_write_req,              //SD card sector data write request
	input[7:0]                  block_write_data,             //SD card sector data write data next clock is valid
	output                      block_write_data_rd,          //SD card sector data write data
	output                      block_write_req_STATE_ACK,          //SD card sector data write response
	output                      cs_ctrl,                     //SPI module chip select control
	output reg[15:0]           clk_div,
	output reg                  spi_wr_req,                   //SPI module data sending request
	input                       spi_wr_STATE_ACK,                   //SPI module data request response
	output[7:0]                 spi_data_in,                  //SPI module send data
	input[7:0]                  spi_data_out                  //SPI module data returned
);
parameter STATE_IDLE         = 0;
parameter STATE_WAIT        = 1;
parameter STATE_INIT        = 2;
parameter STATE_CMD_PRE         = 3;
parameter STATE_CMD             = 4;
parameter STATE_CMD_DATA         = 5;
parameter STATE_READ_WAIT    = 6;
parameter STATE_READ         = 7;
parameter STATE_READ_STATE_ACK     = 8;
parameter STATE_WRITE_TOKEN  = 9;
parameter STATE_WRITE_DATA_0 = 10;
parameter STATE_WRITE_DATA_1 = 11;
parameter STATE_WRITE_CRC    = 12;
parameter STATE_WRITE_SUC    = 13;
parameter STATE_WRITE_BUSY   = 14;
parameter STATE_WRITE_STATE_ACK    = 15;
parameter STATE_ERR          = 16;
parameter STATE_DONE          = 17;

reg[4:0]                      state;
reg                           CS_reg;
reg[15:0]                     byte_cnt;
reg[7:0]                      send_data;
wire[7:0]                     data_recv;
reg[9:0]                      wr_data_cnt;

assign cmd_req_STATE_ACK = (state == STATE_DONE);
assign block_read_req_STATE_ACK = (state == STATE_READ_STATE_ACK);
assign block_write_req_STATE_ACK= (state == STATE_WRITE_STATE_ACK);
assign block_write_data_rd = (state == STATE_WRITE_DATA_0);
assign spi_data_in = send_data;
assign data_recv = spi_data_out;
assign cs_ctrl = CS_reg;
always@(posedge sys_clk or posedge rst)
begin
	if(rst == 1'b1)
	begin
		CS_reg <= 1'b1;
		spi_wr_req <= 1'b0;
		byte_cnt <= 16'd0;
		clk_div <= 16'd0;
		send_data <= 8'hff;
		state <= STATE_IDLE;
		cmd_req_error <= 1'b0;
		wr_data_cnt <= 10'd0;
	end
	else
		case(state)
			STATE_IDLE:begin
				state <= STATE_INIT;
				clk_div <= spi_clk_div;
				CS_reg <= 1'b1;
			end
			STATE_INIT:begin
				//send 11 bytes on power(at least 74 SPI clocks)
				if(spi_wr_STATE_ACK == 1'b1)
				begin
					if(byte_cnt >= 16'd10)
					begin
						byte_cnt <= 16'd0;
						spi_wr_req <= 1'b0;
						state <= STATE_WAIT;
					end
					begin
						byte_cnt <= byte_cnt + 16'd1;
					end
				end
				else
				begin
					spi_wr_req <= 1'b1;
					send_data <= 8'hff;
				end
			end
			STATE_WAIT:begin
				cmd_req_error <= 1'b0;
				wr_data_cnt <= 10'd0;
				//wait for  instruction
				if(cmd_req == 1'b1)
					state <= STATE_CMD_PRE;
				else if(block_read_req == 1'b1)
					state <= STATE_READ_WAIT;
				else if(block_write_req == 1'b1)
					state <= STATE_WRITE_TOKEN;
				clk_div <= spi_clk_div;
			end
			STATE_CMD_PRE:begin
				//before sending a command, send an byte 'ff',provide some clocks
				if(spi_wr_STATE_ACK == 1'b1)
				begin
					state <= STATE_CMD;
					spi_wr_req <= 1'b0;
					byte_cnt <= 16'd0;
				end
				else
				begin
					spi_wr_req <= 1'b1;
					CS_reg <= 1'b1;
					send_data <= 8'hff;
				end
			end
			STATE_CMD:begin
				if(spi_wr_STATE_ACK == 1'b1)
				begin
					if((byte_cnt == 16'hffff) || (data_recv != cmd_r1 && data_recv[7] == 1'b0))
					begin
						state <= STATE_ERR;
						spi_wr_req <= 1'b0;
						byte_cnt <= 16'd0;
					end
					else if(data_recv == cmd_r1)
					begin
						spi_wr_req <= 1'b0;
						if(cmd_data_len != 16'd0)
						begin
							state <= STATE_CMD_DATA;
							byte_cnt <= 16'd0;
						end
						else
						begin
							state <= STATE_DONE;
							byte_cnt <= 16'd0;
						end
					end
					else
						byte_cnt <=  byte_cnt + 16'd1;
				end
				else
				begin
					spi_wr_req <= 1'b1;
					CS_reg <= 1'b0;
					if(byte_cnt == 16'd0)
						send_data <= (cmd[47:40] | 8'h40);
					else if(byte_cnt == 16'd1)
						send_data <= cmd[39:32];
					else if(byte_cnt == 16'd2)
						send_data <= cmd[31:24];
					else if(byte_cnt == 16'd3)
						send_data <= cmd[23:16];
					else if(byte_cnt == 16'd4)
						send_data <= cmd[15:8];
					else if(byte_cnt == 16'd5)
						send_data <= cmd[7:0];
					else
						send_data <= 8'hff;
				end
			end
			STATE_CMD_DATA:begin
				if(spi_wr_STATE_ACK == 1'b1)
				begin
					if(byte_cnt == cmd_data_len - 16'd1)
					begin
						state <= STATE_DONE;
						spi_wr_req <= 1'b0;
						byte_cnt <= 16'd0;
					end
					else
					begin
						byte_cnt <= byte_cnt + 16'd1;
					end
				end
				else
				begin
					spi_wr_req <= 1'b1;
					send_data <= 8'hff;
				end
			end
			STATE_READ_WAIT:begin
				if(spi_wr_STATE_ACK == 1'b1 && data_recv == 8'hfe)
				begin
					spi_wr_req <= 1'b0;
					state <= STATE_READ;
					byte_cnt <= 16'd0;
				end
				else
				begin
					spi_wr_req <= 1'b1;
					send_data <= 8'hff;
				end
			end
			STATE_READ:begin
				if(spi_wr_STATE_ACK == 1'b1)
				begin
					if(byte_cnt == 16'd513)
					begin
						state <= STATE_READ_STATE_ACK;
						spi_wr_req <= 1'b0;
						byte_cnt <= 16'd0;
					end
					else
					begin
						byte_cnt <= byte_cnt + 16'd1;
					end
				end
				else
				begin
					spi_wr_req <= 1'b1;
					send_data <= 8'hff;
				end
			end
			STATE_WRITE_TOKEN:if(spi_wr_STATE_ACK == 1'b1)
				begin
					state <= STATE_WRITE_DATA_0;
					spi_wr_req <= 1'b0;
					byte_cnt <= 16'd0;  
				end
				else
				begin
					spi_wr_req <= 1'b1;
					send_data <= 8'hfe;
				end
			STATE_WRITE_DATA_0:begin
				state <= STATE_WRITE_DATA_1;
				wr_data_cnt <= wr_data_cnt + 10'd1;
			end
			STATE_WRITE_DATA_1:begin
				if(spi_wr_STATE_ACK == 1'b1 && wr_data_cnt == 10'd512)
				begin
					state <= STATE_WRITE_CRC;
					spi_wr_req <= 1'b0;
				end
				else if(spi_wr_STATE_ACK == 1'b1)
				begin
					state <= STATE_WRITE_DATA_0;
					spi_wr_req <= 1'b0;
				end
				else
				begin
					spi_wr_req <= 1'b1;
					send_data <= block_write_data;
				end
			end
			STATE_WRITE_CRC:begin
				if(spi_wr_STATE_ACK == 1'b1)
				begin
					if(byte_cnt == 16'd1)
					begin
						state <= STATE_WRITE_SUC;
						spi_wr_req <= 1'b0;
						byte_cnt <= 16'd0;
					end
					else
					begin
						byte_cnt <= byte_cnt + 16'd1;
					end
				end
				else
				begin
					spi_wr_req <= 1'b1;
					send_data <= 8'hff;
				end
			end
			STATE_WRITE_SUC :begin
				if(spi_wr_STATE_ACK == 1'b1)
				begin
					if(data_recv[4:0] == 5'b00101)
					begin
						state <= STATE_WRITE_BUSY;
						spi_wr_req <= 1'b0;
					end
				end
				else
				begin
					spi_wr_req <= 1'b1;
					send_data <= 8'hff;
				end
			end
			STATE_WRITE_BUSY :begin
				if(spi_wr_STATE_ACK == 1'b1)
				begin
					if(data_recv == 8'hff)
					begin
						state <= STATE_WRITE_STATE_ACK;
						spi_wr_req <= 1'b0;
					end
				end
				else
				begin
					spi_wr_req <= 1'b1;
					send_data <= 8'hff;
				end
			end
			STATE_ERR:begin
				state <= STATE_DONE;
				cmd_req_error <= 1'b1;
			end
			STATE_READ_STATE_ACK,STATE_WRITE_STATE_ACK,STATE_DONE:
			begin
				state <= STATE_WAIT;
			end
			default:
				state <= STATE_IDLE;
		endcase
end
always@(posedge sys_clk or posedge rst)
begin
	if(rst == 1'b1)
		block_read_valid <= 1'b0;
	else if(state == STATE_READ && byte_cnt < 16'd512)
		block_read_valid <= spi_wr_STATE_ACK;
	else
		block_read_valid <= 1'b0;
end

always@(posedge sys_clk or posedge rst)
begin
	if(rst == 1'b1)
		block_read_data <= 8'd0;
	else if(state == STATE_READ && spi_wr_STATE_ACK == 1'b1)
		block_read_data <= data_recv;
end

endmodule