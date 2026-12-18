# NIPU — Neural Intelligence Processing Unit

### *An open-source, runtime-parameterizable AI accelerator. One MAC, every precision — INT1–INT16, FP1–BF16, and custom formats — without adding MACs.*

### *Targets the Tang Primer 20K FPGA (GOWIN GW2A-LV18PG256C8/I7).*

<br>

[![License: CERN-OHL-S](https://img.shields.io/badge/Hardware-CERN--OHL--S--2.0-blue?style=for-the-badge&logo=opensourceinitiative&logoColor=white)](LICENSE-HARDWARE)
[![License: GPL v3](https://img.shields.io/badge/Software-GPL--v3.0-green?style=for-the-badge&logo=gnu&logoColor=white)](LICENSE-SOFTWARE)

<br>

*بِسْمِ اللَّهِ الرَّحْمَنِ الرَّحِيم*
*In the name of Allah, the Most Gracious, the Most Merciful*

<br>

---

## Table of Contents

- [What It Is](#what-it-is)
- [Why NIPU Is More Robust Than Fixed-Precision Accelerators](#why-nipu-is-more-robust-than-fixed-precision-accelerators)
- [Architecture](#architecture)
  - [RTL Hierarchy](#rtl-hierarchy)
  - [Runtime Precision Model](#runtime-precision-model)
  - [Data Flow](#data-flow)
  - [Module Reference](#module-reference)
  - [Key Parameters](#key-parameters)
- [Repository Structure](#repository-structure)
- [Supported Numeric Formats](#supported-numeric-formats)
- [Hardware](#hardware)
- [Toolchain](#toolchain)
  - [GOWIN GUI Flow](#gowin-gui-flow)
  - [Open-Source Flow (yosys + nextpnr)](#open-source-flow-yosys--nextpnr)
- [Quick Start](#quick-start)
- [Simulation](#simulation)
- [DDR3 Memory](#ddr3-memory)
- [Status](#status)
- [Contributing](#contributing)
- [License](#license)

---

## What It Is

NIPU is a hardware AI accelerator for a **coordinate-sparse** inference model,
built from first principles in SystemVerilog. Unlike accelerators that hardcode
a single numeric format, NIPU **chooses its precision at runtime** — each MAC
reads a small configuration field and operates in whatever INT or float format
is selected, with **zero change to the silicon fabric**.

The design is a hierarchy of **independent controllers** that drive a
**compressor-sparse systolic network**, accumulating results in a 32-bit
accumulator and offloading them over UART, with an optional DDR3 memory path.

### The core idea

- **One MAC, every precision.** A single `mac` block reads `exp_w`, `mant_w`,
  `has_inf`, and `int_width` from a config register, and computes in the chosen
  format — INT1–INT16, FP8 (E4M3/E5M2), BF16, or a custom field layout.
- **Sparsity-aware.** A `compressor4` selects non-zero activations, so each MAC
  does useful work instead of multiplying by zero.
- **Fully parameterized and independent.** The `collector → grid → chain →
  network` hierarchy means work can be dispatched independently, not in one
  monolithic blob.

---

## Why NIPU Is More Robust Than Fixed-Precision Accelerators

Classic accelerators (including many early systolic designs) hardcode one
format per MAC — an INT8 MAC here, a separate FP8 MAC there, yet another BF16
MAC. Scaling to N formats means adding N MAC arrays.

NIPU does the opposite:

| Capability | Fixed-precision accelerator | NIPU |
|------------|----------------------------|------|
| INT8 | one MAC | one `int_mac` with `int_width=8` |
| INT1–INT16 | one MAC per width (16 MACs) | **same** `int_mac`, width from config |
| FP8 E4M3 / E5M2 | one MAC each | **same** `float_mac`, field widths from config |
| BF16 | another MAC | **same** `float_mac`, `exp_w=8, mant_w=7` |
| Custom format (e.g. 5-2-9) | new MAC | **same** `float_mac`, fields from config |
| Mixed INT + float per cycle | many MACs | **one** MAC, `cfg[0]` selects |

The result: **a format-agnostic fabric**. You don't add MACs to support new
precisions — you just change a config field. This is the architectural advance
over a fixed-precision design, and it is what makes NIPU extendable to formats
that don't even exist yet.

### How it works at the bit level

The integer path (`int_mac.sv`):
- `int_width[4:0]` selects the active operand width (1–16 bits).
- A mask + sign-extension unit extracts `a_eff`/`b_eff` at that width.
- A 16×16 → 32-bit multiply accumulates into `acc[31:0]`.

The float path (`float_decode` + `float_mac.sv`):
- `exp_w`, `mant_w`, `has_inf` fully describe the format.
- Decode: strips sign, exponent, mantissa; computes unbiased exponent and
  normalized mantissa; flags zero/NaN/Inf.
- MAC: multiplies, aligns, adds, normalizes, rounds, and encodes back —
  all with runtime `exp_w`/`mant_w`/`has_inf`, so **any** float layout works.

---

## Architecture

### RTL Hierarchy

```
fpga_top.sv                            ← FPGA pin wrapper
└── nipu_top.sv                        ← NIPU top: UART packets, DMA, DDR3
    │
    ├── levels/collector.sv            ← Level 0: collects grid results
    │   └── levels/grid.sv             ← Grid of chains (independent cells)
    │       └── levels/chain.sv        ← Chain of networks in series
    │           └── sparse/network.sv  ← Compressor-sparse PE network
    │               ├── sparse/compressor4.sv  ← select non-zero activations
    │               └── sparse/mac.sv  ← PE MAC (runtime precision)
    │                   ├── int/int_mac.sv     ← INT1–16 MAC
    │                   └── float/float_mac.sv ← any-float MAC
    │
    ├── independentController/ic.sv    ← independent controller (packet → cmd)
    ├── uart/uart_tx.sv, uart_rx.sv    ← serial I/O
    ├── NIPU_FPGA/src/ddr3_controller.v ← DDR3 PHY + controller
    └── NIPU_FPGA/src/gowin_rpll.v     ← PLL (100M/400M/400M-90)
```

### Runtime Precision Model

Each PE MAC (`sparse/mac.sv`) takes a `cfg[15:0]` word:

```
cfg[0]    = is_float      (1 = float path, 0 = int path)
cfg[4:1]  = int_width     (integer operand width, 1..16)
cfg[8:5]  = exp_w         (float exponent field width)
cfg[12:9] = mant_w        (float mantissa field width)
cfg[13]   = has_inf       (does the format have an Inf encoding?)
```

This single register is what lets one fabric run INT8, FP8-E4M3, FP8-E5M2,
BF16, or a custom format — selectable per cycle, no extra MACs.

### Data Flow

```
Host ──UART──► ic.v ──packet decode──► nipu_top ──start──► grid ──► chain ──► network
                                                                    │
                                               compressor4 selects non-zero activations
                                                                    ▼
                                                              mac (a,b,c=acc)
                                                                    │
                                                                    ▼
                                              acc[31:0] accumulates ──► collector ──► UART out
                                                                └──► DDR3 (write/read) ──► host
```

### Module Reference

| File | Module | Purpose |
|------|--------|---------|
| `int/int_mac.sv` | `int_mac` | Runtime-width INT1–16 signed MAC: `acc += a×b`. |
| `float/float_mac.sv` | `float_decode`, `float_mac` | Any-float decode + MAC (runtime `exp_w`, `mant_w`, `has_inf`). |
| `sparse/mac.sv` | `mac` | PE MAC: `cfg` selects INT vs float, sparse-input selected `b`. |
| `sparse/compressor4.sv` | `compressor4` | Select non-zero activations from a 4-vector. |
| `sparse/network.sv` | `network` | Compressor-sparse PE network (4×4 MACs). |
| `levels/chain.sv` | `chain` | Networks wired in series. |
| `levels/grid.sv` | `grid` | Grid of independent chains. |
| `levels/collector.sv` | `collector` | Collects grid results. |
| `independentController/ic.sv` | `ic` | Packet → command controller (write/start/read/config). |
| `memory/bram_buffer.sv` | `bram_buffer` | Dual-port BSRAM scratchpad (host write / compute read). |
| `NIPU_FPGA/src/ddr3_controller.v` | `ddr3_controller` | DDR3 PHY + write/read controller. |
| `nipu_top.sv` | `nipu_top` | Top-level: UART packets, DMA, DDR3 path. |

### Key Parameters

```systemverilog
// independentController/nipu_pkg.sv
localparam int NG  = 1;   // number of grids
localparam int NCH = 1;   // chains per grid
localparam int NW  = 1;   // networks per chain
localparam int NA  = 4;   // activations per compressor

// sparse/mac.sv: runtime precision is set by a cfg register, not a build-time
// parameter. See "Runtime Precision Model" above.
```

---

## Repository Structure

```
NIPU/
├── README.md, SECURITY.md, CONTRIBUTING.md
├── LICENSE-HARDWARE, LICENSE-SOFTWARE
├── independentController/   ic.sv, nipu_pkg.sv (packet format + sizes)
├── levels/                  collector.sv, grid.sv, chain.sv (hierarchy)
├── sparse/                  network.sv, mac.sv, compressor4.sv (PEs)
├── int/                     int_mac.sv (INT1–16 MAC)
├── float/                   float_mac.sv (any-float MAC)
├── uart/                    uart_tx.sv, uart_rx.sv, por_gen.sv
├── memory/                  memory / scratchpad support
├── NIPU_FPGA/               FPGA project: top, DDR3 controller, bitstreams
│   └── src/                 ddr3_controller.v, ddr3_test_top.sv, nipu_top.sv, ...
├── tb/                      testbenches
├── docs/                    DDR3.md, UART.md, nextpnr notes, ...
├── scripts/                 sync_nipu.py, host tooling, test scripts
├── hardware/                hardware assets + CERN-OHL-S license
├── software/                software assets + GPL-3.0 license
├── archive/                 legacy scripts, ModelSim work libs, old Guides/
├── third_party/             reference clones (ddr3-tang-primer-20k)
└── dqs_fuzz/                DQS bitstream fuzzing + open-source routing work
```

---

## Supported Numeric Formats

Because precision is runtime-configurable, NIPU supports a continuous range:

| Format | `exp_w` | `mant_w` | `has_inf` | Notes |
|--------|---------|----------|-----------|-------|
| INT1–INT16 | — | — | — | `int_width` masks the integer path |
| FP8 E4M3 | 4 | 3 | 0 | no Inf, NaN = exp_max/mant_max |
| FP8 E5M2 | 5 | 2 | 1 | Inf at exp_max/mant 0 |
| BF16 | 8 | 7 | 1 | truncated FP32 |
| Custom | any | any | optional | any field layout |

No new MACs are required to add a format — it is a config change.

---

## Hardware

- **Board:** Sipeed Tang Primer 20K (GOWIN GW2A-18C, 20K LUTs, SODIMM, SRAM-based).
- **UART:** M11 TX, T13 RX (LVCMOS33), H11 27 MHz clock (LVCMOS33).
- **DDR3:** bank 4/5, DQ0-15 + DQS0/1, DM0/1 (see `NIPU_FPGA/src/ddr3_pins.cst`).

---

## Toolchain

### GOWIN GUI Flow

Open `NIPU_FPGA/NIPU_FPGA.gprj`, Synthesize → Place & Route → Program.
`scripts/sync_nipu.py` copies RTL sources into the project.

### Open-Source Flow (yosys + nextpnr)

NIPU is actively migrating to a **100% open-source** flow. See
`docs/nextpnr_gowin_ddr3_MATURATION_PLAN.md` for the roadmap and
`docs/nextpnr_gowin_9_FIXES.md` for the nextpnr-gowin fixes already applied.

- **yosys** synthesizes the full DDR3 controller.
- **nextpnr-himbaechel** (Gowin arch) packs, places, and routes — the
  write-path DDR3 routing is proven; the read-path timing is under active
  development.

---

## Quick Start

```bash
# 1. Build + flash via Gowin GUI (NIPU_FPGA.gprj) or the open-source flow.
# 2. Test the memory:
python3 scripts/ddr3_smoke.py          # full address hammer / pattern test
python3 scripts/test_ddr3_direct.py    # single-word write/read
# 3. Talk to the design:
python3 scripts/host.py
```

---

## Simulation

Five testbenches live in `tb/`: `collector_tb`, `compressor4_tb`, `ic_tb`,
`int_mac_tb`, and `network_tb`. The simplest way to run one is the driver
script in `levels/` (defaults to `network_tb`):

```bash
levels/run.do collector_tb     # compile + simulate collector_tb
levels/run.do network_tb       # compile + simulate network_tb
levels/run.do int_mac_tb       # INT1-16 MAC testbench
levels/run.do compressor4_tb   # sparse compressor testbench
levels/run.do ic_tb            # controller packet-decode testbench
```

Or compile manually with ModelSim/Questa:

```bash
vlog -work work independentController/nipu_pkg.sv independentController/ic.sv \
  levels/*.sv sparse/*.sv int/int_mac.sv float/float_mac.sv nipu_top.sv tb/collector_tb.sv
# Open the testbench waveforms and verify pass.
```

---

## DDR3 Memory

NIPU includes a full DDR3 controller (`NIPU_FPGA/src/ddr3_controller.v`) with
write-leveling and read-calibration. The `clean_addr` fix in `nipu_top.sv`
strips the OP bits so reads/writes address the same DDR3 cell. See `docs/DDR3.md`
and `docs/DDR3_BIG_CORRECTION.md`.

`nipu_top.sv` uses a hybrid map: addresses below 32K words live in the
on-chip **BSRAM** scratchpad (`bram_ctrl`), higher addresses go to **DDR3**.
**BSRAM** also holds the MAC operand/result storage (`a_mem`/`b_mem`/`c_reg`
in `sparse/network.sv`). The DMA engine streams 32-word blocks from memory
into the BSRAM operand buffers, runs the MAC array, and writes the 32-word
result back.

The GW2A-18C fits both paths in one bitstream when only row 0 carries the
float MAC (`FLOAT_ROWS=1`): `NIPU_FPGA_both.fs` runs the whole sweep
(21/21 passed), with `cfg[0]` selecting int or float at runtime. The two
split bitstreams remain available:
`NIPU_FPGA/impl/pnr/NIPU_FPGA_int.fs` (IN1–IN16 sweep) and
`NIPU_FPGA/impl/pnr/NIPU_FPGA_float.fs` (FP4–BF16 sweep); run
`scripts/test_formats.py int` / `float` / `all` against the matching one.

Hardware results (Tang Primer 20K): **IN1–IN16 all pass**,
**FP4, FP6, FP8 e4m3, FP8 e5m2, BF16 all pass**, and the combined
bitstream passes all 21. The MAC datapath runs on
a clock enable (6.25 MHz effective) because the float MAC path does not
meet 100 MHz timing. Debugging notes and root causes are in
`docs/HARDWARE_BRINGUP.md`; `scripts/build_nipu.tcl` builds a bitstream.

---

## Status

| Area | Status |
|------|--------|
| INT MAC (runtime width) | ✅ done |
| Float MAC (any format) | ✅ done |
| Compressor-sparse PE network | ✅ done |
| Levels hierarchy (collector/grid/chain) | ✅ done |
| Independent controller (packet protocol) | ✅ done |
| UART TX/RX | ✅ done |
| IN1–IN16 on hardware | ✅ verified |
| FP4/FP6/FP8/BF16 on hardware | ✅ verified |
| DDR3 write/read path | ✅ works on board |
| Open-source routing (write path) | ✅ proven |
| Open-source routing (read path) | ✅ routes + packs (hardware bring-up pending) |
| Scale / silicon | ⬜ future |

---

## Contributing

See `CONTRIBUTING.md`. All hardware contributions are licensed **CERN-OHL-S**;
all software contributions are licensed **GPL-3.0**.

---

## License

| What | License | Obligation |
|------|---------|-----------|
| **Hardware** (`.v`/`.sv`, CST, schematics) | [CERN-OHL-S v2](LICENSE-HARDWARE) | derivative hardware must be released under CERN-OHL-S |
| **Software** (Python, C/C++, host tools) | [GPL-3.0](LICENSE-SOFTWARE) | derivative software must be released under GPL-3.0 |

© NIPU contributors
