// ============================================================================
// DNA_PORT_sim.v — iverilog behavioral stub of Xilinx 7-series DNA_PORT
// Behavior matches Unisim: READ=1 loads DNA & DOUT<=DNA[56];
// SHIFT=1 (READ=0) shifts left each posedge, DOUT<=next MSB.
// Parameter name SIM_DNA_VALUE matches Unisim so Vivado xsim works unchanged.
// ============================================================================
`timescale 1ns/1ps
module DNA_PORT #(
    parameter [56:0] SIM_DNA_VALUE = 57'h1FFFFFFFFFFFFFF
)(
    output reg  DOUT,
    input  wire DIN,
    input  wire READ,
    input  wire SHIFT,
    input  wire CLK
);
    reg [56:0] shreg;
    initial begin shreg = 57'd0; DOUT = 1'b0; end
    always @(posedge CLK) begin
        if (READ) begin
            shreg <= SIM_DNA_VALUE;
            DOUT  <= SIM_DNA_VALUE[56];
        end else if (SHIFT) begin
            DOUT  <= shreg[55];
            shreg <= {shreg[55:0], DIN};
        end
    end
endmodule
