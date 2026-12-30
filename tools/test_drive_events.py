#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""pcs286_wd37c65_floppy with DRIVE_EVENTS against the one without, and its events.

    python tools/test_drive_events.py OUTPUT [--iverilog iverilog] [--vvp vvp] [--no-mutants]

tests/floppy_drive_events_tb.sv in Icarus Verilog; five changes that it must
reject. Functional simulation only.
"""
import argparse, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
FLOPPY = ROOT / 'rtl/pcs286_wd37c65_floppy.sv'
MUTANTS = {
    None: (),
    'motor-of-b': ('assign drive_motor=motor_on[0];', 'assign drive_motor=motor_on[1];'),
    'one-rate': ("timer==11'd1999", "timer==11'd999"),
    'first-step-lost': ('if(step_pulse[0])begin step<=1;', 'if(step_pulse[0])begin '),
    'other-answer': ('dma_state==D_TAKE || dma_state==D_GIVE;', '(dma_state==D_TAKE || dma_state==D_GIVE) && !(DRIVE_EVENTS!=0 && drive_motor);'),
    'motor-holds-ready': ('assign idle=io_state==IO_IDLE;', 'assign idle=io_state==IO_IDLE && !(DRIVE_EVENTS!=0 && drive_step);'),
}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('output', type=Path)
    ap.add_argument('--iverilog', default='iverilog'); ap.add_argument('--vvp', default='vvp')
    ap.add_argument('--no-mutants', action='store_true'); ap.add_argument('--jobs', type=int, default=2)
    a = ap.parse_args(); out = a.output.resolve(); out.mkdir(parents=True, exist_ok=True)

    def run(name):
        floppy = FLOPPY
        if name:
            text = FLOPPY.read_text(encoding='utf-8'); old, new = MUTANTS[name]
            assert text.count(old) == 1, name
            floppy = out / f'{name}.sv'; floppy.write_text(text.replace(old, new), encoding='utf-8')
        v = out / f'{name or "events"}.vvp'
        subprocess.run([a.iverilog, '-g2012', '-s', 'floppy_drive_events_tb', '-o', str(v), str(ROOT / 'tests/floppy_drive_events_tb.sv'),
                        str(ROOT / 'tests/slow_fdc_diff_tb.sv'), str(floppy), str(ROOT / 'vendor/palimPCPeripherals/rtl/chips/palim_wd37c65.sv')], check=True)
        r = subprocess.run([a.vvp, '-n', str(v)], capture_output=True, text=True)
        (out / f'{name or "events"}.log').write_text(r.stdout + r.stderr)
        return name, next((x for x in r.stdout.splitlines() if 'PASS' in x or 'FAIL' in x), 'no result: ' + (r.stdout + r.stderr)[-300:])
    bad = False
    with ThreadPoolExecutor(a.jobs) as pool:
        for name, line in pool.map(run, [None] if a.no_mutants else MUTANTS):
            good = ('FAIL' if name else 'PASS') in line
            bad |= not good
            print('ok ' if good else 'BAD', name or 'events', line, flush=True)
    print('FAIL' if bad else 'PASS drive events')
    sys.exit(bad)


if __name__ == '__main__':
    main()
