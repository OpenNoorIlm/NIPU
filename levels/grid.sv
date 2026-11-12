import nipu_pkg::*;

module grid #(
    parameter logic [3:0] ID = 4'd0,
    parameter int NCHAIN = 1
)(
    input  logic        clk, rst_n,
    input  logic        pkt_in_valid,
    input  logic [31:0] pkt_in_addr,
    input  logic [15:0] pkt_in_data,
    output logic        up_done,
    output logic [511:0] up_mem
);
    logic [31:0] grid_addr;
    logic [15:0] grid_data;
    logic        grid_valid, grid_start;

    logic [511:0] grid_up_mem;
    logic         grid_up_done;

    ic #(.LEVEL(1), .ID(ID)) grid_ic (
        .clk(clk), .rst_n(rst_n),
        .rx_data(8'd0), .rx_valid(1'b0),
        .tx_start(), .tx_data(), .tx_busy(1'b0),
        .pkt_in_valid(pkt_in_valid), .pkt_in_addr(pkt_in_addr), .pkt_in_data(pkt_in_data),
        .down_addr(grid_addr), .down_data(grid_data),
        .down_valid(grid_valid), .down_start(grid_start),
        .up_c_mem(grid_up_mem), .up_done(grid_up_done)
    );

    genvar ci;
    generate
        for (ci = 0; ci < NCHAIN; ci++) begin : C
            logic [511:0] c_mem;
            logic         c_done;
            chain #(.ID(ci[3:0])) c (
                .clk(clk), .rst_n(rst_n),
                .pkt_in_valid(grid_valid),
                .pkt_in_addr(grid_addr),
                .pkt_in_data(grid_data),
                .up_done(c_done), .up_mem(c_mem)
            );
        end
    endgenerate

    assign grid_up_mem  = C[0].c_mem;
    assign grid_up_done = C[0].c_done;

    assign up_mem  = grid_up_mem;
    assign up_done = grid_up_done;
endmodule
