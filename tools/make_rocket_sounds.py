#!/usr/bin/env python3
"""Makes the EF-4 test rocket's sounds from scratch for MadMerick: no recordings.

    python tools/make_rocket_sounds.py [out_dir]

Needs numpy and ffmpeg. The rumble joins up with itself. Its wind and landing thump are the Jahash's (make_jahash_sounds.py).
"""
import sys
from pathlib import Path

import numpy as np

from make_packhorse_sounds import RATE, noise, save

OUT = Path(__file__).resolve().parents[1] / 'mod' / 'earth_freight' / 'vehicles' / 'ef_rocket' / 'sounds'


def rumble(seconds):
    """Seven engines: a deep roar that heaves, a hard tearing crackle on top of it, and a hiss."""
    n = int(RATE * seconds)
    t = np.arange(n) / RATE
    heave = 1 + sum(a * np.sin(2 * np.pi * k / seconds * t + p) for k, a, p in ((3, .12, .3), (8, .1, 2.2), (19, .08, 4.4), (41, .06, 1.1)))
    crackle = noise(n, 180, 3200, -.3)
    crackle = np.sign(crackle) * np.abs(crackle / np.std(crackle)) ** 1.9
    return (1.5 * noise(n, 24, 170, -.6) + .6 * noise(n, 90, 700, -.5)) * heave + .16 * crackle * heave + .12 * noise(n, 2000, 9000, -.4)


def alarm():
    """Three pairs of tones, high and low: Assisted is taking over."""
    n = int(RATE * .16)
    t = np.arange(n) / RATE
    edge = np.clip(np.minimum(t, t[::-1]) / .008, 0, 1)
    tone = lambda f: (np.sin(2 * np.pi * f * t) + .35 * np.sin(6 * np.pi * f * t) + .15 * np.sin(10 * np.pi * f * t)) * edge
    return np.concatenate([np.concatenate([tone(1050), tone(780), np.zeros(n // 2)]) for _ in range(3)])


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    target.mkdir(parents=True, exist_ok=True)
    save('rumble.ogg', rumble(6), target)
    save('alarm.ogg', alarm(), target)
