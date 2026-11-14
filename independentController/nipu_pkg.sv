package nipu_pkg;
    localparam int NG  = 1;
    localparam int NCH = 1;
    localparam int NW  = 1;
    localparam int NA  = 4;

    typedef enum logic [1:0] {
        OP_WRITE  = 2'b00,
        OP_START  = 2'b01,
        OP_READ   = 2'b10,
        OP_CONFIG = 2'b11
    } op_t;

    function automatic op_t addr_op(input logic [31:0] a); return op_t'(a[17:16]); endfunction
    function automatic logic [15:0] addr_arg(input logic [31:0] a); return a[15:0]; endfunction

    function automatic logic [7:0] hex2ascii(input logic [3:0] n);
        return (n < 10) ? (8'h30 + n) : (8'h41 + n - 10);
    endfunction
endpackage
