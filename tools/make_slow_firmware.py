#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""Assemble the program of pcs286_slow_devices.

    python tools/make_slow_firmware.py [--check] [--assembler slow_asm.py] [--listing FILE]

Sources: firmware/*.asm, and the keyboard tables taken from the functions of
rtl/pcs286_set2_keyboard.sv and rtl/pcs286_set2_to_set1.sv. Outputs:
rtl/pcs286_slow_program.sv and rtl/pcs286_slow_data.sv. --check only compares.
The build also fails if a pass of the main loop could take over BOUND
instructions: that is the longest time the floppy waits for the rest.
"""
import argparse
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ASSEMBLER = ROOT / 'vendor/palimPCPeripherals/tools/slow_asm.py'
BOUND = 400


def tables():
    kbd = (ROOT / 'rtl/pcs286_set2_keyboard.sv').read_text(encoding='utf-8')
    set1 = (ROOT / 'rtl/pcs286_set2_to_set1.sv').read_text(encoding='utf-8')
    lines = []
    for a, v in re.findall(r"^\s*8'h(\w\w):scan_out=8'h(\w\w);", set1, re.M):
        if int(a, 16) < 0x85:
            lines.append('.data 0x2%s, 0x%s' % (a, v))
        else:
            assert a == v
    codes = {int(a, 16): v for a, v in re.findall(r"9'h([0-9a-f]{3}):set3_code=\{1'b1,8'h([0-9a-f]{2})\};", kbd)}
    a, v = re.search(r"9'h([0-9a-f]{3}):set3_code=\{1'b1,KEYBOARD_102\?8'h\w\w:8'h(\w\w)\};", kbd).groups()
    codes[int(a, 16)] = v                       # the 101-key keyboard
    for a, v in codes.items():
        assert a & 0xff < (0x80 if a & 0x100 else 0x85)
        lines.append('.data 0x%03x, 0x%s' % (0x180 | a & 0x7f if a & 0x100 else 0x300 | a, v))
    for a, v in re.findall(r"8'h(\w\w):set3_default=\{1'b1,2'b(\d\d)\};", kbd):
        a = int(a, 16)
        lines.append('.data 0x%03x, 0x%02x' % (0x381 + (4 if a == 0x84 else a), 0x10 | int(v, 2)))
    return '\n'.join(lines) + '\n'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--check', action='store_true')
    ap.add_argument('--assembler', type=Path, default=ASSEMBLER)
    ap.add_argument('--listing', type=Path)
    ap.add_argument('--sources', type=Path, nargs='+', help='other program sources, for the negative controls')
    ap.add_argument('--output', type=Path, default=ROOT / 'rtl')
    args = ap.parse_args()
    sources = args.sources or [ROOT / 'firmware/pcs286_slow.asm', ROOT / 'firmware/pcs286_slow_fdc.asm']
    with tempfile.TemporaryDirectory() as d:
        t = Path(d) / 'tables.asm'
        t.write_text(tables(), encoding='utf-8')
        command = [sys.executable, args.assembler, *sources, t, '--fold', '--bound', 'main=%d' % BOUND,
                   '--program', args.output / 'pcs286_slow_program.sv', '--program-module', 'pcs286_slow_program',
                   '--data', args.output / 'pcs286_slow_data.sv', '--data-module', 'pcs286_slow_data']
        command += ['--check'] if args.check else []
        command += ['--listing', args.listing] if args.listing else []
        sys.exit(subprocess.run(list(map(str, command))).returncode)


if __name__ == '__main__':
    main()
