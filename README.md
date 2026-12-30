# palimPCS286

An FPGA recreation of the Olivetti PCS 286, a 12 MHz 80286 PC-compatible with
built-in VGA graphics, for the SiDi board and for MiSTer (DE10-Nano). Written
in SystemVerilog.

**License: [GPL-3.0-or-later](COPYING).** It is free software, and anything
built from it has to be distributed with its source under the same terms.
Some parts come from other authors and keep their own licenses and credits;
see [License](#license).

Core by rtzor, [palimbit.com](https://palimbit.com). This project is not
affiliated with or endorsed by Olivetti, Creative or any other company named
here.

## Status

This is an experimental core. It has not been compared with a real PCS 286 on a
bench, and it is not cycle-exact.

**SiDi.** The author has tried the bitstream of version 0.1.0 on a board, and it
works well.

Earlier builds had MS-DOS 6.22 installed on the hard disk and ran games with
AdLib music and Sound Blaster voice, one of them from a CD-ROM image. The EMS
board has worked together with 16 MB of memory. The audio of a CD has only been
simulated.

**MiSTer.** The bitstream of version 0.1.0 was tested on a board on 30 December
2026. Scripts typed the commands and captured the screen, and the captures show:

- MS-DOS 6.22 starts from floppy disk and from hard disk.
- The blank 20 MB hard disk of `dist/blank-disks` was partitioned with FDISK and
  formatted with the system. The machine then started from it with no floppy
  disk in the drive.
- The image of drive C: was changed twice while a program was writing. The
  machine restarted each time and started with the new disk. CHKDSK found
  nothing wrong on the last one.
- A 1.44 MB floppy disk was formatted and ten files copied to it. CHKDSK found
  nothing wrong.
- The 80287 gave pi exact to the last bit, and then 40,000 rounds of loading and
  storing numbers without a mistake.
- The sound card finished its transfers with IRQ 5. A 2 MB file was read from a
  CD-ROM.
- The EMS board worked next to 16 MB of memory.
- Windows 3.1 opened and closed with 2 MB of memory.
- After a reset in the middle of a read from C:, MS-DOS started again and CHKDSK
  found nothing wrong.
- The CuteMouse driver found the PS/2 mouse, and the pointer and both buttons
  answered. A program sent the movement in place of a real mouse.

The author has listened to this bitstream on a board: the speaker, the sounds of
the drives, a tone through the digitized voice of the Sound Blaster, an AdLib
note and the audio track of a test CD. All of them sounded right, and the
picture on the monitor was good.

Other things were seen only with earlier builds. Olivetti MS-DOS 3.30 started
from floppy disk. Commander Keen 4 and Prince of Persia ran up to the start of
the game. The sound card also transferred with IRQ 7. The memory size and the
protection of drive C: were still there after saving the settings and loading
the core again. A CD-ROM was changed while the machine ran.

The SDRAM timing is set for chips of speed grade -7, and the margin of the read
has not been measured on a board.

## Version

Version 0.1.0, experimental. [RELEASE.json](RELEASE.json) lists the commit of
each Palimbit component the core is built from. The About page of the menu
shows the version and the build date.

## How it was made

This core was made with generative AI through agentic development: AI
coding agents did the work under the author's direction.

## Experimental, no warranty

Treat this as an experimental project for retrocomputing and learning. It is
not ready for production use and is not meant for commercial, industrial or
safety-related designs.

As the GPL says, it comes with no warranty of any kind. If you use it, you do
so at your own risk, and the author accepts no responsibility for the results.

## What it emulates

The machine:

- 80286 CPU at 12 MHz. MiSTer also has the 80287 coprocessor in its socket,
  always fitted; the SiDi has none.
- Headland HT101A/HT102 chipset with 512 KB, 1, 2 or 4 MB of memory.
- The Paradise PVGA1A graphics chip: VGA with 256 KB of video memory.
- One 3.5-inch floppy drive, 720 KB and 1.44 MB.
- One IDE hard disk of 20 or 40 MB.
- Keyboard, PS/2 mouse, clock with battery memory, serial port, PC speaker.
  Nothing is connected to the parallel port.

Extras that the PCS 286 did not have from the factory:

| Extra | SiDi | MiSTer |
| --- | --- | --- |
| Processor speed | 12 or 16 MHz, chosen in the menu | 12 MHz |
| Sound card | Sound Blaster Pro 2 compatible, or AdLib. The FM chip is an OPL2, not the OPL3 of the real card | The same |
| CD-ROM | IDE drive on a second channel (170h, IRQ 15), with CD audio | The same |
| Memory | EMS board of 2 MB, and a memory card up to 16 MB. No Olivetti card of that size is known | The same |
| Drive sounds | From recordings of other drives | The same |

## Known limits

- LAN password: the BIOS Set-Up accepts it, but it has no effect. The machine
  starts with the keyboard unlocked. This version ignores the keyboard
  controller commands that the BIOS uses for it (A4h, A5h and A6h). The system
  password does not use them.
- 12/6 in the BIOS Set-Up (processor at 12 MHz, ports at 6) has little effect:
  in simulation on the SiDi a loop of port reads takes 14 % longer than with
  12/12. The wait states that the chipset adds to port accesses are modelled on
  MiSTer and not on the SiDi.
- Video: a few unusual memory settings of the PVGA1A are not served, such as
  chain-4 at B8000h. A program that uses them reads FFh there and goes on.
- MiSTer: after FNINIT the 80287 gives 03FFh as its control word, like an 8087.
  The Intel documents do not agree on the value for the 80287, and no real chip
  has been measured.
- MiSTer: the menu goes back to its defaults once when you come from an earlier
  build, because the settings are stored in another place. The memory is then
  1 MB, and the BIOS opens its Set-Up if it remembered another size. Press Enter
  there, or choose the old size in the menu and use Reset.

## What you need to supply

The BIOS, the program of the sound card, DOS, the drivers and the disks belong
to their owners. They are not in this repository, nor inside the bitstream.
[docs/SETUP.md](docs/SETUP.md) (SiDi) and
[docs/SETUP-MiSTer.md](docs/SETUP-MiSTer.md) give the file names and sizes, and
the menu. Blank hard disk images, which hold only zeros, are in
`dist/blank-disks`, one for each board, with a file of menu settings for the
SiDi.

## Components

| Component | What it provides | Board | Version | Commit |
| --- | --- | --- | --- | --- |
| `palim286` | The 80286 CPU | both | 0.1.0 | [`d4c92bd`](https://github.com/Palimbit/palim286/commit/d4c92bd66d1291d8adbb58629191ad6efa0a423e) |
| `palimHeadland` | The HT101A and HT102 of the chipset | both | 0.1.0 | [`6112259`](https://github.com/Palimbit/palimHeadland/commit/6112259b21bcd5be20119c4a2cf0308f84610257) |
| `palimOlivetti` | The IOC02 of the board | both | 0.1.0 | [`ac24f9c`](https://github.com/Palimbit/palimOlivetti/commit/ac24f9cb61c1b82885801d248a54394563eb249f) |
| `palimPVGA1A` | The graphics chip | both | 0.1.0 | [`8f95497`](https://github.com/Palimbit/palimPVGA1A/commit/8f95497fb125aaa74dee7224a3f079d6825b56c6) |
| `palimPCPeripherals` | Interrupt, DMA, timer, clock, floppy, serial and parallel chips, and the 8051 of the sound card | both | 0.1.1 | [`be0977d`](https://github.com/Palimbit/palimPCPeripherals/commit/be0977d3428e947f06fb34a584632f101a2fbaed) |
| `palimSoundBlasterPro2` | The sound card | both | 0.1.0 | [`b0b8136`](https://github.com/Palimbit/palimSoundBlasterPro2/commit/b0b81366432716943c13cdf492c3cec22434a442) |
| `palimEMS` | The EMS board | both | 0.1.0 | [`4c299a7`](https://github.com/Palimbit/palimEMS/commit/4c299a706e89db40f6e3a275a9992d652771229a) |
| `palimDriveSound` | The drive sounds | both | 0.1.0 | [`aec9dc4`](https://github.com/Palimbit/palimDriveSound/commit/aec9dc4f02ed7804a20afb3c1e27d2898df11af4) |
| `palim80287` | The 80287 coprocessor | MiSTer | 0.1.0 | [`efa96b1`](https://github.com/Palimbit/palim80287/commit/efa96b11304d73148cc65f85ad029f0f728e190e) |
| `palim8087` | The numeric unit that the 80287 uses | MiSTer | 0.1.0 | [`77f7bfb`](https://github.com/Palimbit/palim8087/commit/77f7bfb6dd7917fd8ece4e2d34d33ac4489cb193) |
| `palimCDROMATAPI` | The CD-ROM drive | MiSTer | 0.1.0 | [`471a82e`](https://github.com/Palimbit/palimCDROMATAPI/commit/471a82e0dbdc169b1426c6c266785b3057173c5e) |

They are Git submodules under `vendor/`. The code by other authors that only
MiSTer uses is under `modules/`. All are compiled unchanged, but for the files
listed in [docs/patched-sources.md](docs/patched-sources.md):

```sh
git submodule update --init
```

## Building

You need Python 3.10 or later and Intel Quartus Prime Lite 21.1.

### SiDi

```sh
python tools/build_sidi.py build/sidi --quartus-bin /path/to/quartus/bin64 \
  --seed 3 --set SOUND_BLASTER=1 --set CDROM=1 --set EMS=1 \
  --set DRIVE_SOUND=1 --bitstream
```

The bitstream is `build/sidi/reports/pcs286.rbf`. Nothing is written to a board
or to an SD card. The menu text carries the date of the build, so two builds of
different days are not the same byte for byte. To repeat the bitstream of version
0.1.0, add `--date 261230`.

The FPGA is nearly full: 21,563 of 22,320 logic elements and all 66 memory
blocks. A small change can make it stop fitting or miss its timing. No
path of the version 0.1.0 bitstream misses its timing, and the script makes no
bitstream when one does.
[verification/sidi-build.json](verification/sidi-build.json) has its figures.

### MiSTer

```sh
python tools/prepare.py mister --output build/mister
python tools/build.py build/mister --quartus-bin /path/to/quartus/bin64
```

`prepare.py` checks every source against the hash in
[config/build-inputs.json](config/build-inputs.json) and copies it into a new
directory. `build.py` runs synthesis, fitting and timing analysis there. The
bitstream is `build/mister/output_files/PCS286.rbf`.
Quartus 21.1 sometimes stops in synthesis with an internal error in
`opt_arm_carry.cpp`. It is a fault of the tool: prepare a new directory and run
it again.

[verification/mister-build.json](verification/mister-build.json) has the figures
of the build of 30 December 2026, made with the fitter seed in
`config/build-inputs.json`. It takes 35,850 of the 41,910 ALMs and 386 of the 553
memory blocks, and the tightest setup path has 0.165 ns to spare.

The menu text carries the date of the build, so two builds of different days are
not the same byte for byte.

## Testing

The `tools/test_*.py` scripts say in their first lines what each one checks and
needs: Icarus Verilog or Verilator, and NASM for some.
`tools/test_sidi_full.py` runs the whole machine on its pins and needs your
BIOS. The components have their own tests in their repositories.

Passing simulation or timing analysis is not the same as being tested on a
board.

## License

Copyright (c) 2026 rtzor (Palimbit) for the project's own work, released under
the [GNU General Public License, version 3 or later](COPYING).

| Part | Author and source | Revision | License |
| --- | --- | --- | --- |
| FM sound chip (`modules/jtopl`, modified) | Jose Tejada Gomez, [jtopl](https://github.com/jotego/jtopl) | [`7ac0c81`](https://github.com/jotego/jtopl/commit/7ac0c819ad274e208206f2acccbbde80aa06ed1a) | GPL-3.0-or-later |
| Floppy drive recordings (in `palimDriveSound`) | Andrés del Campo, [RetroDriveSounds](https://github.com/andresdelcampo/RetroDriveSounds) | [`88a3fd4`](https://github.com/andresdelcampo/RetroDriveSounds/commit/88a3fd41050bc7c0f8f9c3240f3a97146d786e4a) | CC-BY-4.0 |
| Hard disk recording (in `palimDriveSound`) | Marco Bortolin, [IBMulator](https://github.com/barotto/IBMulator) | [`48b5bb7`](https://github.com/barotto/IBMulator/commit/48b5bb7a4733672e6fbc5c8b0e3b945ed5659e27) | GPL-3.0-or-later |
| MiSTer framework (`modules/Template_MiSTer`, two files modified) | Alexey Melnikov (Sorgelig) and others, [Template_MiSTer](https://github.com/MiSTer-devel/Template_MiSTer) | [`5dda373`](https://github.com/MiSTer-devel/Template_MiSTer/commit/5dda37366d02b04b8448da7b322235c1831af811) | Stated in each file |

[NOTICE.md](NOTICE.md) has the details. If you distribute a bitstream, you have
to offer the source it was built from under these terms and keep the credits.

## Project history

The core was developed privately from October 2026 in `palimPCS286-dev`, which
keeps the earlier revisions, the design notes and the work for other boards.
This repository receives the versions that are released, with the files of the
SiDi and MiSTer. Some comments name design notes under `docs/` that are in that
repository and not here.
