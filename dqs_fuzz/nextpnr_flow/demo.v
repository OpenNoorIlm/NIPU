module demo (input wire a, b, c, d, output wire y);
    assign y = (a & b) | (c & d);
endmodule
