# Setting up the SiDi

## Files

Copy the bitstream to the SD card and load it from the menu of the board. The
board looks for these files in the root of the card:

| File | Contents | Size in bytes |
| --- | --- | --- |
| `PCS286.ROM` | BIOS 1.42 of the PCS 286, followed by the program of the sound card (CT1341 version 3.02) | 131,072 + 4,096 |
| `PCS286.HD0` | Floppy disk in A: | 737,280 or 1,474,560 |
| `PCS286.HD1` | Hard disk C: | 21,411,840 (20 MB) or 42,864,640 (40 MB) |
| `PCS286.HD2` | Battery memory; start with 512 zeros | 512 |

With the BIOS alone in `PCS286.ROM` the machine starts, and the Sound Blaster
has no digitized voice.

`dist/blank-disks/PCS286_blank_20MB.zip` has a blank hard disk. In the
BIOS set-up choose drive type 1 (615 cylinders, 4 heads, 17 sectors), then use
FDISK and FORMAT from your own DOS. Set `Protect C` to `Off` in the menu first:
both drives start protected against writing.

A CD-ROM image is a CUE or ISO file, chosen in the menu.

## Changing images while the machine runs

- A: another floppy can be chosen at any time. The drive is empty for 3 seconds,
  as if the disk were being changed by hand. Do it with the drive at rest: in
  the middle of a copy DOS says that the drive is not ready. Put the
  first disk back before giving any answer, abort included: DOS may write the
  file table or the rest of the copy of the first disk to the new one.
- C: choosing an image, or taking it out, restarts the PC by itself. Leave DOS
  at rest first, as before switching off: a file being written is cut short.
  If a CD-ROM image is in, take it out before the hard disk's: with both in,
  the board does not tell the core which of the two went, and the PC goes on
  without restarting. Choosing another image is not affected.
- If the SD card takes more than 1.4 seconds with a sector, the program gets a
  disk error, or waits while the BIOS tries again. The sector is not lost: it is
  used when it comes. The board's LED stays lit from then on, until the core is
  loaded again.

## Menu

F12 opens it. The entries of the Machine page but the CPU speed need `Reset`.
The first value of each entry is the default. The choices are not
kept by themselves: on the first page press the right arrow, which opens the
`System` page of the board, and choose `Save settings`. The `System` page in the
table below is another one. The choices go to `PCS286.CFG`, in the root of the
card, but the board may not create the file. If it is
not there, unzip `dist/blank-disks/PCS286_SiDi_menu_settings.zip` into the root:
it has the factory settings. To go back to them later, put that file in place of
yours. Do not just delete `PCS286.CFG`, because the board may not create it again.

| Page | Entry | Values |
| --- | --- | --- |
| (first) | Floppy A:, Hard disk C:, CD-ROM | images |
| Machine | CPU MHz | 12, 16 |
| Machine | RAM | 1M, 2M, 4M, 512K, 16M |
| Machine | EMS 2MB | Off, On |
| Machine | Sound card | Sound Blaster, AdLib, None |
| Machine | SB IRQ | 5, 7 |
| Machine | CD-ROM | On, Off |
| Drives | Protect A, Protect C | On, Off |
| Audio | Volume | High, Max, Normal |
| Audio | Speaker | On, Off |
| Audio | Drive sound | Normal, Low, High, Off |
| System | Load BIOS, Load CMOS | files |
| About | version, build date, credits | |
| (first) | Reset | |

When the RAM is not the amount that the BIOS remembers, the next start stops at
a screen titled `BUILT-IN SET-UP`, with the new size already filled in. If that is
the only change, press Enter: the BIOS saves it and starts again by itself. If you
did not mean to change the memory, choose the old size in the menu and use `Reset`.

The BIOS may also ask for other fields there, for example with a new battery
memory file. Enter does not save until all of them have been confirmed. For each
one press its function key, choose the value with Space, or type it in the date
and the time, and press Enter, even if the value was right. Esc leaves without
saving.

`Load CMOS` lists only files that end in `.NVR`. `PCS286.HD2` is not among them:
the board opens it by itself from the root of the card.

## Drivers

They are not included.

- EMS: `DEVICE=LTEMM.EXE /p:D000 /i:260` in CONFIG.SYS. Nothing else may use
  D0000h-DFFFFh.
- CD-ROM: an ATAPI driver on the second IDE channel, 170h and IRQ 15.
- Sound Blaster: 220h, IRQ 5 or 7 as in the menu, DMA 1.
