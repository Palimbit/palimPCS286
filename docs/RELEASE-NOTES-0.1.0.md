# palimPCS286 0.1.0

First version, experimental. It recreates the Olivetti PCS 286 on SiDi and MiSTer boards.

## What is included

The core reproduces the 80286 at 12 MHz, the Headland chipset and the Paradise PVGA1A VGA with
256 KB of video memory. It has a 3.5-inch floppy drive (720 KB and 1.44 MB), a hard disk of 20 or
40 MB, keyboard, PS/2 mouse, clock, serial port and speaker.

It also brings things that the PCS 286 did not have from the factory, and that you can turn off in
the menu: a card compatible with the Sound Blaster Pro 2 or the AdLib, a CD-ROM drive with music, a
2 MB EMS board, up to 16 MB of memory and the sound of the drives. The music chip of the card is an
OPL2, not the OPL3 of a real Sound Blaster Pro 2. Only MiSTer has the 80287, which is always fitted.
On the SiDi you can choose in the menu between the 12 MHz of the original machine and 16 MHz,
without a restart.

## What you need

The core comes without the BIOS, the program of the sound card, DOS or drivers. The names and sizes
of the files are in [SETUP.md](SETUP.md) for the SiDi and in [SETUP-MiSTer.md](SETUP-MiSTer.md) for
MiSTer.

The disks start write-protected on both boards. Before you install DOS on the hard disk, set
`Protect C` to `Off` in the menu.

## If you come from an earlier build on MiSTer

The menu goes back to its defaults once, because the settings are now stored in another place. The
memory is then 1 MB. If you had chosen another size, the machine stops while it starts, at a screen
titled `BUILT-IN SET-UP`: the BIOS has found a different amount of memory from the one it
remembered. Press Enter, and the PC saves the change and starts again. To keep the memory you had,
choose it in Machine > RAM and use `Reset`.

## Known limits

- The LAN password of the BIOS has no effect: the PC starts with the keyboard unlocked.
- Changing a floppy disk in the middle of a copy can damage the new disk. Do it with the drive at
  rest. If you have already changed it, put the first disk back before you answer DOS.
- Changing the image of C: restarts the PC. Do it with DOS at rest. On the SiDi, if a CD image is in too,
  take it out before you take out the one of C:. With both in, the PC does not restart.
- The sound card does not have the output filters of the original and may sound brighter.
- The 12/6 option of the BIOS Set-Up is hardly noticeable. In a simulation of the SiDi, a loop of
  port reads takes 14 % longer than with 12/12. The wait states that the chipset adds to the ports
  are there on MiSTer, but not on the SiDi.
- The video chip does not serve some unusual memory settings, such as chain-4 at B8000h.
- On the SiDi, CD music has only been simulated: the game played from a CD on the board had no audio
  tracks.
- The choices of the menu are not kept by themselves. On the first page of the menu press the right
  arrow, which opens the `System` page of the board, and choose `Save settings`. On MiSTer they go to
  `config/PCS286.CFG`.
- On the SiDi, `Save settings` may save nothing if `PCS286.CFG` is missing from the root of the
  card, and nothing tells you. The package has one with the factory settings in
  `blank-disks/PCS286_SiDi_menu_settings.zip`.
- On the SiDi, the blank hard disk of the package has not been tried on a board.
- On the SiDi, if the SD card takes more than 1.4 seconds over a sector, the program may get a disk
  error. The sector is not lost, and the LED stays on until you load the core again.
- On MiSTer, the 80287 gives 03FFh as its control word after FNINIT, like an 8087. The Intel documents
  do not agree on the value for the 80287, and no real chip has been measured.
- On MiSTer the core is set for SDRAM modules of speed grade -7. The margin of the read has not been
  measured on a board.
- It has not been compared with a real PCS 286 and it is not cycle-exact.

## Bitstreams

Built on 30 December 2026. SHA-256:

- SiDi: `87c9880aff669d7a95fabdfab1038e29b269c562df9c447adf6cca8b0a7fc621`
- MiSTer: `25c83e5b677aeecb7a79988b787d35dc46bb3f8cf64a6fc449b26abf180bf0c9`

License: GPL-3.0-or-later; the parts by other authors keep theirs, listed in
[NOTICE.md](../NOTICE.md). It has no relation with Olivetti.
