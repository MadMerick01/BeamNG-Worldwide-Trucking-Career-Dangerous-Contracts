"""Build the portable Windows x64 player using ziglang 0.14.1 and a pinned JSON header."""
import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'companion/native'
DIST = ROOT / 'dist'
URL = 'https://raw.githubusercontent.com/nlohmann/json/v3.11.3/single_include/nlohmann/json.hpp'
SHA = '9bea4c8066ef4a1c206b2be5a36302f8926f7fdc6087af5d20b417d0cf103ea6'


def build():
    DIST.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory() as directory:
        with urllib.request.urlopen(URL, timeout=45) as response:
            header = response.read()
        if hashlib.sha256(header).hexdigest() != SHA:
            raise ValueError('Unexpected JSON header digest')
        Path(directory, 'json.hpp').write_bytes(header)
        include = '-I' + directory
        if sys.platform.startswith('linux'):
            test = Path(directory, 'test')
            subprocess.run(['g++', '-std=c++17', include, SOURCE / 'test.cpp', '-o', test], check=True)
            subprocess.run([test], check=True)
        player = DIST / 'TruckingRadio.exe'
        subprocess.run([sys.executable, '-m', 'ziglang', 'c++', '-target', 'x86_64-windows-gnu',
                        '-std=c++17', '-Os', '-s', '-municode', '-Wl,--subsystem,windows', include,
                        SOURCE / 'main.cpp', '-o', player, '-lwinhttp', '-lmfplay', '-lole32',
                        '-lshell32', '-ladvapi32', '-lws2_32', '-luuid'], check=True)
        print(player, player.stat().st_size, 'bytes')


if __name__ == '__main__':
    build()
