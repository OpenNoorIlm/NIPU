// Missing Gowin primitives for Yosys
module OSER8_MEM (
    input D0, D1, D2, D3, D4, D5, D6, D7,
    input TX0, TX1, TX2, TX3,
    input FCLK, PCLK, TCLK, RESET,
    output Q0, Q1
);
    parameter TCLK_SOURCE = "DQSW270";
endmodule

module IDES8_MEM (
    input D, ICLK, FCLK, PCLK, CALIB, RESET,
    output Q0, Q1, Q2, Q3, Q4, Q5, Q6, Q7,
    input [2:0] WADDR, RADDR
);
endmodule

module DLL (
    input CLKIN, RESET, STOP, UPDNCNTL,
    output [7:0] STEP,
    output LOCK
);
    parameter SCAL_EN = "true";
    parameter CODESCAL = "101";
endmodule

module DQS (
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
endmodule
