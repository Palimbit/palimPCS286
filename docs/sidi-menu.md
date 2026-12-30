# SiDi: the menu

The menu text is `CONF_CD` (with `CDROM=1`) or `CONF` in
`boards/sidi/pcs286_sidi_storage.sv`, at most 658 characters: it shares one
memory block with the sector buffer, 512 words of 9 bits with 7 bits for each
character. `tools/build_sidi.py` writes it to the
memory file and puts the date of the build in place of `000000`.

| Page | Entry | Status bits | Values |
|---|---|---|---|
| (first) | Floppy A:, Hard disk C:, CD-ROM | | images in slots 0, 1 and 3 |
| Machine | CPU MHz | 3 | 12, 16 (`docs/sidi-speed.md`); at once |
| Machine | RAM | 15:13 | 1M, 2M, 4M, 512K, 16M |
| Machine | EMS 2MB | 4 | Off, On ([sidi-ems.md](sidi-ems.md)) |
| Machine | Sound card | 10:9 | Sound Blaster, AdLib, None |
| Machine | SB IRQ | 11 | 5, 7 |
| Machine | CD-ROM | 12 | On, Off |
| Drives | Protect A, Protect C | 1, 2 | On, Off |
| Audio | Volume | 6:5 | High, Max, Normal |
| Audio | Speaker | 8 | On, Off |
| Audio | Drive sound | 17:16 | Normal, Low, High, Off ([sidi-drive-sound.md](sidi-drive-sound.md)) |
| System | Load BIOS, Load CMOS | | a file; image in slot 2 |
| About | text lines | 31 | not used by the machine |
| (first) | Reset | 0 | |

The entries of the Machine page but the first are what is fitted: they are taken while the
machine is in reset, so a change needs `Reset`. The others act at once. RAM
has the four sizes of the board's banks; 3 MiB is not one of them. 16M is the
board with 4 MiB and a memory card in a slot ([sidi-memory-card.md](sidi-memory-card.md)). A change of
RAM makes the BIOS ask for its setup, because the size in the battery memory
is then another.

Without the CD-ROM its ports 170h-177h and 376h are not answered and it has no
interrupt. Bit 7 is free. 4:3 were the RAM of the first builds: a
settings file of those builds starts with 1M and may start at 16 MHz.

Load BIOS has to stay the first line of its page: the microcontroller sends
the number of the line as the index of the file, and 3 is the disc's.

## Reset

`Reset` stops the machine for some microseconds. The memory goes on: when the
reset cuts a cycle of the processor, the machine takes the answer during the
reset. Before 24 December 2026 it did not, the memory kept the answer and took no
other cycle, and the machine stood still with the last picture until power off.

The board's reset button and `Load BIOS` stop the machine in the same way.
Ctrl+Alt+Del does not: the keyboard controller resets the processor alone, at
the end of an instruction and with no cycle under way.

The module of the fixed disk, the clock and the way to the VGA ports
(`pcs286_sidi_ata_rtc`) took no reset of the machine until 28 December 2026.
A reset that cut one of its accesses left it with an answer that nobody took,
and the restarted machine stopped at its first access to those ports.
Now the reset ends the access. It also resets the fixed disk, as the reset
line of the AT bus does: Device Control, the selected drive, the interrupt and
the command block start anew. The drive first waits for a sector on its way,
as with SRST: a sector of the image is written whole or not at all. The bytes
of the clock chip stay.

`tools/test_sidi_reset.py` resets, at several moments, programs that use the
memory, the VGA, the fixed disk or the clock all the time. An image of the fixed
disk put in, changed or taken out resets the machine too, for 4,096 clocks:
`tools/test_sidi_disk_change.py` changes it while the guest reads and writes.
`tools/test_sidi_reset_phases.py` resets the drive and the CD-ROM at every
phase of a read and of a write, and compares the image. Simulation only.

## Keys while the menu is open

The microcontroller sends the core the press of a key and, while its menu is
open, no releases, not even of the key that opened it. The keyboard of the
machine then saw a key held down for as long as the menu was open and after
it. When the menu opens, the storage module gives the machine the release of
the last key pressed and not released.
