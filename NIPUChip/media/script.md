# NIPU Explainer Video - Script

**Format:** two-part, chaptered explainer
**Part 1:** What NIPU is, who built it, how it works (target ~15 min)
**Part 2:** File-by-file, line-by-line walkthrough (target ~15-25 min)
**Total minimum:** 30 minutes

Every chapter has a Visual note and the Narration text (spoken by TTS).

---

# PART 1 - WHAT NIPU IS AND HOW IT WORKS

## Chapter 1.1 - Opening

**Visual:** Title card. "NIPU - Neural Intelligence Processing Unit" over a dark
flat-illustration chip. Small caption: "by OpenNoorIlm". A single MAC block
pulses.

**Narration:**
Welcome to NIPU, the Neural Intelligence Processing Unit. NIPU is an open
source AI accelerator, designed and built by OpenNoorIlm. Its whole idea fits
in one sentence: one multiply-accumulate engine that can run every numeric
precision, from one-bit integers all the way to sixteen-bit floats and BF16,
without adding more multipliers. This video has two parts. In the first part I
will explain what NIPU is, who made it, and how it works. In the second part I
will walk through the source files one by one, and explain what each part of
each file does. Let's start.

## Chapter 1.2 - The problem with fixed precision

**Visual:** Two panels. Left: a row of identical fixed-precision MACs labelled
"INT8 only", "FP16 only", each with a red X for the other format. Right: one
NIPU MAC with a dial labelled "cfg" that rotates through INT1..INT16, FP4,
FP6, FP8, BF16.

**Narration:**
Traditional accelerators are built for one precision. An INT8 engine cannot
run BF16. A BF16 engine wastes silicon when the model only needs four-bit
weights. In the real world, one neural network mixes precisions: attention
layers might want FP8, while the embedding table is fine with INT4. The usual
answer is to put several different MAC arrays on the chip, and pay for all of
them all of the time. NIPU takes a different route. It has one reconfigurable
MAC, and a configuration register tells it what numbers it is working with at
runtime. Change the register, and the same hardware changes precision, in one
clock. That is the core promise: one MAC, every precision.

## Chapter 1.3 - Who is OpenNoorIlm

**Visual:** Flat 2D illustration: an open-source logo motif (gear + chip),
text "OpenNoorIlm", and license badges "CERN-OHL-S 2.0 (hardware)" and
"GPL-3.0 (software)".

**Narration:**
OpenNoorIlm is the open-source organisation that builds NIPU. The project is
fully open: the hardware description is released under CERN OHL S version two,
and the software and scripts under the GPL version three. That means you can
study the RTL, simulate it, build your own bitstream, and manufacture derived
hardware, as long as derivatives stay open under the same terms. The main
target board is the Tang Primer 20K, which carries a Gowin GW2A-18C FPGA.
Everything you'll see in this video runs on that board.

## Chapter 1.4 - The numeric formats

**Visual:** A table appears row by row: IN1..IN16, FP4 e2m1, FP6 e3m2,
FP8 e4m3, FP8 e5m2, BF16. Each row shows the bit layout: sign, exponent,
mantissa. For floats, the exponent and mantissa fields are highlighted.

**Narration:**
NIPU's integer mode supports any width from one to sixteen bits, signed. The
value is interpreted in two's complement: a mask keeps the low bits, and the
top kept bit is copied into the sign extension. Float mode is fully
parameterised too: you tell it how many exponent bits, how many mantissa bits,
and whether the format has infinities. That single description covers FP4 with
two exponent and one mantissa bit, FP6, FP8 in both e4m3 and e5m2 flavours,
BF16 with its eight-bit exponent, and even custom formats you invent yourself.
The format lives in the cfg register: bit zero selects int or float, bits four
to one carry the integer width, and the higher fields carry exponent width,
mantissa width and the infinity flag.

## Chapter 1.5 - Architecture overview

**Visual:** Block diagram builds up: host UART on the left, packet parser,
memory (BSRAM + DDR3), DMA engine, network (compressor + 4x4 MAC array),
UART read-out engine. Arrows animate data flow.

**Narration:**
Here is the architecture. On the left, a host talks to NIPU over a simple
serial UART. The packet parser understands four operations: write a word,
read a block, start a computation, and configure precision. Writes and reads
land in the memory system, which is hybrid: the first thirty-two thousand
words live in fast on-chip block RAM, and anything above that goes to the
external DDR3 SDRAM. When the host sends a start command with an address, the
direct memory access engine, the DMA, streams thirty-two words from memory:
sixteen A operands and sixteen B operands. Those go into the operand buffers
inside the network. The compressor then finds the non-zero A values, and feeds
them to a four by four array of MAC units. Each MAC multiplies the A value by
the matching B value and accumulates. Finally the DMA writes the thirty-two
word result block back to memory, and the host can read it out over UART.

## Chapter 1.6 - Memory: BSRAM and DDR3

**Visual:** Memory map bar: 0..32K words "BSRAM scratchpad" in green, above
"32K" "DDR3 SDRAM" in blue. Address bits diagram: bit 17:16 = operation,
clean address strips them.

**Narration:**
Two memory technologies are used together. Block RAM, BSRAM, is fast, on-chip
and needs no calibration, so it serves the low address space. DDR3 SDRAM is
large and cheap per bit but external, with a full controller that does write
levelling and read calibration. The top bit of the address decides which one
answers. There is one subtlety worth knowing: the host address carries the
operation in bits seventeen and sixteen, so the hardware strips those bits
before using the address. That way, a write and a later read of the same
logical address really touch the same memory cell. This exact bug, a read that
went to a different cell than the write, was one of the first things fixed in
NIPU's bring-up.

## Chapter 1.7 - Sparse execution: the compressor

**Visual:** A vector of four values enters a compressor block: 0, 7, 0, 3.
The zeros fade out, and the non-zeros stream out one per cycle with their
indices. A MAC consumes them.

**Narration:**
Neural network operands are full of zeros, especially after pruning and with
low-bit formats. NIPU exploits that in the compressor. When a row of four A
values is loaded, the compressor records which of them are non-zero, then
presents them one at a time, together with their index. The MAC array uses
that index to pick the right B value. A zero A value contributes nothing to
the dot product, so skipping it costs no accuracy at all, and saves cycles.
Critically, the compressor also tells the control logic when it has drained,
so the network knows exactly when the dot product is complete.

## Chapter 1.8 - The MAC and accumulation

**Visual:** Zoom into one MAC: a_val, selected B, cfg -> int or float engine
-> acc register. A pipeline diagram: compressor valid -> acc update.

**Narration:**
Each MAC is small: a multiplexer chooses which of the four B values belongs to
the current A index, a precision engine computes the product plus the running
sum, and an accumulator register stores the result. The accumulator is cleared at the beginning of a run,
and updated every time the compressor presents a valid A value. The precision
engine is where the magic is. For integers it masks and sign-extends both
operands, multiplies, adds the accumulator, and wraps at thirty-two bits. For
floats it decodes both operands, multiplies significands, aligns exponents,
adds, normalises, rounds and re-encodes. Same accumulator, same interface,
completely different arithmetic, chosen by cfg.

## Chapter 1.9 - What was verified on hardware

**Visual:** A results table: IN1..IN16 all green, FP4/FP6/FP8/BF16 all green.
"21/21 passed" stamp. Bullet list of the bugs found: DMA operand index,
uninitialised BSRAM, int_width initialisation, timing.

**Narration:**
NIPU has been run on real silicon, on the GW2A-18C. The integer sweep checks
every width from one to sixteen bits, and the float sweep checks FP4, FP6,
FP8 e4m3, FP8 e5m2 and BF16. All twenty-one cases pass. Getting there uncovered
some genuinely subtle bugs, and they are worth mentioning because they are the
kind of thing you only find on hardware. The DMA loaded only one operand
because an index was not reset. The BSRAM operand buffers had no reset, so
uninitialised entries poisoned simulation. A declared-and-initialised signal
in the MAC was not a continuous assignment, so the integer mask was zero on
the FPGA even though simulation looked fine. And the float MAC path is so deep
that it cannot meet a hundred megahertz timing, so the MAC datapath now runs
on a divided clock enable while every interface stays at full speed.

## Chapter 1.10 - Part 1 wrap-up

**Visual:** Recap card with three bullets: "one MAC, every precision",
"open source by OpenNoorIlm", "verified on GW2A-18C". A "Part 2" title
approaches.

**Narration:**
So that is NIPU in fifteen minutes: an open source, runtime-reconfigurable
sparse MAC array, built by OpenNoorIlm, verified on real hardware. In part
two, we open the source tree and go file by file. For each file I will explain
what it is for, and what each block of lines does. If you are reading along,
the source now also carries line-level comments for every statement.

## Chapter 1.11 - The host packet protocol

**Visual:** Packet byte layout: sync 0xAA, four address bytes, two data bytes.
Bits 17:16 highlighted as the op field with WRITE / START / READ / CONFIG labels.

**Narration:**
Let's look at how the host talks to NIPU. Every command is a fixed seven-byte packet. One sync byte, zero x A A, marks the beginning. Then four address bytes, most significant first, then two data bytes. The operation lives in bits seventeen and sixteen of the address: zero means write a word, one means start a computation at that address, two means read a block, and three means configure precision. The remaining address bits select the memory location, after the hardware strips the operation field. That single design - operation encoded in the address - means the host needs no separate command line, no handshake, and no state machine beyond waiting for the reply. Writes are acknowledged by silence; reads stream back thirty-two words as four hex digits each. It is deliberately modest, because the interesting work is inside the chip, not in the wire protocol.

## Chapter 1.12 - Sparse math: what skipping zeros means

**Visual:** A dot product 4x4 with one row of zeros crossed out; the cycle count drops from 16 to 12.

**Narration:**
Sparsity sounds like a buzzword, but the arithmetic is simple. A dot product multiplies each A value by its B partner and adds up the results. If an A value is zero, its product is zero, no matter what B is. So the compressor throws zero A values away before the multiplier sees them, and hands over only the non-zero values, with their original index so the right B value is still chosen. A row of four values that contains two zeros costs two multiply cycles instead of four. In real neural networks, pruned weights and low-bit formats make many values zero, so the savings are often large. And crucially, this is exact: we skipped only multiplications whose result was provably zero. No accuracy is lost, no approximation is made.

## Chapter 1.13 - Integer arithmetic in the MAC

**Visual:** A 16-bit operand split: width mask in teal, sign extension in red; then the 32-bit product and accumulator.

**Narration:**
The integer engine is a compact piece of bit arithmetic. It builds a mask with as many ones as the configured width. The sign bit is the top bit inside that mask, and the sign mask is everything outside it, filled with copies of the sign bit. The effective operand is the masked value or-ed with the sign mask - a two's complement sign extension done in two operations. Both operands are widened to thirty-two bits, multiplied as signed numbers, added to the thirty-two bit accumulator, and truncated back to thirty-two bits. Truncation means overflow wraps around, which is the standard and predictable behaviour of an integer accumulator. One subtlety: the width field is only four bits, so width sixteen is encoded as zero, and the hardware maps zero back to sixteen.

## Chapter 1.14 - Floating point arithmetic in the MAC

**Visual:** Pipeline: decode, multiply, align, normalise, round, encode. Special cases (NaN/inf/zero) branch off at the side.

**Narration:**
The float engine is where most of the complexity lives. It decodes each operand into sign, unbiased exponent and an eight-bit significand, with the hidden leading one restored. The product of two significands is sixteen bits, and the exponent is the sum. Then the accumulator is aligned: the larger exponent wins, and both mantissas are shifted right to match, sign extended, and added. The sum is normalised by finding its highest set bit and shifting so the leading one sits in a fixed place, rounding to nearest as it goes. Overflow bumps the exponent once more. Finally the result is re-encoded for the configured format: re-bias the exponent, round the mantissa to the target width, detect overflow and underflow, and emit the special patterns for NaN, infinity and zero. Every step is parameterised by the exponent and mantissa widths, which is why one engine covers FP4 through BF16.

## Chapter 1.15 - DDR3 in NIPU

**Visual:** DDR3 chip next to the FPGA; command/address lines, DQ data bus, DQS strobes; a calibration sweep.

**Narration:**
For larger memories, NIPU drives an external DDR3 chip. The controller handles the full protocol: bank and row activation, column commands, refresh, and the bidirectional data bus with its strobe signals. Two calibration steps make it reliable on real hardware. Write levelling finds the delay at which the memory chip samples the strobe correctly, and read calibration sweeps the clock phase until the captured data is stable. That is why the first access after reset is gated: a write issued before calibration would be silently dropped. In the current design the low address space is served by on-chip block RAM, which needs no calibration, while DDR3 handles the bulk storage above it. Both controllers sit side by side behind one address multiplexer, so the DMA does not need to know which memory answered.

## Chapter 1.16 - Building and testing NIPU

**Visual:** Flow: sync sources, Gowin synthesis, place and route, bitstream; then the Python test script over UART.

**Narration:**
The build flow is honest open source. A sync script copies the canonical sources into the Gowin project tree, the Gowin toolchain synthesises, places and routes, and produces a bitstream. A single Tcl script drives the whole thing so a clean build is one command. Then the testing loop: a Python script opens the serial port, sends configuration, operands and a start command, reads back the result block, and compares it against the expected value for every format. That is how the twenty-one-format sweep runs - automatically, over the same UART the host uses. When something fails, the same script can read internal debug probes exposed at a reserved address, which is how the accumulator bug was found without a logic analyser.

## Chapter 1.17 - Simulation and hardware bring-up

**Visual:** Split screen: Questa waveform on one side, the FPGA board on the other, an arrow labelled "same RTL".

**Narration:**
Every bug in this project followed the same rhythm. Simulation first: a small testbench for the exact hardware path, often the DMA, the memory model and the network together. When the board disagreed with the RTL, the testbench was extended until it reproduced the failure. Then the fix was made and proved in simulation, rebuilt, and confirmed on hardware. Three bugs stand out. A DMA index that was not reset loaded only one operand. A signal declared with an initialiser instead of a continuous assignment powered up as zero on the FPGA. And the float MAC path was so deep that it could not meet timing at one hundred megahertz, so the MAC datapath now advances on a divided clock enable. None of these would have been found by staring at the code - they needed the loop between simulation and silicon.

## Chapter 1.18 - What comes next

**Visual:** Roadmap card: more rows, more formats, bigger networks, tooling.

**Narration:**
NIPU today is a working proof: one reconfigurable MAC array, sparse execution, a hybrid memory system, and verified integer and float formats on a real FPGA. What comes next is scale: more MAC rows, larger operand memories, and feeding the hierarchy of collectors, grids and chains that the levels directory already describes. The design is open, the bitstreams are reproducible, and the test scripts run on any board you build. That is the point of open hardware: you can pick it up, change it, and prove it on silicon yourself.

---

# PART 2 - FILE BY FILE, LINE BY LINE

## Chapter 2.1 - The package: nipu_pkg.sv

**Visual:** File card "independentController/nipu_pkg.sv". Lines highlight
one by one as they are explained.

**Narration:**
We begin with nipu_pkg dot s v. A package is SystemVerilog's way of sharing
constants and types across modules. This file defines the operation codes that
the UART protocol uses: write is zero, start is one in the high field, read is
two, and configure is three. It also defines helper functions, like converting
a nibble to an ASCII hex character, which the read-out engine uses to print
memory words as four hex digits. Because everything imports this package, the
host protocol and the FPGA agree on one set of numbers.

## Chapter 2.2 - The top level: nipu_top.sv, part one

**Visual:** File card "nipu_top.sv" with the port list highlighted, then the
clocking section: PLL, BUFGs, reset counter.

**Narration:**
nipu_top is the whole system: the pins, the clocking, the memory mux, the
parser, the DMA, the network, and the read-out engine. Look at the ports: the
raw clock input, UART receive and transmit pins, and the DDR3 pin groups -
address, bank, command lines, clock and clock-enable, data mask, the sixteen
data lines and the data strobes, which are bidirectional because DDR3 shares
them between reads and writes. Inside, a phase-locked loop generates the
clocks: four hundred megahertz for the DDR3 interface, a ninety-degree shifted
version for the strobe timing, and one hundred megahertz for the logic. Each
one goes through a global buffer, because without the global clock network the
DDR3 strobe timing is unreliable. A reset counter holds the design in reset for
one hundred thousand cycles after the PLL locks, so nothing starts before the
clocks are stable.

## Chapter 2.3 - nipu_top.sv, part two: the memory mux

**Visual:** Highlight the sel_bram lines, the BSRAM instance, the DDR3
instance, the DMA, the network, and the parser case statement.

**Narration:**
The hybrid memory mux is four lines of housekeeping. The selection signal is
true when the top address bits are zero, meaning the address is below thirty-two thousand words.
The read and write strobes are routed to the BSRAM only when that signal is
true, and the DDR3 controller receives them only when it is false. The
read-data, ready and busy signals are multiplexed back the same way, so the
DMA never needs to know which memory answered. Next comes the DMA instance,
wiring the memory bus on one side and the network handshake on the other. The
network instance carries the two parameters that select which MAC engines are
built: use_float and int_enable, plus float_rows, which says how many rows get
the float engine. And then the packet parser: a small state machine that reads
a sync byte, four address bytes and two data bytes, then decodes the operation
from bits seventeen and sixteen. Write and start are gated until the DDR3 is
calibrated, or until the address is provably in the BSRAM region, so early
commands cannot be silently dropped.

## Chapter 2.4 - nipu_top.sv, part three: read-out and debug probe

**Visual:** Highlight the read engine FSM states and the debug mux.

**Narration:**
The read engine is a second state machine that serves host reads. It requests
one word, waits for the memory to report busy, waits for data-ready, then
waits thirty cycles before capturing. Why thirty? Because data-ready marks the
command slot, not the arrived data; the DDR3 burst lands around twenty-two
cycles later. Capturing too early was exactly the bug that made reads return
shifted garbage. Captured words go into a thirty-two word buffer, then out over
UART as four hex digits per word. Finally, the debug probe: if the host reads
address zero x three f f e, the transmit stage sends internal signals instead of
memory - the first operand, the first weight, both halves of the first
accumulator, the DMA's first read word and the configuration register. That
single feature is what made it possible to debug the MAC on the board without
a logic analyser.

## Chapter 2.5 - The DMA: dma.sv

**Visual:** File card "dma.sv", FSM states highlighted in order.

**Narration:**
dma dot s v moves data. It is a nine-state machine. Idle waits for a start
pulse and clears the index. Read request asks memory for the word at source
address plus index, but only when the bus is not busy. Read wait watches for
data-ready. Read capture counts thirty cycles, stores the word in a thirty-two
entry buffer, and either advances to the next word or, after the thirty-second,
resets the index and moves on. That reset is important: without it the load
phase started at index thirty-one and wrote exactly one operand into the
network. Load net then walks the buffer: indices zero to fifteen go to the A
operand memory, sixteen to thirty-one go to B, each with a one-cycle write
strobe. Mac start pulses the network, mac wait blocks until the network says
done, and write request streams the fifty-two-bit result back to memory,
sixteen bits at a time, at source address plus thirty-two plus index. Done
raises the done flag and returns to idle.

## Chapter 2.6 - The network: sparse/network.sv

**Visual:** File card "sparse/network.sv". Highlights: operand memories,
generate loop over compressors, generate loop over 4x4 MACs, C packing,
clock-enable divider, FSM.

**Narration:**
network dot s v is the compute core. It holds two small operand memories, A
and B, sixteen words each, and the array of accumulator registers C. Both
operand memories reset to zero, so no unknown value can leak into the
arithmetic. Four compressors are generated in a loop, one per row, each fed
four A values. Then a nested generate loop builds the four by four MAC grid:
row index selects the compressor for A, column index selects which B words
this MAC sees, and the accumulator port connects each MAC to its slot in C.
Notice the parameter expression on each MAC: a row uses the float engine when
use_float is set and the row number is below float_rows; otherwise it gets the
integer engine when int_enable is set, or the integer engine as a fallback in
a float-only build. The C packing loop flattens the sixteen thirty-two-bit
accumulators into one five-hundred-twelve-bit vector for the DMA. Then come the
control pieces: a divider generates the clock enable that advances the MAC
datapath once every sixteen cycles - that is the timing fix - and the small
five-state machine loads, runs, latches and signals done. It also latches the
one-cycle start pulse until the next enabled cycle, so a start can never be
lost.

## Chapter 2.7 - The compressor: sparse/compressor4.sv

**Visual:** File card "sparse/compressor4.sv": val_held, pending, active,
out_valid priority mux, done.

**Narration:**
compressor four dot s v is about forty lines and does one job: turn four
values into a stream of non-zeros. val_held stores the four loaded values.
pending is a four-bit mask of which of them are non-zero, computed on load.
active says the compressor is draining. The clock enable gates every update, so
it advances in step with the MAC. The combinational block at the bottom is a
priority encoder: it outputs the lowest pending index, its value, and a valid
flag. Each cycle the MAC consumes one, and that pending bit is cleared. When
pending reaches zero, active clears, and done - which is simply not active -
tells the network the row is finished. The reset on pending and active matters:
without it, unknown values could keep a bit pending forever, which is exactly
what froze the simulation.

## Chapter 2.8 - The MAC: sparse/mac.sv

**Visual:** File card "sparse/mac.sv": selected_b case, cfg field extraction,
generate int/float engines, output mux, acc register.

**Narration:**
mac dot s v is the reconfigurable multiply-accumulate cell. First it selects
the B operand: the index from the compressor drives a four-way case. Then it
slices the configuration: integer width from bits four to one, exponent width,
mantissa width and the infinity flag from the higher fields. The int_width wire
deserves a comment: it was originally declared as a logic with an initialiser.
In SystemVerilog that is a one-time initialisation, not a continuous
assignment. On the FPGA it powered up as zero, the mask became zero, and every
result was zero. Simulation did not catch it because the configuration happened
to be correct at time zero. It is now a wire, and zero is mapped to sixteen so
that the four-bit field can encode the full range. Below that, a generate block
instantiates the integer engine, the float engine, or both, and a mux chooses
between them by cfg bit zero. Finally the accumulator register: reset to zero,
cleared on start, and updated on an enabled cycle when the compressor has a
valid value.

## Chapter 2.9 - The integer engine: int/int_mac.sv

**Visual:** File card "int/int_mac.sv": mask, sign mask, effective operands,
32-bit sign extension, multiply, add, truncate.

**Narration:**
int_mac is pure combinational arithmetic. It builds a mask of int_width ones.
The sign bit of each operand is the top bit inside that mask. The sign mask is
everything outside the mask, filled with that sign bit. The effective operand
is the masked value OR'd with the sign mask - a compact sign extension. Both
operands are then extended to thirty-two bits by replicating bit fifteen, so
the multiplier sees full-width signed numbers, multiplied, added to the
accumulator, and truncated back to thirty-two bits. Truncation means overflow
wraps, which is the standard, predictable behaviour for an integer
accumulator.

## Chapter 2.10 - The float engine: float/float_mac.sv, part one

**Visual:** File card "float/float_mac.sv": float_decode fields, then the
product section.

**Narration:**
float_mac is the largest arithmetic file. It starts with a decoder, used three
times - for A, B and the accumulator. The decoder computes the maximum exponent
field, the maximum mantissa field and the bias - which is half of the maximum
exponent minus two - then splits the input into sign, exponent and mantissa,
left-aligning the mantissa to eight bits. If the exponent field is all ones, it
is either infinity or NaN, depending on the mantissa and on whether the format
reserves infinities. A zero exponent means subnormal or zero. Everything else
is a normal number: exponent minus bias, with a hidden leading one in the
mantissa. In the product section, a subnormal input is treated as effectively
zero, the exponents are added, the eight-bit significands are multiplied into
sixteen bits, and the result is shifted depending on whether the product
overflowed into bit fifteen. Special cases are handled explicitly: NaN,
infinity and zero each have their own flags.

## Chapter 2.11 - float_mac.sv, part two: align, normalise, round, encode

**Visual:** Highlight max_exp, shift_p, signed aligns, signed_sum, lead_pos
loop, norm_shift, rounding, encode.

**Narration:**
Now the accumulator is folded in. The larger exponent wins, and both the
product and the accumulator mantissas are shifted right to match it, sign
extended, then added as two's complement numbers. If either is more than
twenty bits away it is treated as negligible. The sum's magnitude is
normalised by finding its highest set bit - that is the small loop at the
bottom - and shifting so that the leading one sits at bit seven. While
shifting right, a round-to-nearest bit is added, and an overflow bit is
handled by shifting once more and bumping the exponent. Finally the encoder
packs the result: it re-biases the exponent, rounds the mantissa to the target
width, detects overflow and underflow, and emits the special encodings for
NaN, infinity and zero. The last line simply drives the sixteen-bit result.

## Chapter 2.12 - The hierarchy: levels

**Visual:** File cards for collector.sv, grid.sv, chain.sv with a small
hierarchy diagram.

**Narration:**
The levels directory describes how many compute blocks compose into a bigger
machine. collector dot s v gathers results from several children into one
stream. grid dot s v lays blocks out in a two-dimensional array and routes
operands between neighbours. chain dot s v links stages in a pipeline, passing
partial results forward. These are the building blocks for scaling NIPU
beyond a single array - they are tested by the testbenches in the tb folder,
and are not part of the twenty-one-format hardware demo, which uses the single
network.

## Chapter 2.13 - Memory buffer: memory/bram_buffer.sv

**Visual:** File card "memory/bram_buffer.sv".

**Narration:**
bram_buffer is a simple dual-port scratchpad wrapper around block RAM: a write
port, a read port, and an address width parameter. It exists so that larger
designs can queue operands and results without touching the memory
controller directly. For the format tests, the shared BSRAM in bram_ctrl is
enough, so this module is present but not on the critical path.

## Chapter 2.14 - The controller: independentController/ic.sv

**Visual:** File card "independentController/ic.sv": packet receive, decode,
dispatch.

**Narration:**
ic dot s v is the independent controller: it receives host packets and
dispatches them without needing the rest of the system. It is the prototype of
the packet protocol that nipu_top implements - sync byte, address, data, and
an operation field - and it is exercised by ic_tb. Keeping it separate made it
possible to test the protocol before the memory system existed.

## Chapter 2.15 - UART: uart_rx.sv and uart_tx.sv

**Visual:** Two file cards side by side. Waveform: start bit, eight data bits,
stop bit. Oversampling middle-of-bit sampling highlighted.

**Narration:**
The UART pair is the host link, parameterised by clock frequency and baud
rate, so the same code works at any speed. uart_rx synchronises the incoming
line, detects the falling start edge, waits half a bit period to sample in the
middle of the start bit, then samples eight data bits at one-bit intervals and
checks the stop bit, emitting a one-cycle valid pulse. uart_tx does the
reverse: it takes a byte and a start strobe, shifts out a start bit, eight data
bits and a stop bit, and holds busy high meanwhile, so callers can queue work
by watching that flag. That busy flag is what prevents the status sender and
the read engine from interleaving characters - a race that once corrupted the
first read after boot.

## Chapter 2.16 - UART helpers: uart_string_tx.sv and por_gen.sv

**Visual:** File cards "uart/uart_string_tx.sv" and "uart/por_gen.sv".

**Narration:**
uart_string_tx wraps the transmitter with a small engine that walks a string
and sends each character, useful for human-readable debugging messages.
por_gen is a power-on reset generator: a counter holds reset asserted for a
fixed number of cycles after power-up and then releases it, giving every
register a defined starting state. In nipu_top the reset counter plays the
same role, held until the PLL reports lock.

## Chapter 2.17 - BSRAM controller: NIPU_FPGA/src/bram_ctrl.sv

**Visual:** File card "NIPU_FPGA/src/bram_ctrl.sv": memory array, addr_r,
three-state FSM.

**Narration:**
bram_ctrl gives the hybrid map its on-chip half. It is a thirty-two thousand
word by sixteen bit array with a tiny three-state machine. In idle, a write strobe commits the data immediately, while a read strobe latches the address and moves to busy. Busy lasts one cycle, then the ready state registers the read data, raises data-ready for exactly one cycle, and returns to idle. Keeping dout registered after the read is what lets the DMA wait thirty cycles before capturing - the data stays stable. Note that the array has no reset: real block RAM powers up as zeros, but simulation does not, which is why testbenches must initialise it explicitly.

## Chapter 2.18 - The extra tops: echo_top.sv and fpga_top.sv

**Visual:** File cards for the two tops with a "utility / alternate entry" tag.

**Narration:**
echo_top is the smallest possible bring-up design: it receives UART bytes and sends them straight back. If echo works, the pins, the clock and the UART are correct, and you can trust the link before debugging anything else. fpga_top is an alternate top-level used during earlier bring-up stages that wires the pieces together without the full memory system. They are not part of the final NIPU demo, but they are invaluable when a board misbehaves: you always want a design so simple that a failure can only be the physical layer.

## Chapter 2.19 - The testbenches

**Visual:** File cards for each _tb file with a one-line purpose and a
green check.

**Narration:**
Finally the testbenches. int_mac_tb drives the integer engine with a range of widths and values and checks the products. compressor4_tb loads vectors and checks that exactly the non-zeros stream out in the right order. collector_tb checks the result gathering. ic_tb drives the controller with packet byte streams and checks the decoded operations. network_tb drives a whole network run, and debug_comp is a small waveform-friendly compressor harness. uart_rx_tb feeds synthetic serial waveforms at the configured baud rate and verifies the recovered bytes and valid pulses. Together they cover each piece in isolation - which is exactly how the hardware bugs were narrowed down: when the board disagreed with simulation, the testbench of the exact hardware path - DMA, BSRAM model and network together - reproduced the failure, and the fix was made there first.

## Chapter 2.20 - Part 2 wrap-up

**Visual:** Recap card: "Part 2: every file, line by line." Arrows to
"Part 3: benchmarks" and "Part 4: the benchmark files".

**Narration:**
That is every file in the NIPU tree, from the package constants to the top level, from the MACs to the UART, from the controllers to the testbenches. The RTL you just saw is also commented line by line in the repository, so this part of the video and the source code say the same thing. Next comes part three: benchmarks. We put NIPU on real silicon and measured it - latency, integer exactness across all sixteen widths, float accuracy, matrix products, and a full fine-tuning loop where NIPU does the arithmetic. And part four opens the files behind those measurements.

---

# PART 3 - BENCHMARKS ON REAL HARDWARE

## Chapter 3.1 - Part 3 opening

**Visual:** Title card "PART 3 - BENCHMARKS", with the NIPU chip and a
measuring gauge 2D icon.

**Narration:**
Welcome to part three. Everything here was measured on the Tang Primer 20K, over the UART link, with the combined integer and float bitstream. No estimates, no marketing numbers - just what the hardware did when we asked it to compute. We will look at how fast a command round trip is, whether the integer arithmetic is bit-exact, how the float formats behave with general values, whether a full matrix product matches numpy, and finally what happens when we use NIPU to fine-tune a small neural network with fourteen different activation functions. Some of the results are excellent, and some are honest limitations. Let's go through them.

## Chapter 3.2 - Method: what we measured and how

**Visual:** A 2D diagram: host PC -> UART 115200 -> NIPU board. Three
measurement labels: latency, exactness, training.

**Narration:**
The method is simple. A Python harness on the host speaks the NIPU packet protocol: write a word, read a block, start a computation, configure precision. For latency it times a full run: write thirty-two operand words, issue a start, wait, and read back the thirty-two word result. For exactness it feeds random vectors in every integer width and compares each result against a bit-exact software model of the same arithmetic. For floats it compares against the exact mathematical product and measures relative error. And for training, it runs a real gradient-descent loop where every matrix product goes through NIPU. The same harness writes its findings into markdown files, so the numbers in this video and the numbers in the repository come from the same run.

## Chapter 3.3 - Latency: the round trip

**Visual:** Timeline bar: write 0.6 ms, start, read 49 ms, total 60 ms.

**Narration:**
One complete NIPU run takes about sixty milliseconds, averaged over ten runs, with a minimum of just under sixty and a maximum of sixty-one and a half. Where does the time go? The operand write phase is under one millisecond: thirty-two words go out quickly because the host does not wait for them. The dominant cost is reading the result: forty-nine milliseconds for thirty-two words. That is the UART link: at one hundred fifteen thousand two hundred baud, each word is six characters - four hex digits, carriage return, newline - so the read is bounded by the serial line, not by the FPGA. The compute itself, a full sparse dot-product sweep with the clock enable, takes microseconds. The bottleneck is communication, and that is the honest picture.

## Chapter 3.4 - Integer exactness: every width, every value

**Visual:** Table IN1..IN16 all with "0 mismatches", a big green check.

**Narration:**
This is the strongest result. For every integer width from one to sixteen bits, we ran fifteen randomized cases with full sixteen-bit operands and compared NIPU's result against a bit-exact model of the intended arithmetic: mask to the width, sign-extend, multiply, wrap at thirty-two bits. The mismatch count was zero for all sixteen widths - two hundred forty comparisons, every one exact. That means the mask logic, the sign extension, the multiplier and the accumulator agree with the specification bit for bit. When NIPU says it can do IN1 through IN16, it means exactly that, verified on silicon.

## Chapter 3.5 - Matrix products: 4x4 dot products vs numpy

**Visual:** 4x4 grids A and B feeding the NIPU array, result grid checked
against numpy with green ticks.

**Narration:**
A single NIPU start is a full four by four by four matrix product: sixteen outputs, each a four-term dot product, sixty-four multiply-accumulates in total. We ran randomized signed matrices, computed the same product in numpy, and compared. In the final run, three of three trials matched exactly, with a mean round trip of about fifty-four milliseconds. That is sixty-four MACs per fifty-four milliseconds over UART - about one point two thousand MACs per second end to end, dominated by serial transfer. On chip, the array does those sixty-four MACs in a handful of enabled cycles. The comparison that matters is correctness: NIPU's block product equals numpy's.

## Chapter 3.6 - Float accuracy: the honest picture

**Visual:** Table of formats with error bars; a "known limitation" tag.

**Narration:**
Float accuracy is the honest limitation. For the exact value one point zero, every format returns exactly one point zero - that is what the earlier format sweep verified, twenty-one out of twenty-one. But with random values, relative errors are large: around thirty-seven percent mean for FP4, sixty percent for FP6, seventy-six percent for FP8 e4m3, and for FP8 e5m2 and BF16 some cases read as infinity. Part of this is expected: FP4 has one mantissa bit, so it is inherently coarse. But the larger errors point to real weaknesses: the internal significand is eight bits, the accumulator feeds back through a sixteen-bit float, and special values like infinity and subnormals are the hardest part of any float unit. The integer path is exact; the float path works for the verified encodings but needs more work for general values. Reporting it as it is, is more useful than hiding it.

## Chapter 3.7 - Training on NIPU: gradients are matmuls

**Visual:** A small MLP 4-4-1 with forward arrows and backward arrows,
labels "H = W1 X", "dW2 = dY H^T", "dH = W2^T dY", "dW1 = dH X^T".

**Narration:**
Can NIPU train? The chip has no gradient hardware - it is a MAC array. But look at what training actually needs: the forward pass is a matrix product, and so is every backward step. The hidden gradient is the output weight matrix transposed times the output gradient. The weight gradients are outer products, which are matrix products with one transposed operand. So NIPU can do all the heavy arithmetic of a training step, while the host handles the activation function, the loss, and the weight update. We implemented exactly that for a small network: four inputs, four hidden units, one output, trained on four samples, with weights in fixed point. Every product in the loop runs on the board.

## Chapter 3.8 - Fine-tuning results and quantization noise

**Visual:** Loss curves per activation; a "quantization noise" callout
with a 1/256 tick.

**Narration:**
The fine-tuning run does four NIPU products per epoch: two forward, two backward, for fourteen activations, four hundred twenty products in total, about twenty-five seconds of hardware time, at fifty-nine milliseconds per product. The results are instructive rather than triumphant. activations with large gradients - leaky ReLU, softsign, sigmoid - stay flat or improve slightly. But already-converged models often get worse: tanh starts at seven in ten thousand and drifts up, ELU starts at two in ten thousand and climbs. The reason is quantization: with an eight-bit fractional scale, one step of the least significant bit is about four thousandths, which is the same size as the gradients themselves once the model has converged. The arithmetic is exact - the integer benchmark proves it - but exact arithmetic on quantized values still adds noise. Training wants more fractional bits or float gradients; this is a real design lesson, measured, not guessed.

## Chapter 3.9 - Universal activations: one path, any function

**Visual:** An expression `mish = x*tanh(log(1+exp(x)))` typed into a
terminal, then a row of activation curves appearing.

**Narration:**
One more piece: the activation function. Rather than hardcoding ReLU or GELU in Python, the trainer parses a small C-like language: plus, minus, times, divide, power, parentheses, and functions like exponential, logarithm, tangent, sine, absolute value, minimum and maximum. Any activation is then one expression - GELU, SiLU, Mish, Swish with any beta, Gaussian, softsign, even something you invent. Derivatives come from numeric differentiation, so even a custom function works without writing its derivative by hand. The list lives in a plain text file: one name equals one expression per line. That is the same philosophy as the MAC itself: one parameterized path, many behaviours, selected at runtime.

## Chapter 3.10 - What the numbers mean

**Visual:** Three summary cards: "exact ints", "UART-bound speed",
"float/training need work".

**Narration:**
So what do the numbers say? First: the integer datapath is correct - bit-exact at every width, and matrix products match numpy. Second: the end-to-end speed is dominated by the serial link, not the array; a faster host interface would change the picture completely. Third: the float path and the training loop are functional but numerically immature - they need more precision in the accumulator and a wider significand. None of that is surprising for a first silicon bring-up, and all of it is fixable in the same parameterized way the MAC already handles formats.

## Chapter 3.11 - Part 3 wrap

**Visual:** Recap card with the four measured areas.

**Narration:**
That is part three: measured latency, exact integers, working matrix products, honest float errors, and a real fine-tuning loop with universal activations. Part four opens the files that produced these numbers - the harness, the trainer, the expression language, the build script and the documentation - so you can reproduce every measurement yourself.

---

# PART 4 - THE FILES BEHIND THE BENCHMARKS

## Chapter 4.1 - Part 4 opening

**Visual:** Title card "PART 4 - THE FILES", a folder tree unfolding.

**Narration:**
Welcome to part four. Part two walked through the hardware files; this part walks through the software and scripts that measure, train and document NIPU. Everything here is plain Python, a Tcl build script, and markdown. The goal is that anyone can clone the repository, connect a board, and reproduce the numbers from part three.

## Chapter 4.2 - scripts/benchmark_nipu.py

**Visual:** File card "scripts/benchmark_nipu.py", with the Nipu class and
the four bench functions highlighted.

**Narration:**
The benchmark harness is one Python file. Its first half is a small link layer: a class that opens the serial port, sends seven-byte packets, reads thirty-two word blocks with a timeout and a retry, and runs one full computation - configure, write A and B, start, read C. Its second half is the measurements: a latency loop that times the phases separately, an integer sweep that compares every width against the bit-exact model, a float sweep that decodes random encodings and compares against the exact product, and a matrix product check against numpy. Each function returns plain numbers, and main writes them into a markdown report. One file, no dependencies beyond pyserial and numpy.

## Chapter 4.3 - scripts/nipu_train.py

**Visual:** File card "scripts/nipu_train.py": the matmul wrapper, the
training loop, the activation table.

**Narration:**
The trainer is deliberately small. A wrapper class turns one four by four matrix product into one NIPU run: encode the operands in fixed point, send them, read the thirty-two word result, reconstruct the signed thirty-two bit values from the two halves, and scale back to real units. Two helpful checks live in that wrapper: it counts the calls, and it compares each hardware product against numpy, so a broken link cannot silently train a model. Above it sits the training loop: forward, loss, backward, update - with the activation and its derivative coming from the expression table. And a small command line: pass a port, and it writes the loss curves to the training document.

## Chapter 4.4 - media/activations.txt and the expression language

**Visual:** File card "media/activations.txt" with lines like
`mish = x*tanh(log(1+exp(x)))`.

**Narration:**
This is the file that makes activations universal. Each line is a name, an equals sign, and an expression in x. Comments start with a hash. The parser behind it is a classic recursive-descent grammar - expression, term, unary, power, atom - so precedence and parentheses behave the way anyone who writes C expects. Function names resolve to a table: exponential, logarithm, square root, tangent, sine, cosine, absolute value, minimum, maximum, sigmoid and ReLU. Add a function to that table and it is instantly available to every expression. The derivative is numeric - central difference - which is not the most elegant choice, but it is universal: any expression you can write, it can differentiate.

## Chapter 4.5 - scripts/test_formats.py

**Visual:** File card "scripts/test_formats.py": the case table and the
run_case function.

**Narration:**
The format sweep is the oldest test and the simplest. For each format it writes a configuration, fills A and B with a one in the first position and zeros elsewhere, starts a run, reads the result block, and compares the first word against the expected encoding of one. It also warms up the link with one discarded read, because a status letter still in flight can corrupt the very first response - a real bug we hit. It parses over-long lines by keeping the last four hex characters, and it knows that a single read request answers with thirty-two words. When all twenty-one formats pass on one bitstream, the combined int and float build is proven working.

## Chapter 4.6 - scripts/build_nipu.tcl and sync_nipu.py

**Visual:** File cards for the Tcl build script and the sync script; a
pipeline diagram.

**Narration:**
Two scripts turn the repository into a bitstream. The sync script copies the canonical sources from the repository tree into the Gowin project directory, keeping the generated copies in step with the originals - one source of truth, no manual copying. The build script is a Gowin Tcl script: it creates a scratch project in the temp directory, adds every source plus the pin constraints and the timing constraints, selects SystemVerilog 2017, sets the top module, and runs synthesis and place and route. When it finishes it copies the bitstream back into the repository. One command, one clean build, and the project files in the repository are never touched.

## Chapter 4.7 - scripts/check_comments_only.py and the docs

**Visual:** File card "scripts/check_comments_only.py" plus the docs/
folder tree: DDR3.md, UART.md, HARDWARE_BRINGUP.md, BENCHMARKS.md,
TRAINING.md.

**Narration:**
When you ask an agent to document every file, the first thing you want to prove is that only comments changed. That is what this checker does: it strips line and block comments - respecting string literals - from both the working file and the version in git history, normalizes whitespace, and compares. If any code token differs, it says so. It is the safety net that let us add thousands of comment lines to working RTL without touching a single statement. Beside it, the docs folder collects what we learned: the DDR3 debugging guide, the UART protocol, the hardware bring-up notes with all the root causes, the benchmark report and the training report - the written record of everything in this video.

## Chapter 4.8 - Closing

**Visual:** End card: "NIPU by OpenNoorIlm - CERN-OHL-S / GPL-3.0", the
chip logo with one pulsing MAC, and the measured numbers as small footer
text.

**Narration:**
That is NIPU, end to end: an open source, runtime-reconfigurable sparse neural accelerator from OpenNoorIlm, verified on real hardware, benchmarked honestly, and documented down to the line. One MAC, every precision - and now, measured numbers to go with it. If you want to take it further, the repository is yours: build it, test it, change a format, add an activation, or make the float path better than we did. Thank you for watching.
