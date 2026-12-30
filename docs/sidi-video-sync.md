# SiDi: HSYNC position at the VGA connector and the menu's place

`boards/sidi/pcs286_sidi_osd.sv` is the last stage before the VGA pins of the
SiDi build. It does two things to the picture of the PVGA1A, and both are
board matters: no register of the chip changes, nothing the processor can
read changes (Input Status 1 included), the component `vendor/palimPVGA1A`
is not touched, and the MiSTer build does not use this file.

## HSYNC leaves early: a stand-in

The component takes HSYNC and the visible window from the same counter and
gives them in the same clock (palimPVGA1A issue 55). With the tables of
the card's BIOS the dots then sit too far left for a monitor: in 80-column
text the front porch, pulse and back porch are 45, 108 and 27 dot clocks
where a monitor's 720x400 timing has 18, 108 and 54, and in the 640-dot modes
32, 96 and 32 where 640x480 has 16, 96 and 48. A monitor that goes by its own
table cuts the first column.

In a VGA the dots reach the connector some character clocks after the
counter that makes HSYNC, because they pass through the memory read, the
character generator and the attribute controller, and the tables of the IBM
BIOS count on it (IBM VGA/XGA Technical Reference, section 2, CRT controller
registers 03h to 05h and the mode tables). The PVGA1A data sheet gives the
programmable skews (19-56, 19-57) and not this delay, and no PVGA1A has been
measured. Three character clocks in 9-dot text and two in the 8-dot modes
give the monitor timings above, so that is what the connector does until a
chip is measured:

| dot clock | dots taken | HSYNC earlier than the dots by |
|---|---|---|
| 28.322 MHz | every clock | 27 dot clocks |
| 25.175 MHz | every clock | 16 |
| 28.322 MHz | every second clock (40 columns) | 54 |
| 25.175 MHz | every second clock (320 dots) | 32 |

Delaying the 16 bits of colour would take memory, so the stage moves HSYNC
instead: it measures each line (dot clocks from one falling edge of the
chip's HSYNC to the next, and where it rises) and gives the next line's pulse
that much early. Width, period and polarity are the chip's. The first lines
after a change of mode can be wrong. A line whose HSYNC is low for less than
the advance, or with no HSYNC for 2047 dot clocks, goes out as the chip gives
it. VSYNC is not moved: the chip changes it at the first dot of a line, 108
to 135 dot clocks after the start of the HSYNC pulse, and now 144 (25.175
MHz) or 162 (28.322 MHz) after it.
The menu's own 640x400 frame, shown while the machine is held in reset, is
as it was (16, 96, 48 of 800; 449 lines).

When a real chip gives the delay, the place for it is the component, and
this stage goes back to passing HSYNC on.

## The syncs through a mode change

`boards/sidi/pcs286_sidi_video.sv` sets `FREE_RUNNING_SYNC=1` on the
component: while its display engine is stopped after a change of the registers
the syncs come from the CRTC count, so they go on. Without it the three mode
sets of the BIOS at start-up left 14.1, 23.6 and 9.3 ms without HSYNC on the
pins and a monitor went black. Measured on the whole-machine model
(`sync.txt` of `tests/sidi_full_host.cpp`), the only step left there is one
line of 0.06 ms, at the change of the dot clock.

## The menu in the middle

The menu is 512 dot clocks wide. It starts 64 dot clocks after the first lit
dot of the line when the lit part (visible and not border) is 640 dot clocks
long and 104 when it is 720, whether the chip takes a dot every clock or
every second one. The stage counts dot clocks itself; it does not use the
chip's `raster_x`, which in the graphics modes is 129 dots ahead of the dot
at the pins and in the divided modes counts double dots. The lines are still
those of `raster_y`: lines 128 to 255 of the frame, which is the middle of
400 lines and above it with 480.

## Measured

`tools/test_sidi_av.py` boots `tests/sidi_av_boot.asm` on the whole machine
(Verilator, the user's BIOS), sets each mode with INT 10h, fills the screen
and counts at the VGA pins. Dot clocks: line, pulse, front porch, back porch;
then the menu's margins to the lit part, left and right.

| mode | clock | before | after | menu before | menu after |
|---|---|---|---|---|---|
| 03h, 80x25 text | 28 | 900, 108, 45, 27 | 900, 108, 18, 54 | 63, 145 | 104, 104 |
| 01h, 40x25 text | 28 | 900, 126, 72, -18 | 900, 126, 18, 36 | whole line | 104, 104 |
| 04h, 320x200 four colours | 25 | 800, 112, 48, 0 | 800, 112, 16, 32 | whole line | 64, 64 |
| 06h, 640x200 | 25 | 800, 96, 32, 32 | 800, 96, 16, 48 | -65, 193 | 64, 64 |
| 0Dh, 320x200 sixteen colours | 25 | 800, 112, 48, 0 | 800, 112, 16, 32 | whole line | 64, 64 |
| 13h, 320x200 256 colours | 25 | 800, 96, 32, 32 | 800, 96, 16, 48 | -65, 193 | 64, 64 |
| 10h, 640x350 | 25 | 800, 96, 32, 32 | 800, 96, 16, 48 | -65, 193 | 64, 64 |
| 12h, 640x480 | 25 | 800, 96, 32, 32 | 800, 96, 16, 48 | -65, 193 | 64, 64 |
| the menu's own frame | | 800, 96, 16, 48 | 800, 96, 16, 48 | 64, 64 | 64, 64 |

A back porch of -18 is a pulse that ended 18 dot clocks inside the lit part;
-65 is a menu that began 65 dot clocks before it. In the modes of the
divided dot clock (01h, 04h, 0Dh) the pulse is the longer one of their
tables.

The frame is the same before and after: 449 lines with 2 of pulse, 12 before
and 35 after it for 400 lines (37 and 60 for 350), and 525 with 2, 10 and 33
for 480. The same tool measures the audio pin (docs/sidi-adlib.md).
Simulation only; no monitor has been tried with this.
