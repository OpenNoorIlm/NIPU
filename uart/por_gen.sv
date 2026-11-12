module por_gen #(
    parameter integer CYCLES = 16
)(
    input  logic clk,
    output logic rst_n
);
    logic [15:0] cnt = 0;
    always_ff @(posedge clk) begin
        if (cnt < CYCLES) begin
            cnt   <= cnt + 16'd1;
            rst_n <= 1'b0;
        end else begin
            rst_n <= 1'b1;
        end
    end
endmodule