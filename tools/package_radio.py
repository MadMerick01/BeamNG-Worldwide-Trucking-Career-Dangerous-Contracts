"""Bundle the installed-as-is mod ZIP with the portable Windows player."""
import argparse
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED, ZIP_STORED

MOD = 'worldwide-trucking-dangerous-contracts.zip'
BUNDLE = 'worldwide-trucking-with-radio-win-x64.zip'


def bundle(dist: Path, vlc: bool = False) -> Path:
    if not vlc:
        with ZipFile(dist / MOD) as mod:
            if not mod.namelist() or mod.testzip():
                raise ValueError('Invalid mod ZIP')
        with ZipFile(dist / BUNDLE, 'w', compression=ZIP_DEFLATED) as out:
            out.write(dist / MOD, MOD, compress_type=ZIP_STORED)
            out.write(dist / 'TruckingRadio.exe', 'TruckingRadio.exe')
            out.write(Path(__file__).resolve().parents[1] / 'companion/native/INSTALL.txt', 'INSTALL.txt')
        return dist / BUNDLE
    fallback = dist / 'worldwide-trucking-vlc-fallback-win-x64.zip'

    radio = dist / 'CabRadio'
    for name in ('CabRadio.exe', 'CabRadio.dll', 'README.md', 'COPYING.LGPL-2.1',
                 'libvlc/win-x64/libvlc.dll', 'libvlc/win-x64/libvlccore.dll'):
        if not (radio / name).is_file():
            raise FileNotFoundError(radio / name)
    with ZipFile(dist / MOD) as mod:
        if not mod.namelist() or mod.testzip():
            raise ValueError('Invalid mod ZIP')
    with ZipFile(fallback, 'w', compression=ZIP_DEFLATED) as out:
        out.write(dist / MOD, MOD, compress_type=ZIP_STORED)
        out.write(Path(__file__).resolve().parents[1] / 'companion' / 'INSTALL.txt', 'INSTALL.txt')
        for path in sorted(radio.rglob('*')):
            relative = path.relative_to(radio)
            if not path.is_file() or path.suffix == '.pdb':
                continue
            if relative.parts[:2] in [('libvlc', 'win-x86'), ('libvlc', 'win-arm64')]:
                continue
            out.write(path, 'CabRadio/' + relative.as_posix())
    return fallback


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--vlc', action='store_true')
    print(bundle(Path('dist'), parser.parse_args().vlc))
