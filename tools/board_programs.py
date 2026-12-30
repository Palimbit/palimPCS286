#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""Authored, tiny 286 board programs. No BIOS, OS, third-party binary or font.

PE/descriptor/IRET setup follows Intel semantics and the existing Palim286
functional test conventions (CoreMach-derived GPL2+ project lineage retained).
"""
import json
from pathlib import Path
import struct

def hex_file(path,values):
    with path.open('w',encoding='ascii') as f:
        for address,value in sorted(values.items()):f.write(f'@{address:x} {value:02x}\n')

def build(out):
    out=Path(out);out.mkdir(parents=True,exist_ok=True)
    cases=[]
    def add(name,code,ram=None,protected=False,expected_bx=0,expected_ax=0,
            a20=False,endpoint_failure=False,checks=None):
        ram=dict(ram or {})
        ram.update({0x10100+i:v for i,v in enumerate(code)})
        rom={0x1fff0+i:v for i,v in enumerate(bytes.fromhex('ea00010010'))}
        hex_file(out/(name+'-ram.hex'),ram);hex_file(out/(name+'-rom.hex'),rom)
        cases.append({'name':name,'protected':protected,'expected_bx':expected_bx,
          'expected_ax':expected_ax,'a20_off_after_reset_jump':a20,'endpoint_failure':endpoint_failure,
          'checks':checks or [],'ram_file':name+'-ram.hex','rom_file':name+'-rom.hex'})
    real=bytes.fromhex('b8ffff8ed8a1100089c3b800108ed8891e0104f4')
    seed={0:0x34,1:0x12,0x100000:0x78,0x100001:0x56}
    add('real-a20-on',real,seed,expected_bx=0x5678,expected_ax=0x1000,checks=[[0x10401,0x78],[0x10402,0x56]])
    add('real-a20-off',real,seed,expected_bx=0x1234,expected_ax=0x1000,a20=True,
        checks=[[0x10401,0x34],[0x10402,0x12]])
    # Genuine guest LGDT/LIDT/LMSW/far jump; descriptors and IDT above1MiB.
    prefix=bytes.fromhex('b800108ed88ed0bc00089090909090900f011600020f011e0602b801000f01f0ea30010800')
    assert len(prefix)<=0x30
    prefix+=bytes([0x90])*(0x30-len(prefix))
    setup=bytes.fromhex('b810008ed88ec0b818008ed0bc0008')
    def descriptor(base,limit,access):return struct.pack('<HHBBH',limit,base&65535,(base>>16)&255,access,0)
    gdt=bytes(8)+descriptor(0x10000,0xffff,0x9a)+descriptor(0x130000,0xffff,0x92)+\
        descriptor(0x140000,0xffff,0x92)+descriptor(0x150000,0xff,0x92)
    tables={0x120000+i:v for i,v in enumerate(gdt)}
    tables.update({0x10200+i:v for i,v in enumerate(struct.pack('<HIHI',len(gdt)-1,0x120000,0x7ff,0x121000))})
    def gate(vector,offset):
        return {0x121000+vector*8+i:v for i,v in enumerate(struct.pack('<HHBBH',offset,8,0,0x86,0))}
    basic=prefix+setup+bytes.fromhex('c706ff3f3412a1ff3f050100a30104505bf4')
    add('protected-extended-data-stack',basic,tables,True,0x1235,0x1235,
        checks=[[0x133fff,0x34],[0x134000,0x12],[0x130401,0x35],[0x130402,0x12],
                [0x1407fe,0x35],[0x1407ff,0x12]])
    code=prefix+setup+bytes.fromhex('bb0000ccb83412f4')
    assert len(code)<0x80
    code+=bytes([0x90])*(0x80-len(code))+bytes.fromhex('43cf')
    add('protected-int3-iret',code,{**tables,**gate(3,0x180)},True,1,0x1234)
    code=prefix+setup+bytes.fromhex('bb0000b820008ed8a10002b87856f4')
    assert len(code)<0x90
    code+=bytes([0x90])*(0x90-len(code))+bytes.fromhex('5a580503005043cf')
    add('protected-gp-restart',code,{**tables,**gate(13,0x190),0x150200:0xaa,0x150201:0xbb},True,1,0x5678,
        checks=[[0x150200,0xaa],[0x150201,0xbb]])
    add('reset-backend-error',bytes([0xf4]),endpoint_failure=True)
    (out/'cases.json').write_text(json.dumps(cases,indent=2)+'\n',encoding='utf-8')
    return cases
