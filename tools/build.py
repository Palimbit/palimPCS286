#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See COPYING.
"""Build a prepared board with Quartus: synthesis, fit, bitstream and timing.

    python tools/build.py build/<prepared directory> [--quartus-bin <dir>]

It never touches hardware. The steps run in the prepared directory, one log
per step, and stop at the first failure. They are the commands that
"quartus_sh --flow compile PCS286" ran for the reference build (its flow
report): only synthesis reads the project file and no step writes it, so the
fitter sees exactly the staged settings. The framework's PRE_FLOW_SCRIPT_FILE
(sys/build_id.tcl) is run first by hand, because the top includes build_id.v
(the build date of the About page).

The fitter seed is the one of the board profile recorded in the prepared
directory (prepared.json, "profile"/"seed", copied from config/build-inputs.json
when it was prepared), passed to quartus_fit; the project file holds no seed.
A later change of the work tree's configuration does not change the seed of
a directory already prepared.

This script does not judge the timing: read the reports of the Timing Analyzer
in output_files.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def hdmi_counter(report):
    """Return the output counter of the HDMI clock; it has to be counter 5.

    sys/pll_cfg/pll_cfg_hdmi.v of the framework writes the divider of that
    counter only. With the clock on another one the build passes, timing
    included, but on the board the divider keeps its start value.
    """
    text = report.read_text(encoding='utf-8', errors='replace')
    found = re.findall(r'^; +-- pll_hdmi:[^;]*output_counter +;.*?-- Output Clock Location +; *(\S+)', text, re.M | re.S)
    if found != ['PLLOUTPUTCOUNTER_X0_Y5_N1']:
        raise ValueError('HDMI clock on %s, not on PLLOUTPUTCOUNTER_X0_Y5_N1' % found)
    return found[0]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('directory', type=Path)
    ap.add_argument('--quartus-bin', type=Path, default=os.environ.get('PALIM_QUARTUS_BIN'))
    ap.add_argument('--synthesis-only', action='store_true')
    a = ap.parse_args()
    out = a.directory.resolve()
    if not out.is_relative_to((ROOT / 'build').resolve()):
        ap.error('Prepared directory must be below build/')
    record = json.loads((out / 'prepared.json').read_text())
    board = record['board']
    cfg = json.loads((ROOT / 'config/build-inputs.json').read_text())['boards'][board]
    project = cfg['project']

    def tool(name):
        found = Path(a.quartus_bin) / (name + ('.exe' if os.name == 'nt' else '')) if a.quartus_bin else shutil.which(name)
        if not found:
            raise ValueError('Set PALIM_QUARTUS_BIN or --quartus-bin')
        return str(found)

    controls = {p: p.read_bytes() for p in out.glob('*.qsf')}
    fixed = ['--read_settings_files=off', '--write_settings_files=off', project, '-c', project]
    steps = [('build_id', [tool('quartus_sh'), '-t', 'sys/build_id.tcl', 'compile', project, project]),
             ('map', [tool('quartus_map'), '--read_settings_files=on', '--write_settings_files=off', project, '-c', project])]
    seed = record['profile']['seed']
    if not a.synthesis_only:
        steps += [('fit', [tool('quartus_fit'), '--seed=%d' % seed] + fixed),
                  ('asm', [tool('quartus_asm')] + fixed),
                  ('sta', [tool('quartus_sta'), project, '-c', project])]
    result = {'board': board, 'profile': record['profile'], 'seed': seed, 'steps': [], 'passed': False,
              'RBF_generated': False, 'timing_qualified': False, 'physical_tested': False}
    for name, cmd in steps:
        start = time.monotonic()
        with (out / (name + '.log')).open('wb') as log:
            done = subprocess.run(cmd, cwd=out, stdout=log, stderr=subprocess.STDOUT, timeout=10800)
        result['steps'].append({'name': name, 'exit_code': done.returncode, 'seconds': round(time.monotonic() - start)})
        print(name, done.returncode, flush=True)
        if done.returncode:
            break
        if name == 'fit' and board == 'mister':
            try:
                result['hdmi_counter'] = hdmi_counter(out / 'output_files' / (project + '.fit.rpt'))
            except ValueError as error:
                result['failure'] = str(error)
                break
    # Keep the staged project file; a copy Quartus rewrote goes to tool-exported/.
    for path, data in controls.items():
        if path.read_bytes() != data:
            kept = out / 'tool-exported' / path.name
            kept.parent.mkdir(exist_ok=True)
            kept.write_bytes(path.read_bytes())
            path.write_bytes(data)
    result['passed'] = 'failure' not in result and len(result['steps']) == len(steps) and all(s['exit_code'] == 0 for s in result['steps'])
    rbf = out / cfg['bitstream']
    if result['passed'] and not a.synthesis_only and rbf.is_file():
        digest = hashlib.sha256(rbf.read_bytes()).hexdigest()
        result.update(RBF_generated=True, RBF_sha256=digest,
                      equals_reference_bitstream=digest == json.loads((ROOT / 'config/build-inputs.json').read_text())['reference']['bitstream_sha256'])
    (out / 'build-result.json').write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result))
    return int(not result['passed'])


if __name__ == '__main__':
    raise SystemExit(main())
