#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See COPYING.
"""Make the blank hard disk images of dist/blank-disks, or check them.

    python tools/make_blank_disks.py [--check]

Each zip holds one raw image of zero bytes: 615 cylinders x 4 heads x 17
sectors x 512 bytes. The two images are equal; the name is the one that each
board looks for. The zips are reproducible byte for byte. --check writes
nothing and fails unless the folder holds exactly these zips.
"""
import argparse
import hashlib
import io
import json
import zipfile
from pathlib import Path

FOLDER = Path(__file__).resolve().parents[1] / 'dist/blank-disks'
SIZE = 615 * 4 * 17 * 512
DISKS = {'PCS286_blank_20MB.zip': ('PCS286.HD1', (2026, 12, 24, 0, 0, 0)),
         'PCS286_blank_20MB_MiSTer.zip': ('PCS286_blank_20MB.img', (2026, 12, 28, 0, 0, 0))}


def make(member, date):
    info = zipfile.ZipInfo(member, date)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.create_system = 0
    info.external_attr = 0o600 << 16
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, 'w') as z:
        z.writestr(info, bytes(SIZE), compresslevel=9)
    return buffer.getvalue()


def check():
    found = sorted(p.name for p in FOLDER.iterdir())
    if found != sorted(DISKS):
        raise SystemExit('dist/blank-disks must hold exactly %s, not %s' % (sorted(DISKS), found))
    records = []
    for name, (member, date) in DISKS.items():
        data = (FOLDER / name).read_bytes()
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            if [(m.filename, m.file_size) for m in z.infolist()] != [(member, SIZE)]:
                raise SystemExit(name + ': unexpected contents')
            if z.read(member).count(0) != SIZE:
                raise SystemExit(name + ': the image is not all zeros')
        records.append({'zip': name, 'image': member, 'bytes': SIZE, 'zip_sha256': hashlib.sha256(data).hexdigest(),
                        'equals_this_script': data == make(member, date)})
    return records


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--check', action='store_true')
    a = ap.parse_args()
    if not a.check:
        FOLDER.mkdir(parents=True, exist_ok=True)
        for name, (member, date) in DISKS.items():
            (FOLDER / name).write_bytes(make(member, date))
    print(json.dumps({'passed': True, 'blank_disks': check()}, indent=1))


if __name__ == '__main__':
    main()
