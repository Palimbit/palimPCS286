#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""pcs286_slow_devices against the modules it stands for, with Icarus Verilog.

    python tools/test_slow_devices.py --output DIRECTORY [--only TEXT] [--mutants]
        [--peripherals DIR] [--olivetti DIR] [--iverilog iverilog] [--vvp vvp] [--jobs 3]

Runs every part of tests/slow_kbc_diff_tb.sv and tests/slow_fdc_diff_tb.sv
with the checked-in program; both sides must give the same answers. --mutants
runs the negative controls instead: one change in the program or in the glue
each, that the benches must reject. Functional simulation only: no timing,
fit or hardware claim.
"""
import argparse
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RTL = ROOT / 'rtl'
ASM, FDC, GLUE = 'firmware/pcs286_slow.asm', 'firmware/pcs286_slow_fdc.asm', 'rtl/pcs286_slow_devices.sv'
RUNS = [('kbc', '+part=%d' % p) for p in (0, 2, 3, 4)] + [('kbc', '+part=1 +steps=150 +seed=%d' % s) for s in (1, 77)] + \
       [('fdc', '+part=%d' % p) for p in (0, 3, 4, 5, 6, 7, 8, 9)] + [('fdc', '+part=1 +steps=70 +seed=%d' % s) for s in (3, 1003)] + \
       [('fdc48', '+part=2')]
# name, bench, part, file, text, other text
MUTANTS = [
    ('self-test', 'kbc', 0, ASM, 'ld a,#0x55\n jmp produce', 'ld a,#0x54\n jmp produce'),
    ('irq12-as-irq1', 'kbc', 0, ASM, ' jz sl_out\n ld a,#8\n', ' jz sl_out\n ld a,#4\n'),
    ('pulse-without-end', 'kbc', 0, ASM, ' jnz after_pulse\n jmp levels_from_port', ' jnz after_pulse\n jmp main'),
    ('inhibit', 'kbc', 0, ASM, 'c_ad:\n ld a,#0x10', 'c_ad:\n ld a,#0x20'),
    ('break-translation', 'kbc', 3, ASM, ' or a,BREAK\n', ' or a,F0V\n'),
    ('scaling', 'kbc', 4, ASM, '.data 0x290, 0, 1, 1, 3', '.data 0x290, 0, 1, 2, 3'),
    ('mouse-resend', 'kbc', 4, ASM, ' ld a,ML\n st MN', ' ld a,#1\n st MN'),
    ('transmit-time-out', 'kbc', 2, ASM, ' ld a,#0x70           ; and receive', ' ld a,#0x30           ; and receive'),
    ('ioc-bit-5', 'kbc', 0, GLUE, "wdata^{2'b0,ioc&&address[1],5'b0}", 'wdata'),
    ('irq1-enable', 'kbc', 0, GLUE, 'irq1=obf&&lines[2]', 'irq1=obf&&!lines[3]'),
    ('command-as-data', 'kbc', 0, GLUE, 'f1<=address[2];', 'f1<=address[1];'),
    ('recalibrate-76', 'fdc', 3, FDC, ' cmp #77\n', ' cmp #76\n'),
    ('equipment-check', 'fdc', 3, FDC, ' ld a,#0x70\n jmp seek_end_code', ' ld a,#0x60\n jmp seek_end_code'),
    ('ready-change', 'fdc', 0, FDC, ' ld a,#0xc0\n or a,T0', ' ld a,#0x80\n or a,T0'),
    ('change-line', 'fdc', 0, FDC, ' ld a,#0\n st CHANGED', ' ld a,#0x80\n st CHANGED'),
    ('wrong-cylinder', 'fdc', 4, FDC, 'ld a,#0x10           ; WC', 'ld a,#0x00           ; WC'),
    ('zeros-after-tc', 'fdc', 4, FDC, ' ld a,#0\n chk DRAIN', ' ld a,DATA_IN\n chk DRAIN'),
    ('end-of-cylinder', 'fdc', 4, FDC, ' ld a,#0x80\n or m,ST1\n ld a,#0x40', ' ld a,#0x00\n or m,ST1\n ld a,#0x40'),
    ('side-1', 'fdc', 4, FDC, ' or a,SIDE\n st BL', ' st BL'),
    ('scan-low', 'fdc', 5, FDC, 'se_low:\n ld a,S_GT', 'se_low:\n ld a,S_LT'),
    ('deleted', 'fdc', 5, FDC, 'deleted_end:          ; not a deleted sector: CM, and the command ends\n ld a,#0x40', 'deleted_end:\n ld a,#0x00'),
    ('no-overrun', 'fdc', 5, GLUE, 'if(late)begin offer<=0;overrun<=1;end', 'if(late)offer<=1;'),
    ('tc-lost', 'fdc', 4, GLUE, 'tc<=1;end\n', 'tc<=0;end\n'),
    ('stray-dack', 'fdc', 9, GLUE, 'cell_q|{8{!engaged}}', 'cell_q'),
    ('irq-with-dma', 'fdc', 4, GLUE, '(fdc_lines[0]||offer_ready)', '(fdc_lines[0]||offer)'),
    ('non-dma-irq', 'fdc', 8, GLUE, '(fdc_lines[0]||offer_ready)', 'fdc_lines[0]'),
    ('short-swap', 'fdc', 0, GLUE, 'if(!media_present)absent<=1;', ''),
    ('bus-early', 'fdc', 9, GLUE, "ram_address[3:0]==4'd4)started", "ram_address[3:0]==4'd2)started"),
    ('base-mode', 'fdc', 9, GLUE, '||read_msr&&!cell_q[7])begin', ')begin'),
]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--only', default='')
    ap.add_argument('--mutants', action='store_true')
    ap.add_argument('--peripherals', type=Path, default=ROOT / 'vendor/palimPCPeripherals')
    ap.add_argument('--olivetti', type=Path, default=ROOT / 'vendor/palimOlivetti')
    ap.add_argument('--iverilog', default='iverilog')
    ap.add_argument('--vvp', default='vvp')
    ap.add_argument('--jobs', type=int, default=3)
    a = ap.parse_args()
    out = a.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    make = [sys.executable, str(ROOT / 'tools/make_slow_firmware.py'), '--assembler', str(a.peripherals / 'tools/slow_asm.py')]
    subprocess.run(make + ['--check'], check=True, stdout=subprocess.DEVNULL)
    engine = a.peripherals / 'rtl/engine/palim_slow_engine.sv'
    others = {
        'kbc': [RTL / ('pcs286_%s.sv' % n) for n in ('io_control', 'kbc_port', 'm5l8042_243p', 'set2_to_set1', 'set2_keyboard', 'set2_keyboard_compact',
                                                    'keyboard_tables', 'ps2_mouse')] + [a.olivetti / 'rtl/palim_ioc02.sv'],
        'fdc': [RTL / 'pcs286_wd37c65_floppy.sv', a.peripherals / 'rtl/chips/palim_wd37c65.sv'],
    }

    def build(name, bench, firmware, glue):
        kind = bench[:3]
        v = out / (name + '.vvp')
        options = ['-Pslow_fdc_diff_tb.TICK=48'] if bench == 'fdc48' else []
        subprocess.run([a.iverilog, '-g2012', *options, '-o', str(v), str(ROOT / ('tests/slow_%s_diff_tb.sv' % kind)), str(glue),
                        str(firmware / 'pcs286_slow_program.sv'), str(firmware / 'pcs286_slow_data.sv'), str(engine), *map(str, others[kind])], check=True)
        return v

    def simulate(v, name, args):
        log = out / (name + '.log')
        with log.open('w') as f:
            subprocess.run([a.vvp, '-n', str(v), *args.split()], stdout=f, stderr=subprocess.STDOUT)
        return next((x for x in log.read_text().splitlines() if x.startswith(('PASS', 'FAIL'))), 'no result')

    def run(item):
        bench, args = item
        name = bench + args.replace('+', '_').replace(' ', '').replace('=', '')
        return name, simulate(build(name, bench, RTL, ROOT / GLUE), name, args)

    def mutant(item):
        name, bench, part, path, old, new = item
        d = out / ('mutant_' + name)
        d.mkdir(exist_ok=True)
        text = (ROOT / path).read_text(encoding='utf-8')
        assert text.count(old) == 1, (name, text.count(old))
        changed = d / Path(path).name
        changed.write_text(text.replace(old, new), encoding='utf-8')
        firmware, glue = RTL, ROOT / GLUE
        if path == GLUE:
            glue = changed
        else:
            sources = [changed if p == path else ROOT / p for p in (ASM, FDC)]
            subprocess.run(make + ['--sources', *map(str, sources), '--output', str(d)], check=True, stdout=subprocess.DEVNULL)
            firmware = d
        return name, simulate(build('mutant_' + name, bench, firmware, glue), 'mutant_' + name, '+part=%d' % part)

    failed = []
    todo = [m for m in (MUTANTS if a.mutants else RUNS) if a.only in ' '.join(map(str, m[:2]))]
    with ThreadPoolExecutor(a.jobs) as pool:
        for name, result in pool.map(mutant if a.mutants else run, todo):
            good = result.startswith('FAIL' if a.mutants else 'PASS')
            print('%s %s: %s' % ('ok ' if good else 'BAD', name, result), flush=True)
            if not good:
                failed.append(name)
    if failed:
        sys.exit('not as required: ' + ', '.join(failed))
    print('PASS: %d %s' % (len(todo), 'mutants rejected' if a.mutants else 'runs'))


if __name__ == '__main__':
    main()
