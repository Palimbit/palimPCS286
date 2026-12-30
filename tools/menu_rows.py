# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""Check the texts and the page lengths of a board's menu string.

    python tools/menu_rows.py [file ...]

A comma separates the fields of a menu entry, so a text line, an action or a
page title with a comma in its text is shown cut at the comma. The MiSTer menu
shows 16 rows, Back included, so a page may hold at most 15.

Every localparam whose name starts with CONF is read. Entries under `ifdef are
all taken as present: each text is checked whatever the build options are.
tools/prepare.py runs this check on the menu it stages.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAX_ROWS = 15
PREFIX = r'(?:[HDhd]\d)*(?:P\d)?'
TEXT = re.compile(PREFIX + r'(?:-|T[0-9A-Z]|[RT]\[\d+\])?,(.*)$', re.S)
STRING = re.compile(r'"((?:[^"\\]|\\.)*)"|`BUILD_DATE\b|//[^\n]*')


def menus(source):
    """Name and text of each CONF* string of a Verilog source."""
    found = {}
    for start in re.finditer(r'\blocalparam\s+(CONF\w*)\s*=', source):
        text = ''
        at = start.end()
        while True:
            token = STRING.search(source, at)
            end = source.find(';', at)
            if token is None or 0 <= end < token.start():
                break
            if token.group(1) is not None:
                text += token.group(1)
            elif token.group(0).startswith('`'):
                text += 'YYMMDD'
            at = token.end()
        if text:
            found[start.group(1)] = text
    return found


def check(text):
    entries = text.split(';')
    cut = [m.group(1) for m in map(TEXT.match, entries[1:]) if m and ',' in m.group(1)]
    if cut:
        raise ValueError('Menu text with a comma, shown cut: ' + '; '.join(cut))
    rows = {}
    for entry in entries:
        page = re.match(r'(?:[HDhd]\d)*P(\d)(?!,)', entry)
        if page:
            rows[page.group(1)] = rows.get(page.group(1), 0) + 1
    if any(n > MAX_ROWS for n in rows.values()):
        raise ValueError('Menu page longer than %d rows: %s' % (MAX_ROWS, rows))
    return {'entries': len(entries), 'rows': rows}


def check_source(source):
    found = menus(source)
    if not found:
        raise ValueError('No menu string found')
    return {name: check(text) for name, text in found.items()}


if __name__ == '__main__':
    files = [Path(p) for p in sys.argv[1:]] or sorted((ROOT / 'boards/mister-de10-nano').glob('*_conf.vh'))
    for path in files:
        print(json.dumps({'file': path.name, 'menus': check_source(path.read_text(encoding='utf-8'))}))
