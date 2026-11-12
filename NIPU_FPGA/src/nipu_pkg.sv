package nipu_pkg;

    // =================================================================
    // NIPU shape: NG grids × NCH chains × NW networks × (NA×NA MACs)
    //   MACs total = NG * NCH * NW * NA * NA
    //   For 1×1×1×4×4 = 16 MACs (fits Tang Primer 20K)
    // =================================================================
    localparam int NG  = 1;   // grids
    localparam int NCH = 1;   // chains per grid
    localparam int NW  = 1;   // networks per chain
    localparam int NA  = 4;   // MAC array dim per network

    // 32-bit address layout
    //   [31:28] grid     (4 bits)
    //   [27:24] chain    (4 bits)
    //   [23:20] network  (4 bits)
    //   [19:8]  reserved
    //   [7:6]   op       (00=LOAD, 01=START, 10=CONFIG, 11=RESV)
    //   [5]     A/B      (0=A, 1=B)
    //   [4]     reserved
    //   [3:0]   index    (0..NA*NA-1)

    typedef enum logic [1:0] {
        OP_LOAD   = 2'b00,
        OP_START  = 2'b01,
        OP_CONFIG = 2'b10,
        OP_RESV   = 2'b11
    } op_t;

    function automatic logic [31:0] make_addr(
        input logic [3:0] grid,
        input logic [3:0] chain,
        input logic [3:0] network,
        input op_t        op,
        input logic       ab,
        input logic [3:0] idx
    );
        return {grid, chain, network, 12'd0, op, ab, 1'b0, idx};
    endfunction

    function automatic logic [3:0] addr_grid   (input logic [31:0] a); return a[31:28]; endfunction
    function automatic logic [3:0] addr_chain  (input logic [31:0] a); return a[27:24]; endfunction
    function automatic logic [3:0] addr_network(input logic [31:0] a); return a[23:20]; endfunction
    function automatic op_t        addr_op     (input logic [31:0] a); return op_t'(a[7:6]); endfunction
    function automatic logic       addr_ab     (input logic [31:0] a); return a[5];     endfunction
    function automatic logic [3:0] addr_idx    (input logic [31:0] a); return a[3:0];   endfunction

    function automatic logic [7:0] hex2ascii(input logic [3:0] n);
        return (n < 10) ? (8'h30 + n) : (8'h41 + n - 10);
    endfunction
endpackage