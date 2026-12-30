#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""The serial port of the SiDi on its pins, in the whole machine:
tests/sidi_serial_boot.asm runs in place of the BIOS with UART_TXD joined to
UART_RXD, at 12 and 16 MHz.

    python tools/test_sidi_serial.py --output DIR [--mutant]

--mutant connects the pins to RI and DTR instead of SIN and SOUT: the test has
to fail. Verilator, g++, make and nasm from PATH (VERILATOR_ROOT set)."""
import argparse
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import test_sidi_full

ROOT = Path(__file__).resolve().parents[1]
TOP = 'boards/sidi/pcs286_sidi_top.sv'


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--end', type=int, default=105)
    ap.add_argument('--mutant', action='store_true')
    a = ap.parse_args()
    out = a.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    replace = {}
    if a.mutant:
        text = (ROOT / TOP).read_text()
        for old, new in ((".serial_in({UART_RXD,4'hf})", ".serial_in({4'hf,UART_RXD})"), ('UART_TXD=serial_out[2]', 'UART_TXD=serial_out[0]')):
            assert text.count(old) == 1, old
            text = text.replace(old, new)
        replace[TOP] = out / 'pcs286_sidi_top.sv'
        replace[TOP].write_text(text)
    test_sidi_full.build(out, replace=replace, serial_loop=True)
    rom = out / 'serial.bin'
    subprocess.run(['nasm', '-f', 'bin', '-o', str(rom), str(ROOT / 'tests/sidi_serial_boot.asm')], check=True)
    exe = out / 'obj' / ('Vfull.exe' if os.name == 'nt' else 'Vfull')

    def run(case):
        name, status = case
        d = out / name
        d.mkdir(exist_ok=True)
        subprocess.run([str(exe), f'rom={rom}', f'status={status}', f'end={a.end}'], cwd=d, check=True, stdout=subprocess.DEVNULL)
        # A word to these byte ports is two cycles, the low byte first.
        words, low = [], 0
        for w in map(str.split, (d / 'io.txt').read_text().splitlines()):
            if len(w) == 4 and w[1][0] == 'W' and int(w[2], 16) == 0x2f0:
                low = int(w[3], 16) & 255
            elif len(w) == 4 and w[1][0] == 'W' and int(w[2], 16) == 0x2f1:
                words.append((int(w[3], 16) & 255) << 8 | low)
        return name, {w >> 8 & 15: w & 255 for w in words if w >> 12 == 14}, 0xf0ff in words
    ok = True
    with ThreadPoolExecutor(2) as e:
        for name, errors, ended in e.map(run, (('cpu12', 6), ('cpu16', 14))):
            good = ended and errors == {1: 0, 2: 0}
            print(name, 'PASS' if good else 'FAIL', errors, 'ended' if ended else 'NOT ENDED')
            ok &= good
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()
