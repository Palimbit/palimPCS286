# SiDi: the expanded memory card

`EMS 2MB` puts a 2 MB expanded memory card in a slot: `palim_ems` of palimEMS,
which has the registers of the Lo-tech 2MB EMS Board. It is not an Olivetti
option. Off is the default.

- Page registers 260h-263h, write only; window D0000h-DFFFFh in four parts of
  16 KB. After a reset the window is empty.
- DOS needs the driver of that board, which is not included, in CONFIG.SYS:
  `DEVICE=LTEMM.EXE /p:D000 /i:260`. Its default window is E000h, which is not
  this one.
- Nothing else may use D0000h-DFFFFh: upper memory blocks go elsewhere.
- The card only listens to its ports (`io_write_taken` of `pcs286_system`).
  A byte of the window in one of its 128 pages goes to target 3 of
  `pcs286_sidi_memory`, SDRAM words D00000h-DFFFFFh, through the cache of the
  main memory. The board is an 8-bit card: a word is two cycles. A real one
  would be slower.
- It works with any size of main memory, the 16 MB card included.

`tools/test_sidi_ems.py` runs a program in place of the BIOS in the whole
machine: every page written through one quarter and read through another, words
at odd addresses, a string copy over two quarters, pages that do not exist, main
memory and BIOS after it; 12 and 16 MHz, 1 and 16 MB. Without the card it fails.
LTEMM was not run here.
