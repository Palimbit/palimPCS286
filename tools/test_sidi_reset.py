#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""The reset of the board in the whole machine while the processor uses the memory,
or a port of the VGA, the fixed disk or the clock, all the time:
tests/sidi_reset_boot.asm has to start again and go on every time.

    python tools/test_sidi_reset.py --model DIR --output DIR

DIR is the output directory of test_sidi_full.py --sound --cdrom. nasm from
PATH. Each case presses the
reset button at another moment, or loads the BIOS again; Reset in the menu stops
the machine in the same way (run of pcs286_sidi_storage), and so does another
image of the fixed disk, for less than 0.1 ms. Ctrl+Alt+Del does not: it resets
the processor alone, at the end of an instruction."""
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
    ap.add_argument('--cases', type=int, default=8)
    ap.add_argument('--actions', nargs='+', default=['button', 'loadbios', 'hdin', 'hdout'])
    a = ap.parse_args()
    out = a.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    kinds = {'memory': [], 'VGA': ['-DPORT=0x3da'], 'disk': ['-DPORT=0x1f7'], 'clock': ['-DPORT=0x71']}
    for k, define in kinds.items():
        subprocess.run(['nasm', '-f', 'bin', *define, '-o', str(out / f'{k}.bin'), str(ROOT / 'tests/sidi_reset_boot.asm')], check=True)
    exe = a.model.resolve() / 'obj' / ('Vfull.exe' if os.name == 'nt' else 'Vfull')
    disk = out / 'disk.img'
    disk.write_bytes(bytes(41820 * 512))
    table = (ROOT / 'vendor/palimDriveSound/assets/compact35.hex').read_bytes()

    def run(job):
        k, n, action = job
        rom = out / f'{k}.bin'
        status = 14 if n & 1 else 6
        d = out / f'{action}-{k}{n}'
        d.mkdir(exist_ok=True)
        (d / 'compact35.hex').write_bytes(table)
        subprocess.run([str(exe), f'rom={rom}', f'hd={disk}', f'status={status}', f'{action}={90 + n * 0.00713:.5f}', 'wait=7', 'end=230'],
                       cwd=d, check=True, stdout=subprocess.DEVNULL)
        words = [w for w in map(str.split, (d / 'io.txt').read_text().splitlines()) if len(w) == 4 and w[2] == '02f1']
        starts = [float(w[0]) for w in words if w[3].endswith('f1')]
        alive = [float(w[0]) for w in words if w[3].endswith('e1')]
        good = len(starts) == 2 and alive and alive[0] < 90 and alive[-1] > starts[1]
        return k, n, action, good and {'button': 'button released', 'loadbios': 'BIOS loaded again'}.get(action, 'fixed disk changed, run 0 then 1') in (d / 'log.txt').read_text(), len(starts)
    ok = True
    with ThreadPoolExecutor(4) as e:
        for k, n, action, good, starts in e.map(run, [(k, n, x) for x in a.actions for k in kinds for n in range(a.cases)]):
            print(action, k, 'case', n, 'PASS' if good else 'FAIL', f'{starts} starts', flush=True)
            ok &= bool(good)
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()
