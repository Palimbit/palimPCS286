#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""The Sound Blaster Pro 2 of the SiDi build behind the processor (tests/sidi_sound_tb.sv).

    python tools/test_sidi_sound.py <new directory> --firmware FILE [--irq 5|7] [--mutants [--part I/N]] [--iverilog PATH --vvp PATH --nasm PATH]

FILE is the user's 4,096-byte program of the card's DSP (version 3.02). It is
read at run time and only a text copy for the simulator is written, in the
output directory; it is never part of this repository.
The sources are those of boards/sidi/files.txt without the board's own top.
With --mutants each change of the list must make the bench fail.
"""
import argparse, shutil, subprocess, sys
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from board_programs import hex_file

SLOT = 'boards/sidi/pcs286_sidi_sound.sv'
MACHINE = 'rtl/pcs286_system.sv'
MUTANTS = [('no rest between accesses', SLOT, "rest<=5'd16;", "rest<=5'd0;"),
           ('reply without the card', SLOT, 'if(io_valid&&io_ready)owner<=card;', 'if(io_valid&&io_ready)owner<=0;'),
           ('card data lost', SLOT, 'data<=card_data;', "data<=8'hff;"),
           ('everything to the card', SLOT, 'assign next_valid=io_valid&&!card;', 'assign next_valid=0;'),
           ('card accesses go on too', SLOT, 'assign next_valid=io_valid&&!card;', 'assign next_valid=io_valid;'),
           ('reads are writes', SLOT, '.io_read(strobe&&!io_write)', '.io_read(1\'b0)'),
           ('no writes', SLOT, '.io_write(strobe&&io_write)', ".io_write(1'b0)"),
           ('strobe held', SLOT, 'assign strobe=io_valid&&card&&card_ready;', 'assign strobe=io_valid&&card&&!reply;'),
           ('no DMA strobe', SLOT, 'wire acknowledge=dack_valid&&!served&&transfer;', 'wire acknowledge=0;'),
           ('DMA strobe held', SLOT, 'wire acknowledge=dack_valid&&!served&&transfer;', 'wire acknowledge=dack_valid&&transfer;'),
           ('DMA never done', SLOT, 'assign dack_done=dack_valid&&served;', 'assign dack_done=0;'),
           ('DMA data low', SLOT, '.dma_data(dack_wdata)', ".dma_data(8'h20)"),
           ('DMA the other way', SLOT, ".dma_from_device(dack_type==2'b01)", ".dma_from_device(dack_type==2'b10)"),
           ('read transfers refused', SLOT, "wire transfer=dack_type==2'b10||dack_type==2'b01;", "wire transfer=dack_type==2'b01;"),
           ('no interrupt', SLOT, '.dma_req(drq),.irq(irq)', '.dma_req(drq),.irq()'),
           ('no request', SLOT, '.dma_req(drq),.irq(irq)', '.dma_req(),.irq(irq)'),
           ('another base', SLOT, ".io_base(16'h0220)", ".io_base(16'h0240)"),
           ('no program', SLOT, '.program_valid(program_valid)', ".program_valid(1'b0)"),
           ('program not written', SLOT, '.program_write(program_write)', ".program_write(1'b0)"),
           ('program address', SLOT, '.program_addr(program_address)', ".program_addr({1'b0,program_address[10:0]})"),
           ('left is right', SLOT, '.voice(voice_left)', '.voice(voice_right)'),
           ('right is left', SLOT, '.voice(voice_right)', '.voice(voice_left)'),
           ('no voice', SLOT, '.voice_left(voice_left),.voice_right(voice_right)', '.voice_left(),.voice_right()'),
           ('no gain', SLOT, 'mix_right(.clk(clk),.gain(volume)', "mix_right(.clk(clk),.gain(2'd3)"),
           ('reset of the card', SLOT, '.reset_n(!reset)', ".reset_n(1'b1)"),
           ('whole card for its FM', SLOT, 'selected&&(blaster||fm&&io_port[8]&&!io_port[1])', 'selected&&(blaster||fm)'),
           ('388h-38Bh for the FM', SLOT, 'fm&&io_port[8]&&!io_port[1]', 'fm&&io_port[8]'),
           ('FM status ports not routed', MACHINE, "(EXTERNAL_AUDIO_ENABLE==2&&control_port[15:1]==15'h01c5)", "1'b0"),
           ]

def compile_(a, out, replace=None):
    keep = ('boards/sidi/pcs286_sidi_sound.sv', 'boards/sidi/pcs286_sidi_audio_mix.sv')
    files = [x for x in (ROOT / 'boards/sidi/files.txt').read_text().split() if not x.startswith('boards/sidi/') or x in keep]
    files += ['tests/byte_backend.sv', 'tests/sidi_sound_tb.sv']
    paths = [str((replace or {}).get(x, ROOT / x)) for x in files]
    cmd = [a.iverilog, '-g2012', '-DSIMULATION', '-DJTOPL_ROM_MODEL', '-I', str(ROOT / 'vendor/palim286/rtl'), '-I', str(ROOT / 'rtl'),
           '-P', f'sidi_sound_tb.IRQ={a.irq}', '-s', 'sidi_sound_tb', '-o', str(out / 'tb.vvp')] + paths
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode: sys.exit((r.stdout + r.stderr)[-3000:])

def run(a, out, extra=()):
    r = subprocess.run([a.vvp, '-n', 'tb.vvp', '+ram=ram.hex', '+rom=rom.hex', '+dsp=dsp.hex', *extra], cwd=out, capture_output=True, text=True)
    text = r.stdout + r.stderr; (out / 'run.log').write_text(text)
    line = [x for x in text.splitlines() if x.startswith('PASS SiDi sound')]
    return (line[0] if line and not r.returncode else None), text

def prepare(a, out):
    out.mkdir(parents=True, exist_ok=True)
    image = a.firmware.read_bytes()
    if len(image) != 4096: sys.exit('the DSP program is 4,096 bytes')
    (out / 'dsp.hex').write_text(''.join(f'{x:02x}\n' for x in image))
    subprocess.run([a.nasm, '-f', 'bin', '-DBENCH', f'-DIRQ={a.irq}', '-o', str(out / 'program.bin'), str(ROOT / 'tests/sidi_sound_boot.asm')], check=True)
    code = (out / 'program.bin').read_bytes()
    hex_file(out / 'ram.hex', {0x10100 + i: v for i, v in enumerate(code)})
    hex_file(out / 'rom.hex', {0x1fff0 + i: v for i, v in enumerate(bytes.fromhex('ea00010010'))})
    (out / 'jtopl_compact_rom.mem').write_bytes((ROOT / 'modules/jtopl/hdl/jtopl_compact_rom.mem').read_bytes())

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('output', type=Path); ap.add_argument('--firmware', type=Path, required=True)
    ap.add_argument('--irq', type=int, default=5, choices=(5, 7))
    ap.add_argument('--mutants', action='store_true'); ap.add_argument('--mutant')
    ap.add_argument('--part', help='I/N: with --mutants, every Nth mutant from the Ith')
    ap.add_argument('--iverilog', default='iverilog'); ap.add_argument('--vvp', default='vvp'); ap.add_argument('--nasm', default='nasm')
    a = ap.parse_args(); out = a.output.resolve()
    if not a.mutant:
        prepare(a, out); compile_(a, out)
        line, text = run(a, out)
        if not line: sys.exit(text[-2000:])
        print(line)
        line, text = run(a, out, ['+noprogram=1'])
        if not line: sys.exit(text[-2000:])
        print(line)
    if not (a.mutants or a.mutant): return
    missed = []
    chosen = [x for x in MUTANTS if not a.mutant or x[0] == a.mutant]
    if a.part:
        first, step = (int(x) for x in a.part.split('/'))
        chosen = chosen[first - 1::step]
    for name, file, old, new in chosen:
        source = (ROOT / file).read_text()
        assert source.count(old) == 1, name
        d = out / ('m_' + name.replace(' ', '_')); prepare(a, d)
        (d / Path(file).name).write_text(source.replace(old, new))
        compile_(a, d, {file: d / Path(file).name})
        line, text = run(a, d)
        if line: line2, text = run(a, d, ['+noprogram=1'])
        seen = not (line and line2) if line else True
        print(f'mutant {name}:', 'seen' if seen else 'NOT SEEN', '' if not seen else text.strip().splitlines()[-3:][0][:150] if text.strip() else '')
        if not seen: missed.append(name)
        (d / 'tb.vvp').unlink()
    print(f'{len(chosen) - len(missed)} of {len(chosen)} mutants seen', missed)
    if missed: sys.exit(1)

if __name__ == '__main__':
    main()
