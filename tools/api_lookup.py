#!/usr/bin/env python3
"""Search the BeamNG API dump: list a table's functions, grep function names, or grep every dumped path."""
import argparse
import gzip
import json
import re
from pathlib import Path

RAW = Path(__file__).resolve().parents[1] / 'docs' / 'beamng-api' / 'raw'
LATEST = '0.41'
VERSIONS = ('0.39', '0.41')


def dump_file(version: str, kind: str) -> Path:
    """The dump of one game version: kind 'json' or 'txt', gzipped or not."""
    for name in (f'api_dump_{version}.{kind}.gz', f'api_dump_{version}.{kind}'):
        if (RAW / name).exists():
            return RAW / name
    raise SystemExit(f'no {kind} dump for BeamNG {version} in {RAW}')


def read_text(path: Path) -> str:
    if path.suffix == '.gz':
        with gzip.open(path, 'rt', encoding='utf-8') as f:
            return f.read()
    return path.read_text(encoding='utf-8')


def tables(dump: Path) -> dict:
    found = {}

    def walk(node, path):
        if not isinstance(node, dict):
            return
        functions = node.get('functions')
        if isinstance(functions, dict):
            functions = list(functions.values())
        if functions and path not in found:
            found[path] = sorted(functions)
        for key, child in (node.get('children') or {}).items():
            walk(child, path + '.' + key)

    for key, root in json.loads(read_text(dump))['roots'].items():
        walk(root, key)
    return found


def paths(dump: Path):
    """Each `path : type` line of a flat text dump (0.41 and later). The 0.39 text dump is indented, not flat."""
    for line in read_text(dump).splitlines():
        if ' : ' in line:
            yield line


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version', default=LATEST, choices=VERSIONS, help=f'game version of the dump (default {LATEST})')
    parser.add_argument('--dump', type=Path, help='a JSON dump to read instead (.json or .json.gz)')
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument('--table', help='table path suffix, e.g. extensions.core_vehicles')
    group.add_argument('--grep', help='regex matched against function names (case-insensitive)')
    group.add_argument('--path', help='regex matched against every dumped path, fields and constants too (0.41 and later)')
    args = parser.parse_args()
    if args.path:
        pattern = re.compile(args.path, re.I)
        hits = [line for line in paths(dump_file(args.version, 'txt')) if pattern.search(line.split(' : ')[0])]
        print('\n'.join(hits))
        return 0 if hits else 1
    found = tables(args.dump or dump_file(args.version, 'json'))
    if args.table:
        matches = [path for path in found if path == args.table or path.endswith('.' + args.table)]
        for path in matches:
            print(f'{path} ({len(found[path])} functions)')
            print('  ' + ', '.join(found[path]))
        return 0 if matches else 1
    pattern = re.compile(args.grep, re.I)
    hits = 0
    for path, functions in found.items():
        names = [name for name in functions if pattern.search(name)]
        if names:
            hits += 1
            print(f'{path}: {", ".join(names)}')
    return 0 if hits else 1


if __name__ == '__main__':
    raise SystemExit(main())
