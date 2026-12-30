# Slow devices on one microcontroller (SLOW_ENGINE)

An option for boards short of logic, off by default (`SLOW_ENGINE=0` in
`pcs286_system`, `pcs286_at_devices` and the SiDi top). MiSTer does not use it.

| SLOW_ENGINE | On the microcontroller |
|---|---|
| 0 | nothing; the modules as always |
| 1 | keyboard controller M5L8042-243P, IOC02, keyboard, PS/2 mouse |
| 2 | also the WD37C65 floppy controller |

`rtl/pcs286_slow_devices.sv` is the glue around `palim_slow_engine`
(palimPCPeripherals): port bytes in the engine's data memory, flags, lines,
DRQ2 with its time limit and T/C. The program is `firmware/pcs286_slow.asm`
and `firmware/pcs286_slow_fdc.asm`; `tools/make_slow_firmware.py` writes
`rtl/pcs286_slow_program.sv` and `rtl/pcs286_slow_data.sv`, and `--check`
compares them. The keyboard tables are taken from the RTL of the modules.

With the option the host keyboard and mouse enter as bytes on `key_data`, with
their kind on `mouse_buttons[1:0]`.

## Why a key cannot make the floppy lose a byte

- The 13 us that the host has to serve a byte (22 and 26 us at 300 and 250
  kbit/s) are counted by hardware from DRQ2, and DMA cycles are answered by
  hardware. The program takes no part.
- The program prepares each byte before it is offered. If it is late, the byte
  is offered later: the disk waits for the program, there is no overrun.
- A byte from the image service is stored by hardware when it arrives.
- One pass of the main loop is at most the bound that
  `tools/make_slow_firmware.py` checks at each build. That bound is the
  longest delay other devices add to a step of the floppy.

## Differences from the modules

Floppy:

- An access to 3F2h, 3F5h or 3F7h may wait for the program to take the one
  before: some microseconds. A program that reads 3F5h or 3F7h without a pause
  during a transfer delays the transfer.
- RQM is 0 for some microseconds between command and result bytes.
- FORMAT fills a sector as fast as the image takes it, not at the disk's rate.
- The first step of a seek and its end come up to 1 ms earlier or later; times
  of search and image time-outs have a grain of 125 us.
- 3F7h shows a change of disk some microseconds later, or when the data command
  under way ends. However short, it is not lost.
- In non-DMA reads DIO stays 1 between bytes, while RQM is 0.
- `fdc_read_o` (a diagnostic output) is 0.

Keyboard, mouse and controller:

- Times have a grain of 125 us, 500 us or 4.125 ms: typematic rates are about
  1 % faster, a 60 Hz mouse samples every 16.5 ms.
- Two mouse movements some microseconds apart may leave in one packet where
  the module sends the first one alone.
- An output port pulse (F0h-FFh) lasts eight passes of the main loop, over 6
  us.
- A pulse of output port bits 2 and 3 is ignored.
- The keyboard LEDs are not kept: nothing on these boards shows them.
- Commands that set all key types hold the next key or command for some
  hundreds of microseconds.
- Only the 101-key keyboard.
- The keyboard's tests last 148.5 ms and 297 ms: `KEYBOARD_POR_TICKS`,
  `KEYBOARD_BAT_TICKS` and `KEYBOARD_REPLY_PRIORITY` have no effect.

## Checks

`tools/test_slow_devices.py` runs `tests/slow_kbc_diff_tb.sv` and
`tests/slow_fdc_diff_tb.sv` (the modules and the microcontroller with the same
host, keys, mouse and disk; same answers required) and the negative controls.
Functional simulation only: no timing, fit or hardware claim.
