#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""The audio mix of the SiDi (boards/sidi/pcs286_sidi_audio_mix.sv) against its sums.

    python tools/test_sidi_audio_mix.py <new directory> [--iverilog PATH --vvp PATH] [--mutants]

tests/sidi_audio_mix_tb.sv counts the ones of the pin. With --mutants each
change of the list below has to be seen. Simulation only."""
import argparse, subprocess, sys
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
MIX = ROOT / 'boards/sidi/pcs286_sidi_audio_mix.sv'
MUTANTS = [('wrap high', "(wide>21'sd32767) ? 16'sh7fff : ", ''), ('wrap low', "(wide<-21'sd32768) ? 16'sh8000 : ", ''),
           ('wrap sum low', "(total<-18'sd32768) ? 16'h0000 : ", ''), ('disc dropped', 'near+disc;', 'near;'), ('drives dropped', "drives,5'b0", "11'b0,5'b0"), ('drives unsigned', '{1{drives[10]}}', "1'b0"), ('drives half', "{{1{drives[10]}},drives,5'b0}", "{{2{drives[10]}},drives,4'b0}"), ('disc gain 0', 'cd>>>2', 'cd>>>1'), ('disc gain 1', 'cd>>>1', 'cd>>>2'), ('disc gain 2', 'gain[1]?cd:', "1'b0?cd:"),
           ('wrap sum', "(total>18'sd32767) ? 16'hffff : ", ''), ('gain 0', 'whole<<<SHIFT0', 'whole<<<SHIFT1'), ('gain 1', 'whole<<<SHIFT1', 'whole<<<SHIFT0'),
           ('gain 2', 'whole<<<SHIFT2', 'whole<<<SHIFT1'), ('speaker dropped', "!speaker?15'h0000", "1'b1?15'h0000"),
           ('speaker gain 1', "15'h3000", "15'h2000"), ('speaker gain 2', "15'h4000", "15'h3000"), ('speaker gain 0', ":15'h2000", ":15'h3000"),
           ('speaker always', '!speaker?', "1'b0?"), ('middle', '{!total[15],total[14:0]}', 'total[15:0]'),
           ('card dropped', 'total=loud+', "total=16'sd0+"), ('carry kept', "{1'b0,sum[15:0]}", 'sum'), ('unsigned level', 'wire signed [20:0] wide', 'wire [20:0] wide'),
           ('voice dropped', 'both=fm+voice', 'both=fm'), ('FM dropped', 'both=fm+voice', 'both=voice'), ('sum of 16 bits', 'wire signed [16:0] both', 'wire signed [15:0] both'),
           ('unsigned sum', 'wire signed [16:0] both', 'wire [16:0] both')]
SHIFTS = ((0, 1, 2), (1, 3, 4))


def run(a, out, mix, seed, shifts=(0, 1, 2)):
    out.mkdir(parents=True, exist_ok=True)
    r = subprocess.run([a.iverilog, '-g2012', *[f'-Psidi_audio_mix_tb.S{i}={n}' for i, n in enumerate(shifts)], '-o', str(out / 'tb.vvp'), str(ROOT / 'tests/sidi_audio_mix_tb.sv'), str(mix)], capture_output=True, text=True)
    if r.returncode:
        return r.stdout + r.stderr
    r = subprocess.run([a.vvp, '-n', str(out / 'tb.vvp'), f'+seed={seed}'], capture_output=True, text=True)
    return r.stdout + r.stderr


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('output', type=Path)
    ap.add_argument('--iverilog', default='iverilog'); ap.add_argument('--vvp', default='vvp')
    ap.add_argument('--mutants', action='store_true')
    a = ap.parse_args(); out = a.output.resolve()
    for seed, shifts in [(n, s) for s in SHIFTS for n in (1, 2, 3)]:
        text = run(a, out / f's{seed}_{shifts[0]}', MIX, seed, shifts)
        if 'PASS SiDi audio mix' not in text: sys.exit(text[-1500:])
        print(f'shifts {shifts} seed {seed}:', [x for x in text.splitlines() if x.startswith('PASS')][0])
    if a.mutants:
        source = MIX.read_text(); alive = []
        for name, old, new in MUTANTS:
            assert source.count(old) == 1, name
            d = out / ('m_' + name.replace(' ', '_')); d.mkdir(parents=True, exist_ok=True)
            (d / 'mix.sv').write_text(source.replace(old, new))
            text = run(a, d, d / 'mix.sv', 1, SHIFTS[1])
            if 'PASS SiDi audio mix' in text: alive.append(name)
        print(f'{len(MUTANTS) - len(alive)} of {len(MUTANTS)} mutants seen', alive)
        if alive: sys.exit(1)


if __name__ == '__main__':
    main()
