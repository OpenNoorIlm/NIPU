`timescale 1ns/1ps
// sbm_interleave_tb - checks the address split and that consecutive bursts
// spread across channels (the point of interleaving).
module sbm_interleave_tb;
    localparam int WORD_BITS = 2, BURST_LOG = 5, COL_BITS = 10, BANK_LOG = 2, CHANNEL_LOG = 3;
    logic [63:0] addr;
    logic [CHANNEL_LOG-1:0] channel;
    logic [BANK_LOG-1:0] bank;
    logic [63:0] row;
    logic [COL_BITS-1:0] col;
    logic [BURST_LOG-1:0] burst;

    sbm_interleave #(.WORD_BITS(WORD_BITS), .BURST_LOG(BURST_LOG), .COL_BITS(COL_BITS),
                     .BANK_LOG(BANK_LOG), .CHANNEL_LOG(CHANNEL_LOG)) dut (.*);

    int errors = 0;
    localparam int BURST_BYTES = (1 << (BURST_LOG + WORD_BITS));
    localparam int CHANNELS = (1 << CHANNEL_LOG);

    initial begin
        // 1. field extraction: burst 9 of channel 0
        addr = 64'h0000_0000_0000_0124;
        #1;
        if (burst !== 5'h09 || channel !== 3'h2 || bank !== 2'h0 || col !== 10'h0 || row !== 0) begin
            $display("FAIL fields: burst=%h ch=%h bank=%h col=%h row=%h", burst, channel, bank, col, row);
            errors++;
        end
        // 2. consecutive bursts rotate channels 0..7
        for (int c = 0; c < CHANNELS; c++) begin
            addr = 64'(c * BURST_BYTES);
            #1;
            if (channel !== 3'(c)) begin
                $display("FAIL rotation: burst %0d -> channel %0d (want %0d)", c, channel, c);
                errors++;
            end
        end
        // 3. after one full channel round the mapping repeats for the next bank
        addr = 64'(CHANNELS * BURST_BYTES);
        #1;
        if (channel !== 0 || bank !== 1) begin
            $display("FAIL bank step: ch=%0d bank=%0d (want 0,1)", channel, bank);
            errors++;
        end
        if (errors == 0) $display("PASS: interleave mapping correct");
        else             $display("FAILED: %0d errors", errors);
        $finish;
    end
endmodule
