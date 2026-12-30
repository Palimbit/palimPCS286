#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""Picture and sound of the SiDi top on its pins, with the AdLib card.

    python tools/test_sidi_av.py --bios FILE --output DIR [--state FILE] [--keep-state] [--measure-only]
                                 [--mutant NAME | --mutants] [--check-only]

The bench is that of tools/test_sidi_full.py with tests/sidi_av_boot.asm as the
boot sector and av=1 for the host. For each video mode the host writes the VGA
pins of two frames, the second with an empty menu shown, and here the sync
pulses, the porches and the menu's margins are counted in dot clocks and
lines; for each sound step it gives the mean of the audio pin and its parts at
the FM tone and at the speaker's tone. The numbers wanted are in MODES, OWN
and SOUND below.

--keep-state writes boot.snap at 8150 ms, before the boot sector is read;
--state FILE starts there (the model must have the same registers: the same
sources, or a mutant of the lists below). --mutant NAME runs one change of the
sources, which the checks have to refuse; --mutants runs them all (it needs
--state). --measure-only prints the tables and checks nothing.
Simulation only: about 14 minutes from power-on, 2 from a state."""
import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
import test_sidi_full

# Mode: line total, sync, front porch, back porch in dot clocks; then the same
# in lines. 720x400 and 640x480 monitor timings (18/108/54 of 900 and 16/96/48
# of 800); the modes of the divided dot clock keep the front porch and have the
# pulse their CRTC tables give (IBM VGA Technical Reference, CRT controller
# registers 04h and 05h and the mode tables). docs/sidi-video-sync.md.
MODES = {
    '03': ((900, 108, 18, 54), (449, 2, 12, 35)),
    '01': ((900, 126, 18, 36), (449, 2, 12, 35)),
    '04': ((800, 112, 16, 32), (449, 2, 12, 35)),
    '06': ((800, 96, 16, 48), (449, 2, 12, 35)),
    '0d': ((800, 112, 16, 32), (449, 2, 12, 35)),
    '13': ((800, 96, 16, 48), (449, 2, 12, 35)),
    '10': ((800, 96, 16, 48), (449, 2, 37, 60)),
    '12': ((800, 96, 16, 48), (525, 2, 10, 33)),
}
# The menu's own frame: 640x400 with the menu 64 dots from each side.
OWN = ((800, 96, 16 + 64, 48 + 64), (449, 2))
MENU = (512, 128)
# Sound step: mean of the pin, part at 500 Hz, part at the speaker's tone, as
# fractions of the pin's range; None is the FM tone, only compared between its
# two steps. Gain 1 of pcs286_sidi_audio_mix: the speaker is 3/16 of the range.
H = 3 / 16
SOUND = {'00': (0.5, 0, 0), '01': (0.5 + H / 2, 0, 2 * H / 3.14159265), '02': (0.5 + H / 2, None, 2 * H / 3.14159265),
         '03': (0.5, None, 0), '04': (0.5 + H, 0, 0), '05': (0.5, 0, 0)}

OSD = 'boards/sidi/pcs286_sidi_osd.sv'
MIX = 'boards/sidi/pcs286_sidi_audio_mix.sv'
ADLIB = 'boards/sidi/pcs286_sidi_adlib.sv'
# Changes that add or remove no register, so that a state file still fits.
MUTANTS = [
    ('advance 26', OSD, "12'd27", "12'd26"), ('advance 17', OSD, "12'd16)", "12'd17)"),
    ('divided advance 53', OSD, "12'd54", "12'd53"), ('divided advance 33', OSD, "12'd32", "12'd33"),
    ('clocks swapped', OSD, '(clock_28?', '(!clock_28?'), ('divided not seen', OSD, 'divided=!(ce&&ce_d)', 'divided=!(ce||ce_d)'),
    ('no advance', OSD, 'direct<=early[11];', 'direct<=!early[11];'), ('end not advanced', OSD, 'begin rise_at<=early[10:0];', 'begin rise_at<=count;'),
    ('menu at 96', OSD, "11'd104", "11'd96"), ('menu at 65', OSD, "(wide?11'd104:11'd64)", "(wide?11'd104:11'd65)"),
    ('never wide', OSD, "rx>=11'd596", "rx>=11'd696"), ('always wide', OSD, "rx>=11'd596", "rx>=11'd496"),
    ('own menu at 60', OSD, "(run[1]?menu_at:11'd64)", "(run[1]?menu_at:11'd60)"),
    ('border counted', OSD, 'part=visible&&!border', 'part=visible||border'),
    ('menu lines', OSD, "rows<=py[10:7]==4'd1", "rows<=py[10:7]==4'd2"),
    ('speaker dropped', MIX, "!speaker?15'h0000", "1'b1 ?15'h0000"), ('speaker stuck', MIX, '!speaker?', "1'b0 ?"),
    ('speaker level', MIX, "gain[0]?15'h3000", "gain[0]?15'h2000"),
    ('speaker not wired', ADLIB, '.speaker(speaker)', ".speaker(1'b0)"),
]


def edges(x, level):
    """Starts and ends of the pulses at level in the bytes x (0 or 1)."""
    lead, trail, at = [], [], 0
    a, b = bytes([1 - level, level]), bytes([level, 1 - level])
    while (at := x.find(a, at)) >= 0:
        at += 1
        lead.append(at)
    at = 0
    while (at := x.find(b, at)) >= 0:
        at += 1
        trail.append(at)
    return lead, trail


def extent(x, values):
    """First and last place of any of the byte values in x, or None."""
    first = [i for i in (x.find(bytes([v])) for v in values) if i >= 0]
    return (min(first), max(x.rfind(bytes([v])) for v in values)) if first else None


def measure(path):
    """One frame of the pins: polarity, line, frame, lit area and menu."""
    raw = path.read_bytes()
    hs, vs = raw.translate(bytes(i & 1 for i in range(256))), raw.translate(bytes(i >> 1 & 1 for i in range(256)))
    colour = raw.translate(bytes(i >> 2 & 3 for i in range(256)))
    r = {}
    hl_level, vl_level = int(hs.count(1) * 2 < len(hs)), int(vs.count(1) * 2 < len(vs))
    hl, ht = edges(hs, hl_level)
    vl, vt = edges(vs, vl_level)
    if len(vl) < 2 or len(hl) < 4:
        return {'error': 'no frame'}
    start, end = vl[0], vl[1]
    lines = [i for i, x in enumerate(hl) if start < x <= end]      # a line begins at its sync pulse
    first = lines[0] - 1                                          # the line the frame's pulse begins in
    if first < 0 or lines[-1] + 1 >= len(hl):
        return {'error': 'frame at the edge of the file'}
    r['hpol'], r['vpol'] = '+-'[1 - hl_level], '+-'[1 - vl_level]
    totals = {hl[i + 1] - hl[i] for i in range(first, lines[-1])}
    widths = {min(x for x in ht if x > hl[i]) - hl[i] for i in range(first, lines[-1])}
    r['htotal'], r['hsync'] = sorted(totals), sorted(widths)
    r['vtotal'] = len(lines)
    r['vs_after_hs'] = start - hl[first]
    line_of = lambda x: max(i for i in range(first, lines[-1] + 1) if hl[i] <= x) - first
    r['vsync'] = line_of(min(x for x in vt if x > start))
    lit, menu = {}, {}
    for n in range(r['vtotal']):
        x = colour[hl[first + n]:hl[first + n + 1]]
        if (e := extent(x, (1, 2, 3))):
            lit[n] = e
        if (e := extent(x, (1,))):
            menu[n] = e
    for name, d in (('lit', lit), ('menu', menu)):
        if d:
            lefts, rights = {a for a, _ in d.values()}, {b for _, b in d.values()}
            r[name] = {'left': min(lefts), 'right': max(rights), 'top': min(d), 'bottom': max(d),
                       'even': len(lefts) == 1 and len(rights) == 1 and len(d) == max(d) - min(d) + 1}
    return r


def horizontal(r):
    """(total, sync, front, back) of the lit area, and its width."""
    if 'lit' not in r or len(r['htotal']) != 1 or len(r['hsync']) != 1:
        return None, None
    t, s, a = r['htotal'][0], r['hsync'][0], r['lit']
    return (t, s, t - a['right'] - 1, a['left'] - s), a['right'] - a['left'] + 1


def vertical(r):
    if 'lit' not in r:
        return None, None
    a = r['lit']
    return (r['vtotal'], r['vsync'], r['vtotal'] - a['bottom'] - 1, a['top'] - r['vsync']), a['bottom'] - a['top'] + 1


def report(out, check=True):
    """Print the tables of a run; the list of what is not as wanted."""
    bad = []
    log = (out / 'av.txt').read_text().splitlines()
    print('mode  clock  line total/sync/front/back  width  frame total/sync/front/back  lines  sync  VS after HS  menu left/right/top/bottom of width x height')
    seen = set()
    for x in log:
        w = x.split()
        if w[:2] != ['AV', 'picture']:
            continue
        name, clock = w[2], '25' if w[4] == '1' else '28'
        a, b = measure(out / f'av_{name}_a.bin'), measure(out / f'av_{name}_b.bin')
        if 'error' in a or 'error' in b:
            print(name, a.get('error'), b.get('error'))
            bad.append(f'{name}: no frame')
            continue
        if name == 'own':
            h = (b['htotal'], b['hsync'], b['htotal'][0] - b['menu']['right'] - 1, b['menu']['left'] - b['hsync'][0]) if 'menu' in b else None
            m = b.get('menu')
            size = (m['right'] - m['left'] + 1, m['bottom'] - m['top'] + 1) if m else None
            print(f"own   {clock}     {h} menu {size} frame {b['vtotal']}/{b['vsync']} sync {b['hpol']}{b['vpol']} VS after HS {b['vs_after_hs']}, lit without menu: {'lit' in a}")
            want = ([OWN[0][0]], [OWN[0][1]], OWN[0][2], OWN[0][3])
            if check and (h != want or size != MENU or (b['vtotal'], b['vsync']) != OWN[1] or not m['even'] or 'lit' in a):
                bad.append(f'own frame: {h} {size}, wanted {want} {MENU}')
            seen.add(name)
            continue
        key = name + ('' if name not in seen else '+')
        seen.add(name)
        (h, width), (v, height) = horizontal(a), vertical(a)
        (hb, _), (vb, _) = horizontal(b), vertical(b)
        m, l = b.get('menu'), b.get('lit')
        margins = (m['left'] - l['left'], l['right'] - m['right'], m['top'] - l['top'], l['bottom'] - m['bottom'],
                   m['right'] - m['left'] + 1, m['bottom'] - m['top'] + 1) if m and l else None
        print(f"{key:<5} {clock}     {h}  {width}  {v}  {height}  {a['hpol']}{a['vpol']}  {a['vs_after_hs']}  {margins}")
        if not check:
            continue
        want = MODES[name]
        if h != want[0] or v != want[1]:
            bad.append(f'mode {key}: {h} {v}, wanted {want[0]} {want[1]}')
        if not a['lit']['even'] or hb != h or vb != v:
            bad.append(f'mode {key}: lit area uneven or different with the menu ({hb} {vb})')
        if not margins or margins[0] != margins[1] or margins[4:] != MENU or not m['even'] or margins[2] != 128:
            bad.append(f'mode {key}: menu {margins}')
    if check and seen != set(MODES) | {'own'}:
        bad.append(f'modes seen: {sorted(seen)}')
    print('sound  mean  500 Hz  speaker tone')
    sound = {}
    for x in log:
        w = x.split()
        if w[:2] == ['AV', 'sound']:
            sound[w[2]] = (float(w[4]), float(w[5]), float(w[6]))
            print(w[2], *sound[w[2]])
    if check:
        fm = [sound[n][1] for n in ('02', '03') if n in sound]
        for n, want in SOUND.items():
            got = sound.get(n)
            ok = got and abs(got[0] - want[0]) < 0.004 and abs(got[2] - want[2]) < max(0.003, want[2] * 0.03) and \
                (abs(got[1]) < 0.003 if want[1] is not None else got[1] > 0.02 and max(fm) - min(fm) < 0.03 * max(fm))
            if not ok:
                bad.append(f'sound {n}: {got}, wanted {want}')
    return bad


def run(a, out, replace=None):
    out.mkdir(parents=True, exist_ok=True)
    subprocess.run(['nasm', '-f', 'bin', '-o', str(out / 'boot.bin'), str(ROOT / 'tests/sidi_av_boot.asm')], check=True)
    (out / 'floppy.img').write_bytes((out / 'boot.bin').read_bytes() + bytes(1474560 - 512))
    (out / 'disk.img').write_bytes(bytes(41820 * 512))
    (out / 'battery.nvr').write_bytes(test_sidi_full.battery())
    test_sidi_full.build(out, True, replace)
    exe = out / 'obj' / ('Vfull.exe' if os.name == 'nt' else 'Vfull')
    options = ['av=1', 'status=6', 'end=11000']
    if a.state:
        options.append(f'load={a.state.resolve()}')
    elif a.keep_state:
        options += ['save=8150', 'snap=boot.snap']
    r = subprocess.run([str(exe), f'rom={a.bios.resolve()}', f'fd={out / "floppy.img"}', f'hd={out / "disk.img"}',
                        f'nv={out / "battery.nvr"}', *options], cwd=out, capture_output=True, text=True)
    (out / 'av.txt').write_text(r.stdout + r.stderr)
    return r.returncode


def mutant(a, out, name):
    """True when the checks refuse the change."""
    file, old, new = next(x[1:] for x in MUTANTS if x[0] == name)
    source = (ROOT / file).read_text()
    assert source.count(old) == 1, name
    d = out / ('m_' + name.replace(' ', '_'))
    d.mkdir(parents=True, exist_ok=True)
    (d / Path(file).name).write_text(source.replace(old, new))
    code = run(a, d, {file: d / Path(file).name})
    if code:                                                    # the state did not fit, or the bench broke
        print(f'mutant {name}: NOT RUN, exit {code}')
        return False
    bad = report(d)
    shutil.rmtree(d / 'obj', ignore_errors=True)
    (d / 'disk.img').unlink()
    print(f'mutant {name}:', 'seen' if bad else 'NOT SEEN', bad[:3])
    return bool(bad)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--bios', type=Path, required=True)
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--state', type=Path)
    ap.add_argument('--keep-state', action='store_true')
    ap.add_argument('--measure-only', action='store_true')
    ap.add_argument('--check-only', action='store_true')
    ap.add_argument('--mutant')
    ap.add_argument('--mutants', action='store_true')
    a = ap.parse_args()
    out = a.output.resolve()
    if a.mutant or a.mutants:
        if not a.state:
            sys.exit('a mutant needs --state')
        names = [a.mutant] if a.mutant else [x[0] for x in MUTANTS]
        alive = [n for n in names if not mutant(a, out, n)]
        print(f'{len(names) - len(alive)} of {len(names)} mutants seen', alive)
        sys.exit(1 if alive else 0)
    if not a.check_only and run(a, out):
        sys.exit((out / 'av.txt').read_text()[-2000:])
    bad = report(out, not a.measure_only)
    for x in bad:
        print('WRONG', x)
    print('PASS SiDi picture and sound' if not bad and not a.measure_only else 'measured' if a.measure_only else 'FAIL')
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
