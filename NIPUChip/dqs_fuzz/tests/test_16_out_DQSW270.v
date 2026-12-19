module test_16_out_DQSW270 (
    input wire clk,
    input wire dqs_in,
    output wire out0,
    output wire out1
);
wire [7:0] dll_step;
wire dll_lock;

DLL dll_inst (
    .CLKIN(clk), .RESET(1'b0), .STOP(1'b0), .UPDNCNTL(1'b0),
    .STEP(dll_step), .LOCK(dll_lock)
);

DQS #(.DQS_MODE("X4"), .HWL("false")) dqs0 (
    .FCLK(clk),
    .PCLK(clk),
    .DQSIN(dqs_in),
    .RESET(1'b0),
    .HOLD(1'b0),
    .RLOADN(1'b1),
    .WLOADN(1'b1),
    .RMOVE(1'b0),
    .WMOVE(1'b0),
    .DLLSTEP(dll_step),
    .WSTEP(8'd0),
    .RCLKSEL(3'd0),
    .READ(4'd0),
    .DQSR90(),
    .WPOINT(),
    .RPOINT(),
    .DQSW0(),
    .DQSW270(out0),
    .RBURST(),
    .RVALID()
);
endmodule
