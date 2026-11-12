import nipu_pkg::*;

module chain #(
    parameter logic [3:0] ID = 4'd0
)(
    input  logic        clk, rst_n,
    input  logic        pkt_in_valid,
    input  logic [31:0] pkt_in_addr,
    input  logic [15:0] pkt_in_data,
    output logic        up_done,
    output logic [511:0] up_mem
);
    logic [31:0] chain_addr;
    logic [15:0] chain_data;
    logic        chain_valid, chain_start;
    logic        is_float_mode;

    logic [511:0] chain_up_mem;
    logic         chain_up_done;

    ic #(.LEVEL(2), .ID(ID)) chain_ic (
        .clk(clk), .rst_n(rst_n),
        .rx_data(8'd0), .rx_valid(1'b0),
        .tx_start(), .tx_data(), .tx_busy(1'b0),
        .pkt_in_valid(pkt_in_valid), .pkt_in_addr(pkt_in_addr), .pkt_in_data(pkt_in_data),
        .down_addr(chain_addr), .down_data(chain_data),
        .down_valid(chain_valid), .down_start(chain_start),
        .up_c_mem(chain_up_mem), .up_done(chain_up_done)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) is_float_mode <= 1'b0;
        else if (chain_valid && addr_op(chain_addr) == OP_CONFIG)
            is_float_mode <= chain_data[0];
    end

    wire        chain_we  = chain_valid && (addr_op(chain_addr) == OP_LOAD);
    wire        chain_sel = addr_ab(chain_addr);
    wire [3:0]  chain_idx = addr_idx(chain_addr);

    network n0 (
        .clk(clk), .rst_n(rst_n), .is_float(is_float_mode),
        .host_we(chain_we), .host_sel(chain_sel),
        .host_addr(chain_idx), .host_wdata(chain_data),
        .start(chain_start),
        .c_mem(chain_up_mem), .done(chain_up_done)
    );

    assign up_mem  = chain_up_mem;
    assign up_done = chain_up_done;
endmodule
