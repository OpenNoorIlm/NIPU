// Minimal DQS test design for nextpnr routing dump
module dqs_top (
    input  wire clk,
    input  wire dqs_in,
    output wire dqs_out0
);
    wire [7:0] w_step;
    wire [7:0] dll_step;
    assign w_step   = 8'd0;
    assign dll_step = 8'd0;

    DQS #(.DQS_MODE("X4"), .HWL("false")) dqs0 (
        .FCLK(clk), .PCLK(clk), .DQSIN(dqs_in), .RESET(1'b0),
        .HOLD(1'b0), .RLOADN(1'b1), .WLOADN(1'b1), .RMOVE(1'b0), .WMOVE(1'b0),
        .RDIR(1'b0), .WDIR(1'b0),
        .DLLSTEP(dll_step), .WSTEP(w_step), .RCLKSEL(3'd0), .READ(4'd0),
        .DQSR90(dqs_out0), .DQSW0(), .DQSW270(),
        .WPOINT(), .RPOINT(), .RVALID(), .RBURST(), .RFLAG(), .WFLAG()
    );
endmodule
