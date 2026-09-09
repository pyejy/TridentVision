//SD driver module top
module sd_card_top

(
	input            clk,
	input            rst,
	output           sd_cs,                    //SD card chip select (SPI mode)
	output           sd_clk,                   //SD card clock
	output           sd_mosi,                   //SD card controller data output
	input            sd_miso,                   //SD card controller data input
	output           sd_init_done,              //SD card initialization is complete
	input            sd_card_read,               //SD card sector read
	input[31:0]      sd_card_read_addr,          //SD card sector read address
	output[7:0]      sd_card_read_data,          //SD card sector read data
	output           sd_card_read_data_valid,    //SD card sector read data valid
	output           sd_card_read_end,           //SD card sector read end
	input            sd_card_write,              //SD card sector write
	input[31:0]      sd_card_write_addr,         //SD card sector write address
	input[7:0]       sd_card_write_data,         //SD card sector write data
	output           sd_card_write_data_req,     //SD card sector write data next clock is valid
	output           sd_card_write_end           //SD card sector write end
);
wire[15:0]           spi_clk_div;               //SPI module clock division parameter
wire                 cmd_req;                   //SD card command request
wire                 cmd_req_STATE_ACK;               //SD card command request response
wire                 cmd_req_error;             //SD card command request error
wire[47:0]           cmd;                       //SD card command
wire[7:0]            cmd_r1;                    //SD card expect response
wire[15:0]           cmd_data_len;              //SD card command read data length
wire                 block_read_req;            //SD card sector data read request
wire                 block_read_valid;          //SD card sector data read data valid
wire[7:0]            block_read_data;           //SD card sector data read data
wire                 block_read_req_STATE_ACK;        //SD card sector data read response
wire                 block_write_req;           //SD card sector data write request
wire[7:0]            block_write_data;          //SD card sector data write data next clock is valid
wire                 block_write_data_rd;       //SD card sector data write data
wire                 block_write_req_STATE_ACK;       //SD card sector data write response

wire                 cs_ctrl;                  //SPI module chip select control
wire                 spi_wr_req;                //SPI module data sending request
wire                 spi_wr_STATE_ACK;                //SPI module data request response
wire[7:0]            spi_data_in;               //SPI module send data
wire[7:0]            spi_data_out;              //SPI module data returned
wire[15:0]           clk_div;

sd_card_read_write  sd_card_read_write_inst(
	.clk                            (clk                    ),
	.rst                            (rst                    ),
	.sd_init_done                   (sd_init_done           ),
	.sd_card_read                   (sd_card_read            ),
	.sd_card_read_addr              (sd_card_read_addr       ),
	.sd_card_read_data              (sd_card_read_data       ),
	.sd_card_read_data_valid        (sd_card_read_data_valid ),
	.sd_card_read_end               (sd_card_read_end        ),
	.sd_card_write                  (sd_card_write           ),
	.sd_card_write_addr             (sd_card_write_addr      ),
	.sd_card_write_data             (sd_card_write_data      ),
	.sd_card_write_data_req         (sd_card_write_data_req  ),
	.sd_card_write_end              (sd_card_write_end       ),
	.spi_clk_div                    (spi_clk_div            ),
	.cmd_req                        (cmd_req                ),
	.cmd_req_STATE_ACK              (cmd_req_STATE_ACK            ),
	.cmd_req_error                  (cmd_req_error          ),
	.cmd                            (cmd                    ),
	.cmd_r1                         (cmd_r1                 ),
	.cmd_data_len                   (cmd_data_len           ),
	.block_read_req                 (block_read_req         ),
	.block_read_valid               (block_read_valid       ),
	.block_read_data                (block_read_data        ),
	.block_read_req_STATE_ACK       (block_read_req_STATE_ACK     ),
	.block_write_req                (block_write_req        ),
	.block_write_data               (block_write_data       ),
	.block_write_data_rd            (block_write_data_rd    ),
	.block_write_req_STATE_ACK      (block_write_req_STATE_ACK    )
);

sd_card_cmd sd_card_cmd_inst(
	.sys_clk                        (clk                    ),
	.rst                            (rst                    ),
	.spi_clk_div                    (spi_clk_div            ),
	.cmd_req                        (cmd_req                ),
	.cmd_req_STATE_ACK              (cmd_req_STATE_ACK            ),
	.cmd_req_error                  (cmd_req_error          ),
	.cmd                            (cmd                    ),
	.cmd_r1                         (cmd_r1                 ),
	.cmd_data_len                   (cmd_data_len           ),
	.block_read_req                 (block_read_req         ),
	.block_read_req_STATE_ACK       (block_read_req_STATE_ACK     ),
	.block_read_data                (block_read_data        ),
	.block_read_valid               (block_read_valid       ),
	.block_write_req                (block_write_req        ),
	.block_write_data               (block_write_data       ),
	.block_write_data_rd            (block_write_data_rd    ),
	.block_write_req_STATE_ACK      (block_write_req_STATE_ACK    ),
	.cs_ctrl                        (cs_ctrl               ),
	.clk_div                        (clk_div                ),
	.spi_wr_req                     (spi_wr_req             ),
	.spi_wr_STATE_ACK               (spi_wr_STATE_ACK             ),
	.spi_data_in                    (spi_data_in            ),
	.spi_data_out                   (spi_data_out           )

);

spi_master spi_master_inst(
	.sys_clk                        (clk  ),
	.rst                            (rst ),
	.nCS                            (sd_cs ),
	.DCLK                           (sd_clk ),
	.MOSI                           (sd_mosi),
	.MISO                           (sd_miso),
	.clk_div                        (clk_div),
	.CPOL                           ('b1),
	.CPHA                           ('b1),
	.cs_ctrl                       (cs_ctrl),
	.wr_req                         (spi_wr_req),
	.wr_STATE_ACK                         (spi_wr_STATE_ACK),
	.data_in                        (spi_data_in),
	.data_out                       (spi_data_out)
);
endmodule