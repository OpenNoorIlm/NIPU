#!/usr/bin/env python3
"""Bisect the SBM integration cost in nipu_top.

For each connection level it patches nipu_top.sv, rebuilds with the Gowin
toolchain and reports the logic usage, so we see which connection makes the
design blow past the GW2A-18C budget.

Usage: python3 scripts/sbm_bisect.py
A backup of nipu_top.sv is created first and restored at the end.
"""
import os
import re
import shutil
import subprocess
import sys
import time

REPO = "/home/bismillah/Projects/NIPU"
CHIP = os.path.join(REPO, "NIPUChip")
TOP = os.path.join(CHIP, "nipu_top.sv")
BACKUP = TOP + ".bisect.bak"
LOG = "/tmp/opencode/nipu_build/NIPU_FPGA/impl/gwsynthesis/NIPU_FPGA.log"
RPT = "/tmp/opencode/nipu_build/NIPU_FPGA/impl/pnr/NIPU_FPGA.rpt.txt"

INSTANCE = """
    // SBM bisect: {name}
    logic sbm_we; logic [3:0] sbm_addr; logic [15:0] sbm_data;
    logic sbm_dma_start; logic [26:0] sbm_dma_src; logic sbm_clear; logic [15:0] sbm_cfg;
    logic sbm_busy; logic [7:0] sbm_status;
    logic [15:0] sbm_jobs, sbm_hits, sbm_misses; logic [31:0] sbm_cycles, sbm_words;
    sbm_ctrl u_sbm (
        .clk(clk_100m), .rst_n(sys_rst_n),
        .cmd_we({cmd_we}), .cmd_addr({cmd_addr}), .cmd_data({cmd_data}),
        .dma_start({dma_start_out}), .dma_src({dma_src_out}), .dma_done(dma_done),
        .clear_out({clear_out}), .cfg_out(sbm_cfg),
        .busy(sbm_busy), .status(sbm_status),
        .stat_jobs(sbm_jobs), .stat_cycles(sbm_cycles), .stat_words(sbm_words),
        .cache_hits(sbm_hits), .cache_misses(sbm_misses)
    );
"""


def read():
    return open(TOP).read()


def write(s):
    open(TOP, "w").write(s)


def level0(s):
    """baseline: no SBM at all (only the file list includes it)"""
    return s


def level1(s):
    """sbm_ctrl instantiated, outputs unconnected, inputs tied off"""
    inst = INSTANCE.format(name="outputs unconnected", cmd_we="1'b0", cmd_addr="4'd0",
                           cmd_data="16'd0", dma_start_out="", dma_src_out="",
                           clear_out="")
    return s.replace("    // UART Packet Parser", inst + "\n    // UART Packet Parser")


def level2(s):
    """command port connected (parser decode for CONFIG 0x5Bxx)"""
    s = level1(s)
    s = s.replace(".cmd_we(1'b0), .cmd_addr(4'd0), .cmd_data(16'd0),",
                  ".cmd_we(sbm_we), .cmd_addr(sbm_addr), .cmd_data(sbm_data),")
    s = s.replace("            dma_start <= 0; uart_wr <= 0; read_req_flag <= 0; cmd_clear <= 0;",
                  "            dma_start <= 0; uart_wr <= 0; read_req_flag <= 0; cmd_clear <= 0; sbm_we <= 0;")
    s = s.replace("""                                else if (clean_addr[15:8] == 8'hAC)                // activation table entry
                                    act_param[clean_addr[6:4]*16 +: 16] <= pkt_data;""",
                  """                                else if (clean_addr[15:8] == 8'hAC)                // activation table entry
                                    act_param[clean_addr[6:4]*16 +: 16] <= pkt_data;
                                else if (clean_addr[15:8] == 8'h5B) begin          // SBM command port
                                    sbm_addr <= clean_addr[3:0];
                                    sbm_data <= pkt_data;
                                    sbm_we   <= 1;
                                end""")
    return s


def level3(s):
    """DMA start/source muxed with SBM"""
    s = level2(s)
    s = s.replace(".dma_start(), .dma_src(),",
                  ".dma_start(sbm_dma_start), .dma_src(sbm_dma_src),")
    s = s.replace("        .clk_100m(clk_100m), .sys_rst_n(dma_rst_n), .start(dma_start), .src_addr(dma_src_addr), .done(dma_done),",
                  "        .clk_100m(clk_100m), .sys_rst_n(dma_rst_n), .start(dma_start | sbm_dma_start), .src_addr(sbm_dma_start ? sbm_dma_src : dma_src_addr), .done(dma_done),")
    return s


def level4(s):
    """SBM clear joined into the network/DMA reset"""
    s = level3(s)
    s = s.replace(".clear_out(),", ".clear_out(sbm_clear),")
    s = s.replace("wire  net_rst_n = sys_rst_n && !dma_abort && !cmd_clear;",
                  "wire  net_rst_n = sys_rst_n && !dma_abort && !(cmd_clear || sbm_clear);")
    s = s.replace("wire  dma_rst_n = sys_rst_n && !cmd_clear;",
                  "wire  dma_rst_n = sys_rst_n && !(cmd_clear || sbm_clear);")
    return s


LEVELS = [("0 baseline (no SBM)", level0),
          ("1 sbm_ctrl, outputs unconnected", level1),
          ("2 + command port", level2),
          ("3 + dma start/source", level3),
          ("4 + clear into reset", level4)]


def build():
    env = dict(os.environ,
               LD_LIBRARY_PATH=os.path.expanduser("~/IDE/lib"),
               QT_PLUGIN_PATH=os.path.expanduser("~/IDE/plugins/qt"),
               QT_QPA_PLATFORM="offscreen")
    r = subprocess.run([os.path.expanduser("~/IDE/bin/gw_sh"), "scripts/build_nipu.tcl"],
                       cwd=CHIP, env=env, capture_output=True, text=True, timeout=1800)
    return r.returncode, r.stdout + r.stderr


def logic_usage():
    """Logic usage from the synthesis log (even on failure) or the PnR report."""
    if os.path.exists(LOG):
        m = re.search(r"The number\((\d+)\((\d+) LUTs", open(LOG, errors="ignore").read())
        if m:
            return f"{m.group(1)} logic units ({m.group(2)} LUTs) - OVER BUDGET"
    if os.path.exists(RPT):
        m = re.search(r"Logic\s+\|\s+(\d+)/(\d+)", open(RPT, errors="ignore").read())
        if m:
            return f"{m.group(1)}/{m.group(2)} logic"
    return "unknown"


def main():
    shutil.copy(TOP, BACKUP)
    print(f"backup: {BACKUP}", flush=True)
    results = []
    try:
        base = read()
        for name, fn in LEVELS:
            write(fn(base))
            t = time.time()
            rc, out = build()
            usage = logic_usage()
            results.append((name, rc, usage))
            print(f"{name:36s} rc={rc} {usage} ({time.time()-t:.0f}s)", flush=True)
    finally:
        shutil.copy(BACKUP, TOP)
        print("nipu_top.sv restored", flush=True)
    print("\nsummary:")
    for name, rc, usage in results:
        print(f"  {name:36s} {usage}")


if __name__ == "__main__":
    main()
