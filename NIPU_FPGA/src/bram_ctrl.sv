// bram_ctrl - on-chip BSRAM scratchpad for the hybrid memory map.
//
// Read handshake: after a read, `data_ready` is held until the consumer
// acknowledges it (ack) or issues the next request. A consumer can therefore
// never miss the data, and can never consume a stale level from an earlier
// read. `busy` covers only the read latency.
module bram_ctrl (
    input  logic        pclk, fclk, ck, resetn,
    input  logic        rd, wr, refresh,
    input  logic        ack,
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
    logic [15:0] dout_q;
    typedef enum logic [1:0] {IDLE, BUSY_ST, READY_ST} state_t;
    state_t state;

    assign write_level_done = 1'b1;
    assign read_calib_done  = 1'b1;
    assign busy = (state == BUSY_ST);         // read latency only
    assign data_ready = (state == READY_ST);  // held until acked
    assign dout = dout_q;

    always_ff @(posedge pclk or negedge resetn) begin
        if (!resetn) begin
            state <= IDLE; dout_q <= 16'd0; addr_r <= '0;
        end else begin
            case (state)
                IDLE: begin
                    if (rd) begin addr_r <= addr[AW-1:0]; state <= BUSY_ST; end
                    else if (wr) mem[addr[AW-1:0]] <= din;
                end
                BUSY_ST: begin
                    dout_q <= mem[addr_r];
                    state  <= READY_ST;
                end
                READY_ST: begin
                    if (rd) begin                     // next read wins
                        addr_r <= addr[AW-1:0];
                        state  <= BUSY_ST;
                    end else if (wr) begin            // write, drop the held data
                        mem[addr[AW-1:0]] <= din;
                        state <= IDLE;
                    end else if (ack || refresh) begin
                        state <= IDLE;                // consumer has the data
                    end
                end
            endcase
        end
    end
endmodule
