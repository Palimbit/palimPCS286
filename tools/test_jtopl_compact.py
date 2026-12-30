#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""COMPACT of the local JTOPL patch against the unmodified JTOPL2.

    python tools/test_jtopl_compact.py <new directory> [--full] [--mutants]
        [--mutant NAME ...]
        [--iverilog PATH --vvp PATH]

The unmodified tree is modules/jtopl/hdl with the files of modules/jtopl/
upstream in place (config/jtopl-dependency.json has their hashes). Each tree
runs the same register streams in tests/jtopl_compact_tb.v; the hashes of
snd, dout, irq_n and sample of every clk cycle have to be the same. Without
--full: three short streams. --mutants: changes of the patch that have to be
seen (they also run random1, which has resets in the middle).
"""
import argparse, hashlib, json, shutil, subprocess, sys
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
HDL = ROOT / 'modules/jtopl/hdl'
SHORT, FULL = ['rhythm', 'timers', 'voices'], ['rhythm', 'timers', 'voices', 'rates', 'lfo', 'random1', 'random2', 'random3']
C, O, S = 'jtopl_compact.v', 'jtopl_op.v', 'jtopl_csr.v'
MUTANTS = [  # name, COMPACT, file, text, replacement
 ('place', 1, C, "    if( cenop ) place <= place==2'd2 ? 2'd0 : place+2'd1;\n    if( cenop && update )", "    if( cenop ) place <= place+2'd1;\n    if( cenop && update )"),
 ('always', 1, C, "if( cenop && update ) words[address] <= din;", "if( cenop ) words[address] <= din;"),
 ('group', 1, C, "wire [3:0] address = { group, place };", "wire [3:0] address = { 2'd0, place };"),
 ('order', 1, O, "assign prev_din = { prev_q[OPW-1:0], op_result };", "assign prev_din = { prev_q[PW-1:OPW], op_result };"),
 ('order2', 2, O, "assign prev_din = { prev_q[OPW-1:0], op_result };", "assign prev_din = { op_result, prev_q[OPW-1:0] };"),
 ('romhalf', 1, 'jtopl_compact_rom.v', "word_b <= {1'b1,addr_b};", "word_b <= {1'b0,addr_b};"),
 ('romcen', 1, 'jtopl_compact_rom.v', "always @(posedge clk) if(cen) begin", "always @(posedge clk) begin"),
 ('turn17', 2, C, "turn17==5'd16", "turn17==5'd17"),
 ('turn14', 2, C, "turn14==4'd13", "turn14==4'd12"),
 ('turn18', 2, C, "turn18==5'd17", "turn18==5'd16"),
 ('rststate', 2, C, "{ 3'b111, 19'd0 }", "{ 3'b001, 19'd0 }"),
 ('rstlevel', 2, C, "rst ? 10'h3ff : eg_din[14:5]", "rst ? 10'h000 : eg_din[14:5]"),
 ('rstcsr', 2, C, "rst ? 35'd0 : { eg_din[1], csr_din }", "{ eg_din[1], csr_din }"),
 ('noupdate', 2, C, "step==3'd1 && update ||", "step==3'd1 ||"),
 ('written', 2, C, "written <= { prev_group, place };", "written <= { prev_group, 2'd0 };"),
 ('konswap', 2, C, "kept_b[21:19], q[34], q[35] }", "kept_b[21:19], q[35], q[34] }"),
 ('keptprev', 2, C, "if( step==3'd4 ) kept_prev  <= q[25:0];", "if( step==3'd3 ) kept_prev  <= q[25:0];"),
 ('keptlevel', 2, C, "if( step==3'd3 ) kept_level <= q[ 9:0];", "if( step==3'd2 ) kept_level <= q[ 9:0];"),
 ('readplace', 2, C, "read_at = { 2'd3, 1'b0, prev_group, place };", "read_at = { 2'd3, 1'b0, prev_group, 2'd0 };"),
 ('phbit', 2, C, ": { eg_din[4:2], ph_din };", ": { eg_din[4:2], 1'b0, ph_din[17:0] };"),
 ('chain', 2, C, "next_b <= { 12'd0, next_c };", "next_b <= 22'd0;"),
 ('csrbits', 2, S, "assign shift_out = line_drop[W-1:0];", "assign shift_out = { line_drop[W-1:8], line_drop[0], line_drop[7:1] };"),
]

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('output', type=Path)
    ap.add_argument('--iverilog', default='iverilog'); ap.add_argument('--vvp', default='vvp')
    ap.add_argument('--full', action='store_true'); ap.add_argument('--mutants', action='store_true')
    ap.add_argument('--mutant', action='append', default=[])
    ap.add_argument('--mode', default='2', help='clk cycles per cen; 0: the 13/14 of 3.579545 MHz in 48 MHz')
    a = ap.parse_args(); out = a.output.resolve(); out.mkdir(parents=True, exist_ok=False)
    record = json.loads((ROOT / 'config/jtopl-dependency.json').read_text())
    sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
    stock = out / 'upstream'; shutil.copytree(HDL, stock)
    for f in (ROOT / 'modules/jtopl/upstream').glob('*.v'): shutil.copy(f, stock)
    for f in list(stock.glob('jtopl_compact*')): f.unlink()
    for n, h in record['sources'].items(): assert sha(stock / Path(n).name) == h, n
    for n, h in record['patched'].items(): assert sha(ROOT / n) == h['patched'], n
    for n, h in record['added'].items(): assert sha(ROOT / n) == h, n
    streams = FULL if a.full else SHORT
    wanted = [m for m in MUTANTS if a.mutants or m[0] in a.mutant]
    every = streams + (['random1'] if wanted and 'random1' not in streams else [])
    for s in every:
        name, seed = (s[:-1], s[-1]) if s[-1].isdigit() else (s, '1')
        (out / f'{s}.hex').write_text(subprocess.run([sys.executable, str(ROOT / 'tools/jtopl_streams.py'), name, seed], capture_output=True, text=True, check=True).stdout)
    def run(tree, tag, level, names, stop=None):
        d = out / tag; d.mkdir(exist_ok=True); shutil.copy(HDL / 'jtopl_compact_rom.mem', d)
        cmd = [a.iverilog, '-g2012', '-DSIMULATION', '-DJTOPL_ROM_MODEL', '-o', str(d / 'tb.vvp')] + ([f'-DPATCHED={level}'] if level is not None else [])
        r = subprocess.run(cmd + [str(ROOT / 'tests/jtopl_compact_tb.v')] + [str(x) for x in sorted(tree.glob('*.v'))], capture_output=True, text=True)
        if r.returncode: sys.exit((r.stdout + r.stderr)[-3000:])
        res = {}
        for s in names:
            subprocess.run([a.vvp, '-n', 'tb.vvp', f'+stim={out / (s + ".hex")}', f'+out={d / (s + ".txt")}', f'+mode={a.mode}'], cwd=d, capture_output=True, text=True)
            res[s] = (d / (s + '.txt')).read_text() if (d / (s + '.txt')).is_file() else ''
            if stop and res[s] != stop[s]: break
        return res
    ref = run(stock, 'upstream', None, every)
    for s in every:
        end = ref[s].strip().splitlines()[-1]
        assert end.startswith('end ') and end.endswith('bad 0'), (s, end)
    for level in (0, 1, 2):
        got = run(HDL, f'compact{level}', level, streams)
        bad = [s for s in streams if got[s] != ref[s]]
        if bad: sys.exit(f'COMPACT={level} differs from the unmodified JTOPL2 in: ' + ', '.join(bad))
        print(f'COMPACT={level}: same outputs in ' + ', '.join(streams), flush=True)
    if wanted:
        missed = []
        for name, level, f, old, new in wanted:
            d = out / 'mutant'; shutil.rmtree(d, ignore_errors=True); shutil.copytree(HDL, d)
            t = (d / f).read_bytes().decode('latin-1'); assert t.count(old) == 1, name
            (d / f).write_bytes(t.replace(old, new).encode('latin-1'))
            shutil.rmtree(out / 'mutant-run', ignore_errors=True)
            got = run(d, 'mutant-run', level, every, ref)
            seen = [s for s in got if got[s] != ref[s]]
            print(f'mutant {name} (COMPACT={level}): ' + (f'seen by {seen[0]}' if seen else 'NOT SEEN'), flush=True)
            if not seen: missed.append(name)
        if missed: sys.exit('mutants not seen: ' + ', '.join(missed))
    print('PASS JTOPL COMPACT: ' + ('full' if a.full else 'short') + ' streams' + (f', {len(wanted)} mutants seen' if wanted else ''))

if __name__ == '__main__':
    main()
