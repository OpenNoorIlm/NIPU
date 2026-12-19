// DQS leaf replacement for nextpnr.
// nextpnr-gowin has NO placeable 'DQS' BEL, so replace the Gowin DQS
// primitive with strobe clocks nextpnr CAN route.
//
// Gowin's DQS produces 3 phase-shifted strobe clocks used as serializer clocks:
//   DQSW0    -> TCLK of the DQS output serializer (write strobe)
//   DQSW270  -> TCLK of the DQ/DM output serializers (write)
//   DQSR90   -> ICLK of the DQ input deserializer (read strobe)
//
// Replacement (no DQS BEL needed):
//   DQSW0    = FCLK         (write strobe)
//   DQSW270  = FCLK         (write strobe, phase via write-leveling)
//   DQSR90   = read clock   (from read-calibration / PLL 90)
module dqs_leaf (
    input FCLK, PCLK, DQSIN, RESET, HOLD, RLOADN, WLOADN, RMOVE, WMOVE,
    input [7:0] DLLSTEP, WSTEP,
    input [2:0] RCLKSEL,
    input [3:0] READ,
    output DQSR90,
    output [2:0] WPOINT, RPOINT,
    output DQSW0, DQSW270,
    output RBURST
);
    parameter DQS_MODE = "X4";
    parameter HWL = "false";

    // Read strobe: use FCLK directly (no separate divider) so the IDES8
    // read clock shares the existing fabric clock and avoids creating a
    // conflicting global clock domain.
    assign DQSW0   = FCLK;   // write strobe (0-deg)
    assign DQSW270 = FCLK;   // write strobe (aligned, write-leveling adjusts)
    assign DQSR90  = FCLK;   // read clock (same as fabric clock)

    // Pointers: free-running modulo-8 counters on the read clock.
    reg [2:0] waddr, raddr;
    always @(posedge FCLK or posedge RESET) begin
        if (RESET) waddr <= 3'd0;
        else       waddr <= waddr + 3'd1;
    end
    always @(posedge FCLK or posedge RESET) begin
        if (RESET) raddr <= 3'd0;
        else       raddr <= raddr + 3'd1;
    end
    assign WPOINT = waddr;
    assign RPOINT = raddr;

    // Read burst: assert when READ is active.
    reg rburst_r;
    always @(posedge FCLK or posedge RESET) begin
        if (RESET) rburst_r <= 1'b0;
        else       rburst_r <= (READ != 4'd0);
    end
    assign RBURST = rburst_r;
endmodule
