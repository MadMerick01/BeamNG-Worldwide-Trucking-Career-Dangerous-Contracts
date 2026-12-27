#!/usr/bin/env python3
"""Makes the EF-3 Jahash's propeller (cruising, at full power, in flat pitch and running down), stall horn, wind, flap motor and wheels from scratch for MadMerick's bush plane: no recordings.

    python tools/make_jahash_sounds.py [out_dir]

Needs numpy and ffmpeg. The propeller, horn, wind, motor and rolling wheels are loops that join up with themselves. Its turbine, starter and hatch motor are the
Waler's (make_packhorse_sounds.py). PROP_RPM must match lua/vehicle/earthFreightPlane/sound.lua.
"""
import sys
from pathlib import Path

import numpy as np

from make_packhorse_sounds import RATE, beats, hit, noise, save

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


def prop_power(seconds):
    """Take-off power: the blades biting hard. A rasping saw at the blade beat, the tips cracking as each passes, the shaft's
    growl and the exhaust's deep roar. Only heard near full power, so full power sounds like nothing else."""
    n = int(RATE * seconds)
    t = np.arange(n) / RATE
    beat = round(PROP_RPM / 60 * BLADES * seconds)
    saw = sum(np.sin(2 * np.pi * beat * k / seconds * t + 0.7 * k) / k ** 0.9 for k in range(1, 40))
    growl = 1 + 0.35 * np.sin(2 * np.pi * round(PROP_RPM / 60 * seconds) / seconds * t)      # once a turn: no prop is perfect
    crack = noise(n, 900, 7000, -0.2) * beats(n, beat, 0.0006, 0.0035, 0, 0.3)
    roar = noise(n, 30, 260, -0.6) * (1 + 0.15 * np.sin(2 * np.pi * 3 / seconds * t))
    return 0.55 * saw * growl + 0.9 * crack + 0.8 * roar


def prop_flat(seconds):
    """Little power, blades nearly flat: they cut the air without pulling on it. A hollow, airy whup at each blade, hardly any
    buzz. Loudest at idle and gone by half power, so the way down to idle sounds different from the way up."""
    n = int(RATE * seconds)
    t = np.arange(n) / RATE
    beat = round(PROP_RPM / 60 * BLADES * seconds)
    whup = noise(n, 120, 1400, -0.5) * (0.15 + beats(n, beat, 0.0025, 0.0045, 0, 0.1))
    hum = 0.25 * np.sin(2 * np.pi * beat / seconds * t) + 0.08 * np.sin(4 * np.pi * beat / seconds * t)
    return whup + hum


def spool_down(seconds):
    """The turbine letting go when the lever comes back: a falling breath of air off the compressor with a thin whistle, and
    the blades fluttering as the air drives them. Played only while the power is falling."""
    n = int(RATE * seconds)
    t = np.arange(n) / RATE
    beat = round(PROP_RPM / 60 * BLADES * seconds)
    breath = noise(n, 1200, 7000, -0.3) * (1 + 0.25 * np.sin(2 * np.pi * 2 / seconds * t))
    whistle = sum(a * np.sin(2 * np.pi * round(f * seconds) / seconds * t + 0.4 * np.sin(2 * np.pi * 3 / seconds * t)) for f, a in ((2240, 0.35), (2252, 0.3), (4480, 0.1)))
    flutter = noise(n, 200, 1600, -0.4) * beats(n, beat, 0.002, 0.006, 0, 0.2)
    return breath + whistle + 0.6 * flutter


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


def wheels(seconds):
    """Fat tyres rolling: a low rumble with the tread's hum and small stones, and the legs rattling now and then."""
    n = int(RATE * seconds)
    t = np.arange(n) / RATE
    uneven = 1 + sum(a * np.sin(2 * np.pi * k / seconds * t + p) for k, a, p in ((2, 0.15, 0.3), (5, 0.12, 2.0), (13, 0.1, 4.1)))
    tread = sum(a * np.sin(2 * np.pi * f * t) for f, a in ((88, 0.35), (176, 0.2), (264, 0.08)))
    stones = noise(n, 900, 5000) * beats(n, 23, 0.001, 0.006, 0, 0.9)
    return (noise(n, 28, 320, -0.7) + tread) * uneven + 0.35 * stones + 0.12 * noise(n, 400, 2400, -0.4)


def tyre_chirp():
    """A standing tyre spun up by the runway in a moment: a squeal that falls as it catches up, and a puff of scrubbed rubber."""
    n = int(RATE * 0.55)
    t = np.arange(n) / RATE
    fall = 2 * np.pi * np.cumsum(820 + 520 * np.exp(-t / 0.09)) / RATE
    body = np.exp(-(np.maximum(t - 0.05, 0) / 0.11) ** 1.3) * (1 - np.exp(-t / 0.006))
    squeal = sum(a * np.sin(k * fall + 0.8 * np.sin(2 * np.pi * 47 * t)) for k, a in ((1, 1), (2, 0.55), (3, 0.3)))
    return (squeal * 0.6 + noise(n, 500, 4200, -0.3) * 0.7) * body


def gear_thump():
    """The weight coming on to the legs: a deep thud through the cabin, then the shock absorber's breath and loose things."""
    n = int(RATE * 0.9)
    t = np.arange(n) / RATE
    thud = np.sin(2 * np.pi * (46 * t + 34 * 0.05 * (1 - np.exp(-t / 0.05)))) * np.exp(-t / 0.13) * (1 - np.exp(-t / 0.003)) * 1.6
    oil = noise(n, 700, 3000, -0.4) * np.exp(-((t - 0.16) / 0.09) ** 2) * 0.12
    return thud + hit(n, 0.0, (95, 143, 212), 0.09, 0.7, 900) + oil + hit(n, 0.11, (610, 930, 1480), 0.05, 0.13) + hit(n, 0.19, (720, 1130), 0.04, 0.08)


def gear_creak():
    """Metal taking a heavy landing: two groans as the legs bend and come back, over a bang at the stops."""
    n = int(RATE * 1.3)
    t = np.arange(n) / RATE

    def groan(at, long, low, high):
        x = np.clip((t - at) / long, 0, 1)
        turn = 2 * np.pi * np.cumsum(low + (high - low) * np.sin(np.pi * x)) / RATE
        stick = np.maximum(0, np.sin(turn / 5)) ** 3          # it slips in small jerks
        return sum(np.sin(k * turn) / k for k in (1, 2, 3, 5)) * stick * np.sin(np.pi * x) ** 1.5
    return hit(n, 0.02, (180, 265, 410, 690), 0.16, 0.9, 1600) + groan(0.08, 0.45, 190, 330) * 0.8 + groan(0.55, 0.6, 260, 170) * 0.5


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    target.mkdir(parents=True, exist_ok=True)
    save('prop.ogg', prop(3), target)
    save('stall.ogg', stall(1), target)
    save('wind.ogg', wind(5), target)
    save('flap_motor.ogg', flap_motor(2), target)
    save('wheels.ogg', wheels(4), target)
    save('tyre_chirp.ogg', tyre_chirp(), target, loop=False)
    save('gear_thump.ogg', gear_thump(), target, loop=False)
    save('gear_creak.ogg', gear_creak(), target, loop=False)
    # Last, so the sounds above keep their random noise.
    save('prop_power.ogg', prop_power(3), target)
    save('prop_flat.ogg', prop_flat(3), target)
    save('spool_down.ogg', spool_down(3), target)
