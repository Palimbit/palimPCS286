# Sound Blaster Pro 2 of the SiDi build

`SOUND_BLASTER=1` on `pcs286_sidi_top` puts a Sound Blaster Pro 2 (CT1600) in
a slot of the PCS 286: base 220h, DMA channel 1, IRQ 5. The default is 0, and
then the build is the one without the card. With the card the AdLib card of
`ADLIB=1` is not fitted: the Sound Blaster has its own FM at 388h. The MiSTer
build has its own sound cards and does not use this parameter.

    python tools/build_sidi.py <directory> --set SOUND_BLASTER=1

The menu's `SB IRQ` (5 or 7) is the card's interrupt jumper, and `Sound card`
says what is in the slot: `Sound Blaster` the whole card, `AdLib` its FM chip
alone at 388h-389h, `None` nothing. Both are taken at the next reset of the
machine ([sidi-menu.md](sidi-menu.md)).

Games have played their music and their digitized voice through the card on a
board.

## Parts

- `vendor/palimSoundBlasterPro2/rtl/card/sb_pro2_compact_card.sv`: the card.
  Its DSP is an 80C51 (`palim_mcs51`, `vendor/palimPCPeripherals`) that runs
  the card's own program, version 3.02, behind the card's latches
  (`sb_card_bridge`); the mixer registers (`sb_pro_mixer`), the stereo switch
  (`sb_pro_stereo`), the FM chip (`sb_pro_opl2`, JTOPL2 with `COMPACT=2`) and
  the levels (`sb_pro2_levels`) are the component's. The component's
  `docs/pro2` describes each and what is not known about the real card.
- `boards/sidi/pcs286_sidi_sound.sv`: the slot. The card's ports of the
  external I/O channel go to the card and the others go on; DACK1 cycles of
  the machine's 8237A give and take the card's bytes; the card's interrupt
  goes to the 8259A. The two channels go to the two audio pins, each through
  one `pcs286_sidi_audio_mix` with the speaker.
- `boards/sidi/pcs286_sidi_storage.sv` takes the DSP program after the BIOS
  (below).
- `pcs286_system` sends 220h-22Fh and 388h-38Bh to the external I/O channel
  and DMA channel 1 to the slot with `EXTERNAL_AUDIO_ENABLE=2`.

## Ports

| Ports | |
|---|---|
| 220h-223h, 228h, 229h, 388h-38Bh | FM: one YM3812 (OPL2) |
| 224h, 225h | mixer: index, data |
| 226h | DSP reset |
| 22Ah | DSP data |
| 22Ch | DSP command and data; bit 7 read: busy |
| 22Eh | DSP data available (bit 7); reading it acknowledges the interrupt |

After an access to the card the next one waits sixteen cycles of the 48 MHz
clock, so the two bytes of a word reach the chips one after the other.

## The DSP program

The card's DSP has its program in a mask ROM of 4,096 bytes. The build does
not contain it: the user supplies it after the BIOS, in the same file. With
the two files of the user's own machine and card:

    copy /b bios.bin+ct1341_v302.bin pcs286sb.rom

The file is then 131,072 + 4,096 = 135,168 bytes, and it is loaded with the
menu's Load BIOS or as the core's boot ROM, like the BIOS alone. The first
131,072 bytes go to the BIOS memory as before; the next 4,096 go to the
card's program memory, and the card's DSP leaves reset when all of them have
come. Anything after them is not taken.

With the BIOS alone (131,072 bytes) the machine works as before and the DSP
stays in reset: it does not answer its reset (22Eh bit 7 stays 0), so
programs do not find a Sound Blaster. The FM chip and the mixer registers do
answer, so the card is then an FM card at 388h.

The build has no check of the program: the bytes are taken as they come.

## Sound

The card gives its two parts for each channel, each already at its own level
of the mixer and at the master level: the digitized voice (the DAC, silent
with the DSP's speaker off) and the FM. The mix of each pin is

    pin = middle + (FM + voice) * gain + speaker

with each sum held within the range. The menu's Volume (High, Max, Normal) is
the gain, 8, 16 or 2 times the card's full scale over the pin's, and the
speaker's 3/16, 1/4 or 1/8 of the pin's range. The gain takes the sum of the
two, so the balance the card's mixer sets between them stays. It is this high
because the card's mixer starts at master 4 and voice 4 of 7, where a full
voice comes out at 1/16 of the full scale: High then uses half of the pin. A
program that sets the levels to 7 is cut at High and Max; Normal is for it.
`AUDIO_L` is the left channel and `AUDIO_R` the right one; the speaker is in
both.

## What the card does not have here

- The FM chip is one YM3812 (OPL2) and the CT1600 has a YMF262 (OPL3): the
  second register set, the four-operator voices and the OPL3 stereo bits are
  not there. A program that looks for an OPL3 finds an OPL2. This is the
  component's declared deviation (its `docs/pro2/opl2.md`).
- Recording: no microphone, line or CD input. The DSP's recording commands
  run and read the middle of the range (80h).
- MIDI: the DSP's serial pins are not connected (input idle, output unused).
- The output filter and the input filters. Their mixer bits are kept and
  read back.
- The CD-ROM interface (230h-233h) and the CD, line and microphone levels
  (kept and read back, with no source).
- The joystick port.
- The card's bus is the machine's I/O channel: there is no wait for the
  timing of the ISA signals themselves.

## Checks

    python tools/test_sidi_sound.py <new directory> --firmware <file> [--mutants]
    python tools/test_sidi_audio_mix.py <new directory> [--mutants]
    python tools/test_sidi_full.py --bios <file> --output <new directory> --sound [--firmware <file>]
    python tools/test_sidi_sound_machine.py --bios <file> --firmware <file> --output <new directory>

The first runs `tests/sidi_sound_boot.asm` on the processor with the
machine's DMA and interrupt controllers and the slot: DSP reset and version,
a mixer register, the FM chip's timer 1 at 388h, then a block of 40 bytes
played again and again through DMA channel 1 in the DSP's auto-initialize
mode at 20,000 samples a second, a square of 500 Hz, counting the card's
interrupts; the left voice level goes to 0 half-way, and the DSP is told to
leave the mode at the end. The bench looks at the bytes the card's DAC
channels take, at the DMA cycles, at the interrupts and at both audio pins.
A second run gives the card no program. The third tool is the whole machine
on its pins with the user's BIOS, with and without the DSP program after it;
the fourth boots the same program as a floppy's boot sector and measures both
audio pins. `tests/sidi_storage_tb.sv` has the file with the program after
the BIOS, with part of it, and the BIOS alone.

The card itself, with the component's Pro 2 card as the other side of each
run, is in the component (`tools/test_pro2_compact.py`).

## Results, 2026-12-22

Fit on the EP4CE22F17C8 (22,320 logic elements, 66 M9K), Quartus 21.1:

| build | seed | logic elements | registers | M9K | 9-bit multipliers | setup, slow 85 C | hold, fast |
|---|---|---|---|---|---|---|---|
| `SOUND_BLASTER=1` | 1 | 20,292 | 6,325 | 63 | 35 | +1.503 | +0.143 |
| `SOUND_BLASTER=1` | 3 | 20,232 | 6,325 | 63 | 35 | +1.397 | +0.117 |
| `SOUND_BLASTER=1` | 4 | 20,279 | 6,325 | 63 | 35 | +1.771 | +0.124 |
| `ADLIB=1` | 1 | 19,050 | 5,939 | 56 | 19 | +1.906 | +0.101 |
| neither | 1 | 17,658 | 5,176 | 54 | 15 | +1.624 | +0.137 |

The slot is 2,521 logic elements, 9 M9K and 20 multiplier elements at seed
4: the card 2,282 (the DSP's microcontroller 531 and 3 M9K, its program 4
M9K, the FM chip 1,365 and 2 M9K, the mixer registers 124, the levels 100 and
16 multiplier elements, the stereo switch 56, the latches 40), the two mixes
213.

Whole machine, BIOS 1.42, on its pins:

- With the BIOS alone the build with the card writes the same 117,498 bytes
  and words to every I/O port as the build with the AdLib card, and shows
  the same screen.
- With the DSP program after the BIOS the file takes 2.2 ms more to load.
  Released that much later (the host's `late`), the run with the BIOS alone
  and the run with the program write the same 117,483 values to every port
  and show the same screen: the power-on test does not see the card.
- The program of `tests/sidi_sound_boot.asm` finds the card (AAh, version
  3.02, mixer register read back, FM timer 1) and counts one interrupt on
  IRQ 5 for each block of 400 bytes. The DAC channels change every 1.000 ms
  (twenty samples of 50 us); the first sample of a block comes 9 us late,
  and one sample waited 25 us more for its DMA cycle. The pins, as
  fractions of their range:

| step | left: mean | left: at 500 Hz | right: mean | right: at 500 Hz |
|---|---|---|---|---|
| before | 0.5000 | 0.0000 | 0.5000 | 0.0000 |
| playing, both levels 7 | 0.4997 | 0.4775 | 0.4997 | 0.4775 |
| left voice level 0 | 0.5000 | 0.0024 | 0.4997 | 0.4775 |
| after the last block | 0.4981 | 0.0000 | 0.1250 | 0.0000 |

  A square of 3/8 of the range each way has 0.4775 at its tone, and level 0
  is 46 dB below. After the last block the DAC keeps its last byte (20h).

These are simulations.

## The bus during long instructions, 2026-12-23

The digitized voice had ticks on the board, at 12 and at 16 MHz. DMA got the
bus only at the end of an instruction, so `REP MOVSW` of 2,048 words held a
sample for 1.0 to 1.4 ms, with one due each 44 to 46 us. The bus is now given
between bus cycles, as on the machine (HOLD and HLDA of the
80286).

Whole machine in simulation, a ramp of 256 bytes over and over while the
processor copies memory to memory, memory to screen and screen to screen,
writes FM registers, polls the screen's status and multiplies and divides:

| CPU | DSP mode | longest time between samples | samples lost |
|---|---|---|---|
| 12 MHz | auto-initialize | 61 us | 0 |
| 16 MHz | auto-initialize | 61 us | 0 |
| 16 MHz | a command for each block | 129 us, at the end of a block | 0 |

At the end of a block the next command waits for the processor's interrupt.
Fit with the memory card and the audio of a disc, seed 4: 21,055 logic
elements, 65 M9K, setup +0.881 ns, hold +0.114 ns. On the board, on
24 December 2026, the voice was heard without the ticks.
