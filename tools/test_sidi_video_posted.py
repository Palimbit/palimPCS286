#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""python tools/test_sidi_video_posted.py --output DIR [--iverilog FILE] [--vvp FILE]

tests/sidi_video_posted_tb.sv with several seeds and dot clocks, and mutants
that must fail."""
import argparse
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUS, CROSSING = 'rtl/pcs286_video_bus.sv', 'boards/sidi/pcs286_sidi_video_crossing.sv'
MUTANTS = {
    'next cycle does not wait': (BUS, 'phase==S_IDLE&&!posted;\n wire post', 'phase==S_IDLE;\n wire post'),
    'accepted while it waits': (BUS, 'S_IDLE:if(!posted)begin', 'S_IDLE:begin'),
    'port write not waited for': (BUS, '&&!cycle_io&&cycle_write', '&&cycle_write'),
    'read not waited for': (BUS, '&&!cycle_io&&cycle_write', '&&!cycle_io'),
    'write always waited for': (BUS, 'phase<=post?S_DONE:S_WAIT', 'phase<=S_WAIT'),
    'port write answered at once': (CROSSING, 'POST_WRITES!=0&&!s_req_io&&s_req_write', 'POST_WRITES!=0&&s_req_write'),
    'read answered at once': (CROSSING, 'POST_WRITES!=0&&!s_req_io&&s_req_write', 'POST_WRITES!=0&&!s_req_io'),
    'answer of a write kept': (CROSSING, 'if(!posted)begin response_hold', 'if(1)begin response_hold'),
}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--iverilog', default='iverilog')
    ap.add_argument('--vvp', default='vvp')
    a = ap.parse_args()
    out = a.output.resolve()
    out.mkdir(parents=True, exist_ok=True)

    def build(name, change=None):
        files = []
        for f in (BUS, CROSSING):
            p = ROOT / f
            if change and change[0] == f:
                text = p.read_bytes().decode().replace('\r\n', '\n')
                if text.count(change[1]) != 1:
                    sys.exit('not found once: ' + name)
                p = out / (name.replace(' ', '-') + '.sv')
                p.write_text(text.replace(*change[1:]), encoding='utf-8')
            files.append(str(p))
        exe = out / (name.replace(' ', '-') + '.vvp')
        subprocess.run([a.iverilog, '-g2012', '-s', 'sidi_video_posted_tb', '-o', str(exe), *files,
                        str(ROOT / 'tests/sidi_video_posted_tb.sv')], check=True)
        return exe

    def run(exe, seed, period):
        r = subprocess.run([a.vvp, '-n', str(exe), f'+seed={seed}', f'+dst_period={period}'], capture_output=True, text=True)
        lines = [x for x in r.stdout.splitlines() if x.startswith(('PASS', 'FAIL'))]
        return r.returncode == 0 and bool(lines) and lines[-1].startswith('PASS'), lines[-1:] or ['no result']

    bad = 0
    with ThreadPoolExecutor(6) as pool:
        exe = build('design')
        cases = [(s, p) for s in (1, 2, 3) for p in (35308, 39722, 20900)]
        for c, (ok, line) in zip(cases, pool.map(lambda c: run(exe, *c), cases)):
            print(*c, *line)
            bad += not ok

        def mutant(name):
            m = build(name, MUTANTS[name])
            for c in cases:
                ok, line = run(m, *c)
                if not ok:
                    return line
            return None
        for name, line in zip(MUTANTS, pool.map(mutant, MUTANTS)):
            print('rejected' if line else 'NOT SEEN', name, *(line or []))
            bad += line is None
    print('PASS' if not bad else 'FAIL')
    return bad != 0


if __name__ == '__main__':
    sys.exit(main())
