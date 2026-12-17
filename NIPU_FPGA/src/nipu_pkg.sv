// ============================================================================
// nipu_pkg.sv - shared package for the NIPU neural-network accelerator
// ----------------------------------------------------------------------------
// Collects the topology-size constants, the 2-bit command opcode enum carried
// in every packet address, and small helper functions shared by all levels of
// the hierarchy (collector -> grid -> chain -> network -> MAC).
// ============================================================================
package nipu_pkg;
    // Instance counts at each hierarchy level. All are 1 today, so the design
    // describes a single grid/chain/network; NA is the 4x4 MAC array size.
    localparam int NG  = 1;   // number of grids
    localparam int NCH = 1;   // number of chains per grid
    localparam int NW  = 1;   // number of networks per chain
    localparam int NA  = 4;   // MAC array dimension per network (4x4)

    // Command opcode, taken from address bits [17:16] of every packet.
    typedef enum logic [1:0] {
        OP_WRITE  = 2'b00,   // write an operand/config word into memory
        OP_START  = 2'b01,   // start the datapath
        OP_READ   = 2'b10,   // read back a result word
        OP_CONFIG = 2'b11    // update runtime configuration
    } op_t;

    // Extract the opcode from bits [17:16] of a 32-bit packet address.
    function automatic op_t addr_op(input logic [31:0] a); return op_t'(a[17:16]); endfunction
    // Extract the 16-bit operand/argument field (low half) of a packet address.
    function automatic logic [15:0] addr_arg(input logic [31:0] a); return a[15:0]; endfunction

    // Convert a 4-bit value to its uppercase ASCII hex character
    // ('0'-'9' -> 0x30-0x39, 'A'-'F' -> 0x41-0x46) for the UART result dump.
    function automatic logic [7:0] hex2ascii(input logic [3:0] n);
        return (n < 10) ? (8'h30 + n) : (8'h41 + n - 10);
    endfunction
endpackage
