#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See COPYING.
"""Build the SiDi top (boards/sidi) with Quartus: synthesis, fit and timing.

    python tools/build_sidi.py build/<directory> [--seed N] [--map-only]
        [--device EP4CE55F23C8] [--set NAME=VALUE ...] [--bitstream]
        [--date YYMMDD]
    python tools/build_sidi.py --verify-only [--list FILE]

The sources are boards/sidi/files.txt and the submodules it names (vendor/
palimEMS, palimDriveSound, palim286, palimPCPeripherals, palimHeadland, palimOlivetti, palimPVGA1A and
palimPCS86). --set gives a parameter of the top. A larger --device of the family, without the
board's pins, gives the size of a design that does not fit. No bitstream is
made unless asked for, and nothing touches hardware. The menu shows the day of the
build; --date gives another one, to repeat an earlier build byte for byte.
--verify-only builds nothing: it prints the SHA-256 of the list of the files a
build reads, one line each with its own SHA-256 (LF line ends) and its name.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BOARD = ROOT / 'boards' / 'sidi'
DEVICE = 'EP4CE22F17C8'
# From the SPI_SCK pin to the SPI_DO pin, as in boards/sidi/pcs286.sdc.
SPI_DO_NS = 5.6
SETTINGS = '''FAMILY "Cyclone IV E"
TOP_LEVEL_ENTITY pcs286_sidi_top
PROJECT_OUTPUT_DIRECTORY reports
VERILOG_MACRO "SYNTHESIS=1"
VERILOG_MACRO "PCS286_CPU_CLOCK_2X=1"
VERILOG_MACRO "PCS286_SIDI_CPU_16=1"
VERILOG_MACRO "PALIM_PVGA1A_DSP_MULTIPLIERS=1"
VERILOG_INPUT_VERSION SYSTEMVERILOG_2005
OPTIMIZATION_MODE "AGGRESSIVE AREA"
OPTIMIZATION_TECHNIQUE AREA
CYCLONEII_OPTIMIZATION_TECHNIQUE AREA
AUTO_RESOURCE_SHARING ON
MUX_RESTRUCTURE ON
ALLOW_POWER_UP_DONT_CARE ON
REMOVE_DUPLICATE_REGISTERS ON
PHYSICAL_SYNTHESIS_REGISTER_DUPLICATION OFF
ROUTER_TIMING_OPTIMIZATION_LEVEL MAXIMUM
FITTER_EFFORT "STANDARD FIT"
STATE_MACHINE_PROCESSING "MINIMAL BITS"
'''

SEARCH = ('vendor/palim286/rtl', 'boards/sidi', 'rtl', 'modules/jtopl/hdl', 'vendor/palimDriveSound/assets')


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('directory', type=Path, nargs='?')
    ap.add_argument('--verify-only', action='store_true', help='print the digest of the sources and stop')
    ap.add_argument('--list', type=Path, help='with --verify-only, write the list of the sources')
    ap.add_argument('--quartus-bin', type=Path, default=os.environ.get('PALIM_QUARTUS_BIN'))
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--device', default=DEVICE)
    ap.add_argument('--threads', type=int, default=4)
    ap.add_argument('--set', action='append', default=[], metavar='NAME=VALUE')
    ap.add_argument('--qsf', action='append', default=[], metavar='LINE', help='one more project setting')
    ap.add_argument('--map-only', action='store_true')
    ap.add_argument('--refit', action='store_true', help='keep the synthesis already in the directory')
    ap.add_argument('--bitstream', action='store_true')
    ap.add_argument('--date', default=time.strftime('%y%m%d'), metavar='YYMMDD', help='date in the menu (default: today)')
    a = ap.parse_args()
    if not re.fullmatch('[0-9]{6}', a.date):
        ap.error('--date takes six digits, YYMMDD')
    files = [ROOT / x for x in (BOARD / 'files.txt').read_text().split()]
    missing = [str(f.relative_to(ROOT)) for f in files if not f.is_file()]
    if missing:
        sys.exit('missing (git submodule update --init?): ' + ', '.join(missing[:5]))
    if a.verify_only:
        listing = inputs(files)
        if a.list:
            a.list.write_bytes(listing)
        print(json.dumps({'files': listing.count(b'\n'), 'inputs_sha256': hashlib.sha256(listing).hexdigest()}))
        return
    if not a.directory:
        ap.error('give the directory of the build')
    out = a.directory.resolve()
    out.mkdir(parents=True, exist_ok=True)
    q = ['set_global_assignment -name ' + x for x in SETTINGS.splitlines()]
    q += [f'set_global_assignment -name DEVICE {a.device}', f'set_global_assignment -name SEED {a.seed}',
          f'set_global_assignment -name NUM_PARALLEL_PROCESSORS {a.threads}']
    for d in SEARCH:
        q.append(f'set_global_assignment -name SEARCH_PATH "{(ROOT / d).as_posix()}"')
    for f in files:
        kind = 'SYSTEMVERILOG_FILE' if f.suffix == '.sv' else 'VERILOG_FILE'
        q.append(f'set_global_assignment -name {kind} "{f.as_posix()}"')
    q.append(f'set_global_assignment -name SDC_FILE "{(BOARD / "pcs286.sdc").as_posix()}"')
    q += [f'set_parameter -name {x.split("=")[0]} {x.split("=")[1]}' for x in a.set] + a.qsf
    pins = (BOARD / 'pcs286-pins.qsf').read_text()
    if a.bitstream:
        q.append('set_global_assignment -name GENERATE_RBF_FILE ON')
    if a.device != DEVICE:
        pins = '\n'.join(x for x in pins.splitlines() if 'PIN_' not in x)
    (out / 'pcs286.qsf').write_text('\n'.join(q) + '\n' + pins + '\n')
    config_text(out / 'pcs286_sidi_config.mif', any(re.fullmatch(r'CDROM=0*[1-9]\d*', x) for x in a.set), a.date)
    (out / 'pcs286.qpf').write_text('PROJECT_REVISION = "pcs286"\n')
    steps = [] if a.refit else ['map']
    if not a.map_only:
        steps += ['fit', 'sta'] + (['asm'] if a.bitstream else [])
    exe = '.exe' if os.name == 'nt' else ''
    for step in steps:
        tool = f'quartus_{step}{exe}'
        t = time.time()
        with open(out / f'{step}.log', 'w') as log:
            code = subprocess.run([str(a.quartus_bin / tool) if a.quartus_bin else tool, 'pcs286'],
                                  cwd=out, stdout=log, stderr=subprocess.STDOUT).returncode
        text = (out / f'{step}.log').read_text(errors='replace')
        print(f'{step}: exit {code}, {time.time() - t:.0f} s', flush=True)
        summary = out / 'reports' / f'pcs286.{step}.summary'
        if step != 'sta' and summary.is_file():
            print('\n'.join(x for x in summary.read_text().splitlines() if re.search('Total|Dedicated|Embedded', x)))
        if code:
            print('\n'.join([x[:300] for x in text.splitlines() if x.startswith('Error')][:12]))
            sys.exit(code)
        if step == 'fit' and a.device == DEVICE:
            check_pins(pins, out / 'reports' / 'pcs286.pin')
        if step == 'sta' and a.device == DEVICE:
            check_timing(out, a.quartus_bin / tool if a.quartus_bin else tool)


def inputs(files):
    """One line for each file a build reads: SHA-256, two spaces, name."""
    found = set(files) | {BOARD / 'files.txt', BOARD / 'pcs286.sdc', BOARD / 'pcs286-pins.qsf'}
    for d in SEARCH:
        found |= {p for p in (ROOT / d).glob('*') if p.suffix in ('.vh', '.svh', '.hex', '.mem', '.mif')}
    named = sorted((p.relative_to(ROOT).as_posix(), p) for p in found)
    return ''.join('%s  %s\n' % (hashlib.sha256(p.read_bytes().replace(b'\r\n', b'\n')).hexdigest(), n)
                   for n, p in named).encode()


def config_text(path, cdrom, date):
    """The second half of the storage block: the menu text of pcs286_sidi_storage
    (CONF, or CONF_CD with the CD-ROM), 7 bits for each character."""
    m = re.search(r'^ localparam CONF%s="([^"]*)";' % ('_CD' if cdrom else ''), (BOARD / 'pcs286_sidi_storage.sv').read_text(), re.M)
    if not m or len(m[1]) > 658:
        sys.exit('pcs286_sidi_storage.sv: no menu text of at most 658 characters')
    # The comma separates the fields of an entry: the menu shows a text only up to its first one.
    texts = [re.match(r'(?:P\d)?(?:-|T[0-9A-Z])?,(.*)', x) for x in m[1].split(';')]
    cut = [x[1] for x in texts if x and ',' in x[1]]
    if cut:
        sys.exit('pcs286_sidi_storage.sv: menu text with a comma, shown cut: ' + '; '.join(cut))
    text = m[1].replace('000000', date)
    bits = ''.join(f'{ord(c):07b}' for c in text).ljust(512 * 9, '0')
    lines = ['DEPTH = 1024;', 'WIDTH = 9;', 'ADDRESS_RADIX = HEX;', 'DATA_RADIX = HEX;', 'CONTENT BEGIN',
             '[000..1FF] : 000;']
    lines += [f'{512 + i:03X} : {int(bits[i * 9:i * 9 + 9], 2):03X};' for i in range(512)]
    path.write_text('\n'.join(lines + ['END;']) + '\n')


def check_pins(pins, report):
    """Quartus ignores a location whose name it does not know: compare."""
    want = dict((m[2], m[1]) for m in re.finditer(r'^set_location_assignment PIN_(\w+) -to (\S+)', pins, re.M))
    got = dict((x[0].strip(), x[1].strip()) for x in (y.split(':') for y in report.read_text().splitlines()) if len(x) > 2)
    bad = [f'{k}: {got.get(k)} instead of {v}' for k, v in want.items() if got.get(k) != v]
    if bad:
        sys.exit(f'{len(bad)} pins are not where the board has them: ' + ', '.join(bad[:6]))
    print(f'{len(want)} pins as assigned')


def check_timing(out, sta):
    """No bitstream with a slack below zero, a path without a limit, or SPI_DO later than SPI_DO_NS."""
    run = subprocess.run([str(sta), '-t', (BOARD / 'check-timing.tcl').as_posix()], cwd=out, capture_output=True, text=True)
    values = [(m[1], m[2], float(m[3])) for m in re.finditer(r'^CHECK (\S+) (\S+) (\S+)', run.stdout, re.M)]
    bad = [f'{c} {k} {v}' for c, k, v in values
           if (v > SPI_DO_NS if k == 'SPI_DO' else v < 1 if k == 'SPI_DO_in_pad' else v <= 0)]
    if run.returncode or len(values) != 18:
        bad.append(f'{len(values)} values instead of 18')
    report = (out / 'reports' / 'pcs286.sta.rpt').read_text(errors='replace')
    open_paths = re.findall(r'^; ((?:Illegal|Unconstrained) [\w ]*?) *; (\d+) *; (\d+) *;', report, re.M)
    if len(open_paths) != 6:
        bad.append('no summary of unconstrained paths')
    bad += [f'{n}: {x}, {y}' for n, x, y in open_paths if x != '0' or y != '0']
    for corner in dict.fromkeys(c for c, _, _ in values):
        print(f'{corner}: ' + ', '.join(f'{k} {v:.3f}' for c, k, v in values if c == corner and k != 'SPI_DO_in_pad'))
    if bad:
        sys.exit('TIMING FAILS: ' + '; '.join(bad))
    print('timing met')

if __name__ == '__main__':
    main()
