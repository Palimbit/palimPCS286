# SiDi: the 16 MB memory card

`RAM 16M` is the PCS 286 with its 4 MiB and a memory card in a slot. It is not
an Olivetti option: no document of one was found. It exists because the 80286
and the slots address 16 MB.

- The HT101A is as it was. Every address from 1 MiB up that it leaves to the
  I/O channel goes to the card (`ram_mib` 5 of `pcs286_memory`): with the
  4 MiB of the board, from 460000h to FDFFFFh.
- The BIOS keeps FE0000h-FFFFFFh, so the memory above 1 MiB ends at 15,232 KB.
- The card is as fast as the memory of the board, cache included. A real card
  on the bus would be slower.

The SDRAM (32 MB) holds, by word address, main memory at 000000h, the video
memory at 800000h, the audio of a disc at C00000h and the BIOS at FF0000h.

## Checked, in simulation

- Whole machine with a program in place of the BIOS: a word and a byte in
  twelve 64 KB banks from 10h to FDh. With 16M all read back; with 4M the eight
  of the card do not.
- `tests/sidi_memory_tb.sv`, `tests/sidi_cdda_tb.sv`: main memory over the
  places the video memory had, with the scan-out and the audio running.
