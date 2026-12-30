// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The menu of docs/sidi-menu.md: the same pages, names, order and defaults.
// What is not the same: the CD-ROM has two entries (the sheet and its image,
// which the MiSTer mounts apart), there is no CPU speed and no "Load CMOS"
// (the MiSTer mounts the CMOS file itself), and the framework adds its own.
// Status bits: the options start at bit 24. Bits 1 to 23 belonged to the
// menus before this one and nothing reads them, so a settings file saved by
// one of those leaves every option at its default. Bit 0 is Reset.
//  24 Protect A, 25 Protect C, 28:26 RAM, 29 EMS, 31:30 sound card, 32 its
//  IRQ, 33 CD-ROM, 35:34 volume, 36 speaker, 38:37 drive sound.
// The sound entries exist only with PCS286_SOUND_CARD, the CD-ROM ones only
// with PCS286_CDROM (image slots 3 and 4), the trace ones only with
// PCS286_TRACE (bits 6, 7 and 39; status_menumask bit 0 hides them).
localparam CONF_STR={
 "PCS286;;",
 "S0,IMGDSK,Floppy A:;",
 "S2,IMG,Hard disk C:;",
`ifdef PCS286_CDROM
 "S3,ISOCUE,CD-ROM ISO/CUE;",
 "S4,BIN,CD image of the CUE;",
`endif
 "P1,Machine;",
 "P1O[28:26],RAM,1M,2M,4M,512K,16M;",
 "P1O[29],EMS 2MB,Off,On;",
`ifdef PCS286_SOUND_CARD
 "P1O[31:30],Sound card,Sound Blaster,AdLib,None;",
 "P1O[32],SB IRQ,5,7;",
`endif
`ifdef PCS286_CDROM
 "P1O[33],CD-ROM,On,Off;",
`endif
`ifdef PCS286_TRACE
 "P1O[39],Trace tools,Hidden,Shown;",
 "H0P1S3,IMG,Mount trace target;",
 "H0P1T[6],Arm capture;",
 "H0P1T[7],Export trace;",
`endif
 "P2,Drives;",
 "P2O[24],Protect A,On,Off;",
 "P2O[25],Protect C,On,Off;",
 "P3,Audio;",
`ifdef PCS286_SOUND_CARD
 "P3O[35:34],Volume,High,Max,Normal;",
`endif
 "P3O[36],Speaker,On,Off;",
`ifdef PCS286_SOUND_CARD
 "P3O[38:37],Drive sound,Normal,Low,High,Off;",
`endif
 "P4,System;",
 "P4F0,ROM,Load BIOS;",
 "P5,About;",
 "P5-,PCS 286 for MiSTer;",
 "P5-,Version 0.1.0;",
 "P5-,rtzor - palimbit.com;",
 "P5-,GPL-3.0-or-later;",
 "P5-,Build ",`BUILD_DATE,";",
 "P5-,Third-party:;",
`ifdef PCS286_SOUND_CARD
 "P5-,JTOPL2: Jotego;",
 "P5-,Drives: Campo+Bortolin;",
`endif
 "P5-,MiSTer: Sorgelig;",
 "R[0],Reset;",
 "V,v",`BUILD_DATE
};
