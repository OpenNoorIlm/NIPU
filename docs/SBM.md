# SBM - Super Bandwidth Memory (NIPU memory architecture)

Status: design draft. This is the memory architecture for NIPU, intended to be
implemented as an RTL controller and prototyped on the Tang Primer 20K's
128 MB DDR3 + on-chip BSRAM. It does not assume HBM; it is shaped around what
NIPU actually does.

## What NIPU actually does with memory (measured)

- Operand loads: one bulk stream per job, 32 x 16-bit words (A then B),
  written to BSRAM and copied by the DMA into the network's local operand
  memories.
- Result reads: one 32-word block per job, 32-bit accumulators packed as
  16-bit halves.
- Tiled runs: many A/B tiles resident at 64-word spacing, each run started by
  index with no host traffic in between.
- Debug windows: probe words, state/data captures, activation table.
- Sparse A: rows are compressed on the fly, so the memory traffic is dense
  anyway (B is dense, A is small).

So the traffic is: bursty, block-structured, small working sets reused many
times, and latency-insensitive per block but sensitive in aggregate.

## Architecture

    host link (serial, binary protocol, checksummed)
        |
    command queue  ->  DMA  ->  near-network operand memory (BSRAM)
        |                        |
    read engine  <----------  result memory (BSRAM)
        |
    tile table (address ranges -> tile descriptors)
        |
    DDR3 backing store (weights, activations, C blocks)

Principles:

1. Near-network memory first: operands live next to the MAC array; the DMA
   refills tiles, never single words.
2. Explicit control: the host issues CLEAR / LOAD / RUN / READ; hardware does
   exactly that, no hidden retries or resets.
3. One port, explicit ownership: every memory transaction has a single owner
   (host write, DMA, read engine) and data is only consumed by its owner
   (acked handshake).
4. Binary + checksummed transfers: no ASCII framing, a CRC per bulk packet so
   corruption is rejected and retried rather than silently used.
5. Tiles are the unit of scheduling: a tile descriptor is {base, count,
   precision, activation, mode}, so one command runs a whole tile.

## Bandwidth budget

| link | bytes/s | a 128-byte job |
|---|---|---|
| 2-wire UART 115200 | 11.5 k | ~11 ms |
| 10 MB/s parallel link | 10 M | 13 us |
| on-chip BSRAM at 33 MHz | ~66 M words/s | sub-us |

The UART is the current limit; the SBM design keeps the interface abstract so
a parallel host link (more pins) or on-chip orchestration can replace it
without changing the NIPU-side protocol.

## Prototype plan (on the Tang)

1. Implement the tile table + checksummed bulk protocol in RTL.
2. Move C blocks to DDR3 for large models (the controller already exists).
3. Measure: bytes per job, effective MAC/s, and error rate.
4. Keep the host API stable so a parallel link is a drop-in later.

## Non-goals

- Fabricating a custom DRAM die (requires a memory fab and millions of
  dollars in masks). The design targets standard DDR3/DDR4/LPDDR parts and
  on-chip SRAM.
