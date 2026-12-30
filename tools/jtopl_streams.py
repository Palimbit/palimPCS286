#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""Register streams for tests/jtopl_compact_tb.v: jtopl_streams.py NAME SEED > file.hex

One line a step: cen ticks to wait, action (0 write, 1 rst on, 2 rst off,
3 end, 4 start comparing), address bit and data."""
import random, sys
name, seed = sys.argv[1], int(sys.argv[2]); R = random.Random(seed); out = []
OPS = [0,1,2,3,4,5,8,9,10,11,12,13,16,17,18,19,20,21]
def ev(wait, op, addr=0, data=0): out.append('%04x%x%03x' % (wait, op, (addr << 8) | data))
def wr(reg, val, gap=80):
    ev(gap, 0, 0, reg); ev(8, 0, 1, val & 255)       # gap: cen ticks (72 a sample)
def wait(samples):
    while samples > 0:
        k = min(samples, 900); ev(k * 72, 0, 0, 0); samples -= k   # address 0 write: harmless
def reset(n=160):
    ev(8, 1); ev(n, 2)
def clear():
    for r in range(256): wr(r, 0)
    wr(1, 0x20)
def voice(ch, mod=None, car=None, fb=0, con=0):
    m, c = OPS[ch // 3 * 6 + ch % 3], OPS[ch // 3 * 6 + ch % 3 + 3]
    for o, p in ((m, mod), (c, car)):
        p = p or {}
        wr(0x20 + o, p.get('r20', R.randrange(256))); wr(0x40 + o, p.get('r40', R.randrange(0x30)))
        wr(0x60 + o, p.get('r60', R.randrange(256) | 0x80)); wr(0x80 + o, p.get('r80', R.randrange(256)))
        wr(0xE0 + o, p.get('ws', R.randrange(4)))
    wr(0xC0 + ch, fb << 1 | con)
def note(ch, fnum, block, on=1):
    wr(0xA0 + ch, fnum & 255); wr(0xB0 + ch, on << 5 | block << 2 | fnum >> 8)
reset(); clear(); wait(3); ev(0, 4)
if name == 'voices':      # every operator, waveform, feedback, connection
    for rep in range(4):
        for ch in range(9):
            voice(ch, {'ws': (ch + rep) % 4, 'r60': 0xF0 | R.randrange(16), 'r40': R.randrange(24)},
                  {'ws': (ch + rep + 1) % 4, 'r60': 0xF0 | R.randrange(16), 'r40': 0}, fb=(ch + rep * 3) % 8, con=(ch + rep) & 1)
            note(ch, R.randrange(0x100, 0x400), R.randrange(2, 8))
        wait(120)
        for ch in range(9): note(ch, 0x200, 3, 0)
        wait(40)
elif name == 'rates':     # every attack, decay, sustain and release value; key scale
    for a in range(16):
        for ch in range(9):
            ksr = (a + ch) & 1
            voice(ch, {'r20': 0x01 | ksr << 4 | ((ch & 1) << 5), 'r40': (ch & 3) << 6 | 10, 'r60': a << 4 | (15 - a), 'r80': (a ^ ch) << 4 | a, 'ws': 0},
                  {'r20': 0x21 | ksr << 4, 'r40': (a & 3) << 6, 'r60': ((a + ch) & 15) << 4 | a, 'r80': a << 4 | ((a + ch) & 15), 'ws': 0}, fb=a & 7, con=ch & 1)
            note(ch, 0x150 + 60 * ch, (a + ch) & 7)
        wait(150)
        for ch in range(9): note(ch, 0x150 + 60 * ch, (a + ch) & 7, 0)
        wait(90)
elif name == 'lfo':       # tremolo and vibrato, both depths
    for dep, long in ((0x00, 300), (0x40, 4500), (0x80, 7000), (0xC0, 13500)):
        wr(0xBD, dep)
        for ch in range(9):
            voice(ch, {'r20': 0xC0 | (ch & 1) << 5 | (ch + 1), 'r60': 0xF4, 'r80': 0x24, 'r40': 12},
                  {'r20': 0xE0 if ch & 2 else 0x61, 'r60': 0xF3, 'r80': 0x15, 'r40': 0}, fb=ch & 7, con=ch & 1)
            note(ch, 0x120 + 90 * ch, 2 + ch % 5)
        wait(long)
        for ch in range(9): note(ch, 0, 0, 0)
        wait(30)
elif name == 'rhythm':    # the five rhythm instruments, alone and together
    for ch in range(9):
        voice(ch, {'r60': 0xF6, 'r80': 0x47, 'r40': 8, 'r20': 1 + ch}, {'r60': 0xF7, 'r80': 0x58, 'r40': 0, 'r20': 2}, fb=ch & 7, con=ch & 1)
    note(6, 0x200, 2, 0); note(7, 0x2A0, 3, 0); note(8, 0x180, 4, 0)
    for k in [1, 2, 4, 8, 16, 0x1F, 0x15, 0x0A] + [R.randrange(32) for _ in range(12)]:
        wr(0xBD, 0x20 | k | R.choice((0, 0x40, 0x80, 0xC0))); wait(110); wr(0xBD, 0x20); wait(50)
        if k & 1: note(R.randrange(6), R.randrange(0x400), R.randrange(8))
    wr(0xBD, 0); wait(60)
    for ch in range(6, 9): note(ch, 0x222, 4)
    wait(100)
elif name == 'timers':    # both timers, masks, flag reset, CSM bit
    for ch in range(3):
        voice(ch, fb=3); note(ch, 0x180 + ch * 99, 4)
    for t in range(40):
        wr(2, R.choice((0xFF, 0xFE, 0xF0, R.randrange(256)))); wr(3, R.choice((0xFF, 0xFD, R.randrange(256))))
        wr(4, R.choice((0x01, 0x02, 0x03, 0x41, 0x22, 0x63, 0x03))); wait(R.choice((2, 5, 20, 70)))
        if t % 3 == 0: wr(4, 0x80)
        if t % 5 == 0: wr(8, R.choice((0x80, 0x40, 0xC0, 0)))
        if t % 7 == 0: wr(4, 0x60); wait(3); wr(4, 0)
    wait(300)
elif name == 'random':    # random writes, short and long gaps, a reset in the middle
    regs = [1, 2, 3, 4, 8, 0xBD] + [b + o for b in (0x20, 0x40, 0x60, 0x80, 0xE0) for o in OPS] + [b + c for b in (0xA0, 0xB0, 0xC0) for c in range(9)]
    for part in range(3):
        for k in range(2500):
            r = R.choice(regs); v = R.randrange(256)
            if r == 1: v |= 0x20 if R.random() < .9 else 0
            if r & 0xF0 == 0xB0 and r != 0xBD: v |= 0x20 if R.random() < .7 else 0
            if r & 0xE0 == 0x60: v |= 0xC0 if R.random() < .7 else 0
            wr(r, v, R.choice((1, 2, 3, 5, 9, 20, 40, 80, 200, 700)))
        wait(150)
        if part == 0: reset(R.choice((8, 40, 200)))
        if part == 1:
            ev(8, 1); ev(3, 2)
ev(8, 3)
print('\n'.join(out))
