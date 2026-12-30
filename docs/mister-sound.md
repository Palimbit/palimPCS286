# MiSTer: sound card, expanded memory, 16 MB, drive sounds and the menu

The MiSTer build has the options of the SiDi one, with the same components and
the same menu.

## Sound card

`boards/mister-de10-nano/pcs286_mister_sound.sv`, with the build option
`PCS286_SOUND_CARD` (`options_note` in `config/build-inputs.json`). It is
the slot of the SiDi build ([sidi-sound.md](sidi-sound.md)):
`sb_pro2_compact_card` of palimSoundBlasterPro2 at 220h, DMA channel 1, IRQ 5 or
7, and one FM chip (JTOPL2) at 220h and 388h. **Sound card** chooses Sound
Blaster (Pro 2), AdLib (the FM chip alone) or None; the card and its IRQ are
taken while the machine is in reset, so a change needs *Reset*.

The card, the FM chip and the mix run in the CPU clock. The mix
(`pcs286_mister_audio_mix.sv`) adds the card, the PC speaker, the drive sounds
and the CD audio, with a limit at 16 bits. **Volume** acts on the card, the
speaker and the CD audio (a quarter, a half or all of its range at Normal, High
and Max). No output filter is modelled.

## The ROM file

The DSP program of the card is the user's file. `boot.rom` (or *Load BIOS*) is
either

- 131,072 bytes, the BIOS: the machine starts, and the Sound Blaster has its
  mixer and FM chip but its DSP does not answer; or
- 135,168 bytes, the BIOS and the 4,096 bytes of the DSP program after it.

Any other length, and a load cut half way, is refused and the machine does not
start (`rtl/pcs286_mister_bios.sv`).

## Expanded memory and 16 MB

**EMS 2MB** is `palim_ems` as in [sidi-ems.md](sidi-ems.md): page registers
260h-263h, window D0000h-DFFFFh. Its 2 MB are SDRAM bytes 1000000h-11FFFFFh.
**RAM** has a 16M setting: the memory of the machine goes from 100000h to
FDFFFFh, below the BIOS. Main memory is SDRAM bytes 0-FFFFFFh and the BIOS copy
is at 1FE0000h. Both options are taken in reset.

## Drive sounds

`palimDriveSound` with its 3.5-inch set: the motor and the head steps of drive A,
and the seek of the hard disk. `DRIVE_EVENTS` of `pcs286_wd37c65_floppy` gives the motor output and one
pulse for each cylinder a seek passes; it is 0 by default, and 1 only here. The
SiDi build has another floppy controller with events of its own.

## Menu

The pages, names, order and defaults of [sidi-menu.md](sidi-menu.md).
Differences: the CD-ROM has two entries, there is no CPU speed (12 MHz only)
and no *Load CMOS*, and the MiSTer adds its own entries.

The options are in status bits 24 to 38. Bits 1 to 23 belonged to earlier test
builds and nothing reads them.

## Checks (simulation)

| Tool | What it checks |
| --- | --- |
| `tools/test_mister_sound.py` | The card with its clock crossing, DMA and IRQ 5 or 7: DSP found, version, mixer, FM timer, a block played in both channels, voice level; without a DSP program |
| `tests/mister_bios_loader_tb.sv` | Both lengths of the ROM file, others, a cut load, a displaced byte, another file |
| `tests/mister_audio_mix_tb.sv` | The mix against a model, at every volume |
| `tools/test_drive_events.py` | The floppy controller with `DRIVE_EVENTS` 1 against 0, every output in every clock; motor, steps in both directions, recalibrate, empty drive, format |
