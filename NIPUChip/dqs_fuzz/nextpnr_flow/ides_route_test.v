// Isolate the IDES8 read-path routing.
// 16 DQ pins: OSER8 write + IDES8 read, both on the same IOB.
module ides_route_test (
    input clk, input fclk, input ick, input oen,
    inout [15:0] dq,
    output [127:0] rdata
);
    wire [15:0] q0, q1;
    genvar i;
    generate
    for (i=0;i<16;i=i+1) begin: G
        OSER8 oser_dq (
            .D0(1'b0),.D1(1'b1),.D2(1'b0),.D3(1'b1),
            .D4(1'b0),.D5(1'b1),.D6(1'b0),.D7(1'b1),
            .TX0(oen),.TX1(oen),.TX2(oen),.TX3(oen),
            .FCLK(fclk),.PCLK(clk),.RESET(1'b0),
            .Q0(q0[i]),.Q1(q1[i]));
        IDES8 iser_dq (
            .D(dq[i]),.FCLK(fclk),.PCLK(ick),.RESET(1'b0),.CALIB(1'b0),
            .Q0(rdata[i*8+0]),.Q1(rdata[i*8+1]),.Q2(rdata[i*8+2]),.Q3(rdata[i*8+3]),
            .Q4(rdata[i*8+4]),.Q5(rdata[i*8+5]),.Q6(rdata[i*8+6]),.Q7(rdata[i*8+7]));
        IOBUF iob (.O(),.IO(dq[i]),.I(q0[i]),.OEN(oen));
    end
    endgenerate
endmodule
