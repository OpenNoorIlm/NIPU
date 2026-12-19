# Contributing to NIPU

Thank you for contributing! NIPU is an open-source AI accelerator for the Tang
Primer 20K. This project spans **hardware** (Verilog/SystemVerilog) and
**software** (Python, C/C++ tooling), and contributions are welcome in both.

## Code of Conduct

Be respectful and constructive. This is a learning-focused project; clear,
well-explained contributions are valued as much as big ones.

## How to contribute

1. **Fork** the repository and create a feature branch.
2. **Develop** against `main`.
3. **Document** what you changed and why, including test results.
4. **Open a pull request** describing the change and its verification.

## What we're working on

- INT8 / FP8 (E4M3, E5M2) / BF16 MACs and the systolic hierarchy.
- DDR3 memory controller and PHY (`NIPU_FPGA/src/ddr3_controller.v`).
- Open-source flow: yosys + nextpnr for GOWIN (see
  `nextpnr_gowin_ddr3_MATURATION_PLAN.md` and `nextpnr_gowin_9_FIXES.md`).

## Development conventions

### Hardware (Verilog / SystemVerilog)

- Use named port connections and explicit widths.
- Keep each module self-contained and commented for learners.
- Prefer non-destructive / parameterized designs where reasonable.

### Software (Python, C/C++)

- Follow PEP 8 for Python; keep tooling scripts simple and deterministic.
- Nextpnr patches: keep them minimal, reproducible, and upstreamable; include
  a test case.

## Verification

- **Hardware:** simulate with your preferred simulator, and document pass/fail
  on the Tang Primer 20K.
- **Open-source routing:** include the exact yosys + nextpnr command line and
  the resulting `.json`/routing status.

## Licensing

By contributing, you agree that your contributions are released under the same
dual license as the project:

- **Hardware** (`.v` / `.sv`, schematics, board data): **CERN-OHL-S**.
- **Software** (Python, C/C++, build glue): **GPL-3.0**.

Derivative hardware must be released under CERN-OHL-S; derivative software
under GPL-3.0. See `README.md` for details.
