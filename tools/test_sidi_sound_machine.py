#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""The Sound Blaster Pro 2 in the whole SiDi machine, on its pins (tests/sidi_sound_boot.asm).

    python tools/test_sidi_sound_machine.py --bios FILE --firmware FILE --output DIR [--model DIR] [--state FILE] [--irq 5|7]

The BIOS and the 4,096-byte DSP program are the user's files; they go over SPI
as one file, the program after the BIOS, as the board sends it. The machine
boots the program from a floppy; it finds the card (DSP reset, version 3.02,
mixer, FM timer), plays a 500 Hz square through DMA channel 1 in the DSP's
auto-initialize mode and counts the interrupts. The host measures both audio
pins at each step and writes what the card's DAC channels took.
--model: the output directory of a run of tools/test_sidi_full.py --sound,
to use its model; --state: a state saved by such a run before the boot
(save=8150 snap=FILE), which must have been loaded with the same two files.
"""
import argparse, os, subprocess, sys
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
import test_sidi_full

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--bios', type=Path, required=True); ap.add_argument('--firmware', type=Path, required=True)
    ap.add_argument('--output', type=Path, required=True); ap.add_argument('--model', type=Path); ap.add_argument('--state', type=Path)
    ap.add_argument('--irq', type=int, default=5, choices=(5, 7)); ap.add_argument('--check-only', action='store_true')
    a = ap.parse_args(); out = a.output.resolve(); out.mkdir(parents=True, exist_ok=True)
    if not a.check_only:
        subprocess.run(['nasm', '-f', 'bin', f'-DIRQ={a.irq}', '-o', str(out / 'boot.bin'), str(ROOT / 'tests/sidi_sound_boot.asm')], check=True)
        (out / 'floppy.img').write_bytes((out / 'boot.bin').read_bytes() + bytes(1474560 - 512))
        (out / 'disk.img').write_bytes(bytes(41820 * 512))
        (out / 'battery.nvr').write_bytes(test_sidi_full.battery())
        (out / 'bios-dsp.bin').write_bytes(a.bios.read_bytes() + a.firmware.read_bytes())
        if not a.model: test_sidi_full.build(out, sound=True)
        exe = (a.model or out).resolve() / 'obj' / ('Vfull.exe' if os.name == 'nt' else 'Vfull')
        options = ['av=1', 'status=6', 'end=11500'] + ([f'load={a.state.resolve()}'] if a.state else [])
        r = subprocess.run([str(exe), f'rom={out / "bios-dsp.bin"}', f'fd={out / "floppy.img"}', f'hd={out / "disk.img"}',
                            f'nv={out / "battery.nvr"}', *options], cwd=out, capture_output=True, text=True)
        (out / 'run.txt').write_text(r.stdout + r.stderr)
        (out / 'disk.img').unlink(); (out / 'bios-dsp.bin').unlink()
        if r.returncode: sys.exit(f'the model ended with {r.returncode}')
    bad = []
    sound = {}
    for x in (out / 'run.txt').read_text().splitlines():
        w = x.split()
        if w[:2] == ['AV', 'sound']:
            sound[w[2]] = [float(w[i]) for i in (4, 5, 8, 9)]            # mean and 500 Hz part, left and right
            print(x)
    found = {}
    leave = None
    for when, kind, port, value in test_sidi_full.lines(out / 'io.txt'):
        if kind[0] == 'W' and port == 0x22c and value & 255 == 0xda: leave = float(when)
        if kind[0] == 'W' and port == 0x2f0: low = value & 255
        if kind[0] == 'W' and port == 0x2f1 and 0xe0 <= value & 255 <= 0xe7: found[(value & 255) - 0xe0] = low
    got = [found.get(i) for i in range(8)]
    print('DSP reset byte, version, mixer 22h, FM status before and after timer 1, interrupts before and after the end:',
          ' '.join('--' if x is None else f'{x:02x}' for x in got))
    if got[:6] != [0xaa, 3, 2, 0xee, 0, 0xc0]: bad.append('card not found as wanted')
    if None in got[6:] or not 4 <= got[6] <= 9 or got[7] != got[6] + 1: bad.append('interrupts counted')
    # The DAC channels: 20 samples at E0h and 20 at 20h, 50 us each, both alike.
    dac = [(float(a), int(b, 16), int(c, 16)) for a, b, c in (x.split() for x in (out / 'dac.txt').read_text().splitlines())] if (out / 'dac.txt').exists() else []
    square = [x for x in dac if x[1] in (0xe0, 0x20) and x[1] == x[2]]
    # The DSP's program takes the command that ends the mode (DAh) between two samples: the next one may be up to two sample times late.
    taken = [round(b[0] - a[0], 3) for a, b in zip(square, square[1:]) if leave and a[0] <= leave < b[0]]
    gaps = [round(b[0] - a[0], 3) for a, b in zip(square, square[1:]) if not (leave and a[0] <= leave < b[0])]
    print(f'DAC changes: {len(dac)}, of the square {len(square)}, gaps {min(gaps, default=0)} to {max(gaps, default=0)} ms, at the command that ends the mode {taken}')
    blocks = got[7] or 0
    # Changes that are not of the square, up to its end: the two of the start and the middle level. Later the DSP leaves its port at FFh.
    other = [x for x in dac if x not in square and square and x[0] < square[-1][0]]
    rest = [x for x in dac if square and x[0] > square[-1][0]]
    # A sample waits for its DMA cycle: the first of a block is some microseconds late, and one may wait for the processor.
    if not square or len(other) > 3 or any(x[1:] != (0xff, 0xff) for x in rest) or any(abs(g - 1.0) > 0.03 for g in gaps) or sum(abs(g - 1.0) > 0.012 for g in gaps) > 2 \
            or len(taken) != 1 or not .97 <= taken[0] <= 1.1 or abs(len(square) - blocks * 20) > 2:
        bad.append('DAC samples')
    # The pins, with the menu's Volume at High (gain 8): silence at the middle; at level 7 the
    # square is 3/8 of the card's range each way, so the pin is cut at both ends and its 500 Hz
    # part is 4/pi of 1/2; at level 0 the left one is 46 dB below 3/8 and is not cut.
    gain, want = 8, 0.5 * 4 / 3.14159265
    low = 0.375 * gain * 164 / 32768
    def near(x, y, e): return abs(x - y) <= e
    s = sound
    if not ('00' in s and near(s['00'][0], .5, .004) and near(s['00'][2], .5, .004) and s['00'][1] < .003 and s['00'][3] < .003): bad.append('silence')
    if not ('10' in s and near(s['10'][1], want, .02) and near(s['10'][3], want, .02)): bad.append('square on both pins')
    if not ('11' in s and near(s['11'][1], low * 4 / 3.14159265, .001) and near(s['11'][3], want, .02) and near(s['11'][0], .5, .004)): bad.append('left level 0')
    if not ('12' in s and s['12'][1] < .003 and s['12'][3] < .003 and near(s['12'][0], .5 - low, .002) and near(s['12'][2], 0, .004)): bad.append('stopped')
    if 'host errors 0' not in (out / 'run.txt').read_text(): bad.append('host errors')
    print('PASS' if not bad else 'FAIL: ' + ', '.join(bad))
    sys.exit(1 if bad else 0)

if __name__ == '__main__':
    main()
