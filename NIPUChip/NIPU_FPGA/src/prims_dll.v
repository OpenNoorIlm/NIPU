module DLL (
    input CLKIN, RESET, STOP, UPDNCNTL,
    output [7:0] STEP,
    output LOCK
);
    parameter SCAL_EN = "true";
    parameter CODESCAL = "101";
endmodule
