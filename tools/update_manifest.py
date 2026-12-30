#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See COPYING.
"""Record the current hash of every staged file in config/build-inputs.json.

    python tools/update_manifest.py [--check]

Run it after changing RTL, a board file or a component revision, and commit
the manifest together with the change. After such a change the inputs no
longer equal those of the reference build ("reference" in the manifest):
that is the point at which a new build has to be qualified.

A component file is hashed as git stores it (HEAD of the submodule), so the
result does not depend on core.autocrlf. A file of this repository is hashed
as it is in the working tree, which .gitattributes stores unchanged. Entries marked
"line_endings" keep the mark: their compiled hash is the one of the stored
bytes after the conversion.

An entry with "patched_from" is a modified copy of another file (a component
file, or a file of this repository that the removed tools/build_mister.py
transformed; docs/patched-sources.md). The base's stored hash is recorded
there, so a change of the base shows up in the report and the modification
has to be ported again.

An entry marked "option_filter" (files.qip) records the hash of its bytes
without the lines of the inputs that the build options leave out
(tools/prepare.py, docs/mister-build-options.md); entries left out keep their
hashes, so turning an option on again needs only this script.

With --check nothing is written; the exit status is 1 when the manifest is
out of date.
"""
import argparse
import json
import subprocess
from pathlib import Path

import prepare

ROOT = prepare.ROOT


def stored_bytes(source, components):
    """The stored bytes of a component file (HEAD of the submodule) or the working file of this repository."""
    for component in sorted(components.values(), key=lambda c: -len(c['path'])):
        if source.startswith(component['path'] + '/'):
            directory = ROOT / component['path']
            relative = source[len(component['path']) + 1:]
            break
    else:
        # A file of this repository: the working file, which .gitattributes
        # (* -text) stores unchanged, so a change is recorded before its commit.
        return (ROOT / source).read_bytes()
    return subprocess.check_output(['git', '-C', str(directory), 'cat-file', 'blob', 'HEAD:' + relative])


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--check', action='store_true')
    a = ap.parse_args()
    path = ROOT / 'config/build-inputs.json'
    config = prepare.read(path)
    changed = []
    for name, component in config['components'].items():
        directory = ROOT / component['path']
        if (directory / '.git').exists():
            commit = subprocess.check_output(['git', '-C', str(directory), 'rev-parse', 'HEAD'], text=True).strip()
            if commit != component['commit']:
                changed.append('component ' + name)
            component['commit'] = commit
    for board, data in config['boards'].items():
        dropped, kept = prepare.left_out(config, board)
        for item in data['inputs']:
            stored = stored_bytes(item['source'], config['components'])
            ending = item.get('line_endings')
            if ending == 'crlf':
                if prepare.CR_LF in stored:
                    raise SystemExit('Stored with CRLF, remove the line_endings mark: ' + item['source'])
                compiled = stored.replace(prepare.LF, prepare.CR_LF)
            elif ending == 'lf':
                compiled = stored.replace(prepare.CR_LF, prepare.LF)
            else:
                compiled = stored
            if item.get('option_filter'):
                compiled = prepare.filter_lines(compiled, dropped, kept)
            digests = prepare.sha(stored), prepare.sha(compiled)
            if digests != (item['source_sha256'], item['compiled_sha256']):
                changed.append(board + ': ' + item['source'])
            item['source_sha256'], item['compiled_sha256'] = digests
            base = item.get('patched_from')
            if base:
                digest = prepare.sha(stored_bytes(base['source'], config['components']))
                if digest != base['source_sha256']:
                    changed.append(board + ': base of ' + item['source'])
                base['source_sha256'] = digest
    if not a.check:
        path.write_bytes((json.dumps(config, indent=1) + '\n').encode())
    print(json.dumps({'updated' if not a.check else 'out_of_date': changed}, indent=1))
    return int(bool(a.check and changed))


if __name__ == '__main__':
    raise SystemExit(main())
