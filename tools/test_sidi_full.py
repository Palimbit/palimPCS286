# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""The SiDi top on its pins with a model of the board's microcontroller.

    python tools/test_sidi_full.py --bios FILE --output DIR [--floppy FILE] [--disk FILE] [host options]

Verilator, g++, make and nasm from PATH (VERILATOR_ROOT set). The BIOS is the
user's file, sent over SPI as the board does. Without --floppy a test disk is
made: tests/sidi_boot.asm and random sectors; without --disk, 20 MB of random
sectors. The battery file is made here (1 MB, one 1.44 MB drive, disk type 1).
Then every sector the drives gave to memory or to the processor is compared
with the image. Simulation only; minutes per second of machine time."""
import argparse
import os
import random
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FDC_LENGTH = {0x03: 3, 0x04: 2, 0x05: 9, 0x06: 9, 0x07: 2, 0x08: 1, 0x0a: 2, 0x0d: 6, 0x0f: 3}


def battery():
    c = bytearray(512)
    c[0:14] = bytes([0, 0, 2, 0, 0x12, 0, 3, 0x22, 0x12, 0x26, 0x26, 2, 0x40, 0x80])
    c[0x10:0x20] = bytes([0x40, 0, 0x10, 0x48, 1, 0x80, 2, 0x80, 1, 0, 0, 4, 0x20, 0, 0, 0])
    c[0x2e:0x34] = sum(c[0x10:0x2e]).to_bytes(2, 'big') + bytes([0x80, 1, 0x20, 0])
    return bytes(c)


def build(out, adlib=False, replace=None, sound=False, cdrom=False, cpu16=True, serial_loop=False):
    """replace: other files for some of boards/sidi/files.txt, by their names there."""
    files = [str((replace or {}).get(x, ROOT / x)) for x in (ROOT / 'boards/sidi/files.txt').read_text().split() if 'sidi_clocks' not in x]
    (out / 'full.vlt').write_text('`verilator_config\npublic_flat_rd -module "sidi_full_tb" -var "mem"\n')
    subprocess.run(['verilator_bin' if os.name == 'nt' else 'verilator', '--cc', '--exe', '--savable', '--no-timing', '-O3', '-fno-inline-cfuncs',
                    '--x-assign', 'fast', '--x-initial', 'fast', '-Wno-fatal', '-Wno-lint', '-Wno-style', '-DSYNTHESIS=1',
                    '-DPCS286_CPU_CLOCK_2X=1', '-DJTOPL_ROM_MODEL=1', f'-I{ROOT / "vendor/palim286/rtl"}', '--top-module', 'sidi_full_tb', f'-GADLIB={int(adlib)}', f'-GSERIAL_LOOP={int(serial_loop)}', f'-GSOUND_BLASTER={int(sound)}', f'-GCDROM={int(cdrom)}', *([] if not sound else ['-GEMS=1', '-GDRIVE_SOUND=1']), '--prefix', 'Vfull',
                    '--Mdir', str(out / 'obj'), '-CFLAGS', '-O2 -std=c++20' + (' -DCPU_16' if cpu16 else ''), *(['-DPCS286_SIDI_CPU_16=1'] if cpu16 else []), *files, str(ROOT / 'tests/sidi_full_tb.sv'),
                    str(ROOT / 'tests/sidi_full_host.cpp'), str(out / 'full.vlt')], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.run(['make', '-C', str(out / 'obj'), '-f', 'Vfull.mk', '-j4', 'VM_PARALLEL_BUILDS=1', 'OPT_FAST=-O2',
                    f'PYTHON3={Path(sys.executable).as_posix()}'], check=True, stdout=subprocess.DEVNULL)


def lines(path):
    """The trace with its repeated reads written out."""
    last = None
    for x in path.read_text().splitlines():
        w = x.split()
        if x.startswith('  repeated'):
            for _ in range(int(w[1])):
                yield last
        elif len(w) == 4:
            last = (float(w[0]), w[1], int(w[2], 16), int(w[3], 16))
            yield last


def check(run, floppy, disk):
    """Sectors equal and different, for each drive: to the image, or to the
    image after the run where the guest wrote it."""
    after = [(run / n).read_bytes() if (run / n).exists() else b'' for n in ('fd.out', 'hd.out')]
    commands, cur = [], []
    io = list(lines(run / 'io.txt'))
    for t, kind, port, data in io:
        if port == 0x3f5 and kind[0] == 'W':
            cur.append(data & 255)
            if len(cur) == FDC_LENGTH.get(cur[0] & 31, 1):
                commands.append((t, cur))
                cur = []
    dma = [(float(a), int(b, 16), int(d, 16)) for a, b, _, d in (x.split() for x in (run / 'dma.txt').read_text().splitlines())]
    good = bad = 0
    for i, (t, c) in enumerate(commands):
        if c[0] & 31 != 6:
            continue
        end = commands[i + 1][0] if i + 1 < len(commands) else 1e12
        part = [x for x in dma if t <= x[0] < end]
        at = ((c[2] * 2 + c[3]) * 18 + c[4] - 1) * 512
        data = bytes(x[2] & 255 for x in part)
        last = i + 1 == len(commands)                       # the run may stop inside it
        same = data and (last or len(data) % 512 == 0) and data in (floppy[at:at + len(data)], after[0][at:at + len(data)]) and all(b[1] == a[1] + 1 for a, b in zip(part, part[1:]))
        good, bad = good + bool(same) * len(data) // 512, bad + (not same)
        if not same:
            print(f'{t:.1f} ms: floppy C{c[2]} H{c[3]} R{c[4]}, {len(data)} bytes, DIFFERENT')
    print(f'floppy: {good} sectors equal, {bad} commands different')
    regs, heads, sectors, start, data, dgood, dbad = {}, 4, 17, None, b'', 0, 0
    for t, kind, port, value in io + [(0, 'Wb', 0x1f7, 0)]:
        if kind[0] == 'W' and 0x1f2 <= port <= 0x1f6:
            regs[port] = value & 255
        if kind == 'Wb' and port == 0x1f7:
            if start is not None and data:
                same = data in (disk[start:start + len(data)], after[1][start:start + len(data)])
                dgood, dbad = dgood + same * len(data) // 512, dbad + (not same)
                if not same:
                    print(f'{t:.1f} ms: disk sector {start // 512}, {len(data)} bytes, DIFFERENT')
            start, data = None, b''
            if value & 255 == 0x91:
                heads, sectors = (regs[0x1f6] & 15) + 1, regs[0x1f2]
            if value & 254 == 0x20:
                start = (((regs[0x1f4] | regs[0x1f5] << 8) * heads + (regs[0x1f6] & 15)) * sectors + regs[0x1f3] - 1) * 512
        if kind == 'Rw' and port == 0x1f0 and start is not None:
            data += value.to_bytes(2, 'little')
    print(f'disk: {dgood} sectors equal, {dbad} commands different')
    return bad + dbad == 0 and good > 0


SET1 = {0x1c: 0x1e, 0x32: 0x30, 0x21: 0x2e, 0x23: 0x20, 0x24: 0x12, 0x2b: 0x21, 0x34: 0x22, 0x33: 0x23,
        0x43: 0x17, 0x3b: 0x24, 0x42: 0x25, 0x4b: 0x26, 0x3a: 0x32, 0x31: 0x31, 0x44: 0x18, 0x4d: 0x19}


def check_input(run):
    """Keys and mouse packets the test disk reported, against those sent."""
    keys, mouse, got_keys, got_mouse, low, packet = [], [], [], [], 0, []
    buttons = 0
    for x in (run / 'log.txt').read_text().splitlines():
        w = x.split()
        if len(w) == 4 and w[1] == 'key' and int(w[2]) % 2 == 0:
            keys.append(SET1[int(w[3], 16)])
        if len(w) == 6 and w[1] == 'mouse':
            dx, dy, b = map(int, w[3:])
            if dx or dy or b != buttons:                        # a mouse at rest sends nothing
                mouse.append((8 | b | (16 if dx < 0 else 0) | (32 if dy < 0 else 0), dx & 255, dy & 255))
            buttons = b
    for _, _, port, value in lines(run / 'io.txt'):
        value &= 255
        if port == 0x2f0:
            low = value
        elif port == 0x2f1 and value == 0xa5:
            got_keys.append(low)
        elif port == 0x2f1 and 0xa6 <= value <= 0xa8:
            packet = [low] if value == 0xa6 else packet + [low]
            if value == 0xa8:
                got_mouse.append(tuple(packet))
    ok = True
    for name, sent, got in (('keys', keys, got_keys), ('mouse packets', mouse, got_mouse)):
        # the first ones may come before the guest listens
        same = any(sent[i:i + len(got)] == got and len(sent) - i - len(got) < 8 for i in range(len(sent) + 1))
        print(f'{name}: {len(sent)} sent, {len(got)} received,', 'in order' if same else 'DIFFERENT')
        ok &= same and bool(got) == bool(sent)
    return ok


def check_written(run):
    """What the test disk wrote to both drives and to the battery memory."""
    want = b''.join(((0x5aa5 + 0x1235 * n) & 0xffff).to_bytes(2, 'little') for n in range(256))
    ok = True
    for name, sector in (('fd.out', 2879), ('hd.out', 679)):
        if (run / name).exists():                               # absent when protected
            same = (run / name).read_bytes()[sector * 512:][:512] == want
            print(name, 'written sector', 'equal' if same else 'DIFFERENT')
            ok &= same
    nv = (run / 'nv.out').read_bytes() if (run / 'nv.out').exists() else b''
    same = len(nv) == 512 and nv[0x34] == 0x96
    print('battery file', 'saved' if same else 'NOT SAVED')
    return ok and same


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--bios', type=Path, required=True)
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--floppy', type=Path)
    ap.add_argument('--disk', type=Path)
    ap.add_argument('--check-only', action='store_true')
    ap.add_argument('--adlib', action='store_true', help='with the AdLib card in its slot')
    ap.add_argument('--sound', action='store_true', help='with the Sound Blaster Pro 2 in its slot')
    ap.add_argument('--cdrom', action='store_true', help='with the ATAPI CD-ROM on the second IDE channel')
    ap.add_argument('--disc', type=Path, help='a disc image of 2,048-byte sectors for the CD-ROM')
    ap.add_argument('--firmware', type=Path, help="the user's 4,096-byte DSP program, sent after the BIOS as one file")
    ap.add_argument('--model', type=Path, help='the output directory of an earlier run, to use its model')
    ap.add_argument('options', nargs='*', help='name=value for the host, e.g. end=12500 keys=8300 mouse=8300 status=6')
    a = ap.parse_args()
    out = a.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    r = random.Random(286)
    test_disk = not a.floppy
    if not a.floppy:
        a.floppy = out / 'floppy.img'
        subprocess.run(['nasm', '-f', 'bin', '-o', str(out / 'boot.bin'), str(ROOT / 'tests/sidi_boot.asm')], check=True)
        a.floppy.write_bytes((out / 'boot.bin').read_bytes() + r.randbytes(1474560 - 512))
    if not a.disk:
        a.disk = out / 'disk.img'
        d = bytearray(random.Random(615).randbytes(41820 * 512))
        d[510:512] = b'\0\0'
        a.disk.write_bytes(d)
    (out / 'battery.nvr').write_bytes(battery())
    if a.firmware:
        (out / 'bios-dsp.bin').write_bytes(a.bios.read_bytes() + a.firmware.read_bytes())
        a.bios = out / 'bios-dsp.bin'
    # The table of the drive sounds is read from the directory of the run.
    (out / 'compact35.hex').write_bytes((ROOT / 'vendor/palimDriveSound/assets/compact35.hex').read_bytes())
    if not a.check_only:
        if not a.model:
            build(out, a.adlib, sound=a.sound, cdrom=a.cdrom)
        exe = (a.model or out).resolve() / 'obj' / ('Vfull.exe' if os.name == 'nt' else 'Vfull')
        options = a.options or ['end=12500', 'keys=8300', 'mouse=8300', 'status=6']
        subprocess.run([str(exe), f'rom={a.bios.resolve()}', f'fd={a.floppy.resolve()}', f'hd={a.disk.resolve()}',
                        f'nv={out / "battery.nvr"}', *([f'cd={a.disc.resolve()}'] if a.disc else []), *options], cwd=out, check=True)
    ok = check(out, a.floppy.read_bytes(), a.disk.read_bytes())
    if test_disk:
        ok &= check_input(out) & check_written(out)
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()
