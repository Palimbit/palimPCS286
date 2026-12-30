#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""The CD-ROM card of the MiSTer build (docs/mister-cdrom.md).

    python tools/test_mister_cdrom.py <new directory> [--iverilog PATH --vvp PATH] [--jobs N]
                                      [--large-drive]

image: tests/mister_cd_image_tb.sv, the card with its drive, the disc from
two image slots (ISO; CUE with data and audio tracks) and the audio sum.
cpu: tests/cpu_cdrom_tb.sv, a guest on the processor and the board. It takes
the ATAPI signature from 170h-177h, sends IDENTIFY PACKET DEVICE, READ
CAPACITY and READ(10) with IRQ15 through the slave 8259A, reads a sector of
the fixed disk at 1F0h with IRQ14 and starts CD audio, which the bench
follows to the sum. cpu runs in modes 0 and 3 of the memory, and once
without the card. waits: tests/mister_cd_waits_tb.sv, the disc alone with a
drive that leaves sec_rd_ready low at any word. Every variant in MUTANTS must
fail. --large-drive runs all of it with palim_cdrom_atapi, the
other drive of vendor/palimCDROMATAPI, in the place of the one that is built. Simulation only: no
disc image but the made-up ones, no timing, no hardware.
"""
import argparse, concurrent.futures, json, re, struct, subprocess, sys
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from board_programs import hex_file

BOARD = 'boards/mister-de10-nano/'
IMAGE, MIX, CARD = (BOARD + 'pcs286_mister_' + n + '.sv' for n in ('cd_image', 'cd_mix', 'cdrom'))
DRIVE, MEMORY, LARGE = ('vendor/palimCDROMATAPI/rtl/palim_cdrom_atapi' + n + '.sv' for n in ('_small', '_small_mem', ''))
SYSTEM = 'rtl/pcs286_system.sv'
# name, bench, file, text, replacement, what the bench must say. The text
# occurs once in the file.
MUTANTS = [
    ('word-port', 'cpu', SYSTEM, "(EXTERNAL_CDROM_ENABLE&&cpu_io_port==16'h0170)||", '', 'guest'),
    ('no-irq15', 'cpu', CARD, '.intrq(irq15)', '.intrq()', 'watchdog'),
    ('decode-1f0', 'cpu', CARD, "io_port[15:3]==13'h002e", "(io_port[15:3]==13'h002e||io_port[15:3]==13'h003e)", 'other channel'),
    ('control-377', 'image', CARD, "io_port==16'h0376", "io_port[15:1]==15'h01bb", '377h'),
    ('mix-one-side', 'image', MIX, 'left<=cd_left;right<=cd_right;', 'left<=cd_left;right<=cd_left;', 'play'),
    ('mix-wraps', 'image', MIX, 'limited=s[16]==s[15]?s[15:0]:{s[16],{15{!s[16]}}};', 'limited=s[15:0];', 'play'),
    ('small-ring', 'image', CARD, '.AUDIO_RING_BITS(13)', '.AUDIO_RING_BITS(11)', 'slow play'),
    ('byte-order', 'image', IMAGE, 'host_word<={sd_buff_dout,low}', 'host_word<={low,sd_buff_dout}', 'ISO read'),
    ('cut-read-waits', 'waits', IMAGE, 'else if(drive_reset)drop<=1;', ';', 'the next request is not taken'),
    ('ready-ignored', 'waits', IMAGE, 'sec_rd_valid&&(sec_rd_ready||drop)', 'sec_rd_valid', 'does not come'),
    ('word-repeated', 'waits', IMAGE, 'if(word_taken&&queued)queue_out', 'if(word_taken&&queued&&!arrived)queue_out', 'words wrong'),
    ('lost-in-silence', 'waits', IMAGE, 'if(!queued)bad_sector<=1;', '', 'gives no error'),
    ('late-taken', 'waits', IMAGE, 'ack&&sd_buff_wr&&!late', 'ack&&sd_buff_wr', 'late'),
    ('late-given-up', 'waits', IMAGE, 'begin late<=1;host_error<=1;', 'begin sd_rd<=0;host<=H_IDLE;host_error<=1;', 'late'),
    ('change-not-seen', 'waits', IMAGE, 'else if(on_b?mounted_event[1]:mounted_event[0])begin', 'else if(1\'b0)begin', 'taken back'),
    ('end-not-held', 'waits', IMAGE, 'if(sec_done_ready||drop)core<=C_IDLE', 'core<=C_IDLE', 'end of the sector does not wait'),
    ('engine-kept-by-srst', 'resets', DRIVE, '        if(reset)begin es<=E_IDLE;silent<=0;end', '        if(restart)begin es<=E_IDLE;silent<=0;end', 'words wait in the queue'),
]


def guest():
    """The guest: 1000h:0100h, its data from 1000h:0F00h."""
    code = bytearray(); labels = {}; fixups = []
    def emit(h): code.extend(bytes.fromhex(h))
    def word(v): code.extend(struct.pack('<H', v))
    def label(n): labels[n] = 0x100 + len(code)
    def jump(n): emit('e9'); fixups.append((len(code), n)); word(0)
    def check(): emit('7403'); jump('fail')                    # fails unless ZF
    def outb(p, v): emit('ba'); word(p); emit('b0'); code.append(v); emit('ee')
    def inb(p): emit('ba'); word(p); emit('ec')
    def expect(p, v): inb(p); emit('3c'); code.append(v); check()
    def poll(p, mask, want):
        emit('ba'); word(p); emit('ec24'); code.append(mask); emit('3c'); code.append(want); emit('75f9')
    def wait_irq(at, n):                                        # sti; wait: cmp byte [at],n; jne wait; cli
        emit('fb803e'); word(at); code.append(n); emit('75f9fa')
    def status(v): emit('803e020f'); code.append(v); check()    # as the IRQ15 handler read it, without DSC
    def insw(p, at, n): emit('bf'); word(at); emit('b9'); word(n); emit('ba'); word(p); emit('f36d')
    packets = []; irqs = [0]
    def irq15(v): irqs[0] += 1; wait_irq(0xf01, irqs[0]); status(v)
    def packet(data):
        outb(0x174, 0); outb(0x175, 8); outb(0x177, 0xa0); poll(0x376, 0x88, 8)
        emit('be'); word(0x800 + 12 * len(packets)); emit('b90600ba7001f36f')
        packets.append(bytes(data) + bytes(12 - len(data)))
    emit('fafcb800108ed88ec0b800208ed0bc0008')
    for p, v in [(0x20, 0x11), (0xa0, 0x11), (0x21, 0x20), (0xa1, 0x28), (0x21, 4), (0xa1, 2), (0x21, 1), (0xa1, 1),
                 (0x21, 0xfb), (0xa1, 0x3f)]:
        outb(p, v)
    # Is there a second channel? Without the card its ports read FFh.
    inb(0x177); emit('3cff7503'); jump('nocard')
    outb(0x376, 4); outb(0x376, 0); poll(0x376, 0x80, 0)
    for p, v in [(0x172, 1), (0x173, 1), (0x174, 0x14), (0x175, 0xeb)]: expect(p, v)
    expect(0x377, 0xff)
    outb(0x176, 0xa0); outb(0x177, 0xa1); irq15(0x48); insw(0x170, 0x1000, 256)
    packet([0]); irq15(0x41)                                    # after power-on: Unit Attention
    packet([3, 0, 0, 0, 18]); irq15(0x48); insw(0x170, 0x1200, 9); irq15(0x40)
    packet([0]); irq15(0x40)
    packet([0x25]); irq15(0x48); insw(0x170, 0x1220, 4); irq15(0x40)
    packet([0x28, 0, 0, 0, 0, 20, 0, 0, 2])
    for at in (0x2000, 0x2800): irq15(0x48); insw(0x170, at, 1024)
    irq15(0x40)
    # A sector of the fixed disk, with the drive at rest and then playing.
    def fixed(at, n):
        for p, v in [(0x1f6, 0xa0), (0x1f2, 1), (0x1f3, 1), (0x1f4, 0), (0x1f5, 0), (0x1f7, 0x20)]: outb(p, v)
        wait_irq(0xf00, n); insw(0x1f0, at, 256)
    fixed(0x1400, 1)
    packet([0x45, 0, 0, 0, 0, 155, 0, 0, 3]); irq15(0x40)
    fixed(0x1600, 2)
    emit('c6060f0fccf4')
    label('nocard')
    for p in (0x170, 0x174, 0x376): expect(p, 0xff)
    fixed(0x1400, 1); emit('c6060f0fddf4')
    label('fail'); emit('c6060f0feef4')
    label('irq14'); emit('5052'); inb(0x1f7); emit('fe06000f'); outb(0xa0, 0x20); outb(0x20, 0x20); emit('5a58cf')
    label('irq15'); emit('5052'); inb(0x177); emit('24efa2020ffe06010f'); outb(0xa0, 0x20); outb(0x20, 0x20); emit('5a58cf')
    for at, n in fixups: code[at:at + 2] = struct.pack('<h', labels[n] - (0x100 + at + 2))
    assert len(code) < 0x700 and len(packets) * 12 < 0x700, len(code)
    ram = {0x10100 + i: v for i, v in enumerate(code)}
    ram.update({0x10800 + i: v for i, v in enumerate(b''.join(packets))})
    for n in ('irq14', 'irq15'):
        ram.update({4 * (0x2e + (n == 'irq15')) + i: v for i, v in enumerate(struct.pack('<HH', labels[n], 0x1000))})
    return ram, irqs[0]


def sources(bench):
    if bench == 'waits': return [IMAGE, 'tests/mister_cd_waits_tb.sv']
    drive = [IMAGE, MIX, CARD, DRIVE, MEMORY]
    if bench in ('image', 'resets'): return drive + ['tests/mister_cd_image_tb.sv']
    lock = json.loads((ROOT / 'cpu-reference-lock.json').read_text())
    files = [x.relative_to(ROOT).as_posix() for d in ('rtl', 'vendor/palimHeadland/rtl/chips') for x in sorted((ROOT / d).glob('*.sv'))]
    files += [f'vendor/palimPCPeripherals/rtl/chips/palim_{x}.sv' for x in
              ('pic8259', 'at_dma', 'ls612', 'dma8237', 'vl16c451', 'ds1287', 'pit8254', 'pit8254_counter')]
    files += ['vendor/palimOlivetti/rtl/palim_ioc02.sv'] + ['vendor/palim286/' + x for x in lock['files_sha256']]
    return files + drive + ['tests/byte_backend.sv', 'tests/cpu_cdrom_tb.sv']


def run(a, out, bench, mode=0, waits=0, card=1, change=None, plus=()):
    """The PASS line, or None and the log of a failure in out/run.log."""
    out.mkdir(parents=True)
    files = {x: ROOT / x for x in sources(bench)}
    if a.large_drive and bench != 'waits':
        text, n = re.subn(r'\bmodule palim_cdrom_atapi\b', 'module palim_cdrom_atapi_small', (ROOT / LARGE).read_text(encoding='utf-8'))
        if n != 1: raise SystemExit('large drive: %d modules' % n)
        files[DRIVE] = out / 'drive.sv'; files[DRIVE].write_text(text, encoding='utf-8')
        del files[MEMORY]
    if change:
        path, old, new = change
        text = (ROOT / path).read_text(encoding='utf-8')
        if text.count(old) != 1: raise SystemExit('variant source: ' + path + ': ' + old)
        files[path] = out / Path(path).name
        files[path].write_text(text.replace(old, new), encoding='utf-8')
    top = {'image': 'mister_cd_image_tb', 'resets': 'mister_cd_image_tb', 'waits': 'mister_cd_waits_tb'}.get(bench, 'cpu_cdrom_tb')
    command = [a.iverilog, '-g2012', '-I', str(ROOT / 'vendor/palim286/rtl'), '-I', str(ROOT / 'rtl'), '-s', top, '-o', str(out / 'tb.vvp')]
    args = ['+resets', *(plus or ('+kind=0', '+step=1009'))] if bench == 'resets' else []
    if bench == 'cpu':
        command += ['-P', f'{top}.MODE={mode}', '-P', f'{top}.CARD={card}']
        ram, irqs = guest()
        hex_file(out / 'ram.hex', ram)
        hex_file(out / 'rom.hex', {0x1fff0 + i: v for i, v in enumerate(bytes.fromhex('ea00010010'))})
        args = ['+ram=ram.hex', '+rom=rom.hex', f'+waits={waits}', f'+irqs={irqs}']
    r = subprocess.run(command + [str(x) for x in files.values()], capture_output=True, text=True)
    if r.returncode: raise SystemExit((r.stdout + r.stderr)[-2000:])
    r = subprocess.run([a.vvp, '-n', 'tb.vvp'] + args, cwd=out, capture_output=True, text=True)
    text = r.stdout + r.stderr
    (out / 'run.log').write_text(text, encoding='utf-8')
    (out / 'tb.vvp').unlink()
    final = {'image': 'PASS mister CD image', 'resets': 'PASS mister CD resets', 'waits': 'PASS mister CD waits'}.get(bench, 'PASS CPU CD-ROM')
    return None if r.returncode else next((x for x in text.splitlines() if x.startswith(final)), None)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('output', type=Path); p.add_argument('--iverilog', default='iverilog'); p.add_argument('--vvp', default='vvp')
    p.add_argument('--jobs', type=int, default=4); p.add_argument('--large-drive', action='store_true')
    a = p.parse_args(); out = a.output.resolve(); out.mkdir(parents=True)
    jobs = [('image', None, dict(bench='image')), ('waits', None, dict(bench='waits')), ('cpu-mode0', None, dict(bench='cpu')),
            ('cpu-mode3', None, dict(bench='cpu', mode=3, waits=2)), ('cpu-no-card', None, dict(bench='cpu', card=0))]
    # A READ of two blocks cut every 101 clocks by SRST, DEVICE RESET and the bus reset.
    jobs += [(f'resets-{k}', None, dict(bench='resets', plus=(f'+kind={k}', '+last=26765', '+step=101', '+whole'))) for k in range(3)]
    jobs += [(n, says, dict(bench=b, change=(f, old, new))) for n, b, f, old, new, says in MUTANTS]
    failed = 0
    with concurrent.futures.ThreadPoolExecutor(a.jobs) as pool:
        work = [(n, says, pool.submit(run, a, out / n, **k)) for n, says, k in jobs]
        for name, says, job in work:
            line = job.result()
            log = (out / name / 'run.log').read_text(encoding='utf-8')
            if says is None:
                good = line is not None; text = line
            else:
                why = next((x for x in log.splitlines() if x.startswith('FAIL ')), '')
                good = line is None and says in why; text = 'variant fails: ' + why[5:]
            failed += not good
            print(name + ':', text if good else 'WRONG RESULT: ' + log[-400:], flush=True)
    if failed: sys.exit('FAIL %d of %d' % (failed, len(jobs)))
    print('PASS CD-ROM card: %d runs, %d variants rejected' % (len(jobs) - len(MUTANTS), len(MUTANTS)))


if __name__ == '__main__':
    main()
