import os

inputs = [
    ("DQSIN", "dqs_in"), ("RESET", "1'b1"), ("HOLD", "1'b1"),
    ("RLOADN", "1'b0"), ("WLOADN", "1'b0"), ("RMOVE", "1'b1"), ("WMOVE", "1'b1"),
    ("PCLK", "clk"), ("FCLK", "clk"), 
    ("DLLSTEP", "8'hFF"), ("WSTEP", "8'hFF"), ("RCLKSEL", "3'b111"), ("READ", "4'b1111")
]
outputs = [
    ("DQSR90", "out0"), ("DQSW0", "out0"), ("DQSW270", "out0"), ("RBURST", "out0"),
    ("WPOINT", "out1"), ("RPOINT", "out1"), ("RVALID", "out0")
]

os.makedirs("tests", exist_ok=True)

with open("run_all.tcl", "w") as tcl:
    test_id = 0
    # INPUT TESTS
    for port, val in inputs:
        test_id += 1
        name = f"test_{test_id:02d}_in_{port}"
        
        conns = [
            ".FCLK(clk)", ".PCLK(clk)", ".DQSIN(dqs_in)", ".RESET(1'b0)",
            ".HOLD(1'b0)", ".RLOADN(1'b1)", ".WLOADN(1'b1)", ".RMOVE(1'b0)", ".WMOVE(1'b0)",
            ".DLLSTEP(dll_step)", ".WSTEP(8'd0)", ".RCLKSEL(3'd0)", ".READ(4'd0)",
            ".DQSR90(out0)", ".WPOINT(out1)", ".RPOINT()", ".DQSW0()", ".DQSW270()", ".RBURST()"
        ]
        for i, c in enumerate(conns):
            if c.startswith(f".{port}("):
                conns[i] = f".{port}({val})"
        
        conn_str = ",\n    ".join(conns)
        
        with open(f"tests/{name}.v", "w") as f:
            f.write(f"""module {name} (
    input wire clk,
    input wire dqs_in,
    output wire out0,
    output wire out1
);
wire [7:0] dll_step;
wire dll_lock;

DLL dll_inst (
    .CLKIN(clk), .RESET(1'b0), .STOP(1'b0), .UPDNCNTL(1'b0),
    .STEP(dll_step), .LOCK(dll_lock)
);

DQS #(.DQS_MODE("X4"), .HWL("false")) dqs0 (
    {conn_str}
);
endmodule
""")
        with open(f"tests/{name}.cst", "w") as f:
            f.write('''IO_LOC "clk" H11;
IO_PORT "clk" PULL_MODE=NONE IO_TYPE=LVCMOS18;
IO_LOC "dqs_in" G2;
IO_PORT "dqs_in" PULL_MODE=NONE IO_TYPE=SSTL15D BANK_VCCIO=1.5;
IO_LOC "out0" M11;
IO_PORT "out0" PULL_MODE=NONE IO_TYPE=LVCMOS33;
IO_LOC "out1" M10;
IO_PORT "out1" PULL_MODE=NONE IO_TYPE=LVCMOS33;
''')
        tcl.write(f"create_project -name proj_{name} -pn GW2A-LV18PG256C8/I7 -device_version C -force\nadd_file $(pwd)/tests/{name}.v\nadd_file $(pwd)/tests/{name}.cst\nset_option -top_module {name}\nrun syn\nrun pnr\nfile copy -force $(pwd)/proj_{name}/impl/pnr/{name}.fs $(pwd)/tests/{name}.fs\nclose_project\n")

    # OUTPUT TESTS
    for port, out_target in outputs:
        test_id += 1
        name = f"test_{test_id:02d}_out_{port}"
        
        conns = [
            ".FCLK(clk)", ".PCLK(clk)", ".DQSIN(dqs_in)", ".RESET(1'b0)",
            ".HOLD(1'b0)", ".RLOADN(1'b1)", ".WLOADN(1'b1)", ".RMOVE(1'b0)", ".WMOVE(1'b0)",
            ".DLLSTEP(dll_step)", ".WSTEP(8'd0)", ".RCLKSEL(3'd0)", ".READ(4'd0)",
            ".DQSR90()", ".WPOINT()", ".RPOINT()", ".DQSW0()", ".DQSW270()", ".RBURST()", ".RVALID()"
        ]
        for i, c in enumerate(conns):
            if c.startswith(f".{port}("):
                conns[i] = f".{port}({out_target})"
        
        conn_str = ",\n    ".join(conns)
        
        with open(f"tests/{name}.v", "w") as f:
            f.write(f"""module {name} (
    input wire clk,
    input wire dqs_in,
    output wire out0,
    output wire out1
);
wire [7:0] dll_step;
wire dll_lock;

DLL dll_inst (
    .CLKIN(clk), .RESET(1'b0), .STOP(1'b0), .UPDNCNTL(1'b0),
    .STEP(dll_step), .LOCK(dll_lock)
);

DQS #(.DQS_MODE("X4"), .HWL("false")) dqs0 (
    {conn_str}
);
endmodule
""")
        with open(f"tests/{name}.cst", "w") as f:
            f.write('''IO_LOC "clk" H11;
IO_PORT "clk" PULL_MODE=NONE IO_TYPE=LVCMOS18;
IO_LOC "dqs_in" G2;
IO_PORT "dqs_in" PULL_MODE=NONE IO_TYPE=SSTL15D BANK_VCCIO=1.5;
IO_LOC "out0" M11;
IO_PORT "out0" PULL_MODE=NONE IO_TYPE=LVCMOS33;
IO_LOC "out1" M10;
IO_PORT "out1" PULL_MODE=NONE IO_TYPE=LVCMOS33;
''')
        tcl.write(f"create_project -name proj_{name} -pn GW2A-LV18PG256C8/I7 -device_version C -force\nadd_file $(pwd)/tests/{name}.v\nadd_file $(pwd)/tests/{name}.cst\nset_option -top_module {name}\nrun syn\nrun pnr\nfile copy -force $(pwd)/proj_{name}/impl/pnr/{name}.fs $(pwd)/tests/{name}.fs\nclose_project\n")

print("Generated 20 valid test cases with DLL and dqs_in!")
