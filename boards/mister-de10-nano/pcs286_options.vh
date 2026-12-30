// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// MiSTer build options (docs/mister-build-options.md). Each define here has a
// flag of the same meaning in boards.mister.options of
// config/build-inputs.json; tools/prepare.py refuses to stage when the two
// disagree, and pcs286_audio.sdc reads this file to choose its endpoints.
//
// PCS286_SOUND_CARD: the Sound Blaster Pro 2 of the SiDi build
// (vendor/palimSoundBlasterPro2 with its 8051 program on palim_mcs51 and one
// YM3812, JTOPL2; docs/mister-audio.md) and the sounds of the drives
// (vendor/palimDriveSound). Without it the PC speaker alone reaches the
// MiSTer audio output. To build without the card:
//  1. put two slashes in front of the define below;
//  2. set "sound_card": false in boards.mister.options of
//     config/build-inputs.json;
//  3. run tools/update_manifest.py and build and qualify as usual.
`define PCS286_SOUND_CARD
//
// PCS286_COMPACT_CPU: the COMPACT_CPU parameter of the 80286 of
// vendor/palim286, value 1: fewer registers, the same behaviour clock by
// clock, with the same three-entry queue of decoded instructions
// (docs/palim286-clean-cpu.md). Off here. For the compact CPU: remove the two slashes in front of the
// define below, set "compact_cpu": true in boards.mister.options of
// config/build-inputs.json, run tools/update_manifest.py, then build and
// qualify.
//`define PCS286_COMPACT_CPU
//
// PCS286_TRACE: the MODE CO80 trace capture (pcs286_mister_co80_trace.sv,
// image slot 3 and the trace entries of the menu; docs/mister.md). Off: a
// diagnostic build only, it takes about 1,600 ALMs. For a trace build:
// remove the two slashes in front of the define below, set "trace": true
// in boards.mister.options of config/build-inputs.json, run
// tools/update_manifest.py, then build and qualify.
//`define PCS286_TRACE
//
// PCS286_NPX: an 80287 in the coprocessor socket (palim80287 of
// vendor/palim80287, with the busy latch, IRQ13 and the F0h/F1h controls of
// rtl/pcs286_npx.sv; docs/npx-80287.md). Off: the socket is empty, as in
// every build before it. For a build with the 80287: remove the two slashes
// in front of the define below, set "npx": true in boards.mister.options of
// config/build-inputs.json, run tools/update_manifest.py, then build and
// qualify.
`define PCS286_NPX
//
// PCS286_CDROM: the CD-ROM card (pcs286_mister_cdrom.sv with the ATAPI drive
// of vendor/palimCDROMATAPI: 170h-177h, 376h and IRQ15, image slots 3 and 4,
// CD audio; docs/mister-cdrom.md). Off: no card, as in every build before it.
// Not together with PCS286_TRACE, which uses slot 3. For a build with the
// card: remove the two slashes in front of the define below, set "cdrom":
// true in boards.mister.options of config/build-inputs.json, run
// tools/update_manifest.py, then build and qualify.
`define PCS286_CDROM
