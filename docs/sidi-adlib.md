# AdLib card of the SiDi build

`ADLIB=1` on `pcs286_sidi_top` puts an AdLib Music Synthesizer Card in a slot
of the PCS 286: a YM3812 at 388h (address, status) and 389h (data). The
default is 0, and then the build is the one without the card. The MiSTer
build has its own sound cards and does not use this parameter.

    python tools/build_sidi.py <directory> --set ADLIB=1

## Parts

- `rtl/pcs286_adlib_card.sv`: the card. A byte port, the chip's reset, and one
  write strobe for each write. The chip is JTOPL2 (`modules/jtopl`).
- `boards/sidi/pcs286_sidi_adlib.sv`: the slot. 388h and 389h of the external
  I/O channel go to the card and the other ports go on to the next device.
  The chip's clock, OSC/4, is three enables for each one of the timer's
  OSC/12. The card's output and the speaker go to the audio pins through one
  first-order modulator, `boards/sidi/pcs286_sidi_audio_mix.sv`. The menu's
  Volume (High, Max, Normal) is its gain 1, 2, 0: the card at 2, 4 or 1
  times its own full scale over the pin's, and the speaker 3/16, 1/4 or 1/8
  of the pin's range.
- `pcs286_system` sends 388h and 389h to the external I/O channel when
  `EXTERNAL_ADLIB_ENABLE=1`. Word accesses are split into bytes before.

## JTOPL and its local patch

JTOPL is by Jose Tejada Gomez (GPL-3.0-or-later). `modules/jtopl/hdl` has a
local patch, the parameter `COMPACT` of `jtopl2`:

- 0, the default: the original logic. 8 M9K on a Cyclone IV E.
- 1: the feedback results of the nine channels in one memory read by channel,
  and the two tables in one memory with two ports. 5 M9K.
- 2: also every 18- and 15-stage shift register in one memory of four words
  for each operator slot. 2 M9K. The card uses this one (`ADLIB_COMPACT`).

With `COMPACT` not 0 the operator slots must be 8 or more `clk` cycles apart; on the card they are 48 or more. The outputs are then
the same as the original's in every `clk` cycle.

`config/jtopl-dependency.json` has the upstream revision and the hashes of
the original files, the patched files and the added files.
`modules/jtopl/upstream` holds the unmodified copy of each patched file. The
patch is local and is not proposed upstream.

## Checks

    python tools/test_jtopl_compact.py <new directory> [--full] [--mutants]
    python tools/test_sidi_adlib.py <new directory>

The first runs register streams on the unmodified JTOPL2 and on the patched
one at `COMPACT` 0, 1 and 2 and compares a hash of `snd`, `dout`, `irq_n` and
`sample` of every `clk` cycle. The second runs a program on the processor: it
finds the card by its timer 1, writes a register with one word access, sets a
tone, and the bench looks at the card's output and at the audio pin.

    python tools/test_sidi_av.py --bios <file> --output <new directory>

The third is the whole machine on its pins with the user's BIOS
(docs/sidi-video-sync.md has its picture part). Its boot sector programs
timer 2 for 1193182/1193 Hz and sets bits 1:0 of port 61h, then plays a 500 Hz
sine on the card, and the bench takes the audio pin for 40 ms each time: the
mean of the pin and the parts at the two tones, as fractions of the pin's
range, at Volume High:

| step | mean | at 500 Hz | at the speaker's tone |
|---|---|---|---|
| nothing | 0.5000 | 0.0000 | 0.0002 |
| speaker | 0.5938 | 0.0000 | 0.1193 |
| speaker and card | 0.5939 | 0.0792 | 0.1203 |
| card | 0.5000 | 0.0792 | 0.0010 |
| timer 2 gate off, speaker bit on | 0.6875 | 0.0000 | 0.0002 |
| gate on, speaker bit off | 0.5000 | 0.0000 | 0.0002 |

A square wave of 3/16 of the range has a mean 3/32 over the middle and
0.1194 at its tone. The speaker goes from port 61h and timer 2
(`palim_ht101a_misc`: bit 1 and OUT2) through `pcs286_system`,
`pcs286_sidi_machine` and `pcs286_sidi_adlib` to the mix.

These are simulations. On the board, on 22 December 2026, a game played its
music through the card.

## For programs

- After a write to 389h a program waits before the next write, as on the
  card (23 us): the chip takes the value into an operator when its slot
  comes, up to one sample later.
- Reset clears the chip's registers except the feedback value of each
  channel (C0h-C8h, bits 3-1), which JTOPL keeps.
