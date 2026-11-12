import nipu_pkg::*;

module collector #(
    parameter logic [3:0] ID = 4'd0,
    parameter int NGRID = 1
)(
    input  logic        clk, rst_n,
    input  logic [7:0]  uart_rx_data,
    input  logic        uart_rx_valid,
    output logic        uart_tx_start,
    output logic [7:0]  uart_tx_data,
    input  logic        uart_tx_busy
);
    logic [31:0] coll_addr;
    logic [15:0] coll_data;
    logic        coll_valid, coll_start;

    logic [511:0] coll_up_mem;
    logic         coll_up_done;

    ic #(.LEVEL(0), .ID(ID)) coll_ic (
        .clk(clk), .rst_n(rst_n),
        .rx_data(uart_rx_data), .rx_valid(uart_rx_valid),
        .tx_start(uart_tx_start), .tx_data(uart_tx_data), .tx_busy(uart_tx_busy),
        .pkt_in_valid(1'b0), .pkt_in_addr(32'd0), .pkt_in_data(16'd0),
        .down_addr(coll_addr), .down_data(coll_data),
        .down_valid(coll_valid), .down_start(coll_start),
        .up_c_mem(coll_up_mem), .up_done(coll_up_done)
    );

    genvar gi;
    generate
        for (gi = 0; gi < NGRID; gi++) begin : G
            logic [511:0] g_mem;
            logic         g_done;
            grid #(.ID(gi[3:0])) g (
                .clk(clk), .rst_n(rst_n),
                .pkt_in_valid(coll_valid),
                .pkt_in_addr(coll_addr),
                .pkt_in_data(coll_data),
                .up_done(g_done), .up_mem(g_mem)
            );
        end
    endgenerate

    assign coll_up_mem  = G[0].g_mem;
    assign coll_up_done = G[0].g_done;
endmodule
