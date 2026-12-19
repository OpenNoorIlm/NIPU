// Simulation stub for the DDR3 PHY/controller: keeps calibration "done" and
// stays idle. The BSRAM path (addresses < 32K words) does not use it.
module ddr3_controller #(parameter ROW_WIDTH = 14, parameter COL_WIDTH = 10) (
    input  logic pclk, fclk, ck, resetn,
    input  logic rd, wr, refresh,
    input  logic [26:0] addr,
    input  logic [15:0] din,
    output logic [15:0] dout,
    output logic [127:0] dout128,
    output logic data_ready,
    output logic busy,
    output logic write_level_done,
    output logic wstep,
    output logic read_calib_done,
    output logic [1:0] rclkpos,
    output logic [2:0] rclksel,
    output logic debug,
    inout  wire [15:0] DDR3_DQ,
    inout  wire [1:0] DDR3_DQS,
    output logic [13:0] DDR3_A,
    output logic [2:0] DDR3_BA,
    output logic DDR3_nRAS, DDR3_nCAS, DDR3_nWE, DDR3_nCS,
    output logic DDR3_CK, DDR3_CKE, DDR3_nRESET,
    output logic [1:0] DDR3_DM,
    output logic DDR3_ODT
);
    assign dout = 16'd0;
    assign dout128 = 128'd0;
    assign data_ready = 1'b0;
    assign busy = 1'b0;
    assign write_level_done = 1'b1;
    assign wstep = 1'b0;
    assign read_calib_done = 1'b1;
    assign rclkpos = 2'd0;
    assign rclksel = 3'd0;
    assign debug = 1'b0;
    assign DDR3_A = 14'd0;
    assign DDR3_BA = 3'd0;
    assign DDR3_nRAS = 1'b1; assign DDR3_nCAS = 1'b1; assign DDR3_nWE = 1'b1; assign DDR3_nCS = 1'b1;
    assign DDR3_CK = 1'b0; assign DDR3_CKE = 1'b0; assign DDR3_nRESET = 1'b1;
    assign DDR3_DM = 2'd0; assign DDR3_ODT = 1'b0;
endmodule
