module bram_ctrl (
    input  logic        pclk, fclk, ck, resetn,
    input  logic        rd, wr, refresh,
    input  logic [26:0] addr,
    input  logic [15:0] din,
    output logic [15:0] dout,
    output logic        data_ready,
    output logic        busy,
    output logic        write_level_done,
    output logic        read_calib_done
);
    localparam AW = 15; // 32K words
    logic [15:0] mem [0:(1<<AW)-1];
    logic [AW-1:0] addr_r;
    typedef enum logic [1:0] {IDLE, BUSY_ST, READY_ST} state_t;
    state_t state;

    assign write_level_done = 1'b1;
    assign read_calib_done  = 1'b1;

    always_ff @(posedge pclk or negedge resetn) begin
        if (!resetn) begin
            state <= IDLE; busy <= 1'b0; data_ready <= 1'b0; dout <= 16'd0; addr_r <= '0;
        end else begin
            data_ready <= 1'b0;
            case (state)
                IDLE: begin
                    busy <= 1'b0;
                    if (rd) begin state <= BUSY_ST; busy <= 1'b1; addr_r <= addr[AW-1:0]; end 
                    else if (wr) begin mem[addr[AW-1:0]] <= din; end
                end
                BUSY_ST: begin busy <= 1'b1; state <= READY_ST; end
                // keep busy high through READY_ST: a requester that sees
                // !busy must be looking at IDLE, where rd is accepted
                READY_ST: begin data_ready <= 1'b1; dout <= mem[addr_r]; state <= IDLE; end
            endcase
        end
    end
endmodule
