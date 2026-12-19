`timescale 1ns/1ps
// nipu_top_tb - bit-level host test for the full NIPU top.
// Drives real UART packets into uart_rx_in and decodes uart_tx_out with a
// real UART receiver. The Gowin PLL/BUFG and the DDR3 PHY are stubbed; all
// BSRAM-path logic (parser, read engine, DMA, network, bram_ctrl) is real.
module nipu_top_tb;
    logic clk = 0;
    always #20 clk = ~clk;                 // 25 MHz (24.89 MHz design clock)

    logic rx_line = 1, tx_line;
    logic [13:0] DDR3_A; logic [2:0] DDR3_BA;
    logic DDR3_nCS, DDR3_nRAS, DDR3_nCAS, DDR3_nWE, DDR3_CK, DDR3_CKE, DDR3_ODT, DDR3_nRESET;
    logic [1:0] DDR3_DM;
    wire [15:0] DDR3_DQ; wire [1:0] DDR3_DQS;

    nipu_top dut (
        .clk(clk), .uart_rx_in(rx_line), .uart_tx_out(tx_line),
        .DDR3_A(DDR3_A), .DDR3_BA(DDR3_BA),
        .DDR3_nCS(DDR3_nCS), .DDR3_nRAS(DDR3_nRAS), .DDR3_nCAS(DDR3_nCAS), .DDR3_nWE(DDR3_nWE),
        .DDR3_CK(DDR3_CK), .DDR3_CKE(DDR3_CKE), .DDR3_ODT(DDR3_ODT), .DDR3_nRESET(DDR3_nRESET),
        .DDR3_DM(DDR3_DM), .DDR3_DQ(DDR3_DQ), .DDR3_DQS(DDR3_DQS));

    // monitor the transmitted byte stream with the real UART receiver
    logic [7:0] mon_data; logic mon_valid;
    uart_rx #(.CLK_FREQ(24_890_000), .BAUD_RATE(115_200)) mon (
        .clk(clk), .rst_n(1'b1), .rx_pin(tx_line), .rx_data(mon_data), .rx_valid(mon_valid));

    byte q[$];
    int n_mon = 0;
    int n_edges = 0;
    always @(tx_line) n_edges++;
    always @(posedge clk) if (mon_valid) begin
        q.push_back(mon_data);
        if (n_mon < 6) begin $display("t=%0t: mon byte %02x", $time, mon_data); n_mon++; end
    end

    logic [2:0] rst_q = 0;
    logic [3:0] dq = 0;
    int n_rx = 0;
    always @(posedge clk) begin
        if (dut.rx_valid && n_rx < 12) begin $display("t=%0t: rx byte %02x", $time, dut.rx_data); n_rx++; end
        if (dut.read_req_flag) $display("t=%0t: read_req_flag pulse, read_addr=%0d", $time, dut.read_addr);
        if (dut.rstate !== rst_q) begin $display("t=%0t: rstate -> %0d", $time, dut.rstate); rst_q <= dut.rstate; end
        if (dut.dma_state !== dq) begin $display("t=%0t: dma_state -> %0d", $time, dut.dma_state); dq <= dut.dma_state; end
    end

    localparam int BIT = 216;              // clock cycles per bit at 24.89 MHz
    task automatic send_byte(input logic [7:0] b);
        rx_line = 0; repeat (BIT) @(posedge clk);
        for (int i = 0; i < 8; i++) begin rx_line = b[i]; repeat (BIT) @(posedge clk); end
        rx_line = 1; repeat (BIT) @(posedge clk);
    endtask

    task automatic send_pkt(input logic [31:0] addr, input logic [15:0] data);
        send_byte(8'hAA);
        send_byte(addr[31:24]); send_byte(addr[23:16]); send_byte(addr[15:8]); send_byte(addr[7:0]);
        send_byte(data[15:8]);  send_byte(data[7:0]);
    endtask

    logic [15:0] payload [0:31];
    logic [15:0] C [0:31];

    task automatic send_bulk(input logic [26:0] base, input int n);
        send_pkt(32'h0003_0000 | base, 16'hB10B);
        send_byte(n[15:8]); send_byte(n[7:0]);
        for (int i = 0; i < n; i++) begin send_byte(payload[i][15:8]); send_byte(payload[i][7:0]); end
    endtask

    task automatic recv_byte(output logic [7:0] b);
        @(negedge tx_line);                     // start edge
        repeat (BIT + BIT / 2) @(posedge clk);   // middle of bit 0
        #1;
        for (int i = 0; i < 8; i++) begin
            b[i] = tx_line;
            repeat (BIT) @(posedge clk);
            #1;
        end
    endtask

    task automatic recv_block(input int n);
        logic [15:0] w;
        for (int got = 0; got < n; got++) begin
            recv_byte(w[15:8]);
            recv_byte(w[7:0]);
            C[got] = w;
        end
    endtask

    initial begin
        repeat (120_000) @(posedge clk);    // reset release (100k) + margin
        $display("t=%0t: reset released", $time);
        // A = -2 * identity, B = 1..16  =>  C[i] = -2 * B[i]
        for (int i = 0; i < 16; i++) begin
            payload[i]      = (i % 4 == i / 4) ? 16'hFFFE : 16'd0;
            payload[16 + i] = i + 1;
        end
        send_pkt(32'h0003_0000, 16'h4000);  // binary read mode, IN16
        $display("t=%0t: cfg sent", $time);
        send_pkt(32'h0003_0000, 16'hC1EA);  // clear state
        $display("t=%0t: clear sent", $time);
        send_bulk(0, 32);                  // one bulk operand load
        $display("t=%0t: operands sent, parser state=%0d", $time, dut.state);
        send_pkt(32'h0002_0000, 16'h0000);  // read the operands back
        recv_block(32);
        $display("t=%0t: operand readback A0=%0d B0=%0d B3=%0d", $time,
                 $signed(C[0]), $signed(C[16]), $signed(C[19]));
        send_pkt(32'h0001_0000, 16'h0000);  // start
        $display("t=%0t: start sent", $time);
        send_pkt(32'h0002_0020, 16'h0000);  // read the C block at word 32
        $display("t=%0t: read requested", $time);
        recv_block(32);
        $display("t=%0t: block received", $time);
        for (int i = 0; i < 16; i++) begin
            logic signed [31:0] v;
            v = {C[2 * i + 1], C[2 * i]};
            $display("C[%0d] = %0d", i, v);
        end
        $finish;
    end

    initial begin
        #200_000_000;
        $display("TIMEOUT: %0d bytes queued, tx_line=%b edges=%0d", q.size(), tx_line, n_edges);
        $display("  dma_state=%0d net_state=%0d rstate=%0d a_mem0=%0d",
                 dut.dma_state, dut.net_state, dut.rstate, dut.dbg_a0);
        $finish;
    end
endmodule
