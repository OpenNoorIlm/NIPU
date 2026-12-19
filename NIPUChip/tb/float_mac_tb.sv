`timescale 1ns/1ps
// float_mac_tb - exact-oracle regression for float_mac.
// Cases come from /tmp/opencode/fmac_cases.txt, generated with the exact
// model: decode a/b/c, compute a*b+c in real arithmetic, encode the nearest
// representable value.
module float_mac_tb;
    logic [15:0] a_in, b_in, c_in, result;
    logic [3:0] ew, mw;
    logic hi;
    logic clk = 0;
    always #5 clk = ~clk;

    float_mac dut (.clk(clk), .exp_w(ew), .mant_w(mw), .has_inf(hi),
                   .a(a_in), .b(b_in), .c(c_in), .result(result));

    integer fd, cases, errors;
    integer done;
    integer e_tok, m_tok, inf_tok, a_tok, b_tok, c_tok, exp_tok;

    initial begin
        fd = $fopen("/tmp/opencode/fmac_cases.txt", "r");
        if (fd == 0) begin $display("no cases"); $finish; end
        cases = 0; errors = 0;
        done = 0;
        while (!$feof(fd) && !done) begin
            if ($fscanf(fd, "%d %d %d %d %d %d %d",
                        e_tok, m_tok, inf_tok, a_tok, b_tok, c_tok, exp_tok) != 7) done = 1;
            else begin
                ew = e_tok[3:0]; mw = m_tok[3:0]; hi = inf_tok[0];
                a_in = a_tok[15:0]; b_in = b_tok[15:0]; c_in = c_tok[15:0];
                repeat (4) @(posedge clk); #1;          // 3 pipeline stages + margin
                cases++;
                if (result !== exp_tok[15:0]) begin
                    if (errors < 12)
                        $display("e%d m%d inf%d: a=%04x b=%04x c=%04x -> %04x want %04x",
                                 e_tok, m_tok, inf_tok, a_in, b_in, c_in, result, exp_tok[15:0]);
                    errors++;
                end
            end
        end
        $display("ERRORS: %0d / %0d", errors, cases);
        $finish;
    end
endmodule
