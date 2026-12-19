module ddr3_phy_top (
    input wire clk, input wire fclk,
    inout wire dq,
    input wire [7:0] wdata,
    output wire [7:0] rdata,
    input wire oen,
    output wire dqs_out, input wire dqs_in
);
    ddr3_phy_leaf u_phy (
        .clk(clk), .fclk(fclk), .dq(dq), .wdata(wdata), .rdata(rdata),
        .oen(oen), .dqs_out(dqs_out), .dqs_in(dqs_in)
    );
endmodule
