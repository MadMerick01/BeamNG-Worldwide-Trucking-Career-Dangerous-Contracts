#!/usr/bin/env python3
"""Cuts the Merick 500's idle from MadMerick's own recording of a bike idling (29 Dec), for the exhaust's 1500 rpm loops.

    python tools/merick500/make_idle.py path/to/recording.wav

The recording isn't kept in the repo (it is 16 MB). From its steadiest stretch, about 23.6 s in, it takes the piece that
best repeats itself near 2 s long, fades its end into its start so it loops without a click, and slows it so the firing,
about 31.8 a second in the recording, becomes 25 a second: a two-stroke single at 1500 rpm. make_sounds.py leaves these
two files alone.
"""
import sys
import wave
from pathlib import Path

import numpy as np

OUT = Path(__file__).resolve().parents[2] / 'mod/earth_freight/art/sound/merick500/exhaust'
START, FIRING, TARGET = 23.6, 31.8, 25.0


def read(path):
    w = wave.open(str(path))
    x = np.frombuffer(w.readframes(w.getnframes()), np.int16).reshape(-1, w.getnchannels()).astype(float) / 32767
    return (x if x.shape[1] == 2 else np.repeat(x, 2, 1)), w.getframerate()


def loop(x, sr):
    mono, t0, probe = x.mean(1), int(START * sr), int(0.25 * sr)
    a = mono[t0:t0 + probe]
    best, length = -2, 0
    for n in range(int(1.8 * sr), int(2.3 * sr)):
        b = mono[t0 + n:t0 + n + probe]
        c = np.dot(a, b) / np.sqrt(np.dot(a, a) * np.dot(b, b))
        if c > best:
            best, length = c, n
    fade = int(0.06 * sr)
    seg = x[t0:t0 + length + fade]
    out = seg[:length].copy()
    r = np.linspace(0, 1, fade)[:, None]
    out[:fade] = seg[:fade] * r + seg[length:length + fade] * (1 - r)
    step = TARGET / FIRING
    src = np.arange(int(len(out) / step)) * step
    out = np.stack([np.interp(src, np.arange(len(out)), out[:, c], period=len(out)) for c in range(2)], 1)
    return out - out.mean(0)


def save(path, y, rms, sr):
    y = np.clip(y * (rms / np.sqrt((y ** 2).mean())), -0.98, 0.98)
    w = wave.open(str(path), 'wb')
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(sr)
    w.writeframes((y * 32767).astype(np.int16).tobytes())
    w.close()


def main():
    x, sr = read(sys.argv[1])
    y = loop(x, sr)
    save(OUT / '1500off.wav', y, 0.05, sr)
    save(OUT / '1500on.wav', y, 0.077, sr)
    print(f'wrote the idle loops, {len(y) / sr:.2f} s')


if __name__ == '__main__':
    main()
