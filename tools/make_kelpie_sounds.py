#!/usr/bin/env python3
"""Makes the EF-5 Kelpie's engine sound from scratch: two big marine diesels driving the jets, a low lumpy rumble.
No recordings, so nothing is borrowed (MadMerick, 28 Dec: "there is no satisfying low diesel engine rumble").

    python tools/make_kelpie_sounds.py [out_dir]

Needs numpy and ffmpeg. The loop joins up with itself: every part of it repeats a whole number of times in its length,
and the noise is made in the frequency domain, so it wraps round too. efKelpieDrive.lua turns its pitch up with the
throttle: at pitch 1 it is REF_RPM.
"""
import subprocess
import sys
from pathlib import Path

import numpy as np

RATE = 44100
OUT = Path(__file__).resolve().parents[1] / 'mod' / 'earth_freight' / 'vehicles' / 'ef_kelpie' / 'sounds'
REF_RPM = 800                       # at pitch 1: a big V12 four-stroke, firing 6 times a turn
CYLINDERS = 12
SECONDS = 3.0                       # 20 whole engine cycles (two turns each) at REF_RPM
rng = np.random.default_rng(5)


def noise(n, low, high):
    """Noise between two frequencies that wraps round."""
    f = np.fft.rfftfreq(n, 1 / RATE)
    level = 1 / (1 + (low / np.maximum(f, 1)) ** 4) / (1 + (f / high) ** 4)
    x = np.fft.irfft(level * np.exp(2j * np.pi * rng.random(len(f))), n)
    return x / np.sqrt(np.mean(x ** 2))


def diesel(rpm, seconds):
    n = int(RATE * seconds)
    t = np.arange(n) / RATE
    cycle = 2 * 60 / rpm                        # seconds for every cylinder to fire once
    fires = round(seconds / cycle) * CYLINDERS
    gap = seconds / fires
    # Each cylinder a little different, the same every cycle: that unevenness is the lumpy beat of a big diesel.
    strength = 1 + 0.35 * rng.uniform(-1, 1, CYLINDERS)
    knock = np.zeros(n)
    for i in range(fires):
        since = (t - i * gap + seconds / 2) % seconds - seconds / 2
        s = np.maximum(since, 0)
        knock += strength[i % CYLINDERS] * (since >= 0) * np.exp(-s / 0.009) * np.sin(2 * np.pi * 95 * s)
    firing = 1 / gap
    # The firing note and its harmonics, the half-order thud of each turn, the hull's deep hum, and the exhaust's rush.
    hum = sum(np.sin(2 * np.pi * firing * k * t + k) / k ** 1.3 for k in range(1, 6))
    half = np.sin(2 * np.pi * (rpm / 60 / 2) * t) * 0.6 + np.sin(2 * np.pi * (rpm / 60) * t + 1) * 0.45
    rush = noise(n, 60, 700) * (0.6 + 0.4 * np.abs(knock) / np.max(np.abs(knock)))
    clatter = noise(n, 900, 3500) * np.abs(knock) / np.max(np.abs(knock))
    x = 1.4 * knock / np.max(np.abs(knock)) + 0.55 * hum + 0.5 * half + 0.35 * rush + 0.08 * clatter
    return x


def save(name, x, out):
    x = np.tanh(x / np.percentile(np.abs(x), 99.7) * 1.1)
    x = x / np.max(np.abs(x)) * 0.89
    data = (x * 32767).astype('<i2').tobytes()
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 's16le', '-ar', str(RATE), '-ac', '1', '-i', '-', '-c:a',
                    'libvorbis', '-q:a', '4', '-map_metadata', '-1', '-fflags', '+bitexact', '-flags:a', '+bitexact',
                    str(out / name)], input=data, check=True)
    print(f'{name}: {len(x) / RATE:.1f} s, {(out / name).stat().st_size // 1024} KB')


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    target.mkdir(parents=True, exist_ok=True)
    save('diesel.ogg', diesel(REF_RPM, SECONDS), target)
