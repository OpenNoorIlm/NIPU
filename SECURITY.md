# Security Policy

## Reporting a Vulnerability

This is an open-source research/education project. If you find a security issue
in the hardware or software, please report it privately rather than in a public
issue.

- **Email:** open a private advisory via GitHub (if this repo is hosted there),
  or contact the maintainers directly.
- **Do not** post unpatched vulnerabilities in public issue trackers.

## Supported Versions

Because this is an active research project, only the current `main` branch is
supported. There are no long-term-support releases.

## Scope

Security-relevant areas include:

- **FPGA bitstream integrity** — the design has no external secure-boot. The
  FPGA is configured over JTAG; treat the host connection as trusted.
- **UART protocol** — packet framing, address decoding (`clean_addr` in
  `nipu_top.sv`), and buffer bounds.
- **DDR3 memory** — address bounds and the write/read state machines.
- **Toolchain** — the GOWIN and yosys/nextpnr flows produce bitstreams; review
  any third-party tooling you integrate.

## Known limitations

- No cryptographic boundary; the design is not hardened against an attacker with
  physical access to the JTAG or the host serial link.
- The DDR3 read path and multi-clock timing are under active development (see
  `nextpnr_gowin_ddr3_MATURATION_PLAN.md`).

## Responsible disclosure

We ask for a reasonable disclosure window before publishing. This is a learning
project, so be constructive: include a reproducible description and, if possible,
a suggested fix.
