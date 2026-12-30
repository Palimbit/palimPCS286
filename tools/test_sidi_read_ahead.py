#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""python tools/test_sidi_read_ahead.py --output DIR [--iverilog FILE] [--vvp FILE]

tests/sidi_read_ahead_tb.sv with several seeds and both dot clocks, the rate of
640x400 in 256 colours, no read too many in short runs, and mutants that must fail."""
import argparse
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MEMORY = 'boards/sidi/pcs286_sidi_memory.sv'
ENGINES = ('rtl/pcs286_mister_sdram96.sv', 'boards/mister-de10-nano/pcs286_mister_sdram96.sv')
MUTANTS = {
    'a write leaves the group read ahead': ('if(issue&&pick==HOST&&slot_write&&slot_addr[15:2]==ahead)have<=0;', ''),
    'next read at once': ('keep<=5;end', 'keep<=0;end'),
    'any group answered': ('next_one=scan_addr[15:2]==ahead', 'next_one=1'),
    'nothing read ahead': ('in_row&&!have&&keep==0', '0'),
    'read ahead in a short run': ('in_row=row[3]', 'in_row=row!=0'),
    'group read ahead not counted': ('have<=0;ahead<=ahead+1\'b1;', 'have<=0;'),
}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--iverilog', default='iverilog')
    ap.add_argument('--vvp', default='vvp')
    a = ap.parse_args()
    out = a.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    engine = next(ROOT / f for f in ENGINES if (ROOT / f).exists())
    text = (ROOT / MEMORY).read_bytes().decode().replace('\r\n', '\n')

    def build(name, change=None):
        p = ROOT / MEMORY
        if change:
            if text.count(change[0]) != 1:
                sys.exit('not found once: ' + name)
            p = out / (name.replace(' ', '-') + '.sv')
            p.write_text(text.replace(*change), encoding='utf-8')
        exe = out / (name.replace(' ', '-') + '.vvp')
        subprocess.run([a.iverilog, '-g2012', '-s', 'sidi_read_ahead_tb', '-o', str(exe), str(engine), str(p),
                        str(ROOT / 'tests/sidi_read_ahead_tb.sv')], check=True)
        return exe

    def run(exe, args):
        r = subprocess.run([a.vvp, '-n', str(exe), *('+' + x for x in args.split())], capture_output=True, text=True)
        lines = [x for x in r.stdout.splitlines() if x.startswith(('PASS', 'FAIL'))]
        return r.returncode == 0 and bool(lines) and lines[-1].startswith('PASS'), lines[-1:] or ['no result']

    cases = [f'seed={s} period={p} n=6000' for s in (1, 2, 3) for p in (39683, 35273)]
    cases += ['rate=1 main=0 n=3000', 'rate=1 host=0 n=3000', 'rate=1 n=3000', 'rate=1 host=0 main=0 runs=5 n=3000']
    bad = 0
    with ThreadPoolExecutor(4) as pool:
        exe = build('design')
        for c, (ok, line) in zip(cases, pool.map(lambda c: run(exe, c), cases)):
            print(c, *line, sep=': ')
            bad += not ok

        def mutant(name):
            m = build(name, MUTANTS[name])
            for c in cases:
                ok, line = run(m, c)
                if not ok and line[0].startswith("FAIL"):
                    return c, *line
            return None
        for name, line in zip(MUTANTS, pool.map(mutant, MUTANTS)):
            print('rejected' if line else 'NOT SEEN', name, *(line or []), sep=': ')
            bad += line is None
    print('PASS' if not bad else 'FAIL')
    return bad != 0


if __name__ == '__main__':
    sys.exit(main())
