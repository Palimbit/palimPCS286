# CD-ROM drive (MiSTer build option)

An optional ISA card: a second IDE channel with one ATAPI CD-ROM drive that
also plays audio discs. The PCS 286 had no such drive; the card is an
expansion: the build includes it (option `cdrom`, on since 2026-12-26) and the
menu turns it on.

| | |
|---|---|
| Ports | 170h-177h (170h as words) and 376h. 377h is not decoded |
| Interrupt | IRQ15 |
| Drive | Device 0, `palim_cdrom_atapi_small` of `vendor/palimCDROMATAPI`, unmodified |
| Absent (menu Off) | the ports read FFh, writes are lost, IRQ15 stays low |

The fixed disk keeps its own channel (1F0h-1F7h, 3F6h, IRQ14), and 3F7h stays
with the diskette adapter. The BIOS of the machine knows one fixed disk
channel only: software reaches the drive through a DOS driver for an ATAPI
CD-ROM at 170h, IRQ15. No driver is in this repository.

## Build

The option is on in `boards/mister-de10-nano/pcs286_options.vh` and in
`boards.mister.options` of `config/build-inputs.json`. To leave the drive out,
turn it off in both and run `tools/update_manifest.py`.

`tools/prepare.py` stops when the two disagree and when `trace` is on too:
the trace capture also uses image slot 3. With the option off none of the
files below is staged, `hps_io` keeps four slots and the menu is as before.

## Menu and disc images

- *CD-ROM drive (restart)*: Off or On, status bit 11, Off in a saved
  configuration of an earlier build. Taken at a restart of the core, as the
  memory size is. The two entries below are hidden while it is Off.
- *CD-ROM ISO/CUE*: an ISO image (2048-byte sectors) or a CUE sheet.
- *CD image of the CUE*: the BIN image (2352-byte sectors) the sheet names.
  The core cannot open a file by name, so it is chosen here. There is a disc
  once both are mounted; the order does not matter.

A new choice is a change of disc; the guest sees Unit Attention.

Sheets: one `FILE`; tracks `AUDIO` or `MODE1/2352`, from 01 in order;
`INDEX 00` and `INDEX 01`; `PREGAP`. A second `FILE`, another track mode,
`POSTGAP`, a track without `INDEX 01` or a position past the image leaves
the drive empty. An image with 2048-byte sectors is mounted directly, without
its sheet. The header of `pcs286_mister_cd_image.sv` has the details.

## Structure

- `rtl/pcs286_system.sv`, parameter `EXTERNAL_CDROM_ENABLE`: the ports go to
  the external I/O channel, 170h as word cycles.
- `boards/mister-de10-nano/pcs286_mister_cdrom.sv`: the card, on that channel
  after `pcs286_ata_io` and before the video.
- `pcs286_mister_cd_image.sv`: the disc from the image slots. Derived from
  `m396f_mister_cd_image.sv` of the palimM396F core, by the same author,
  made smaller: no sector buffer,
  the sheet is parsed as it arrives, and no `MODE1/2048` sheets.
  The drive may leave `sec_rd_ready` low at any word; the host cannot be held
  up, so up to 16 words wait in a queue. A longer wait ends the sector with an
  error. A reset of the drive drops the rest of its sector.
- The CD audio: with the sound card the drive's 44.1 kHz samples are added in
  `pcs286_mister_audio_mix.sv`, in the CPU clock they come in, at the level of
  the menu's *Volume*; without it `pcs286_mister_cd_mix.sv` takes them into the
  service clock and adds them, at full level, to the PC speaker.
- `pcs286_cdrom.sdc`: the clock crossings between the CPU clock and the
  service clock.

## Checks

`tools/test_mister_cdrom.py` (simulation):

- the card and the disc: ISO reads, a short block, a host that does not
  answer, resets in the middle of a read, changes of disc, a CUE with a data
  track and two audio tracks, the audio samples at the sum, rejected sheets;
- a READ of two blocks cut every 101 clocks, from the packet until after its
  end, by SRST, DEVICE RESET or the bus reset; each time IDENTIFY PACKET DEVICE
  and a READ of another block must be right;
- the disc alone with a drive that waits at every word of a sector in turn, at
  random, at the end of the sector and for longer than the queue holds, and
  that is reset in any part of it;
- a guest on the processor and the board: signature, IDENTIFY PACKET DEVICE,
  READ CAPACITY, READ(10) and PLAY AUDIO with IRQ15 through the slave 8259A,
  and the fixed disk at 1F0h with IRQ14 before and during the audio; the
  same machine without the card;
- 13 variants that must fail.

`palim_cdrom_atapi_small` waits while the host uses its registers. With
`--large-drive` all of it runs with `palim_cdrom_atapi`, the drive of the
builds up to 26 December 2026, which never waits.

On the board (24 December 2026) DOS stopped while VIDE-CDD.SYS 2.14 loaded: the
driver repeats TEST UNIT READY while the sense key is 6 and sends no REQUEST
SENSE there, and the drive kept its unit attention until that command.
The pinned drive reports it once.

With that fix the driver loads, a game reads its disc and CD audio plays (same
day), with a faint, regular break in the music. Each sector was read in five or
six requests of one block and the drive's ring left 10 ms for all of them; a
host slower than that leaves silence. A sector is now one request and the ring
holds 93 ms.

Not checked: the music on the board with that change.
