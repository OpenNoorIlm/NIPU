// ============================================================================
// bram_buffer.sv -- Inferred dual-port block RAM scratchpad.
//
// Purpose
//   A small synchronous RAM used as scratch space between the host/UART side
//   and the MAC/compute side: port A is write-only, port B is read-only. The
//   coding style (registered write, registered read, no reset on the memory)
//   is what Gowin synthesis infers as BSRAM.
//
// Parameters
//   DEPTH -- number of words (default 256)
//   WIDTH -- bits per word  (default 16)
//
// Ports
//   clk                 -- single clock for both ports
//   we_a, addr_a, din_a -- write port: store din_a at addr_a when we_a
//   addr_b, dout_b      -- read port: dout_b gets mem[addr_b] one cycle later
//
// Algorithm / flow
//   On every clock edge: if we_a, mem[addr_a] <= din_a (write) and
//   dout_b <= mem[addr_b] (read). The read is registered, so dout_b is valid
//   one cycle after addr_b is presented. There is no reset on the memory
//   contents or on dout_b, which keeps the RAM inferable as BSRAM.
// ============================================================================
module bram_buffer #(
    parameter DEPTH = 256,       // Number of words
    parameter WIDTH = 16         // Bits per word
)(
    input  logic clk,            // single clock for both ports
    
    // Port A: Write (Host / UART side)
    input  logic                  we_a,       // write enable
    input  logic [$clog2(DEPTH)-1:0] addr_a,  // write address
    input  logic [WIDTH-1:0]      din_a,      // write data
    
    // Port B: Read (MAC / Compute side)
    input  logic [$clog2(DEPTH)-1:0] addr_b,  // read address
    output logic [WIDTH-1:0]      dout_b      // read data (registered)
);
    // Gowin will automatically infer BSRAM from this code pattern
    logic [WIDTH-1:0] mem [0:DEPTH-1];   // the inferred block RAM array

    // Write port: synchronous, no reset (keeps the array inferable as BSRAM).
    always_ff @(posedge clk) begin
        if (we_a) begin                 // host/UART side writes ...
            mem[addr_a] <= din_a;       // ... din_a into the addressed word
        end
    end

    // Read port: registered output, so dout_b is valid one cycle after addr_b.
    always_ff @(posedge clk) begin
        dout_b <= mem[addr_b];          // compute side reads the addressed word
    end
endmodule