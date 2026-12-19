# DQS Portmap — from bitstream fuzzing (GW2A-18C)

Method: 19 identical DQS designs, each differing in exactly ONE DQS port
connection. Compared each .fs against the all-defaults baseline (test_01).
The differing bitstream bytes in the early config region are the port's
fuses. (Byte tail = CRC/checksum noise, ignored.)

## Three fuse groups

1. **cfg128/cfg13f** (offset 0x128 and its mirror 0x13f):
   Input/phase-control multiplexer code. Two identical copies = the two
   DQS lane halves (read-phase / write-phase in X4 mode).

2. **clk208** (offset 0x208): shared derived-clock / DLL-step clock wiring.
   Re-times when any control or data input changes. Reset does not touch it.

3. **out206** (offset 0x206): DQS output strobe enable. Toggles only for
   output-driver ports (DQSW270, RBURST, RPOINT, RVALID, WPOINT).

## Port -> fuse code map (value at cfg128; baseline = 0x31)

| port            | cfg128 | clk208 | out206 |
|-----------------|--------|--------|--------|
| (baseline)      | 0x31   | 0x32   | 0x34   |
| in_RESET        | 0x31   | 0x32   | 0x34   |
| in_PCLK         | 0x31   | 0x34   | 0x34   |
| in_FCLK         | 0x31   | 0x34   | 0x34   |
| in_HOLD         | 0x32   | 0x33   | 0x34   |
| in_WMOVE        | 0x32   | 0x34   | 0x34   |
| in_WSTEP        | 0x32   | 0x34   | 0x34   |
| in_WLOADN       | 0x34   | 0x33   | 0x34   |
| in_RMOVE        | 0x36   | 0x33   | 0x34   |
| in_RCLKSEL      | 0x36   | 0x35   | 0x34   |
| in_READ         | 0x38   | 0x35   | 0x34   |
| in_RLOADN       | 0x39   | 0x33   | 0x34   |
| out_DQSR90      | 0x31   | 0x35   | 0x34   |
| out_DQSW0       | 0x31   | 0x35   | 0x34   |
| out_DQSW270     | 0x31   | 0x30   | 0x35   |
| out_RBURST      | 0x31   | 0x30   | 0x35   |
| out_WPOINT      | 0x34   | 0x30   | 0x35   |
| out_RPOINT      | 0x34   | 0x30   | 0x35   |
| out_RVALID      | 0x31   | 0x31   | 0x35   |

## Meaning

- **Control inputs** (HOLD, WMOVE, WSTEP, WLOADN, RMOVE, RCLKSEL, READ,
  RLOADN) each set a distinct phase-mux code in cfg128/cfg13f. These are the
  DQS delay/phase adjustment fuses.
- **Clock inputs** (PCLK, FCLK) change only clk208 — they drive the global
  clock tree, no per-lane mux code.
- **Output strobes** (DQSW270, RBURST, RPOINT, WPOINT, RVALID) all flip
  out206 (output-enable), and several also drive clk208.
- **RESET** is the only port that changes nothing in these three bytes —
  it resets the primitive without reconfiguring phase or clock routing.

This is the physical layout of the DQS IOB config bits on GW2A-18C.
