#!/usr/bin/env python3
"""Build a deterministic, standalone mod archive with no user settings or saves."""
import argparse
import hashlib
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


# The game converts a model and its pictures once, keeps the result in the player's temp folder and goes by the file dates
# to see whether it is still good. Every file here has the same date, so a changed model kept its old look. In the ZIP the
# files under these folders carry a mark made from their contents in their names, so a changed file is a new file.
MARKED = ('vehicles/ef_packhorse/', 'vehicles/ef_jahash/', 'vehicles/ef_rocket/', 'vehicles/ef_kelpie/', 'vehicles/merick500/')


def mark_names(entries: dict[str, bytes]) -> dict[str, bytes]:
    """The same files with the models and pictures of MARKED renamed, there and in the materials that name them."""
    renamed = {}
    for name, content in entries.items():
        if name.startswith(MARKED) and (name.endswith('.dae') or '/textures/' in name):
            folder, _, file = name.rpartition('/')
            stem, dot, ending = file.partition('.')           # .color.png and the like say what a picture is for
            renamed[name] = f'{folder}/{stem}_{hashlib.sha256(content).hexdigest()[:8]}{dot}{ending}'
    out = {}
    for name, content in entries.items():
        if name.startswith(MARKED) and name.endswith('.materials.json'):
            for old, new in renamed.items():
                content = content.replace(f'"/{old}"'.encode(), f'"/{new}"'.encode())
        out[renamed.get(name, name)] = content
    return out


def build(output: Path, number: int | None = None) -> Path:
    root = Path(__file__).resolve().parents[1]
    source = root / 'mod' / 'earth_freight'
    entries = {}
    for path in sorted(source.rglob('*')):
        if path.is_symlink():
            raise ValueError(f'Symlink not permitted in mod package: {path}')
        if path.is_file():
            entries[path.relative_to(source).as_posix()] = path.read_bytes()
    entries['docs/DESIGN.md'] = (root / 'docs' / 'DESIGN.md').read_bytes()
    entries['docs/STICKMAN.md'] = (root / 'docs' / 'STICKMAN.md').read_bytes()
    entries['README.md'] = (root / 'README.md').read_bytes()
    entries['CHANGELOG.md'] = (root / 'CHANGELOG.md').read_bytes()
    entries['LICENSE'] = (root / 'LICENSE').read_bytes()
    if number:
        # The build number, sent to a multiplayer server on joining so it can turn away older copies.
        entries['lua/ge/extensions/earthFreight/build.lua'] = f'return {int(number)}\n'.encode()
    entries = mark_names(entries)
    output = output.resolve()
    if output.is_relative_to(source):
        raise ValueError('Write the archive outside the mod source folder.')
    output.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(output, 'w', compression=ZIP_DEFLATED) as archive:
        for name, content in sorted(entries.items()):
            info = ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0))
            info.compress_type = ZIP_DEFLATED
            info.external_attr = 0o100644 << 16
            archive.writestr(info, content)
    return output


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path,
                        default=Path(__file__).resolve().parents[1] / 'dist' / 'worldwide-trucking-dangerous-contracts.zip')
    parser.add_argument('--build', type=int, help='the build number (the release workflow\'s run number)')
    args = parser.parse_args()
    print(build(args.output, args.build))
