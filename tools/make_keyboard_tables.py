#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""Write rtl/pcs286_keyboard_tables.sv from the tables of the keyboard.

    python tools/make_keyboard_tables.py [--check]

The sources are the set3_code and set3_default functions of
rtl/pcs286_set2_keyboard.sv and rtl/pcs286_set2_to_set1.sv; the output is the
same data as one registered 1024 x 9 table. --check only compares.
"""
import re
import sys
from pathlib import Path

RTL = Path(__file__).resolve().parents[1] / 'rtl'
OUT = RTL / 'pcs286_keyboard_tables.sv'


def build():
    kbd = (RTL / 'pcs286_set2_keyboard.sv').read_text(encoding='utf-8')
    set1 = (RTL / 'pcs286_set2_to_set1.sv').read_text(encoding='utf-8')
    rom = {}
    for a, v in re.findall(r"9'h([0-9a-f]{3}):set3_code=\{1'b1,8'h([0-9a-f]{2})\};", kbd):
        rom[int(a, 16)] = '9\'h%03x' % (0x100 | int(v, 16))
    a, x, y = re.search(r"9'h([0-9a-f]{3}):set3_code=\{1'b1,KEYBOARD_102\?8'h(\w\w):8'h(\w\w)\};", kbd).groups()
    rom[int(a, 16)] = "KEYBOARD_102?9'h1%s:9'h1%s" % (x, y)
    # Pause: its first byte, and its last one, which the keyboard looks up
    # with the E0h bit set.
    assert 0x0e1 not in rom and 0x177 not in rom
    rom[0x0e1] = rom[0x177] = "9'h162"
    translated = {int(a, 16): int(v, 16) for a, v in re.findall(r"^\s*8'h(\w\w):scan_out=8'h(\w\w);", set1, re.M)}
    for a in range(256):
        rom[0x200 + a] = "9'h%03x" % translated[a]
    for a, v in re.findall(r"8'h(\w\w):set3_default=\{1'b1,2'b(\d\d)\};", kbd):
        rom[0x300 + int(a, 16)] = "9'h%03x" % (4 | int(v, 2))
    text = '''// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Written by tools/make_keyboard_tables.py; do not edit. The tables of
// pcs286_set2_keyboard and pcs286_set2_to_set1 in one block RAM:
//  000h-1FFh {E0h prefix, set 2 code}: bit 8 a key, bits 7-0 its set 3 code;
//            0E1h and 177h are the first and last byte of Pause;
//  200h-2FFh set 2 code: set 1 code;
//  300h-3FFh set 3 code: bit 2 a key, bit 1 typematic, bit 0 sends a break.
`timescale 1ns/1ps
module pcs286_keyboard_tables #(parameter KEYBOARD_102=0)(input wire clk,input wire [9:0] address,output reg [8:0] q);
 (* romstyle="M9K" *) reg [8:0] entries[0:1023];
 integer i;
 initial begin
  for(i=0;i<1024;i=i+1)entries[i]=9'h000;
'''
    for a in sorted(rom):
        text += "  entries[10'h%03x]=%s;\n" % (a, rom[a])
    return text + " end\n always @(posedge clk)q<=entries[address];\nendmodule\n"


if __name__ == '__main__':
    text = build()
    if '--check' in sys.argv:
        if OUT.read_bytes().replace(b'\r\n', b'\n') != text.encode():
            sys.exit('keyboard tables differ from their sources')
        print('PASS keyboard tables')
    else:
        OUT.write_bytes(text.encode())
