#!/usr/bin/env python3
"""Reverse-engineered DDR3 pin->IOB->bitstream routing map for Tang Primer 20K.
Cross-references:
  1. Physical package pin (from ddr3_pins.cst)
  2. IOB name (from apycula chipdb pinout)
  3. R55Cxx IOBUF cell used in the unpacked ddr3_test.fs bitstream
"""
import json, os, re

def load_pinout(device='GW2A-18C', pkg='PBGA256'):
    from apycula import chipdb
    p = os.path.expanduser('~/apycula-venv/lib/python3.14/site-packages/apycula/GW2A-18C.msgpack.xz')
    c = chipdb.load_chipdb(p)
    return c.pinout[device][pkg]  # {pin: (iob, funcs)}

def load_unpack_bels():
    # Parse the unpacked netlist for IOBUF cell names and their FCLK (DQS) usage
    bels = {}
    lines = open('/home/bismillah/Projects/NIPU/NIPU_FPGA/src/ddr3_unpack.v').read().splitlines()
    for i, l in enumerate(lines):
        m = re.match(r'\s*IOBUF\s+(R\d+C\d+_\w+)', l)
        if not m:
            continue
        name = m.group(1)
        blk = ' '.join(x.strip() for x in lines[i:i+8])
        fclk = re.search(r'\.FCLK\(([\w]+)\)', blk)
        bels[name] = fclk.group(1) if fclk else ''
    return bels

pinout = load_pinout()
bels = load_unpack_bels()

# The DDR3 signals and their physical pins (from ddr3_pins.cst)
ddr = {
 'DQ0':'G5','DQ1':'F5','DQ2':'F4','DQ3':'F3','DQ4':'E2','DQ5':'C1','DQ6':'E1','DQ7':'B3',
 'DQ8':'M3','DQ9':'K4','DQ10':'N2','DQ11':'L1','DQ12':'P4','DQ13':'H3','DQ14':'R1','DQ15':'M2',
 'DQS0':'G2','DQS0n':'G3','DQS1':'J5','DQS1n':'K6','DM0':'G1','DM1':'K5',
}

print("DDR3 reverse-engineered routing map (Tang Primer 20K / GW2A-LV18PG256C8/I7)")
print("="*78)
print(f"{'Sig':<8}{'Pin':<6}{'IOB':<9}{'DQSgrp':<9}{'bitstream_cell':<16}{'DQSclock'}")
print("-"*78)
for sig, pin in ddr.items():
    iob, funcs = pinout.get(pin, ('?',[]))
    dqs = ''
    for f in funcs:
        if f.startswith('DQ'):
            dqs = f
    # find matching bitstream cell by IOB number
    cell = ''
    fclk = ''
    for cn, ck in bels.items():
        if iob in cn or iob.replace('IOB','R55') in cn:
            cell, fclk = cn, ('HCLK' if ck else '')
            break
    print(f"{sig:<8}{pin:<6}{iob:<9}{dqs:<9}{cell:<16}{fclk}")
