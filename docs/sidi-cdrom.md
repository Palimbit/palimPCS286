# ATAPI CD-ROM of the SiDi build

`CDROM=1` on `pcs286_sidi_top` puts a second IDE channel in a slot of the
PCS 286: 170h-177h and 376h, IRQ 15, with one device, an ATAPI CD-ROM whose
disc is an image on the board's SD card. The default is 0, and then the build
is the one without the channel. The machine's own IDE channel (1F0h-1F7h,
3F6h, 3F7h) is the same in both. The MiSTer build does not use this
parameter.

    python tools/build_sidi.py <directory> --set SOUND_BLASTER=1 --set CDROM=1

On the board, on 23 December 2026, a game ran from a disc image with the
VIDE-CDD driver. The audio of a disc has been simulated only.

## Parts

- `boards/sidi/pcs286_sidi_cdrom.sv`: the slot and the device. The accesses
  to the channel's ports stay there and the others go on to the machine's
  devices. It holds the device's registers, one buffer for a block of data
  and the interrupt line; the packet commands are answered by the board's
  microcontroller.
- `boards/sidi/pcs286_sidi_spi.sv` answers the microcontroller's question for
  the core's features and gives the frames of the data select to the device.
- `boards/sidi/pcs286_sidi_storage.sv` has the menu entry and keeps the disc
  image apart from the three drive images (below).
- `pcs286_system` sends 170h-177h and 376h to the external I/O channel with
  `EXTERNAL_CDROM_ENABLE=1`, and takes 170h as a 16-bit port.

## Ports

| Port | read | written |
|---|---|---|
| 170h | data, 16 bits | data, 16 bits |
| 171h | Error | Features |
| 172h | Sector Count: interrupt reason | Sector Count |
| 173h | Sector Number | Sector Number |
| 174h, 175h | Cylinder: byte count | Cylinder: byte count limit |
| 176h | Device/Head | Device/Head |
| 177h | Status; takes the interrupt back | Command |
| 376h | Alternate Status | Device Control: bit 1 nIEN, bit 2 SRST |

377h is not the card's: it reads as a port nobody answers, and the diskette
change bit stays at 3F7h alone. Status is BSY, DRDY, DRQ and ERR in bits 7,
6, 3 and 0; bit 4 follows DRDY; the others are 0.

## What the device answers and what the microcontroller answers

Sections and pages are those of ATA/ATAPI-4 (T13/1153D revision 18, 1998);
SFF-8020i revision 2.6 describes the same device for CD-ROM drives.

The device itself:

- The signature of a packet device, Sector Count 01h, Sector Number 01h,
  Cylinder Low 14h, Cylinder High EBh (9.1, page 210), with Error 01h and
  Status 00h, after power on and the machine's reset, after SRST (9.3: BSY is
  set while SRST is 1) and after DEVICE RESET (08h; 9.4, page 219: ERR, DRQ
  and the other bits cleared, DRDY not set, no interrupt, the DEV bit kept).
  Power on, the machine's reset and SRST clear Device/Head. DRDY is set by
  the first answer to a command after that, and stays.
- EXECUTE DEVICE DIAGNOSTIC (90h; 9.5): signature, Error 01h, device 0
  selected, an interrupt. It is taken with either device selected.
- IDENTIFY DEVICE (ECh): aborted, with the signature in the registers
  (8.12.5.2, pages 77 and 78), which is how a host tells a packet device.
- SET FEATURES (EFh) with Features 03h for the PIO transfer modes (Sector
  Count 00h, 01h, 08h to 0Fh): accepted, nothing changes. Any other: aborted.
- PACKET with bit 0 of Features set (DMA): aborted. There is no DMA.
- Every other command but A0h and A1h: aborted (Status 51h, Error 04h, an
  interrupt).
- A command written while BSY or DRQ is set is ignored, but for DEVICE RESET
  and EXECUTE DEVICE DIAGNOSTIC.
- Device 1 is absent, in the way of a device 0 with no device 1 (9.16.1):
  with device 1 selected Status and Alternate Status read 00h, commands other
  than EXECUTE DEVICE DIAGNOSTIC are ignored, the interrupt line is low, and
  the other registers are the same ones.
- nIEN (Device Control bit 1) holds the interrupt line low; an interrupt that
  is pending shows when nIEN is cleared. Only reading Status takes it back;
  Alternate Status does not.
- The end of a packet command (9.11, figure 16, pages 235 to 238). When the
  host has read the last word of the last block, the device clears DRQ, shows
  interrupt reason 3 (I/O and C/D) in Sector Count and raises the
  interrupt. The microcontroller says that a block is the last one when it
  writes it; it does not wait for the host to read it, so the device keeps
  that to itself until then.
- The byte count limit. The host's limit is given to the microcontroller as
  at most the buffer's size and even: 0, FFFFh and anything greater read as
  the buffer's size, an odd limit as the even one below it, 1 as 1. Every
  block then fits the buffer and has the byte count the host reads in the
  Cylinder registers. The last block of a command may be odd; its last word
  has 00h above the last byte.
- Word 49 of the IDENTIFY PACKET DEVICE data reads 0200h (LBA, no DMA)
  whatever the microcontroller sends: its data say DMA and no LBA.

The microcontroller, through the device's registers and buffer:

- IDENTIFY PACKET DEVICE (A1h): 512 bytes, one block, an interrupt.
- PACKET (A0h): it asks for the 12 bytes of the command packet (interrupt
  reason 1, DRQ, no interrupt), reads them, and answers the command of the
  disc: data in blocks (interrupt reason 2, DRQ, an interrupt for each), a
  parameter list from the host (interrupt reason 0), or the end, with Error
  holding the sense key and ERR when it failed. The commands of a disc, the
  table of contents, the sense data and the answers with no disc in are its
  own.

A host that resets the device in the middle of a command leaves the
microcontroller working on it. Until it ends that command, what it writes is
dropped, and a new command of the host waits with BSY set.

## The disc

The first page of the menu has one more entry, `CD-ROM`, for a file of type CUE or ISO
(`S3C,CUEISO,CD-ROM;`). A CUE file names the tracks of the disc and their
files; an ISO file is one data track of 2,048-byte sectors. Choosing a file
puts the disc in; the firmware has no entry to take it out but the one of the
same menu line. The `CD-ROM` line of the Machine page takes the
drive and its card away at the next reset ([sidi-menu.md](sidi-menu.md)).
No disc at power on: the device is there and its commands
answer that there is no medium.

A CUE sheet with one `MODE1/2352` track in a single file is such a disc: the
firmware takes the 2,048 bytes of data out of each sector of 2,352, and the
core sees the same blocks as with an ISO file.

### Its audio

After PLAY AUDIO the firmware asks with C0h frames whether one more sector
fits and sends each one, 2,352 bytes, in a D0h frame. `pcs286_sidi_cdda` puts
them in a ring of 32 KB in the SDRAM (186 ms) and takes one pair of 16-bit
samples every 1/44100 s; each reads the SDRAM once, so no block RAM is used.
With nothing in the ring the output is silent. The samples join the mix after
the sound card, at 1/4, 1/2 or all of the range for the volumes Normal, High
and Max. The CD volume register of the card's mixer does not reach them.

- The firmware ends the audio when the host reads data from the disc.
- What is in the ring is still heard after a pause or a stop.
- The firmware goes on playing over a reset of the machine, which it does not
  see. The device then empties the ring and answers "no room" until the host
  sends a command that reads or plays the disc (28h, A8h, 45h, 47h-49h).
- The firmware reads the audio from the one file it holds open: a CUE sheet
  with its tracks in several files is not expected to play.

### The fixed disk is never touched

The firmware announces a disc image to the core as it announces a new image
for the fixed disk: the image's size, then "image in slot 1". Before that it
sends the number of the menu entry as the index of the file: 3 for the disc,
1 for the fixed disk. The storage module takes an announcement for slot 1 as
the disc's, and leaves the fixed disk alone, when the last index was 3.

Taking a disc out and taking the fixed disk's image out are the same two
commands, size 0 and "image in slot 1", with no index. The firmware sends
them only for an image it holds, so the storage module keeps which of four
cases the firmware may be in (nothing, a disc, a fixed disk image, both) and
follows every announcement:

- With only one of the two in, it is known which one went.
- With both in, it is not. The fixed disk stays, and both "only the disc" and
  "only the fixed disk" stay possible. The next image taken out is then the
  other one, and the fixed disk goes with it.
- The fixed disk goes only when no possible case has its image. So it is
  never removed, changed or given another size while the firmware holds its
  image, whatever the order. What can happen is the opposite: the fixed
  disk's image was taken out with a disc in, and the core still shows a
  fixed disk until the disc is taken out too or another image is put in.

A change of the fixed disk's image resets the machine, and a disc does not. The
last case is the exception: taking the fixed disk's image out first resets
nothing, and taking the disc out after it does.

The sectors of the fixed disk are asked for as unit 1 and those of the disc
never through that path, so a write of the fixed disk cannot reach the disc
image. An image announced for slot 3 (a file named after the core with the
extension HD3) is ignored.

## The microcontroller's firmware

The interface is that of mist-firmware, release `firmware_260409`, read at
commit `f0d5596d9e0a10355291a99ac3beb6b8fab85375` (`hdd.c`, `user_io.c`,
`menu-8bit.c`). The core does not need a change of it. Against its master
`8eac477` the IDE service differs in three corrections of the audio commands
of a disc and in the fixed disk's sector transfers, none in the frames below.

- The core's features (command 80h of the user select) are 00000200h: an
  ATAPI CD-ROM as the first device of the second channel. With `CDROM=0` the
  question is not answered, as before.
- Every round of the firmware's loop reads a status byte on the data select.
  Bit 2: a command waits, or the block written before has been read. Bit 3:
  the host has written the block that was asked for.
- 80h reads the registers, 90h writes Error, Sector Count, Sector Number and
  Cylinder, A0h writes a block, B0h reads the block the host wrote, F0h says
  what the device is to show: 80h the end, 20h packet data, 10h interrupt,
  08h a block for the host, 04h a block from the host, 01h error.
- FAh (the units present) is not used. C0h and D0h, the audio of a disc, are
  not answered: see below.

The status bits are read by the SPI clock, which runs only inside a frame,
and what a frame changes is known some cycles after it. So every A0h and F0h
frame is counted on the SPI clock and again when its bytes have had their
effect, and both bits read 0 while the two counts differ.

## The buffer

`BUFFER_BYTES` of `pcs286_sidi_cdrom` is the size of the buffer and the
greatest block: 2,048 bytes, two M9K blocks, a whole sector in one block. With
1,024 it is one M9K block, and a sector comes in two blocks with one
interrupt each. It must be a power of two. The deliverable has 2,048.

## Left out

- Device 1.
- 377h.
- DMA, and with it the DMA transfer modes of SET FEATURES.
- The power management commands, NOP and the other commands a packet device
  may have besides the ones above: aborted.

## What the documents do not settle, and what was chosen

- Status bit 4 (DSC for a packet device) follows DRDY.
- A byte count limit of 0 with a command that transfers data: 8.21.4 says the
  command is aborted. The firmware takes 0 as FFFEh, and the device gives the
  buffer's size; the command is not aborted.
- An odd limit greater than 1 is taken as the even one below it, so that only
  the last block of a command is odd (8.21.4).
- The firmware aborts IDENTIFY DEVICE with Error 02h; the device answers it
  itself with 04h (ABRT).
- The firmware waits 20 ms for the command packet after it asked for it, and
  then ends the command with an error.
- READ(10) with a length of 0 is never ended by the firmware: the host sees
  BSY until it resets the device.

## Checks

    python tools/test_sidi_cdrom.py <new directory> [--bytes 1024] [--mutants]
    python tools/test_sidi_cdrom_machine.py --bios <file> --output <new directory> [--sound]
    python tools/test_sidi_full.py --bios <file> --output <new directory> --sound --cdrom

The first is the card, the storage module and its SPI block between a host
and a model of the microcontroller on the SPI pins, written from the frames
above (`tests/sidi_cdrom_tb.sv`). The host issues the register sequences of
the document: the signature after power on, SRST, DEVICE RESET and the
machine's reset, also in the middle of a command; device 1; IDENTIFY DEVICE
and IDENTIFY PACKET DEVICE; packet commands with and without a disc, with
byte count limits of 2,048, FFFEh, 0, FFFFh, 1,024, 255, 15, 7 and 1; a
parameter list written by the host; nIEN; the commands the device answers
itself. It compares every register, the interrupt line at each step and every
byte, and the ports that are not the card's. With `--mutants` each of a list
of one-line changes must make it fail; three still pass. `tools/test_sidi_reset_phases.py --only cd`
cuts a READ(10) of two sectors with SRST, DEVICE RESET and the machine's reset
at every phase (`+resets`).

The second boots `tests/sidi_cdrom_boot.asm` from a floppy in the whole
machine on its pins, with the microcontroller's IDE service in the host
model: the ports of both channels, SRST, IDENTIFY PACKET DEVICE, sector 16 of
a disc image made by the tool, the interrupts on IRQ 15, then a sector of the
fixed disk. The third is the whole machine with the BIOS and the test disk
of the build without the channel.

`tests/sidi_storage_tb.sv` with `CDROM=1` has the menu text, the features and
the announcements of a disc and of an image in slot 3 between accesses to the
three drives.
