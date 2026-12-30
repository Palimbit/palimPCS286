// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// I/O port decode of the PCS 286 board for the devices behind
// pcs286_at_devices. The system board ports 000h-0FFh are decoded by the
// HT101A (palim_ht101a of palimHeadland: cs_* below, from [A] and [G]); this
// module adds the ports of the board's other chips and names the holes.
// Every claimed port names its source; every other port is a hole. Sources:
//  [A]  IBM 5170 Technical Reference 6280070 (1985), p. 1-37, I/O address
//       map (part 1, system board 000h-0FFh) and p. 1-38 (part 2, I/O
//       channel); the G2 GC101/GC102 data sheet describes a "PC/AT
//       compatible" set and gives no port table of its own;
//  [G]  G2 GC101 data sheet: /CS8042, RTCAS//RTCRD//RTCWR, /NPCS, the
//       8237A, 8259A, 8254 and 74LS612 functions (pp. 1-9);
//  [D]  the data sheet of the board chip at that address (VL16C451,
//       WD37C65), as recorded in the integration documents;
//  [B]  PCS 286 BIOS 1.42 accesses (F000 offsets);
//  [P]  the Paradise PVGA1A setup ports, outside this step.
// Aliases: [A] gives each system board device a range (020h-03Fh, ...); it
// does not say whether the GC101 decodes the whole range or only the
// register addresses, and BIOS 1.42 uses only the register addresses. The
// decode takes the register addresses only (unknown).
`timescale 1ns/1ps
module pcs286_io_decode #(parameter FDC_ENABLE=0)(input wire [15:0] port,
 // The cycle is a write (IOW); 0 for a read.
 input wire write,
 // HT101A chip selects of the same port.
 input wire cs_dma,cs_pic,cs_pit,cs_8042,cs_port61,cs_rtc,cs_npx_control,
 output wire kbc_ioc,pic,pit,dma,rtc,port61,npx_absent,lpt,com,video_setup,fdc,fdc_open,claimed_elsewhere,hole);
 // 8042 (/CS8042: 60h/64h) and the IOC02 share the keyboard controller
 // path. The IOC02 answers reads and writes of 68h and 6Ah and writes of 6Ch
 // ([B] F000:3C14-3D72; the PCS 386SX BIOS 1.14 writes 6Ch, F000:0971;
 // palimOlivetti docs/ioc02.md); a read of 6Ch is not answered.
 assign kbc_ioc=cs_8042||port==16'h68||port==16'h6a||(write&&port==16'h6c);
 // The HT101A functions: the 8259A pair, the 8254, the 8237A pair with the
 // 74LS612 (90h-9Fh and odd C1h-DFh are holes, #24), the RTC with the NMI
 // mask, port 61h.
 assign pic=cs_pic;
 assign pit=cs_pit;
 assign dma=cs_dma;
 assign rtc=cs_rtc;
 assign port61=cs_port61;
 // F0h clear busy, F1h reset of the math coprocessor; no 80287 is fitted in
 // this profile (docs/npx-absent-controls.md). /NPCS (F8h-FFh) selects no
 // device here: those ports are holes.
 assign npx_absent=cs_npx_control;
 // VL16C451: CSP~ 378h-37Ah, CSA~ 3F8h-3FFh ([A] printer port 1, serial
 // port 1; [D]).
 assign lpt=port>=16'h378&&port<=16'h37a;
 assign com=port>=16'h3f8&&port<=16'h3ff;
 // PVGA1A setup ports 46E8h and 102h ([P]).
 assign video_setup=port==16'h46e8||port==16'h0102;
 // WD37C65: 3F2h, 3F4h, 3F5h, 3F7h ([D]); 3F0h, 3F1h, 3F3h are in the
 // diskette range of [A] (3F0h-3F7h) with no device on the board.
 assign fdc=FDC_ENABLE&&(port==16'h3f2||port==16'h3f4||port==16'h3f5||port==16'h3f7);
 assign fdc_open=FDC_ENABLE&&(port==16'h3f0||port==16'h3f1||port==16'h3f3);
 // Claimed by a device that does not answer here: the diskette range of [A]
 // (3F0h-3F5h, 3F7h; 3F6h is the fixed disk's) when the floppy is off, and
 // the video range 3B0h-3DFh ([A] monochrome, EGA, colour adapters; [P]).
 assign claimed_elsewhere=(port>=16'h3f0&&port<=16'h3f5)||port==16'h3f7||(port>=16'h3b0&&port<=16'h3df);
 assign hole=!(kbc_ioc||pic||pit||dma||rtc||port61||npx_absent||lpt||com||video_setup||claimed_elsewhere);
endmodule
