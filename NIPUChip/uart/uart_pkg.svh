package uart_pkg;
    parameter int CLK_FREQ  = 27_000_000;
    parameter int BAUD_RATE = 115_200;
    parameter int DIVISOR   = CLK_FREQ / BAUD_RATE;
    
    typedef enum logic [1:0] {IDLE, START, DATA, STOP} state_t;
endpackage