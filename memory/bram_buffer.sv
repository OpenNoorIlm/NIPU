module bram_buffer #(
    parameter DEPTH = 256,       // Number of words
    parameter WIDTH = 16         // Bits per word
)(
    input  logic clk,
    
    // Port A: Write (Host / UART side)
    input  logic                  we_a,
    input  logic [$clog2(DEPTH)-1:0] addr_a,
    input  logic [WIDTH-1:0]      din_a,
    
    // Port B: Read (MAC / Compute side)
    input  logic [$clog2(DEPTH)-1:0] addr_b,
    output logic [WIDTH-1:0]      dout_b
);
    // Gowin will automatically infer BSRAM from this code pattern
    logic [WIDTH-1:0] mem [0:DEPTH-1];

    // Write port
    always_ff @(posedge clk) begin
        if (we_a) begin
            mem[addr_a] <= din_a;
        end
    end

    // Read port
    always_ff @(posedge clk) begin
        dout_b <= mem[addr_b];
    end
endmodule