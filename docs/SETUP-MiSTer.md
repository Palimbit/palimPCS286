# Setting up MiSTer

You need a DE10-Nano with an SDRAM module.

## Files

| Path on the SD card | Contents | Size in bytes |
| --- | --- | --- |
| `_Computer/` | The bitstream | |
| `games/PCS286/boot.rom` | BIOS 1.42 of the PCS 286, followed by the program of the sound card (CT1341 version 3.02) | 131,072 + 4,096 |
| `games/PCS286/boot1.vhd` | Battery memory; start with 1,024 zeros | 1,024 |
| `games/PCS286/` | Floppy disk images, `IMG` or `DSK` | 737,280 or 1,474,560 |
| `games/PCS286/` | Hard disk images, `IMG` | 21,411,840 (20 MB) or 42,864,640 (40 MB) |

MiSTer loads `boot.rom` and mounts `boot1.vhd` when the core starts. The
floppy disk and the hard disk are chosen in the menu. Images are raw, without
a header.

With the BIOS alone in `boot.rom` (131,072 bytes) the machine starts, and the
Sound Blaster has no digitized voice. A file of any other size is refused and
the machine does not start.

`dist/blank-disks/PCS286_blank_20MB_MiSTer.zip` has a blank hard disk,
`PCS286_blank_20MB.img`. In the BIOS set-up choose drive type 1 (615
cylinders, 4 heads, 17 sectors), then use FDISK and FORMAT from your own DOS.
Set `Protect C` to `Off` in the menu first: both drives start protected
against writing.

## Menu

F12 opens it. The first value of each entry is the default. The choices are not
kept by themselves: on the first page press the right arrow, which opens the
`System` page of MiSTer, and choose `Save settings`. They go to
`config/PCS286.CFG`. The `System` page in the table below is another one.

| Page | Entry | Values |
| --- | --- | --- |
| (first) | Floppy A:, Hard disk C: | images |
| (first) | CD-ROM ISO/CUE | `ISO` or `CUE` |
| (first) | CD image of the CUE | the `BIN` that the `CUE` names |
| Machine | RAM | 1M, 2M, 4M, 512K, 16M |
| Machine | EMS 2MB | Off, On |
| Machine | Sound card | Sound Blaster, AdLib, None |
| Machine | SB IRQ | 5, 7 |
| Machine | CD-ROM | On, Off |
| Drives | Protect A, Protect C | On, Off |
| Audio | Volume | High, Max, Normal |
| Audio | Speaker | On, Off |
| Audio | Drive sound | Normal, Low, High, Off |
| System | Load BIOS | `ROM` |
| About | version, build date, credits | |
| (first) | Reset | |

The entries of the Machine page need `Reset`.

When the RAM is not the amount that the BIOS remembers, the next start stops at
a screen titled `BUILT-IN SET-UP`, with the new size already filled in. If that is
the only change, press Enter: the BIOS saves it and starts again by itself. If you
did not mean to change the memory, choose the old size in the menu and use `Reset`.

The BIOS may also ask for other fields there, for example with a new battery
memory file. Enter does not save until all of them have been confirmed. For each
one press its function key, choose the value with Space, or type it in the date
and the time, and press Enter, even if the value was right. Esc leaves without
saving.

Keys pressed while the machine starts can make the BIOS show `Keyboard Error`
and `Press F1 to continue`. Press F1.

## Drivers

They are not included.

- EMS: `DEVICE=LTEMM.EXE /p:D000 /i:260` in CONFIG.SYS. Nothing else may use
  D0000h-DFFFFh.
- Sound Blaster: 220h, IRQ 5 or 7 as in the menu, DMA 1.

## CD-ROM

The drive is on the second IDE channel, 170h and IRQ 15, and needs an ATAPI
driver in DOS, which is not included. A `CUE` sheet has to name one file with
sectors of 2,352 bytes; [mister-cdrom.md](mister-cdrom.md) has the details.

## Changing images while the machine runs

- A: the drive is empty for 3 seconds. Do it with the drive at rest. If a copy
  was under way, put the first disk back before giving any answer to DOS.
- C: mounting, changing or taking out the image restarts the PC. Save your work
  first and wait for the DOS prompt: a file that was being copied is left
  unfinished. An image saved in the settings is there from the first start.
