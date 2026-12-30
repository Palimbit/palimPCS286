#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""The ATAPI CD-ROM in the whole SiDi machine, on its pins (tests/sidi_cdrom_boot.asm).

    python tools/test_sidi_cdrom_machine.py --bios FILE --output DIR [--model DIR] [--sound] [--raw]

The BIOS is the user's file. The machine boots the program from a floppy; the
host model serves the second IDE channel as the board's firmware does, with a
disc image made here (32 sectors of 2,048 bytes, random but for the first
bytes of sector 16), put in as the menu does it. With --raw the image is the
single file of a CUE sheet with one MODE1/2352 track: sectors of 2,352 bytes
with the 2,048 of data after 16 of header, which the firmware takes out. The
program reads the ports of both channels, resets the second one, identifies
the device, reads sectors 16 to 18 with one command and counts the interrupts
on IRQ 15, then reads a sector of the fixed disk. Every word read from port 170h and 1F0h is compared here as well.
--model: the output directory of an earlier run, to use its model.
Simulation only.
"""
import argparse, os, random, subprocess, sys
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
import test_sidi_full

NAMES = ['3F6h', '3F7h', '1F7h', '376h', '377h', '16Fh', 'Status with SRST', 'Error', 'Sector Count', 'Sector Number', 'Cylinder Low',
         'Cylinder High', 'Device/Head', 'Status', 'IDENTIFY: Status', 'word 0 high', 'word 49 high', 'Status after', 'PACKET: Sector Count',
         'Status', 'Sector Count', 'Cylinder Low', 'Cylinder High', 'Status, block 2', 'Status, block 3', 'Status at the end', 'Sector Count', 'interrupts', 'sum low', 'sum high',
         'disk: Status', 'sum low', 'sum high', 'second channel Status', 'interrupts', 'end']


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--bios', type=Path, required=True); ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--model', type=Path); ap.add_argument('--sound', action='store_true'); ap.add_argument('--check-only', action='store_true')
    ap.add_argument('--end', type=int, default=9500); ap.add_argument('--raw', action='store_true')
    a = ap.parse_args(); out = a.output.resolve(); out.mkdir(parents=True, exist_ok=True)
    disc = bytearray(random.Random(1620).randbytes(32 * 2048)); disc[16 * 2048:16 * 2048 + 8] = b'\x01CD001\x01\x00'
    disk = bytearray(random.Random(615).randbytes(41820 * 512)); disk[510:512] = b'\0\0'
    if not a.check_only:
        subprocess.run(['nasm', '-f', 'bin', '-o', str(out / 'boot.bin'), str(ROOT / 'tests/sidi_cdrom_boot.asm')], check=True)
        (out / 'floppy.img').write_bytes((out / 'boot.bin').read_bytes() + bytes(1474560 - 512))
        (out / 'disk.img').write_bytes(disk)
        raw = random.Random(2352).randbytes(32 * 2352)
        (out / 'disc.img').write_bytes(b''.join(raw[i * 2352:i * 2352 + 16] + disc[i * 2048:(i + 1) * 2048] + raw[i * 2352 + 2064:(i + 1) * 2352]
                                                for i in range(32)) if a.raw else disc)
        (out / 'battery.nvr').write_bytes(test_sidi_full.battery())
        if not a.model: test_sidi_full.build(out, sound=a.sound, cdrom=True)
        exe = (a.model or out).resolve() / 'obj' / ('Vfull.exe' if os.name == 'nt' else 'Vfull')
        r = subprocess.run([str(exe), f'rom={a.bios.resolve()}', f'fd={out / "floppy.img"}', f'hd={out / "disk.img"}', f'cd={out / "disc.img"}',
                            f'nv={out / "battery.nvr"}', 'status=6', f'end={a.end}', f'cdraw={int(a.raw)}'], cwd=out, capture_output=True, text=True)
        (out / 'run.txt').write_text(r.stdout + r.stderr)
        (out / 'disk.img').unlink(); (out / 'floppy.img').unlink(); (out / 'ram.bin').unlink(missing_ok=True)
        if r.returncode: sys.exit(f'the model ended with {r.returncode}')
    bad = []
    got, low, cd, hd, first, bios = {}, 0, b'', b'', None, 0
    for t, kind, port, value in test_sidi_full.lines(out / 'io.txt'):
        if kind[0] == 'W' and port == 0x2f0: low = value & 255
        if kind[0] == 'W' and port == 0x2f1 and 0xc0 <= value & 255 < 0xc0 + len(NAMES):
            got[(value & 255) - 0xc0] = low
            if first is None: first = t
        if first is None and (0x170 <= port <= 0x177 or port in (0x376, 0x377)): bios += 1
        if first is not None and kind == 'Rw' and port == 0x170: cd += value.to_bytes(2, 'little')
        if first is not None and kind == 'Rw' and port == 0x1f0: hd += value.to_bytes(2, 'little')
    g = [got.get(i) for i in range(len(NAMES))]
    for n, v in zip(NAMES, g): print(f'{n}: ' + ('--' if v is None else f'{v:02x}'))
    print(f'accesses to the second channel before the program: {bios}')
    if None in g: bad.append('the program did not end')
    else:
        sector, block = bytes(disc[16 * 2048:19 * 2048]), bytes(disk[:512])
        if g[0] != g[2]: bad.append('3F6h is not the Status of the first channel')
        if g[3] != 0x00: bad.append('376h after power on')
        if g[4] != g[5]: bad.append('377h is not an empty port')
        if g[6:14] != [0x80, 1, 1, 1, 0x14, 0xeb, 0, 0]: bad.append('SRST')
        if g[14:18] != [0x58, 0x85, 0x02, 0x50]: bad.append('IDENTIFY PACKET DEVICE')
        if g[18:28] != [1, 0x58, 2, 0x00, 0x08, 0x58, 0x58, 0x50, 3, 5]: bad.append('PACKET')
        if g[28:30] != [sum(sector) & 255, sum(sector) >> 8 & 255] or cd[512:] != sector: bad.append('sectors 16 to 18')
        if g[30] != 0x58 or g[31:33] != [sum(block) & 255, sum(block) >> 8 & 255] or hd != block: bad.append('fixed disk')
        if g[33:] != [0x50, 5, 0xff]: bad.append('the end')
    run = (out / 'run.txt').read_text()
    print('\n'.join(x for x in run.splitlines() if x.startswith(('host errors', 'IDE commands'))))
    if 'host errors 0' not in run or 'IDE commands 2, blocks 4, packets not written in time 0' not in run: bad.append('host')
    print('PASS' if not bad else 'FAIL: ' + ', '.join(bad))
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
