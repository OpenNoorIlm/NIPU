module oser_test (
    input clk, input fclk,
    output q0, q1
);
    OSER8 o1 (.D0(1'b0),.D1(1'b1),.D2(1'b0),.D3(1'b1),.D4(1'b0),.D5(1'b1),.D6(1'b0),.D7(1'b1),
              .TX0(1'b0),.TX1(1'b0),.TX2(1'b0),.TX3(1'b0),
              .FCLK(fclk),.PCLK(clk),.RESET(1'b0),.Q0(q0),.Q1(q1));
endmodule
