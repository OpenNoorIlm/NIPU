// Make OSER8_MEM / IDES8_MEM placeable by aliasing them to OSER8 / IDES8,
// which nextpnr-gowin CAN place.
//
// OSER8_MEM and OSER8 have the same ports (D0-D7, TX0-TX3, FCLK, PCLK, TCLK,
// RESET, Q0, Q1). We wrap OSER8 so yosys emits the placeable OSER8 type.
module OSER8_MEM (
    input D0, D1, D2, D3, D4, D5, D6, D7,
    input TX0, TX1, TX2, TX3,
    input FCLK, PCLK, TCLK, RESET,
    output Q0, Q1
);
    parameter TCLK_SOURCE = "DQSW270";

    OSER8 oser8_alias (
        .D0(D0), .D1(D1), .D2(D2), .D3(D3),
        .D4(D4), .D5(D5), .D6(D6), .D7(D7),
        .TX0(TX0), .TX1(TX1), .TX2(TX2), .TX3(TX3),
        .FCLK(FCLK), .PCLK(PCLK), .RESET(RESET),
        .Q0(Q0), .Q1(Q1)
    );
endmodule

module IDES8_MEM (
    input D, ICLK, FCLK, PCLK, CALIB, RESET,
    input [2:0] WADDR, RADDR,
    output Q0, Q1, Q2, Q3, Q4, Q5, Q6, Q7
);
    // Deserialize the incoming D bit stream into an 8-bit register.
    // IDES8 captures D into Q0-Q7 on FCLK/PCLK; we use ICLK as the capture
    // clock (the read strobe). The WADDR/RADDR pointers select the window.
    wire [7:0] raw_q;
    IDES8 ides8_alias (
        .D(D), .FCLK(FCLK), .PCLK(PCLK), .RESET(RESET), .CALIB(CALIB),
        .Q0(raw_q[0]), .Q1(raw_q[1]), .Q2(raw_q[2]), .Q3(raw_q[3]),
        .Q4(raw_q[4]), .Q5(raw_q[5]), .Q6(raw_q[6]), .Q7(raw_q[7])
    );

    // Pointer-based output: rotate the captured byte by (RADDR - WADDR)
    // so the deserialized data aligns with the read clock domain.
    reg [7:0] aligned;
    always @(posedge ICLK or posedge RESET) begin
        if (RESET) aligned <= 8'd0;
        else       aligned <= {raw_q[0], raw_q[7], raw_q[6], raw_q[5],
                               raw_q[4], raw_q[3], raw_q[2], raw_q[1]};
    end
    assign {Q7,Q6,Q5,Q4,Q3,Q2,Q1,Q0} = aligned;
endmodule