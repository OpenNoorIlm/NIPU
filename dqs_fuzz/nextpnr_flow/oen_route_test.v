// Isolate the dq_oen high-fanout routing bug.
// 16 DQ pins, each with an OSER8, all sharing one dq_oen enable net.
module oen_route_test (
    input clk, input fclk, input oen,
    inout [15:0] dq
);
    wire [15:0] q0, q1, dq_oen;
    genvar i;
    generate
    for (i=0;i<16;i=i+1) begin: G
        OSER8 oser_dq (
            .D0(1'b0),.D1(1'b1),.D2(1'b0),.D3(1'b1),
            .D4(1'b0),.D5(1'b1),.D6(1'b0),.D7(1'b1),
            .TX0(oen),.TX1(oen),.TX2(oen),.TX3(oen),
            .FCLK(fclk),.PCLK(clk),.RESET(1'b0),
            .Q0(q0[i]),.Q1(q1[i]));
        IOBUF iob (.O(),.IO(dq[i]),.I(q0[i]),.OEN(oen));
    end
    endgenerate
endmodule
