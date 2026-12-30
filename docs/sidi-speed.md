# SiDi: 16 MHz (23 December 2026)

An experiment for the SiDi. The PCS 286 has a 12 MHz 80286, which stays the
default; `CPU MHz` in the menu changes it at any time. It has run DOS on the
board at both speeds.

## Clocks

`COMPACT_CPU=2` needs eight cycles of its clock for each processor clock. With
`PCS286_SIDI_CPU_16` (set by `tools/build_sidi.py`):

| Clock | From 27 MHz | Value |
|---|---|---|
| `cpu_clk` | x 19 / 4 | 128.25 MHz |
| `clk` | x 57 / 32 | 48.09 MHz |

Eight cycles of `cpu_clk` last three of `clk`. A register on a third output of
the PLL (16.03 MHz), `cpu_mark`, changes at the edges the two have in common.
The processor clock enable is the `clk` cycle that ends at one, and
`pcs286_system` gives it to the processor in the last `cpu_clk` cycle before
it. What the board gives is taken there, a whole `clk` period after its last
change; what the bus unit gives changes there, a whole `clk` period before
`clk` takes it. `boards/sidi/pcs286.sdc` says this to the timing analyser.

At 12 MHz three of every four of these processor clocks pass, so the mean is
12.02 MHz; two of them are never closer than at 16 MHz.

`clk` is 0.2 % fast. The 8254 and the DS1287 count from its real value; the
sound card, the serial port and the 1 MHz service tick are 0.2 % fast.

## Memory

At 48 MHz a word took eight `clk` cycles, as two bytes, from a cache that has
the whole word in its answer. At 16 MHz that is two wait states, and code that
waits for memory gained nothing from the clock. With `BRIDGE_COMPACT=3` main
memory and BIOS words go in one request, five cycles: one wait state. The external bus (the PVGA1A) keeps its two bytes. The number of wait
states of the real board is not known from a document.

At 16 MHz a memory cycle also starts in its Ts, in the `clk` cycle after the
address appears (`start_in_ts` of `pcs286_cpu_bridge`), and not at the end of
it: a word that is in the cache then has no wait state. This follows the author
of this core, who recalls the 16 MHz PCS 286S (1992) without wait states and the 12 MHz
PCS 286 (1990) with them; no document of either was found. The machine is
still the PCS 286 with its Headland chips: the PCS 286S has others.

Time of small loops in RAM in the whole-machine simulation, against the 12 MHz
machine before this change:

| Loop | 12 MHz | 16 MHz, bytes | 16 MHz, words | 16 MHz, words, start in Ts |
|---|---|---|---|---|
| registers | 1.00 | 1.03 | 1.33 | 1.94 |
| short loop | 1.00 | 1.00 | 1.33 | 1.45 |
| MUL, DIV | 1.01 | 1.27 | 1.33 | 1.40 |
| REP MOVSW | 1.02 | 1.00 | 1.31 | 1.82 |
| memory reads and writes | 1.03 | 1.09 | 1.32 | 1.69 |
| calls | 1.01 | 1.15 | 1.33 | 1.68 |

## Display memory

A byte for the display memory crosses from `clk` to the dot clock and from
there to the SDRAM, and each side waited for the answer of the next: about
1.1 us a byte at 12 and at 16 MHz. Now

- `pcs286_video_bus` and `pcs286_sidi_video_crossing` answer a memory write
  once it is copied (`POST_WRITES`). The next cycle for the PVGA1A waits for
  the end of that write; main memory does not. I/O and reads wait as before.
- `pcs286_sidi_memory` copies the chip's write and answers it at once.
- A write with nothing for planes 1-0 or for planes 3-2 takes one SDRAM cycle
  and not two.
- A read of the address read last, with no write between, does not go to the
  SDRAM: the other bytes of a group in text and 256-colour modes.

Whole-machine simulation, ns for each word (byte where it says so), picture on:

| Access | 12 MHz, before | 12 MHz | 16 MHz, before | 16 MHz |
|---|---|---|---|---|
| 256 colours, memory to screen | 2,643 | 1,092 | 2,308 | 687 |
| 256 colours, fill | 2,246 | 723 | 2,126 | 640 |
| 256 colours, fill, bytes | 1,305 | 529 | 1,151 | 393 |
| 256 colours, screen to screen | 4,390 | 2,304 | 4,000 | 2,167 |
| 256 colours, read | 2,439 | 1,698 | 2,126 | 1,439 |
| text, memory to screen | 2,578 | 1,029 | 2,188 | 724 |
| text, read | 2,299 | 1,925 | 2,052 | 1,590 |
| 16 colours, memory to screen | 2,681 | 1,212 | 2,394 | 1,177 |
| 16 colours, read | 2,437 | 2,441 | 2,126 | 2,114 |

TopBench on the board before this: display memory 680 us at 12 MHz and 653 us
at 16 MHz. Not measured again yet.

## I/O cycles

The SiDi build leaves out the wait states that the GC101 adds to I/O cycles
(`IO_WAIT_STATES(0)` in `pcs286_sidi_machine.sv`); an I/O cycle lasts what its
device takes. The 12/6 setting of the Set-Up then has little effect: in
simulation a loop of reads of port 61h takes 1.055 ms with 12/12 and 1.201 ms
with 12/6, 14 % more.

## Tests

- `tools/test_sidi_video_posted.py`: order, content and answers of the posted
  writes, with random waits; eight mutants rejected.

- `tests/sidi_memory_tb.sv`: bytes and words against the SDRAM model.
- `tests/sidi_storage_tb.sv`: the menu option.
- `tools/test_sidi_full.py ... status=14` is the whole machine at 16 MHz,
  `status=6` at 12.
