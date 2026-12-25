#!/usr/bin/env python3
"""Makes the EF-3 Jahash's propeller, stall horn, wind and flap motor from scratch for MadMerick's bush plane: no recordings.

    python tools/make_jahash_sounds.py [out_dir]

Needs numpy and ffmpeg. All are loops that join up with themselves. Its turbine, starter and hatch motor are the
Waler's (make_packhorse_sounds.py). PROP_RPM must match lua/vehicle/earthFreightPlane/sound.lua.
"""
import sys
from pathlib import Path

import numpy as np

from make_packhorse_sounds import RATE, beats, noise, save

OUT = Path(__file__).resolve().parents[1] / 'mod' / 'earth_freight' / 'vehicles' / 'ef_jahash' / 'sounds'
PROP_RPM, BLADES = 2000, 3


def prop(seconds):
    """Three blades at full speed: a hard buzz at each blade's passing, no two blades quite alike, over rushing air."""
    n = int(RATE * seconds)
    t = np.arange(n) / RATE
    turn = PROP_RPM / 60
    out = np.zeros(n)
    for k in range(1, 34):              # the buzz's overtones; those between blade beats are the small differences
        level = (1 / (k / BLADES) ** 0.85 if k % BLADES == 0 else 0.07 / (1 + k / 9)) * np.exp(-k / 26)
        out += level * np.sin(2 * np.pi * round(turn * k * seconds) / seconds * t + 0.9 * k * k)
    beat = 0.5 + 0.5 * np.maximum(0, np.sin(2 * np.pi * round(turn * BLADES * seconds) / seconds * t)) ** 2
    slow = 1 + 0.05 * np.sin(2 * np.pi * 2 / seconds * t)
    return (out + 0.55 * noise(n, 150, 2600, -0.45) * beat) * slow


def stall(seconds):
    """A reed horn: two reeds a little apart."""
    t = np.arange(int(RATE * seconds)) / RATE
    return sum(a / k * np.sin(2 * np.pi * f * k * t) for f, a in ((430, 1), (434, 0.7)) for k in (1, 2, 3, 4, 5, 7))


def wind(seconds):
    """Air tearing past the cabin: a broad rush that swells and drops, with a thin whistle at the door seals."""
    n = int(RATE * seconds)
    t = np.arange(n) / RATE
    gusts = 1 + sum(a * np.sin(2 * np.pi * k / seconds * t + p) for k, a, p in ((1, 0.12, 0.4), (3, 0.1, 2.1), (7, 0.07, 4.0), (16, 0.04, 1.0)))
    whistle = noise(n, 1500, 1750) * (1 + 0.6 * np.sin(2 * np.pi * 2 / seconds * t))
    return noise(n, 90, 1500, -0.5) * gusts + 0.3 * noise(n, 700, 6000, -0.3) + 0.08 * whistle


def flap_motor(seconds):
    """A small electric motor turning a screw: a whine with its gear teeth, and the screw's slow rub."""
    n = int(RATE * seconds)
    t = np.arange(n) / RATE
    whine = sum(a * np.sin(2 * np.pi * f * t + 0.5 * np.sin(2 * np.pi * 12 * t)) for f, a in ((174, 0.6), (348, 1), (696, 0.5), (1044, 0.35), (2088, 0.15)))
    return whine + 0.35 * noise(n, 600, 4500) * (0.5 + beats(n, round(12 * seconds), 0.006, 0.02, 0, 0.2))


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    target.mkdir(parents=True, exist_ok=True)
    save('prop.ogg', prop(3), target)
    save('stall.ogg', stall(1), target)
    save('wind.ogg', wind(5), target)
    save('flap_motor.ogg', flap_motor(2), target)
