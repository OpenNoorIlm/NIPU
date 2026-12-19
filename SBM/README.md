# SBM - Super Bandwidth Memory (chip target)

The tape-out memory subsystem for NIPU. Designed around NIPU's access
pattern (tiled, block-structured, sparse-A) instead of following HBM
standards, using standard DRAM interfaces underneath.

## Target

| spec | value |
|---|---|
| capacity | 120 GB |
| bandwidth | 2 TB/s |
| full memory pass | 60 ms |

## Lane math (2 TB/s)

| lane rate | GB/s per lane | lanes |
|---|---|---|
| 8 Gbps  | 1.0 | 2048 |
| 16 Gbps | 2.0 | 1000 |
| 25 Gbps | 3.125 | 640 |

So 2 TB/s is roughly a 2000-bit interface at 8 Gbps DDR, or 1000 SERDES
lanes at 16 Gbps - HBM3e-class stacked DRAM with a very wide PHY.

## Why it is sized this way

2 TB/s = 1 T operand words/s (16-bit), which feeds ~500 GMAC/s of array
work (2 operand words per MAC). The BSRAM cache sits in front of SBM to
absorb latency, so SBM only needs to sustain the average operand stream.

The FPGA prototype (`NIPUChip/SBM`) implements the same controller at the
board's scale (100 lanes x 16 Gbps modeled; 1.6 GB/s DDR3 + BSRAM physically)
so the architecture, protocol and cache policy are verified before silicon.

## Non-goals

Fabricating a custom DRAM die - SBM uses standard stacked DRAM parts and a
custom controller/interface.
