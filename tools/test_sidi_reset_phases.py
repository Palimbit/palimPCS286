#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""A reset at every phase of a disk and of a CD-ROM command on the SiDi.

    python tools/test_sidi_reset_phases.py --output DIR [--jobs N] [--only disk|cd|controls] [--quick] [--iverilog PATH --vvp PATH]

Disk (tests/sidi_ata_reset_tb.sv): SRST, SRST held, the machine's reset, and
the same with the drive left deselected, without interrupts and with SRST held,
cut reads and writes of one and three sectors with a quick and a slow
microcontroller. A sector of the cut command is written whole or not at all.
Then faulty copies of the drive, which have to fail. CD-ROM (the +resets sweep
of tests/sidi_cdrom_tb.sv): SRST, DEVICE RESET and the machine's reset in a
READ(10). Simulation only."""
import argparse
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ATA = 'boards/sidi/pcs286_sidi_ata.sv'
RTC = 'boards/sidi/pcs286_sidi_ata_rtc.sv'
SHARED = ['boards/sidi/pcs286_sidi_spi.sv', 'boards/sidi/pcs286_sidi_storage.sv']
DISK = SHARED + [ATA, RTC, 'vendor/palimHeadland/rtl/chips/palim_ht101a_nmi_mask.sv',
                 'vendor/palimPCPeripherals/rtl/chips/palim_ds1287.sv', 'vendor/palimPCPeripherals/rtl/chips/palim_ds1287_compact.sv',
                 'tests/sidi_ata_reset_tb.sv']
CD = SHARED + ['boards/sidi/pcs286_sidi_cdrom.sv', 'tests/sidi_cdrom_tb.sv']
DRIVE = 'reset_drive=assert_srst||board_reset'
ASK = 2377      # clocks from WRITE SECTORS to the drive's request for the sector
CONTROLS = [
    ('nothing takes the reset of the machine', [
        (ATA, DRIVE, 'reset_drive=assert_srst'), (ATA, 'if(board_reset)begin rsp_valid', "if(1'b0)begin rsp_valid"),
        (RTC, 'if(reset||board_reset)begin active', 'if(reset)begin active'), (RTC, '&&!board_reset&&', '&&')], ['+event=2']),
    ('only the access ends', [(ATA, DRIVE, 'reset_drive=assert_srst')], ['+event=2']),
    ('the drive does not wait for the sector', [
        (RTC, '.reset(reset),.board_reset(board_reset),.req_valid', ".reset(reset||board_reset),.board_reset(1'b0),.req_valid")], ['+event=2', '+write']),
    ('Device Control is kept', [(ATA, 'read_pending<=0;control<=0;end\n', 'read_pending<=0;end\n')], ['+event=3']),
    ('a request during the reset', [(ATA, '!soft_reset&&!reset_drive&&media', 'media')], ['+event=2', '+write']),
]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--jobs', type=int, default=4)
    ap.add_argument('--only', choices=('disk', 'cd', 'controls'))
    ap.add_argument('--quick', action='store_true', help='one phase of every ten')
    ap.add_argument('--iverilog', default='iverilog')
    ap.add_argument('--vvp', default='vvp')
    a = ap.parse_args()
    out = a.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    scale = 10 if a.quick else 1

    def build(name, top, files, changes=()):
        text = {}
        for path, old, new in changes:
            t = text.get(path, (ROOT / path).read_text(encoding='utf-8'))
            if t.count(old) != 1:
                sys.exit(f'{name}: the text occurs {t.count(old)} times in {path}')
            text[path] = t.replace(old, new)
        (out / name).mkdir(exist_ok=True)
        for path, t in text.items():
            (out / name / Path(path).name).write_text(t, encoding='utf-8')
        subprocess.run([a.iverilog, '-g2012', '-gno-assertions', '-s', top, '-o', str(out / name / 'tb.vvp')] +
                       [str(out / name / Path(f).name if f in text else ROOT / f) for f in files], check=True, stderr=subprocess.DEVNULL)
        return out / name / 'tb.vvp'

    def run(job):
        r = subprocess.run([a.vvp, '-n', str(job[0]), *job[1]], capture_output=True, text=True)
        lines = (r.stdout + r.stderr).splitlines()
        good = [x for x in lines if x.startswith('PASS')]
        cuts = next((x.split()[1:] for x in lines if x.startswith('CUTS')), [])
        return (good[0] if good and not r.returncode else None, ' | '.join(x for x in lines if 'FAIL' in x or 'WRONG' in x)[:300],
                dict(zip(cuts[::2], map(int, cuts[1::2]))))

    def length(binary, args):
        r = subprocess.run([a.vvp, '-n', str(binary), '+measure', *args], capture_output=True, text=True)
        m = re.search(r'LENGTH (\d+)', r.stdout)
        if not m:
            sys.exit(f'no length of the uncut command: {args} {r.stdout[-300:]}')
        return int(m[1])
    sweeps = []     # name, length, last phase, states that must be cut, runs

    def sweep(name, binary, args, needs, points, extra=0, each=30):
        """Phases from the command to past its end: `points` in all, the same
        number apart, `each` in one run. extra: how much longer than measured
        the command can take."""
        size = length(binary, args)
        last = size + size // 10 + extra + 500
        step = max(1, last // max(12, points // scale)) | 1
        parts = max(1, round(last / step / each))
        runs = [(binary, args + [f'+first={last * i // parts + i}', f'+last={last * (i + 1) // parts}', f'+step={step}']) for i in range(parts)]
        sweeps.append((name, size, last, needs, runs))

    def dense(name, binary, args, needs, first, last, step=1):
        parts = max(1, round((last - first) / step / 30))
        size = (last - first) // parts + 1
        runs = [(binary, args + [f'+first={first + size * i}', f'+last={min(last, first + size * (i + 1) - 1)}', f'+step={step}']) for i in range(parts)]
        sweeps.append((name, 0, last, needs, runs))
    controls = []
    if a.only in (None, 'disk'):
        disk = build('disk', 'sidi_ata_reset_tb', DISK)
        for e, event in enumerate(('SRST', 'SRST held', 'reset', 'reset, device 1, nIEN, SRST')):
            for w, data in ((), 'out'), (('+write',), 'in'):
                for n in 1, 3:
                    for wait in 0, 40000:
                        if wait and e in (1, 3):
                            continue
                        args = [f'+event={e}', f'+sectors={n}', *w] + ([f'+wait={wait}'] if wait else []) + (['+atonce'] if n == 1 else [])
                        needs = ['wait', 'move', data, 'end']
                        sweep(f'disk {event}, {"write" if w else "read"} {n}{", slow host" if wait else ""}', disk, args, needs, 105, wait)
        sweep('disk reset, read 1, sector kept by the storage module', disk, ['+event=2', '+kept'], ['wait', 'out', 'end'], 105)
        if not a.quick:
            for x in [], ['+atonce']:
                # Every clock where the drive asks for the sector.
                dense('disk reset, read, the request' + ' at once' * bool(x), disk, ['+event=2', *x], ['run', 'ask', 'wait'], 0, 160)
                dense('disk reset, write, the request' + ' at once' * bool(x), disk, ['+event=2', '+write', *x], ['in', 'ask', 'wait'], ASK - 60, ASK + 60)
        for port in '3da', '1f7', '71':
            sweeps.append((f'access to {port}h', 0, 40, [], [(disk, [f'+port={port}', '+first=0', '+last=40'])]))
    if a.only != 'cd':
        for i, (name, changes, args) in enumerate(CONTROLS):
            binary = build(f'control{i}', 'sidi_ata_reset_tb', DISK, changes)
            controls.append((name, [(binary, args + ['+first=0', '+last=16500', '+step=1031']), (binary, args + ['+first=3400', '+last=5200', '+step=61']),
                                    (binary, args + ['+atonce', f'+first={ASK - 20}', f'+last={ASK + 20}', '+step=1'])]))
    if a.only in (None, 'cd'):
        cd = build('cd', 'sidi_cdrom_tb', CD)
        for e, event in enumerate(('SRST', 'DEVICE RESET', 'reset')):
            for pause in 0, 20000, 800000:
                sweep(f'CD {event}{f", poll every {pause} ns" if pause else ""}', cd, [f'+resets={e}'] + ([f'+pause={pause}'] if pause else []),
                      ['packet', 'wait', 'out', 'end'], 105 if pause else 200, pause // 10, 6 if pause else 30)
    failed = phases = runs = 0
    with ThreadPoolExecutor(a.jobs) as pool:
        for (name, size, last, needs, jobs), results in [(x, [pool.submit(run, j) for j in x[4]]) for x in sweeps]:
            cuts, many = {}, 0
            for job, result in zip(jobs, results):
                good, why, c = result.result()
                runs += 1
                if good:
                    many += int(re.search(r'(\d+) phases', good)[1])
                else:
                    failed += 1
                    print('FAIL', *job[1], why, flush=True)
                for k, v in c.items():
                    cuts[k] = cuts.get(k, 0) + v
            missing = [k for k in needs if not cuts.get(k)]
            failed += bool(missing)
            phases += many
            print('FAIL, no cut in: ' + ', '.join(missing) if missing else 'ok', '--', name + ':', f'{many} phases to {last} clocks' + (f', the command takes {size}' if size else ''),
                  '--', ' '.join(f'{k} {v}' for k, v in cuts.items()), flush=True)
        for name, list_ in controls:
            why = next((w for good, w, _ in pool.map(run, list_) if not good), None)
            print('rejected:' if why is not None else 'NOT REJECTED:', name, '--', (why or '')[:160], flush=True)
            failed += why is None
    print('PASS' if not failed else 'FAIL', f'{len(sweeps)} sweeps, {runs} runs, {phases} phases, {len(controls)} controls, {failed} failed')
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
