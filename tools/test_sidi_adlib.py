#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""The AdLib card of the SiDi build behind the processor (tests/sidi_adlib_tb.sv).

    python tools/test_sidi_adlib.py <new directory> [--iverilog PATH --vvp PATH]

The sources are those of boards/sidi/files.txt without the board's own top.
"""
import argparse, subprocess, sys
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
import sidi_adlib_program

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('output', type=Path)
    ap.add_argument('--iverilog', default='iverilog'); ap.add_argument('--vvp', default='vvp')
    ap.add_argument('--define', action='append', default=[])
    a = ap.parse_args(); out = a.output.resolve(); out.mkdir(parents=True, exist_ok=True)
    sidi_adlib_program.build(out)
    keep = ('boards/sidi/pcs286_sidi_adlib.sv', 'boards/sidi/pcs286_sidi_audio_mix.sv')
    files = [x for x in (ROOT / 'boards/sidi/files.txt').read_text().split() if not x.startswith('boards/sidi/') or x in keep]
    files += ['tests/byte_backend.sv', 'tests/sidi_adlib_tb.sv']
    (out / 'jtopl_compact_rom.mem').write_bytes((ROOT / 'modules/jtopl/hdl/jtopl_compact_rom.mem').read_bytes())
    cmd = [a.iverilog, '-g2012', '-DSIMULATION', '-DJTOPL_ROM_MODEL', '-I', str(ROOT / 'vendor/palim286/rtl'), '-I', str(ROOT / 'rtl'),
           '-s', 'sidi_adlib_tb', '-o', str(out / 'tb.vvp')] + ['-D' + x for x in a.define] + [str(ROOT / x) for x in files]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode: sys.exit((r.stdout + r.stderr)[-3000:])
    r = subprocess.run([a.vvp, '-n', 'tb.vvp', '+ram=ram.hex', '+rom=rom.hex'], cwd=out, capture_output=True, text=True)
    text = r.stdout + r.stderr; (out / 'run.log').write_text(text)
    line = [x for x in text.splitlines() if x.startswith('PASS SiDi AdLib')]
    if r.returncode or not line: sys.exit(text[-2000:])
    print(line[0])

if __name__ == '__main__':
    main()
