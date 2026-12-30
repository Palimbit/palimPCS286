#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""Paths, hashes and component files that the other tools share."""
import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
# The component chip models that pcs286_system instantiates (palimHeadland,
# palimPCPeripherals, palimOlivetti); a tool that compiles rtl/*.sv adds these.
CHIP_SOURCES = [
    'vendor/palimHeadland/rtl/chips/palim_ht101a_nmi_mask.sv',
    'vendor/palimHeadland/rtl/chips/palim_ht101a_misc.sv',
    'vendor/palimHeadland/rtl/chips/palim_ht101a_pic.sv',
    'vendor/palimHeadland/rtl/chips/palim_ht101a_pit.sv',
    'vendor/palimHeadland/rtl/chips/palim_ht101a_dma.sv',
    'vendor/palimHeadland/rtl/chips/palim_ht101a.sv',
    'vendor/palimHeadland/rtl/chips/palim_ht101a_rsel_decode.sv',
    'vendor/palimHeadland/rtl/chips/palim_ht102_a20_gate.sv',
    'vendor/palimHeadland/rtl/chips/palim_ht101a_speed.sv',
    'vendor/palimHeadland/rtl/chips/palim_gc103_regs.sv',
    'vendor/palimPCPeripherals/rtl/chips/palim_wd37c65.sv',
    'vendor/palimPCPeripherals/rtl/chips/palim_pic8259.sv',
    'vendor/palimPCPeripherals/rtl/chips/palim_at_dma.sv',
    'vendor/palimPCPeripherals/rtl/chips/palim_ls612.sv',
    'vendor/palimPCPeripherals/rtl/chips/palim_dma8237.sv',
    'vendor/palimPCPeripherals/rtl/chips/palim_vl16c451.sv',
    'vendor/palimPCPeripherals/rtl/chips/palim_ds1287.sv',
    'vendor/palimOlivetti/rtl/palim_ioc02.sv',
    'vendor/palimPCPeripherals/rtl/chips/palim_pit8254.sv',
    'vendor/palimPCPeripherals/rtl/chips/palim_pit8254_counter.sv',
]
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def normalized(p): return hashlib.sha256(p.read_bytes().replace(b'\r\n', b'\n')).hexdigest()
def source_matches(p, digest):
    """A pinned component file matches its lock entry with any line ends.

    The locks hold the SHA-256 of the bytes git stores. A working file can
    have other line ends (core.autocrlf, or a component's .gitattributes), so
    it is accepted when the stored, LF or CRLF form of its text has that hash.
    """
    data = p.read_bytes()
    lf = data.replace(b'\r\n', b'\n')
    return digest in {hashlib.sha256(x).hexdigest() for x in (data, lf, lf.replace(b'\n', b'\r\n'))}

