module dqs_test (
    input wire clk,
    input wire rst_n,
    input wire dqs_pin_0,
    input wire dqs_pin_1
);
wire [7:0] dll_step;
wire dll_lock;

// The DLL is required to drive the DQS cells
DLL dll_inst (
    .CLKIN(clk),
    .RESET(~rst_n),
    .STOP(1'b0),
    .UPDNCNTL(1'b0),
    .STEP(dll_step),
    .LOCK(dll_lock)
);

DQS #(.DQS_MODE("X4"), .HWL("false")) dqs0 (
    .FCLK(clk),
    .PCLK(clk),
    .DQSIN(dqs_pin_0),
    .RESET(~rst_n),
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
    .DQSW270(),
    .RBURST()
);

DQS #(.DQS_MODE("X4"), .HWL("false")) dqs1 (
    .FCLK(clk),
    .PCLK(clk),
    .DQSIN(dqs_pin_1),
    .RESET(~rst_n),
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
    .DQSW270(),
    .RBURST()
);
endmodule
