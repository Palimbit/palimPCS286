#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See COPYING.
"""Stage the PCS286 MiSTer project from this checkout and its pinned submodules.

    python tools/prepare.py mister --verify-only
    python tools/prepare.py mister --output build/<name>

Every file of the Quartus project is listed in config/build-inputs.json with
the file it is taken from and two SHA-256 values: the one of the source as git
stores it and the one of the file the compiler reads. They differ only for the
entries marked "line_endings": "crlf" (the stored LF line ends become CRLF)
or "line_endings": "lf" (the stored CRLF line ends become LF); see
docs/curated-build.md.

A checkout made with core.autocrlf, or by a component whose .gitattributes ask
for CRLF, has other line ends in its working files than git stores. Such a
file is accepted when it equals the stored bytes after CRLF is turned back
into LF, so the result does not depend on the git configuration of the
machine. Nothing is read from outside the repository and its submodules.

Build options (boards.<board>.options, docs/mister-build-options.md): an
entry marked "option": "<name>" is staged only when that option is true, and
an entry marked "option_filter": true (files.qip) is compiled without its
lines that name (-name) or source an input left out, or a directory that
holds only such inputs. Its compiled hash is the one of the filtered bytes. Each option has
a define in boards/mister-de10-nano/pcs286_options.vh; staging stops when the
two disagree.
"""
import argparse
import hashlib
import json
import re
import subprocess
from pathlib import Path

import menu_rows

ROOT = Path(__file__).resolve().parents[1]
CR_LF = bytes([13, 10])
LF = bytes([10])
# Option name -> (file of this repository, define that turns it on).
OPTION_DEFINES = {'sound_card': ('boards/mister-de10-nano/pcs286_options.vh', 'PCS286_SOUND_CARD'),
                  'compact_cpu': ('boards/mister-de10-nano/pcs286_options.vh', 'PCS286_COMPACT_CPU'),
                  'trace': ('boards/mister-de10-nano/pcs286_options.vh', 'PCS286_TRACE'),
                  'npx': ('boards/mister-de10-nano/pcs286_options.vh', 'PCS286_NPX'),
                  'cdrom': ('boards/mister-de10-nano/pcs286_options.vh', 'PCS286_CDROM')}
# Options that cannot be built together: both use image slot 3.
OPTION_CONFLICTS = [('cdrom', 'trace')]


def sha(data):
    return hashlib.sha256(data).hexdigest()


def read(path):
    return json.loads(path.read_text(encoding='utf-8'))


def define_set(path, name):
    """True when path has an active (not commented) `define name line."""
    text = (ROOT / path).read_text(encoding='utf-8')
    return re.search(r'^\s*`define\s+' + re.escape(name) + r'\s*$', text, re.M) is not None


def board_options(config, board):
    """The build options of a board; each must agree with its define."""
    options = config['boards'][board].get('options', {})
    for name, value in options.items():
        if not isinstance(value, bool):
            raise ValueError('Option %s must be true or false' % name)
        if name in OPTION_DEFINES:
            path, define = OPTION_DEFINES[name]
            if define_set(path, define) != value:
                raise ValueError('Option %s is %s in config/build-inputs.json but %s is %s in %s'
                                 % (name, value, define, 'defined' if not value else 'not defined', path))
    for first, second in OPTION_CONFLICTS:
        if options.get(first) and options.get(second):
            raise ValueError('Options %s and %s cannot be built together' % (first, second))
    return options


def enabled(item, options):
    """Whether an entry is staged with these options."""
    name = item.get('option')
    if name is None:
        return True
    if name not in options:
        raise ValueError('Unknown option %s of %s' % (name, item['destination']))
    return options[name]


def left_out(config, board):
    """(destinations left out by the options, destinations staged)."""
    options = board_options(config, board)
    entries = config['boards'][board]['inputs']
    return ({i['destination'] for i in entries if not enabled(i, options)},
            {i['destination'] for i in entries if enabled(i, options)})


def filter_lines(data, dropped, kept):
    """Remove the lines of a .qip that name (-name) or source a dropped input, or a directory with only dropped inputs."""
    lines = data.splitlines(keepends=True)
    result = []
    for line in lines:
        m = re.search(rb'-name\s+\S+\s+"?([^"\s]+)"?\s*$', line) or re.match(rb'\s*source\s+"?([^"\s]+)"?\s*$', line)
        if m:
            path = m.group(1).decode()
            under = lambda names: any(n.startswith(path.rstrip('/') + '/') for n in names)
            if path in dropped or (under(dropped) and not under(kept) and path not in kept):
                continue
        result.append(line)
    return b''.join(result)


def source_bytes(item, dropped=frozenset(), kept=frozenset()):
    """Return the bytes the compiler reads for one entry, checking both hashes.

    dropped and kept are the destinations left out and staged by the build
    options; they matter only for an entry marked option_filter."""
    path = ROOT / item['source']
    if not path.is_file():
        raise ValueError('Missing source (run git submodule update --init): ' + item['source'])
    data = path.read_bytes()
    if sha(data) != item['source_sha256']:
        # A working file with converted line ends; git stores LF.
        stored = data.replace(CR_LF, LF)
        if sha(stored) != item['source_sha256']:
            raise ValueError('Source changed: ' + item['source'])
        data = stored
    ending = item.get('line_endings')
    if ending == 'crlf':
        if CR_LF in data:
            raise ValueError('Expected LF line ends in the stored source: ' + item['source'])
        data = data.replace(LF, CR_LF)
    elif ending == 'lf':
        data = data.replace(CR_LF, LF)
    elif ending is not None:
        raise ValueError('Unknown line_endings value: ' + item['source'])
    if item.get('option_filter'):
        data = filter_lines(data, dropped, kept)
    if sha(data) != item['compiled_sha256']:
        raise ValueError('Compiled bytes differ from the manifest: ' + item['destination'])
    return data


def verify_components(config):
    """Return the checked-out revision of each component; none may be moved or modified."""
    revisions = {}
    for name, item in config['components'].items():
        path = ROOT / item['path']
        if not path.is_dir() or not any(path.iterdir()):
            raise ValueError('Initialize submodules (git submodule update --init): ' + name)
        if (path / '.git').exists():
            cmd = ['git', '-c', 'safe.directory=' + path.as_posix(), '-C', str(path)]
            revisions[name] = subprocess.check_output(cmd + ['rev-parse', 'HEAD'], text=True).strip()
            if revisions[name] != item['commit']:
                raise ValueError('Component %s is at %s, the manifest pins %s' % (name, revisions[name], item['commit']))
    return revisions


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('board', choices=['mister'])
    ap.add_argument('--output', type=Path, help='new directory below build/')
    ap.add_argument('--verify-only', action='store_true', help='check every source hash, write nothing')
    ap.add_argument('--list', type=Path, help='write the SHA-256 and the name of every file that goes into the build')
    a = ap.parse_args()
    config = read(ROOT / 'config/build-inputs.json')
    revisions = verify_components(config)
    options = board_options(config, a.board)
    dropped, kept = left_out(config, a.board)
    entries = [i for i in config['boards'][a.board]['inputs'] if enabled(i, options)]
    staged = {}
    for item in entries:
        relative = Path(item['destination'])
        if relative.is_absolute() or '..' in relative.parts:
            raise ValueError('Invalid staging destination')
        if item['destination'] in staged:
            raise ValueError('Duplicate destination: ' + item['destination'])
        staged[item['destination']] = source_bytes(item, dropped, kept)
    for name, data in staged.items():
        if name.endswith('_conf.vh'):
            menu_rows.check_source(data.decode('utf-8'))
    # What is compiled and nothing else: no licence text, commit, seed or date.
    compiled = [n for n in sorted(staged) if n != 'FRAMEWORK-LICENSE' and not n.startswith('dependencies/licenses/')]
    listing = ''.join(f'{sha(staged[n])}  {n}\n' for n in compiled).encode()
    if a.list:
        a.list.write_bytes(listing)
    if a.verify_only:
        print(json.dumps({'passed': True, 'board': a.board, 'options': options, 'left_out': len(dropped),
                          'source_hashes_verified': len(staged), 'inputs': len(compiled), 'inputs_sha256': sha(listing)}))
        return
    if not a.output:
        ap.error('--output is required for staging')
    out = a.output.resolve()
    build = (ROOT / 'build').resolve()
    if out.exists() or not out.is_relative_to(build):
        ap.error('Use a new output directory under build/')
    out.mkdir(parents=True)
    for item in entries:
        target = out / item['destination']
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(staged[item['destination']])
    matched = all(sha((out / i['destination']).read_bytes()) == i['compiled_sha256'] for i in entries)
    record = {
        'board': a.board,
        'profile': config['boards'][a.board]['profile'],
        'source_manifest_sha256': sha((ROOT / 'config/build-inputs.json').read_bytes()),
        'components': revisions,
        'options': options,
        'left_out_by_options': sorted(dropped),
        'matches_declared_compiler_inputs': matched,
        'compiled_input_sha256': {i['destination']: i['compiled_sha256'] for i in entries},
        'physical_tested': False, 'publication_authorized': False, 'programming_attempted': False}
    (out / 'prepared.json').write_text(json.dumps(record, indent=2) + '\n')
    print(json.dumps({'staged': 'build/' + out.relative_to(build).as_posix(), 'options': options,
                      'files': len(entries), 'left_out': len(dropped), 'matches_declared_compiler_inputs': matched}))
    if not matched:
        raise SystemExit(1)


if __name__ == '__main__':
    main()
