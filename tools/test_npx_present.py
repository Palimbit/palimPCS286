#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""python tools/test_npx_present.py --cpu <palim286 checkout> --output <dir> --iverilog <iverilog> --vvp <vvp>

Board bench with an 80287 (pcs286_system NPX_PRESENT=1, docs/npx-80287.md):
the program of tools/npx_programs.py runs from a normal reset through the
CPU pinned by cpu-reference-lock.json, the board's 00F8h-00FFh decode, the
busy latch, IRQ13 and F0h/F1h of rtl/pcs286_npx.sv and palim80287 pinned by
npx-reference-lock.json (tests/npx_present_tb.sv), with memory waits 0 and
7. Three mutants of the board side must fail: a busy latch that never sets
(no IRQ13), one set by the level of ERROR# instead of its assertion (FNCLEX
in the handler sets it again: a second IRQ13) and one that OUT F0h does not
clear (the CPU waits for ever).
Functional simulation only.
"""
import argparse
import json
import shutil
import subprocess
from pathlib import Path

from npx_programs import build
from test_registers import ROOT, sha, source_matches

CHIPS = ['vendor/palimHeadland/rtl/chips/' + n for n in [
    'palim_ht101a_nmi_mask.sv', 'palim_ht101a_misc.sv', 'palim_ht101a_pic.sv', 'palim_ht101a_pit.sv',
    'palim_ht101a_dma.sv', 'palim_ht101a.sv', 'palim_ht101a_rsel_decode.sv', 'palim_ht102_a20_gate.sv',
    'palim_ht101a_speed.sv', 'palim_gc103_regs.sv']] + ['vendor/palimPCPeripherals/rtl/chips/' + n for n in [
    'palim_wd37c65.sv', 'palim_pic8259.sv', 'palim_at_dma.sv', 'palim_ls612.sv', 'palim_dma8237.sv',
    'palim_vl16c451.sv', 'palim_ds1287.sv', 'palim_pit8254.sv', 'palim_pit8254_counter.sv']] + ['vendor/palimOlivetti/rtl/palim_ioc02.sv']
MUTANTS = {
    'latch-never-sets': ('else if(error_q&&!npx_error_n&&!npx_busy_n)busy_latch<=1;', "else if(1'b0)busy_latch<=1;"),
    'latch-on-error-level': ('else if(error_q&&!npx_error_n&&!npx_busy_n)busy_latch<=1;', 'else if(!npx_error_n&&!npx_busy_n)busy_latch<=1;'),
    'f0-does-not-clear': ('if(reset||clear_busy)busy_latch<=0;', 'if(reset)busy_latch<=0;'),
}


def main(a):
    cpu = a.cpu.resolve()
    lock = json.loads((ROOT / 'cpu-reference-lock.json').read_text())
    refs = {**lock['files_sha256'], **lock['notice_files_sha256']}
    head = subprocess.check_output(['git', '-c', 'safe.directory=' + cpu.as_posix(), '-C', str(cpu), 'rev-parse', 'HEAD'], text=True).strip()
    if head != lock['commit']:
        raise SystemExit('CPU revision differs from cpu-reference-lock.json')
    for n, h in refs.items():
        if not source_matches(cpu / n, h):
            raise SystemExit('CPU source differs: ' + n)
    npx = json.loads((ROOT / 'npx-reference-lock.json').read_text())
    npx_files = {c: item['files_sha256'] for c, item in npx['components'].items()}
    for c, files in npx_files.items():
        for n, h in files.items():
            if not source_matches(ROOT / 'vendor' / c / n, h):
                raise SystemExit(c + ' source differs from npx-reference-lock.json: ' + n)
    out = a.output.resolve()
    out.mkdir(parents=True, exist_ok=False)
    frozen = out / 'inputs'
    own = [f.relative_to(ROOT).as_posix() for f in sorted((ROOT / 'rtl').glob('*.sv'))] + CHIPS
    own += ['tests/npx_present_tb.sv', 'tests/byte_backend.sv', 'tools/test_npx_present.py', 'tools/npx_programs.py',
            'tools/board_programs.py', 'cpu-reference-lock.json', 'npx-reference-lock.json', 'COPYING', 'NOTICE.md']
    hashes = {n: sha(ROOT / n) for n in own}
    for base, names, prefix in [(ROOT, own, ''), (cpu, refs, 'Palim286'), *[(ROOT / 'vendor' / c, files, c) for c, files in npx_files.items()]]:
        for n in names:
            f = frozen / prefix / n
            f.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(base / n, f)
    case = build(out / 'programs')[0]
    iv, vvp = a.iverilog.resolve(), a.vvp.resolve()

    def run(cmd, name, timeout):
        r = subprocess.run([str(v) for v in cmd], capture_output=True, text=True, timeout=timeout)
        (out / (name + '.log')).write_text(r.stdout + r.stderr, encoding='utf-8')
        return r

    sources = ([frozen / n for n in own if n.endswith('.sv') and not n.startswith('tests/')] +
               [frozen / 'Palim286' / n for n in lock['files_sha256']] +
               [frozen / c / n for c, files in npx_files.items() for n in files] +
               [frozen / 'tests/byte_backend.sv', frozen / 'tests/npx_present_tb.sv'])
    args = ['+ram=' + str(out / 'programs/npx-ram.hex'), '+rom=' + str(out / 'programs/npx-rom.hex')]
    args += [f'+{k}={case[k]}' for k in ['data', 'cw', 'sw_sum', 'sw_masked', 'sw_isr', 'sw_reset', 'count', 'marker', 'sum', 'inf', 'after']]
    args += [f'+words={case["operand_words"]}']

    def compile_(paths, name):
        binary = out / (name + '.vvp')
        r = run([iv, '-B', iv.parent.parent / 'lib/ivl', '-g2012', '-I', frozen / 'Palim286/rtl', '-s', 'npx_present_tb',
                 '-o', binary, *paths], 'compile-' + name, 600)
        if r.returncode != 0:
            raise SystemExit('compile failed: ' + name + '\n' + r.stdout[-2000:] + r.stderr[-2000:])
        return binary

    results = []
    binary = compile_(sources, 'present')
    for waits in [0, 7]:
        name = f'present-w{waits}'
        r = run([vvp, '-n', binary, *args, f'+waits={waits}'], name, 1800)
        line = next((l for l in r.stdout.splitlines() if l.startswith('PASS NPX present')), None)
        if r.returncode != 0 or not line or 'WARNING' in r.stdout:
            raise SystemExit(name + ' failed:\n' + r.stdout[-3000:] + r.stderr[-1000:])
        print(line, flush=True)
        results.append({'waits': waits, 'result': line, 'log_sha256': sha(out / (name + '.log'))})
    socket = frozen / 'rtl/pcs286_npx.sv'
    rejected = []
    for name, (old, new) in MUTANTS.items():
        text = socket.read_text(encoding='utf-8')
        if text.count(old) != 1:
            raise SystemExit('mutant anchor not found: ' + name)
        altered = out / 'mutants' / name / 'pcs286_npx.sv'
        altered.parent.mkdir(parents=True, exist_ok=True)
        altered.write_text(text.replace(old, new), encoding='utf-8')
        binary = compile_([altered if p == socket else p for p in sources], 'mutant-' + name)
        r = run([vvp, '-n', binary, *args, '+waits=0'], 'mutant-' + name, 1800)
        if r.returncode == 0 and 'PASS NPX present' in r.stdout:
            raise SystemExit('mutant not rejected: ' + name)
        reason = next((l for l in (r.stdout + r.stderr).splitlines() if 'FATAL' in l), 'nonzero exit')
        print(f'mutant {name} rejected: {reason.strip()}', flush=True)
        rejected.append({'mutant': name, 'reason': reason.strip()})
    for n, h in hashes.items():
        if sha(ROOT / n) != h:
            raise SystemExit('input changed during the run: ' + n)
    report = {'schema': 'pcs286-npx-present-v1', 'status': 'pass', 'cpu_commit': lock['commit'], 'npx_commits': {c: item['commit'] for c, item in npx['components'].items()},
              'project_inputs_sha256': hashes, 'case': case, 'results': results, 'mutants_rejected': rejected,
              'limits': ['Functional simulation of one authored real-mode program; no BIOS, no protected mode, no timing or board claim.',
                         'Bit 7 of the control word after FNINIT is not checked (palim80287#1).']}
    (out / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print(f'PASS NPX present: {len(results)} runs, {len(rejected)} mutants rejected', flush=True)


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for n in ['cpu', 'output', 'iverilog', 'vvp']:
        p.add_argument('--' + n, type=Path, required=True)
    main(p.parse_args())
