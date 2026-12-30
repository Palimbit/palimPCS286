#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""The images of the SiDi and the reset after a change of the fixed disk's
(tests/sidi_storage_tb.sv), without and with the disc, and changed copies of
the storage module that the bench has to reject.

    python tools/test_sidi_disk_change.py --verilator-root VDIR --output DIR

The C++ compiler from PATH. DIR must be new or empty."""
import argparse
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STORAGE = 'boards/sidi/pcs286_sidi_storage.sv'
FILES = ['boards/sidi/pcs286_sidi_spi.sv', 'boards/sidi/pcs286_sidi_ata.sv', 'boards/sidi/pcs286_sidi_ata_rtc.sv',
         'vendor/palimPCPeripherals/rtl/chips/palim_ds1287.sv', 'vendor/palimPCPeripherals/rtl/chips/palim_ds1287_compact.sv',
         'vendor/palimHeadland/rtl/chips/palim_ht101a_nmi_mask.sv', 'tests/sidi_storage_tb.sv']
# The changed copies are one build: the argument mutant=n picks one.
NAMES = ['', 'no-reset', 'no-reset-when-out', 'no-reset-when-in', 'reset-with-no-disk', 'reset-by-a-disc', 'reset-by-a-floppy',
         'drive-never-empty', 'reset-stays', 'old-request-goes-on']
CONDITION = 'if(rx_data[1:0]==1&&run&&(disk_present||same[4:3]!=0))restart<=13\'h1000;'
CHANGES = [
    (' reg [12:0] restart=0;\n', ' reg [12:0] restart=0;integer mutant=0;initial if(!$value$plusargs("mutant=%d",mutant))mutant=0;\n'),
    (CONDITION, 'case(mutant)1:begin end 2:if(rx_data[1:0]==1&&run&&same[4:3]!=0)restart<=13\'h1000;3:if(rx_data[1:0]==1&&run&&disk_present)restart<=13\'h1000;4:if(rx_data[1:0]==1&&run)restart<=13\'h1000;default:' + CONDITION + 'endcase '),
    ('if(CDROM!=0&&announce)begin\n', 'if(CDROM!=0&&announce)begin\n      if(mutant==5&&run&&disc)restart<=13\'h1000;\n'),
    ('floppy_present<=0;floppy_720<=same[1];end', 'floppy_present<=0;floppy_720<=same[1];if(mutant==6&&run)restart<=13\'h1000;end'),
    ('disk_present<=0;disk_40', 'if(mutant!=7)disk_present<=0;disk_40'),
    ('if(replaced)begin', 'if(replaced&&mutant!=9)begin'),
    ('if(restart[12])', 'if(restart[12]&&(mutant!=8||slow_tick))'),
]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--verilator-root', type=Path, required=True)
    ap.add_argument('--jobs', type=int, default=6)
    ap.add_argument('--cuts', type=int, default=40)
    a = ap.parse_args()
    out = a.output.resolve()
    if out.exists() and any(out.iterdir()):
        ap.error('the output directory is not empty')
    root = a.verilator_root.resolve()
    share = root / 'share/verilator'
    env = dict(os.environ, VERILATOR_ROOT=(share if share.is_dir() else root).as_posix())
    tool = str(root / 'bin' / ('verilator_bin.exe' if os.name == 'nt' else 'verilator'))
    source = (ROOT / STORAGE).read_text(encoding='utf-8')

    def build(job):
        name, cdrom = job
        d = out / f'{name}-{cdrom}'
        d.mkdir(parents=True)
        text = source
        for old, new in CHANGES if name == 'mutants' else []:
            assert text.count(old) == 1, old
            text = text.replace(old, new)
        (d / 'storage.sv').write_text(text, encoding='utf-8')
        b = subprocess.run([tool, '--binary', '--timing', '-Wno-fatal', '-Wno-lint', '-j', '4', '-CFLAGS', '-O1 -std=c++20',
                            '--top-module', 'sidi_storage_tb', f'-GCDROM={cdrom}', f'-GCUTS={a.cuts}', '--Mdir', str(d / 'obj'),
                            str(d / 'storage.sv'), *[str(ROOT / f) for f in FILES]], capture_output=True, text=True, env=env)
        if b.returncode:
            raise SystemExit(f'{name} does not build:\n{b.stderr[-1500:]}')
        return d / 'obj' / ('Vsidi_storage_tb' + ('.exe' if os.name == 'nt' else ''))

    def run(job):
        exe, name, cdrom, number = job
        r = subprocess.run([str(exe), f'+mutant={number}'], cwd=out, capture_output=True, text=True)
        (out / f'{name}-{cdrom}.txt').write_text(r.stdout + r.stderr, encoding='utf-8')
        lines = [x for x in r.stdout.splitlines() if x.startswith(('PASS', 'FAIL'))]
        return name, cdrom, r.returncode == 0 and any(x.startswith('PASS') for x in lines), lines[-1] if lines else 'no result'

    ok = True
    with ThreadPoolExecutor(a.jobs) as e:
        plain, disc, changed = e.map(build, [('design', 0), ('design', 1), ('mutants', 1)])
        # Mutant 0 is the design again: the added selection changes nothing.
        jobs = [(plain, 'design', 0, 0), (disc, 'design', 1, 0), (changed, 'design-in-mutants', 1, 0)]
        jobs += [(changed, NAMES[n], 1, n) for n in range(1, len(NAMES))]
        for name, cdrom, passed, line in e.map(run, jobs):
            # A run that ends with no FAIL rejects nothing.
            good = passed if name.startswith('design') else not passed and line.startswith('FAIL')
            ok &= good
            print('ok ' if good else 'BAD', name, f'CDROM={cdrom}', line, flush=True)
    print('PASS SiDi disk change' if ok else 'FAIL SiDi disk change')
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()
