#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""The expanded memory card in the whole machine: tests/sidi_ems_boot.asm runs
in place of the BIOS, with the card and without it, at 12 and 16 MHz.

    python tools/test_sidi_ems.py --model DIR --output DIR

DIR is the output directory of test_sidi_full.py --sound --cdrom. nasm from
PATH. Without the card every phase that needs its memory has to fail."""
import argparse
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--model', type=Path, required=True)
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--end', type=int, default=105)
    a = ap.parse_args()
    out = a.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    rom = out / 'ems.bin'
    subprocess.run(['nasm', '-f', 'bin', '-o', str(rom), str(ROOT / 'tests/sidi_ems_boot.asm')], check=True)
    exe = a.model.resolve() / 'obj' / ('Vfull.exe' if os.name == 'nt' else 'Vfull')
    table = (ROOT / 'vendor/palimDriveSound/assets/compact35.hex').read_bytes()

    def run(case):
        name, status = case
        d = out / name
        d.mkdir(exist_ok=True)
        (d / 'compact35.hex').write_bytes(table)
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
    with ThreadPoolExecutor(4) as e:
        for name, errors, ended in e.map(run, (('card12', 22), ('card16', 30), ('card16m', 0x8000 + 30), ('none16', 14))):
            card = name != 'none16'
            good = ended and len(errors) == 4 and (not any(errors.values()) if card else errors[1] == 0 and errors[2] and errors[3])
            print(name, 'PASS' if good else 'FAIL', errors, 'ended' if ended else 'NOT ENDED')
            ok &= bool(good)
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()
