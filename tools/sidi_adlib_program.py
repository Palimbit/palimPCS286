#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""Program of tests/sidi_adlib_tb.sv: finds the AdLib card and sets a tone.

    python tools/sidi_adlib_program.py <directory>   -> ram.hex, rom.hex
"""
import struct, sys
from pathlib import Path
from board_programs import hex_file

def build(out):
    out = Path(out); out.mkdir(parents=True, exist_ok=True)
    code = bytearray(); failures = []
    def e(s): code.extend(bytes.fromhex(s))
    def delay(n): e('b9' + struct.pack('<H', n).hex() + 'e2fe')
    def wr(port, value): e('ba' + struct.pack('<H', port).hex() + f'b0{value:02x}ee')
    # The chip takes a value into an operator when its slot comes, up to one
    # sample (about 20 us) after the write: the program waits, as on the card.
    def fm(reg, value): wr(0x388, reg); wr(0x389, value); delay(20)
    def check(port, mask, value):
        e('ba' + struct.pack('<H', port).hex() + f'ec24{mask:02x}3c{value:02x}7403e9'); failures.append(len(code)); e('0000')
    def mark(value): e(f'c6060030{value:02x}')
    e('fab800108ed88ed0bc0008')
    check(0x1f6, 0xff, 0xf7)            # another device of the channel
    # Every register to 0, as a program does before it uses the card.
    e('b301' + 'ba880388d8ee42b000eeb91400e2fefec380fbf675ea')
    mark(0x11)
    wait = len(code); e('803e013022' + '75f9')   # the bench measures silence, then lets go
    fm(4, 0x60); fm(4, 0x80); check(0x388, 0xff, 0x06); check(0x389, 0xff, 0xff)
    fm(2, 0xff); fm(4, 0x21); delay(600); check(0x388, 0xe0, 0xc0)
    fm(4, 0x60); fm(4, 0x80); check(0x388, 0xff, 0x06)
    e('ba8803b8025aef')                 # a word: register 02h = 5Ah
    check(0x1f7, 0xff, 0xf8)            # and the next device again
    fm(1, 0x20); fm(0x20, 0x01); fm(0x23, 0x01); fm(0x40, 0x10); fm(0x43, 0x00)
    fm(0x60, 0xf0); fm(0x63, 0xf0); fm(0x80, 0x77); fm(0x83, 0x77); fm(0xc0, 0x06)
    fm(0xa0, 0x44); fm(0xb0, 0x32)
    mark(0xcc); e('f4ebfe')
    fail = len(code); mark(0xee); e('faf4ebfe')
    for at in failures: code[at:at + 2] = struct.pack('<h', fail - at - 2)
    hex_file(out / 'ram.hex', {0x10100 + i: v for i, v in enumerate(code)})
    hex_file(out / 'rom.hex', {0x1fff0 + i: v for i, v in enumerate(bytes.fromhex('ea00010010'))})

if __name__ == '__main__':
    build(sys.argv[1])
