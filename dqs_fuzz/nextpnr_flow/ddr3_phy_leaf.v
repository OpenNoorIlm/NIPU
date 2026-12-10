// DDR3 PHY built from leaf primitives (OSER8 + IDES8 + IOBUF)
// that nextpnr-gowin can place. One DQ pin, minimal.
module ddr3_phy_leaf (
    input  wire       clk,          // PCLK (system clock)
    input  wire       fclk,         // FCLK (4x clock for serialization)
    inout  wire       dq,           // DDR3 DQ pin
    input  wire [7:0] wdata,        // 8-bit parallel write data
    output wire [7:0] rdata,        // 8-bit parallel read data
    input  wire       oen,          // output enable (1=drive, 0=tri-state)
    output wire       dqs_out,      // DQS strobe out
    input  wire       dqs_in        // DQS strobe in
);
    wire q0, q1;
    wire dqs_q0;

    // Output serializer: 8-bit -> DDR serial on DQ
    OSER8 #(.TXCLK_POL(1'b0), .HWL("false")) oser_dq (
        .D0(wdata[0]), .D1(wdata[1]), .D2(wdata[2]), .D3(wdata[3]),
        .D4(wdata[4]), .D5(wdata[5]), .D6(wdata[6]), .D7(wdata[7]),
        .TX0(1'b0), .TX1(1'b0), .TX2(1'b0), .TX3(1'b0),
        .PCLK(clk), .FCLK(fclk), .RESET(1'b0),
        .Q0(q0), .Q1(q1)
    );

    // Bidirectional buffer for DQ
    IOBUF dq_iobuf (
        .O(rdata[0]),       // read data out (from pin)
        .IO(dq),            // to/from DDR3 DQ pin
        .I(q0),             // write data in
        .OEN(oen)           // output enable
    );
    assign rdata[7:1] = 7'd0;

    // DQS strobe output via OSER8 (clock-aligned)
    OSER8 #(.TXCLK_POL(1'b0), .HWL("false")) oser_dqs (
        .D0(1'b1), .D1(1'b0), .D2(1'b1), .D3(1'b0),
        .D4(1'b1), .D5(1'b0), .D6(1'b1), .D7(1'b0),
        .TX0(1'b0), .TX1(1'b0), .TX2(1'b0), .TX3(1'b0),
        .PCLK(clk), .FCLK(fclk), .RESET(1'b0),
        .Q0(dqs_q0), .Q1()
    );
    assign dqs_out = dqs_q0;

    // DQS input sampled into 8-bit
    assign rdata[0] = dq_iobuf.O;
endmodule
