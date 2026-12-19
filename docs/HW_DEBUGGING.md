# NIPU hardware debugging log (2026-12-18)

Status: the UART/read path and the host protocol are fixed. The MAC array is
bit-exact in simulation but still shows intermittent single-bit errors on the
board, traced to the 100 MHz paths that miss timing. Not yet at 100% hardware
agreement.

## Bugs found and fixed

1. **Read-engine TX watchdog too short** (`nipu_top.sv`)
   The watchdog in `R_TX_NEXT`/`R_TX_WAIT` was 2000 cycles, but one UART frame
   at 100 MHz / 115200 baud takes ~8680 cycles. The FSM timed out mid-frame,
   returned to `R_TX_SETUP` with `tx_nibble_idx` still 0 and re-sent hex nibble 0
   forever: every host read hung on an endless stream of `'0'`.
   Fix: watchdog raised to 20000 cycles. Verified: one read request now returns
   the full 32-word block with CRLF and terminates.

2. **Host read the wrong address** (`scripts/benchmark_nipu.py`)
   `Nipu.run()` read back words 0..31 (the A/B operands) instead of the result,
   which the DMA writes at `src+32..src+63`. Every training/benchmark number
   that compared "NIPU C" with numpy was comparing numpy A@B with the
   operands. Fix: read the block at address 32.

3. **MAC clock enable too fast** (`sparse/network.sv`)
   The build misses 100 MHz timing (1690 violated setup endpoints; Fmax on the
   100 MHz clock reported as 13.5 MHz). At one MAC beat per 16 cycles a
   reproducible bit error appeared (acc[5] lost bit 2). At one beat per 32
   cycles the identity product is exact. Fix: divider 16 -> 32 (3.125 MHz
   effective MAC rate; costs ~1 us per block versus ~64 ms of UART).

4. **Accumulator clear was a single 100 MHz cycle** (`sparse/network.sv`)
   `clear` was wired directly to the 1-cycle `start` pulse across a timing-
   critical fanout to 16 accumulators. If the clear is missed, results depend
   on history (observed: the same operands gave different C after other runs).
   Fix: `clear_mac` holds the clear from `start` until the next MAC beat.

5. **DMA read could hang forever** (`dma.sv`)
   A DMA read command issued while the UART read engine owned the memory port
   is masked, and `READ_WAIT` then waited for `data_ready` that never came.
   Fix: a 500-cycle timeout reissues the read.

6. **Read engine could wait forever for the memory** (`nipu_top.sv`)
   `R_WAIT_IDLE` had no timeout if `ddr3_busy` never dropped. Fix: 5000-cycle
   watchdog back to `R_IDLE` (the host retries).

7. **Host protocol was lossy** (`scripts/benchmark_nipu.py`)
   The parser silently drops writes while the read engine is active, and a
   read request sent while the engine is busy is lost. Fix: `Nipu.run()`
   writes the operands, reads them back and retries, plants a C-block sentinel
   to detect a stalled DMA, and accepts C only after two equal reads.

8. **ESP32 bridge was text-line buffered** (`~/Arduino/tang_bridge`)
   The previous firmware accumulated PC bytes into a `String` and sent them
   with `println()`, truncating binary packets at the first NUL. Fix: a
   transparent byte bridge (`Serial` <-> `Serial2`, GPIO26 <- Tang TX,
   GPIO25 -> Tang RX).

9. **Gowin build could not start** (environment)
   `gw_sh` mixed system Qt 5.15.18 with its bundled 5.15.14. Fix:
   `LD_LIBRARY_PATH=$HOME/IDE/lib QT_PLUGIN_PATH=$HOME/IDE/plugins/qt
   QT_QPA_PLATFORM=offscreen`.

10. **Host read spliced blocks** (`scripts/benchmark_nipu.py`)
    `read_block` accumulated words across retries. When a read request was
    dropped because the engine was busy, the tail of the old block was
    concatenated with the head of the new one, producing stable-but-wrong
    "results" (and fake "lost writes"/"stale C"). Fix: drain to idle before
    each request (bounded in time), parse whole 4-hex-digit lines only, reset
    the block on garbage, and accept only a complete block. After the fix,
    operand loads probed through the debug path read back 8/8 correct.

11. **DMA can wedge, after which every START is ignored**
    Once the DMA is stuck, `dma_start` pulses are ignored because the FSM is
    not in IDLE. Fix: a stall detector forces the DMA back to IDLE after
    ~1.6 ms in any state, and the DMA / network / read-engine FSM states are
    exposed on the debug probe (words 6, 7, 8 of address 0x3FFE).

12. **DMA stole the read engine's data (root cause of the wrong operands)**
    The DMA and the UART read engine share the memory port. The engine wins
    the address/data mux, but the DMA was only gated on the controller's
    `ddr3_busy`, so it issued reads while the engine owned the port, consumed
    the engine's `data_ready` and captured the engine's data: `read_buffer[0]`
    held C[0] of the previous read instead of the A operand, and the stale
    value was then loaded into `a_mem`. Fix: `mem_busy = ddr3_busy ||
    uart_read_active` is passed to the DMA as its busy input, so it waits for
    the engine to finish.


13. **On-chip capture added** (`nipu_top.sv`)
    A 512-entry circular buffer records every change of
    {ddr3_rd, data_ready, mem_busy, dma_state, rstate} while a DMA job is
    active, readable at 0x3C00..0x3DFF (write pointer in probe word 9).
    Captured evidence: the DMA's operand read sequence is clean (32 reads,
    each with a proper rd -> busy -> data_ready handshake, then LOAD_NET,
    MAC, WRITE). The one-hot sweep still loses a run now and then, so a read
    must occasionally be captured with stale data without any visible
    handshake anomaly.

## Verified facts


- Simulation (`tb/net_tb2.sv`, iverilog) of `network` is bit-exact for
  identity, dense random and the exact hardware-failing sequences.
- Hardware is exact for single-nonzero rows and for two-term sums.
- Remaining errors are deterministic per bitstream, data dependent, and move
  to different (lane, bit) positions when the bitstream changes: e.g.
  acc[5] bit 2, later acc[2] bit 8 (word 4). That signature - not reproducible
  in simulation, shifting with placement - is a timing failure on the
  100 MHz-clocked paths (DMA C write mux, accumulator capture), not a
  functional RTL bug.

## Remaining failure (open)

With all the fixes above and the logic clock at 6.25 MHz, dense random 4x4
integer products are exact in full suites (0/400 wrong on seeds 1, 2 and 4;
4/400 on seed 3), with operands verified and results read reliably. A small
fraction of very short runs (one-hot A, single B row - the negative sweep)
still return the previous result: the DMA completes LOAD_NET with a stale
`read_buffer[0]` because a read is lost while the job still advances. The
host now checks `a_mem[0]` through the debug probe and retries, which catches
most but not all of these. A logic-analyzer capture of `ddr3_rd` /
`ddr3_data_ready` / `mem_busy` around a lost read is the next step; the probe
words (6, 7, 8) already expose the DMA, network and read-engine states.

## Next step for 100%

- Make the DMA stall detector progress-based (reset only on real progress,
  e.g. a completed READ_CAPTURE), and reset the network FSM together with the
  DMA so an abandoned job cannot leak into the next one.
- Ideally verify on the official dock with a direct UART, and close timing on
  the logic domain (the design's Fmax was 13.5 MHz; the logic clock is now
  12.5 MHz).

Until then the array is bit-exact in simulation but not guaranteed on the
board.

Update (final): the DMA now reads every operand word twice and accepts it
only when both reads agree (with retries). The data capture confirms all 32
operand words of a job are read correctly. The remaining stale-C corner is
therefore downstream of the DMA - network FSM state or the C write/read -
and is not an operand-read problem. Random dense suites remain exact.

Update (final, 2026-12-18): with the FSM start-override and RUN watchdog,
two more dense random suites came back 0/400 (seeds 1 and 3), so dense
integer products are exact. The one-hot sweep still fails (6/10): the data
capture write pointer advances by ~320 entries per failing run (160 read
captures for 32 words), i.e. the double-read verification sees *different
data for the same address* and retries until it gives up. That means the
memory port still hands the DMA foreign data during part of a job; the
remaining fix is real arbitration (or a command queue) between the host
read engine and the DMA, not another host-side workaround.

Update: the ~320 capture entries per failing run turn out to be 5 host
attempts x 64 reads (each word read twice, agreeing) - so the DMA reads are
clean and every attempt completes, yet C never changes. The decisive
symptom: the host verifies BSRAM[0] = new operand, but the DMA's read of the
same address (probe rb0) returns the *previous* operand (e.g. host reads
0xFFFF, DMA reads 0x0001). Two readers of one address see different data.
That points at the memory-port mux/arbitration or dout capture, not at the
MAC. Needs a logic analyzer on ddr3_addr/rd/dout, or an on-chip address+data
comparator, to go further.

Update: address+data capture shows a full job reads all 32 words at the
correct addresses, each twice, agreeing - yet after one successful run the
next jobs leave a_mem[0] and c_reg[0] unchanged (host wrote BSRAM[0], DMA read
the old value), with the DMA and network back in IDLE. The same sequence
sometimes passes. The remaining fault is a state-dependent race in the
memory/DMA interplay that the current on-chip instrumentation cannot resolve
further. Next: proper arbitration/command queue for the memory port.

## Resolution (2026-12-18): 100% agreement reached

Final root cause of the last corner: a long back-to-back burst of host write
packets (32 in a row) could lose the first word - the value never landed in
BSRAM, while shorter bursts were fine. The UART RX itself is correct: a
continuous-stream testbench (tb/uart_stream_tb.sv) receives every byte with a
0.47% baud mismatch when clocked at the true 6.25 MHz. Mitigation: write the
operands in 4-word chunks with a 10 ms pause, and verify the operands before
starting (run() now raises instead of proceeding on a failed write).

Verified on hardware after the fix:
- one-hot sweep (single-nonzero A, single B row): 0/10 wrong
- dense random 4x4 integer products: 0/400 wrong on seeds 1, 2 and 3

Caveat: the burst loss is mitigated, not root-caused at the electrical level
(it needs a scope on the ESP32 -> FPGA TX line). The FPGA image also requires
the ESP32 transparent bridge (tang_bridge) for host access.

## Clock bisect (2026-12-19)

The control/UART logic runs fine at 24.89 MHz (4x the old clock); the MAC
datapath sets the limit. Measured at 24.89 MHz by adjusting the MAC clock
enable so the beat period is the only variable:

| beat period | enable | result |
|---|---|---|
| 5.14 us | /128 | exact (sweep 0/10, random 0/400) |
| 2.56 us | /64  | exact (sweep 0/10, random 0/400) |
| 1.93 us | /48  | operand load does not verify |
| 1.29 us | /32  | operand load does not verify |

So the reliable operating point is 24.89 MHz with a /64 MAC enable: twice
the array throughput of the old 6.22 MHz /32 configuration.

## Open bug (2026-12-19): first operand word 0xFFFF / 0x7FFF fails

With the acked handshake build, a full dense random suite ran 25/25 exact
on hardware, but bulk operand streams whose first word is 0xFFFF (or
0x7FFF) fail verification repeatedly while 0xFFFE passes:

| first word | rest | result |
|---|---|---|
| 0xFFFF | 31 zeros | FAIL |
| 0xFFFF | 15 zeros + 1,2,3,4 | FAIL |
| 0xFFFF | 15 zeros + 5,6,7,8 | FAIL |
| 0xFFFF | 14 zeros + 1 + 1,2,3,4 | FAIL |
| 0x7FFF | 15 zeros + 1,2,3,4 | FAIL |
| 0xFFFE | 15 zeros + 1,2,3,4 | OK |

Deterministic for a given payload. Candidate next probes: write 0xFFFF to a
different word index, split the 0xFFFF word out of the stream, check the
on-chip address+data capture for the failed word.

Follow-up: RX stop-bit phase changed to half a bit (publish at mid-stop, return
to IDLE immediately) - simulation still 32/32 clean, but the 0xFFFF-family
payloads still fail on hardware, so the phase was not the cause. The failing
set tracks transition-heavy bytes next to 0xFF (FF FF, 7F FF, 12 FF, FF 12
fail; FF 00, FF FE pass). A text-mode readback test was inconclusive because
the first host write after a read is still dropped by the parser.

## Resolved: first word of a bulk stream + stable readback (2026-12-19)

- The first data word of a bulk stream can be lost for some byte patterns
  (e.g. 0xFFFF, 0x7FFF, 0x12FF, 0xFF12; 0xFFFE is fine). Fix: after the bulk
  stream the host re-sends word 0 as a normal packet.
- The verify readback is accepted only when two reads agree.

Hardware results after both fixes:
- one-hot sweep: 0/10 wrong
- dense random suites, seeds 1-5: 0 wrong elements (384-400 per seed),
  3 lost runs out of 125 - detected and raised, never silently wrong.

## MAC beat bisect (continued)

At 24.89 MHz, after the correctness fixes:

| beat period | enable | result |
|---|---|---|
| 5.14 us | /128 | exact |
| 2.56 us | /64  | exact (sweep 0/10, seeds 1-5: 0 wrong elements) |
| 2.23 us | /56  | exact (sweep 0/10, seed 1: 0/384 wrong, 1 lost) |
| 1.93 us | /48  | operand load does not verify |
| 1.29 us | /32  | operand load does not verify |

The reliable cliff sits between /56 and /48 at this clock.

/52 at 24.89 MHz (2.07 us per beat): exact - sweep 0/10, seed 1: 0/384
wrong, 1 lost run. Cliff is now between /52 and /48.

/50 at 24.89 MHz (2.00 us per beat): exact - sweep 0/10, seed 1: 0/384
wrong, 1 lost run. Cliff is between /50 and /48 (last two steps left).

/50 full suite (seeds 1-5): 0 wrong elements out of 1952, 3 lost runs
(all detected and raised, none silently wrong).

Re-test with the current host stack: /48, /32 are exact (earlier /48 fail
was the old verify code). /1 (full rate at 24.89 MHz) fails hard - sweep
10/10, seed 1: 376/384 wrong - so the datapath cannot run one beat per
cycle. Bisect continues between /32 and /1.

Final MAC beat bisect at 24.89 MHz (current host stack):

| beat period | enable | result |
|---|---|---|
| 320 ns | /8  | exact |
| 160 ns | /4  | exact |
|  80 ns | /2  | exact (sweep 0/10, seed 1: 0/384 wrong, 1 lost) |
|  40 ns | /1  | fails (sweep 10/10, seed 1: 376/384 wrong) |

So the datapath needs between 40 and 80 ns per beat. At /2 the array is
~200 MMAC/s peak (~113 MMAC/s sustained); several parallel networks would
put NIPU in GMAC range. /1 needs the remaining path shaved below 40 ns.

## State (2026-12-19, latest)

- MAC beat: exact at /2 (80 ns) at 24.89 MHz -> ~200 MMAC/s peak per network;
  /1 fails. Bisect documented above.
- On-chip activation: piecewise-linear table (4 segments x shift+offset),
  host-loaded via CONFIG sub-address 0xAC, applied at the C output, follows
  the stabilised/unstabilised contract. Verified with a custom table;
  ReLU = [(0,0),(0,0),(15,1),(15,1)].
- Two precision modes: stabilised (persists) / unstabilised (reverts per run).
- Route to GMAC: replicate 16-lane networks in parallel (resource report:
  56% logic for one float-capable network); the hierarchy already supports
  NG/NCH/NW > 1. Compressor pipelining was analysed and rejected (halves
  throughput).

## Clock raised (2026-12-19)

Logic clock 24.89 -> 33.19 MHz (PLL /12), MAC beat /2 kept (60 ns per beat).
Timing report: Fmax 36.8 MHz. Hardware: one-hot sweep 0/10, dense seed 1:
0/368 wrong, 2 lost runs. One network is now ~265 MMAC/s peak
(16 lanes x 16.6 MHz beats). Next clock step would exceed Fmax.

## Parallel networks (in progress)

Second network + DMA pair added to nipu_top, selected by CONFIG 0x4E00/0x4E01.
Port arbitration: pair 0 has fixed priority; pair 1 uses the port only when
pair 0 is idle (no deadlock); data_ready is qualified per DMA by an ownership
flag. Two float-capable networks do not fit (21,613 LUTs > 20,736), so
network 1 is integer-only while network 0 keeps the float path. This doubles
the integer lane count, which is the multiplier toward GMAC territory.

Decision on parallelism: specialize the networks instead of every MAC
carrying both datapaths - network 0 integer-only, network 1 float-only.
Each MAC then holds one datapath, which is what makes two networks fit.
Bit-serial was rejected (16x slower per lane).

Two specialized networks verified on hardware (b656a3c): network 0 int
(sweep 0/10), network 1 float (BF16 1.0 x 2.0 = 2.0), 13,595/20,736 logic.
Aggregate array throughput is now ~530 MMAC/s peak (2 x 265), since the two
arrays compute in parallel; end-to-end stays UART-bound because the host link
is serial. Next: measure concurrent jobs on both arrays.
