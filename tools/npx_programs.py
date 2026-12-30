# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). Authored 80286/80287 program for the
# board with an 80287 (tests/npx_present_tb.sv, tools/test_npx_present.py).
"""One real-mode program, from a normal reset (far jump at FFFF0h to
1000:0100), through the CPU, the board's 00F8h-00FFh decode and palim80287:

- FNINIT; FNSTCW (bit 7 of the control word is not checked: palim80287#1);
- FLD m64 1.5; FADD m64 2.25; FSTP m64 -> 3.75; FWAIT; FNSTSW AX (mask B8BFh);
- masked zero divide (FLDZ; FLD1; FDIV ST,ST(1); FSTP m64 -> +inf; FSTP ST(0));
  FNSTSW AX shows ZE and no ES; no IRQ13;
- FNCLEX; FLDCW 037Bh (zero divide unmasked); STI; the same divide; FWAIT:
  ERROR# while BUSY# sets the board's busy latch, the CPU waits on /BUSY286,
  IRQ13 (slave 8259A IR5, vector 75h) is taken during the wait. The handler
  writes OUT F0h (clears the latch and IRQ13), stores FNSTSW AX (ES and ZE
  set), FNCLEX, EOI to both 8259As, counts and returns; the FWAIT ends;
- OUT F1h (resets the 80287); FNINIT; FNSTSW AX (mask B8BFh);
- FLD m64; FSTP m64 (the coprocessor works after the reset); marker; HLT.
"""
import json
import struct
from pathlib import Path

from board_programs import hex_file

CODE = 0x10100            # CS 1000h, IP 0100h
DATA = 0x10000            # DS = SS = 1000h
CW, SW_SUM, SW_MASKED, SW_ISR, SW_RESET = 0x3000, 0x3020, 0x3022, 0x3024, 0x3026
NEW_CW, COUNT, MARKER = 0x3030, 0x3040, 0x3050
A, B, SUM, INF, AFTER = 0x3100, 0x3108, 0x3110, 0x3118, 0x3130


def le(value):
    return struct.pack('<H', value).hex()


def build(out):
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    code = bytearray()
    labels = {}

    def e(text):
        code.extend(bytes.fromhex(text))

    def wr(port, value):
        e(f'b0{value:02x}e6{port:02x}')

    e('fa' 'b80010' '8ed8' '8ed0' 'bc0008')          # CLI; DS = SS = 1000h; SP 0800h
    for port, value in [(0x20, 0x11), (0x21, 0x08), (0x21, 0x04), (0x21, 0x01), (0x21, 0xfb),
                        (0xa0, 0x11), (0xa1, 0x70), (0xa1, 0x02), (0xa1, 0x01), (0xa1, 0xdf)]:
        wr(port, value)                              # 8259A pair, only IR2 (cascade) and IRQ13 open
    e('dbe3')                                        # FNINIT
    e('d93e' + le(CW))                               # FNSTCW [CW]
    e('dd06' + le(A))                                # FLD qword [A]
    e('dc06' + le(B))                                # FADD qword [B]
    e('dd1e' + le(SUM))                              # FSTP qword [SUM]
    e('9b')                                          # FWAIT
    e('dfe0' 'a3' + le(SW_SUM))                      # FNSTSW AX; MOV [SW_SUM],AX
    e('d9ee' 'd9e8' 'd8f1')                          # FLDZ; FLD1; FDIV ST,ST(1): masked zero divide
    e('dd1e' + le(INF) + 'ddd8')                     # FSTP qword [INF]; FSTP ST(0)
    e('dfe0' 'a3' + le(SW_MASKED))                   # FNSTSW AX; MOV [SW_MASKED],AX
    e('dbe2')                                        # FNCLEX
    e('d92e' + le(NEW_CW))                           # FLDCW [NEW_CW]: zero divide unmasked
    e('fb')                                          # STI
    e('d9ee' 'd9e8' 'd8f1')                          # FLDZ; FLD1; FDIV ST,ST(1): unmasked zero divide
    e('9b')                                          # FWAIT: waits on /BUSY286, IRQ13 taken
    e('fa')                                          # CLI
    wr(0xf1, 0x00)                                   # OUT F1h: reset the 80287
    e('dbe3' 'dfe0' 'a3' + le(SW_RESET))             # FNINIT; FNSTSW AX; MOV [SW_RESET],AX
    e('dd06' + le(A) + 'dd1e' + le(AFTER) + '9b')    # FLD qword [A]; FSTP qword [AFTER]; FWAIT
    e('c606' + le(MARKER) + 'cc' 'f4' 'ebfe')        # marker; HLT
    labels['isr'] = len(code)
    e('50')                                          # PUSH AX
    wr(0xf0, 0x00)                                   # OUT F0h: clear the busy latch
    e('dfe0' 'a3' + le(SW_ISR))                      # FNSTSW AX; MOV [SW_ISR],AX
    e('dbe2')                                        # FNCLEX
    e('b020' 'e6a0' 'e620')                          # EOI to the slave and the master
    e('fe06' + le(COUNT))                            # INC byte [COUNT]
    e('58' 'cf')                                     # POP AX; IRET
    ram = {CODE + i: v for i, v in enumerate(code)}
    ram.update({0x75 * 4 + i: v for i, v in enumerate(struct.pack('<HH', 0x100 + labels['isr'], 0x1000))})
    for address, value in [(A, 1.5), (B, 2.25)]:
        ram.update({DATA + address + i: v for i, v in enumerate(struct.pack('<d', value))})
    ram.update({DATA + NEW_CW + i: v for i, v in enumerate(struct.pack('<H', 0x037b))})
    hex_file(out / 'npx-ram.hex', ram)
    hex_file(out / 'npx-rom.hex', {0x1fff0 + i: v for i, v in enumerate(bytes.fromhex('ea00010010'))})
    case = {'name': 'npx', 'data': DATA, 'cw': CW, 'sw_sum': SW_SUM, 'sw_masked': SW_MASKED, 'sw_isr': SW_ISR,
            'sw_reset': SW_RESET, 'count': COUNT, 'marker': MARKER, 'sum': SUM, 'inf': INF, 'after': AFTER,
            'operand_words': 1 + 4 + 4 + 4 + 4 + 1 + 4 + 4, 'handler_offset': 0x100 + labels['isr']}
    (out / 'cases.json').write_text(json.dumps([case], indent=2) + '\n')
    return [case]
