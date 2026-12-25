#!/usr/bin/env python3
"""Makes the EF-3 Jahash's propeller and stall horn from scratch for MadMerick's bush plane: no recordings.

    python tools/make_jahash_sounds.py [out_dir]

Needs numpy and ffmpeg. Both are loops that join up with themselves. Its turbine, starter and hatch motor are the
Waler's (make_packhorse_sounds.py). PROP_RPM must match lua/vehicle/earthFreightPlane/sound.lua.
"""
import sys
from pathlib import Path

import numpy as np

from make_packhorse_sounds import RATE, noise, save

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


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    target.mkdir(parents=True, exist_ok=True)
    save('prop.ogg', prop(3), target)
    save('stall.ogg', stall(1), target)
