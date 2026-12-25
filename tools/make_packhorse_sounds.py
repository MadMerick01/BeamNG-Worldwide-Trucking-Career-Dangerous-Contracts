#!/usr/bin/env python3
"""Makes the EF-2 Packhorse's sounds from scratch for MadMerick's helicopter: no recordings, so nothing is borrowed.

    python tools/make_packhorse_sounds.py [out_dir]

Needs numpy and ffmpeg. The rotors, turbines, starter and ramp motor are loops that join up with themselves: everything in it repeats a whole number of
times, and the noise is made in the frequency domain, so it wraps round too. The game changes their pitch and loudness
(lua/vehicle/earthFreightHeli/sound.lua), so REF_RPM here must match the ones there.
"""
import subprocess
import sys
from pathlib import Path

import numpy as np

RATE = 44100
OUT = Path(__file__).resolve().parents[1] / 'mod' / 'earth_freight' / 'vehicles' / 'ef_packhorse' / 'sounds'
BLADES = 3
FULL_RPM, SLOW_RPM = 240, 80
rng = np.random.default_rng(2)


def noise(n, low, high, tilt=0.0):
    """Noise between two frequencies that wraps round; tilt < 0 makes the top end quieter."""
    f = np.fft.rfftfreq(n, 1 / RATE)
    level = 1 / (1 + (low / np.maximum(f, 1)) ** 4) / (1 + (f / high) ** 4) * np.maximum(f, 20) ** tilt
    x = np.fft.irfft(level * np.exp(2j * np.pi * rng.random(len(f))), n)
    return x / np.sqrt(np.mean(x ** 2))


def beats(n, count, attack, decay, offset=0.0, vary=0.0):
    """A bump for each blade passing: count of them round the loop, seconds of attack and decay, starting offset beats in."""
    t = np.arange(n) / RATE
    gap = n / RATE / count
    out = np.zeros(n)
    for i in range(count):
        since = (t - (i + offset) * gap + n / RATE / 2) % (n / RATE) - n / RATE / 2
        shape = np.where(since < 0, np.exp(-(since / attack) ** 2), np.exp(-np.maximum(since, 0) / decay))
        out += shape * (1 + vary * rng.uniform(-1, 1))
    return out


def thumps(n, count, freq, decay, offset, vary):
    """A low knock for each blade passing: a short tone falling in pitch."""
    t = np.arange(n) / RATE
    gap = n / RATE / count
    out = np.zeros(n)
    for i in range(count):
        since = (t - (i + offset) * gap) % (n / RATE)
        out += np.sin(2 * np.pi * freq * (since + 0.012 * (1 - np.exp(-since / 0.012)))) * (1 - np.exp(-since / 0.003)) \
            * np.exp(-since / decay) * (1 + vary * rng.uniform(-1, 1))
    return out


def rotor(rpm, seconds):
    """Both rotors at rpm: the front one's blades pass, then the rear one's a little after, giving the double beat."""
    n = int(RATE * seconds)
    count = round(rpm / 60 * BLADES * seconds)
    k = FULL_RPM / rpm
    wide = 0.012 * min(k, 3)
    front, rear = beats(n, count, wide, wide * 1.5, 0, 0.12), beats(n, count, wide, wide * 1.2, 0.42, 0.12)
    low = thumps(n, count, 62, 0.045, 0, 0.1) + 0.75 * thumps(n, count, 78, 0.035, 0.42, 0.1)
    air = noise(n, 90, 900, -0.5) * (0.12 + front) + 0.8 * noise(n, 140, 1500, -0.5) * (0.12 + rear)
    if rpm < FULL_RPM / 2:              # turning slowly it is mostly a swish
        return 0.35 * low + air
    return 1.1 * low + 0.8 * air


def slap(seconds):
    """Blade slap when the rotors work hard: sharp cracks at full speed, both rotors."""
    n = int(RATE * seconds)
    count = round(FULL_RPM / 60 * BLADES * seconds)
    a = noise(n, 160, 2200, -0.4) * beats(n, count, 0.003, 0.009, 0, 0.25)
    b = noise(n, 220, 2800, -0.4) * beats(n, count, 0.003, 0.007, 0.42, 0.25)
    return a + 0.7 * b + 0.7 * thumps(n, count, 115, 0.02, 0, 0.2)


def turbine(seconds):
    """The two engines and the gearbox at full speed: close pairs of whines that beat together, over rushing air."""
    n = int(RATE * seconds)
    t = np.arange(n) / RATE

    def tone(freq, level, wobble=0.0):
        freq = round(freq * seconds) / seconds      # a whole number of turns round the loop
        return level * np.sin(2 * np.pi * freq * t + wobble * np.sin(2 * np.pi * 2 / seconds * t) + rng.uniform(0, 6))

    whine = sum(tone(f, a, 0.6) for f, a in ((1480, 0.35), (1487, 0.3), (2960, 0.2), (2974, 0.17), (4440, 0.07),
                                             (5230, 0.06), (5243, 0.05)))
    gears = sum(tone(f, a) for f, a in ((620, 0.22), (1240, 0.12), (310, 0.14)))
    return whine + gears + 0.38 * noise(n, 500, 5000, -0.35) + 0.25 * noise(n, 60, 300, -0.3)


def starter(seconds):
    """The electric starter motor turning an engine over: a gritty whine through its gears, with the igniters snapping."""
    n = int(RATE * seconds)
    t = np.arange(n) / RATE
    motor = sum(a * np.sin(2 * np.pi * round(f * seconds) / seconds * t + 0.5 * np.sin(2 * np.pi * 3 / seconds * t) + f)
                for f, a in ((172, 0.5), (344, 0.35), (860, 0.4), (1720, 0.28), (1732, 0.2), (2580, 0.14)))
    rush = 0.45 * noise(n, 250, 3200, -0.35)
    snap = 1.4 * noise(n, 2500, 9000) * beats(n, round(7 * seconds), 0.0008, 0.004, 0, 0.35)
    return motor * (1 + 0.15 * np.sin(2 * np.pi * round(24 * seconds) / seconds * t)) + rush + snap


def hit(n, at, freqs, decay, level, dull=2500):
    """Something solid shutting: a burst of noise and the ringing of the metal, starting at 'at' seconds."""
    since = np.arange(n) / RATE - at
    on = since >= 0
    since = np.maximum(since, 0)
    ring = sum(np.sin(2 * np.pi * f * since + i) * np.exp(-since / (decay / (1 + i * 0.4))) / (1 + i * 0.5) for i, f in enumerate(freqs))
    return on * level * (ring * 0.6 + noise(n, 80, dull) * np.exp(-since / 0.012) * 0.8) * (1 - np.exp(-since / 0.0006))


def door_open():
    """A latch clicking back, then the hinge and the rubber seal letting go."""
    n = int(RATE * 0.9)
    t = np.arange(n) / RATE
    swish = noise(n, 300, 1800, -0.4) * np.exp(-((t - 0.3) / 0.16) ** 2) * 0.16
    creak = np.sin(2 * np.pi * (310 * t + 60 * t ** 2)) * np.maximum(0, np.sin(2 * np.pi * 38 * t)) ** 6 * np.exp(-((t - 0.45) / 0.15) ** 2) * 0.1
    return hit(n, 0.02, (1900, 2750, 3900), 0.02, 0.5, 6000) + hit(n, 0.09, (420, 980, 1650), 0.035, 0.6, 3500) + swish + creak


def door_close():
    """A solid truck-door thunk and the latch catching."""
    n = int(RATE * 0.8)
    return hit(n, 0.02, (74, 128, 215, 390), 0.09, 1.0, 1200) + hit(n, 0.05, (1500, 2300, 3300), 0.02, 0.35, 6000)


def ramp_latch():
    """The ramp's heavy locks letting go or taking the weight."""
    n = int(RATE * 1.2)
    return hit(n, 0.02, (52, 97, 160, 310, 470), 0.16, 1.0, 1500) + hit(n, 0.14, (68, 140, 260, 820), 0.1, 0.6, 2500)


def blade_hit():
    """A blade tip slapping something hard, two blades running."""
    n = int(RATE * 0.9)
    return hit(n, 0.01, (95, 240, 610, 1300), 0.06, 1.0, 5000) + hit(n, 0.093, (105, 260, 650), 0.05, 0.6, 4000)


def blade_break():
    """A whole rotor coming apart: a heavy bang, then splintering blades and bits raining down."""
    n = int(RATE * 2.6)
    x = hit(n, 0.01, (48, 83, 150, 340, 720), 0.25, 1.5, 3000)
    for i, at in enumerate((0.09, 0.17, 0.26, 0.4)):
        x += hit(n, at, (70 + 9 * i, 190, 520, 1500), 0.09, 1.0 - 0.17 * i, 5000)
    for at in np.sort(rng.uniform(0.4, 2.2, 22)):
        x += hit(n, at, tuple(rng.uniform(300, 3200, 3)), 0.03, 0.3 * (1 - at / 2.6), 7000)
    return x


def glass_break():
    """A window smashing: the crack, then the pieces."""
    n = int(RATE * 1.5)
    x = hit(n, 0.01, (1700, 2900, 4300), 0.03, 1.0, 9000)
    for at in np.sort(0.02 + rng.exponential(0.22, 45)):
        x += hit(n, min(at, 1.3), tuple(rng.uniform(2200, 9000, 3)), 0.03, 0.3 * np.exp(-at / 0.5), 12000)
    return x


def ramp_motor(seconds):
    """A hydraulic pump under load: a gritty hum with a slow waver, and the curved racks ticking round."""
    n = int(RATE * seconds)
    t = np.arange(n) / RATE
    hum = sum(np.sin(2 * np.pi * f * t + 0.8 * np.sin(2 * np.pi * 1.5 * t) + i) / (1 + i * 0.6) for i, f in enumerate((98, 196, 294, 588, 882)))
    return 0.5 * hum + 0.35 * noise(n, 400, 3500, -0.4) + 0.5 * noise(n, 900, 4000) * beats(n, round(9 * seconds), 0.002, 0.006, 0, 0.3)


def engine_start():
    """The starter's heavy switch closing and its gears taking hold."""
    n = int(RATE * 0.9)
    t = np.arange(n) / RATE
    grab = np.sin(2 * np.pi * (90 * t + 190 * t ** 2)) * np.exp(-((t - 0.3) / 0.16) ** 2) * 0.35
    return hit(n, 0.005, (130, 290, 640, 1500), 0.05, 1.0, 4000) + hit(n, 0.11, (85, 210, 480), 0.08, 0.7, 2500) + grab


def save(name, x, out, loop=True):
    if not loop:                        # runs out to silence
        x = x * np.minimum(1, np.arange(len(x))[::-1] / (0.08 * RATE))
    x = np.tanh(x / np.percentile(np.abs(x), 99.7) * (1.1 if loop else 0.8))
    x = x / np.max(np.abs(x)) * 0.89
    data = (x * 32767).astype('<i2').tobytes()
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 's16le', '-ar', str(RATE), '-ac', '1', '-i', '-', '-c:a',
                    'libvorbis', '-q:a', '4', '-map_metadata', '-1', '-fflags', '+bitexact', '-flags:a', '+bitexact',
                    str(out / name)], input=data, check=True)
    print(f'{name}: {len(x) / RATE:.1f} s, {(out / name).stat().st_size // 1024} KB')


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    target.mkdir(parents=True, exist_ok=True)
    save('rotor.ogg', rotor(FULL_RPM, 4), target)
    save('rotor_slow.ogg', rotor(SLOW_RPM, 6), target)
    save('slap.ogg', slap(4), target)
    save('turbine.ogg', turbine(4), target)
    save('ramp_motor.ogg', ramp_motor(4), target)
    save('door_open.ogg', door_open(), target, loop=False)
    save('door_close.ogg', door_close(), target, loop=False)
    save('ramp_latch.ogg', ramp_latch(), target, loop=False)
    save('blade_hit.ogg', blade_hit(), target, loop=False)
    save('blade_break.ogg', blade_break(), target, loop=False)
    save('glass_break.ogg', glass_break(), target, loop=False)
    save('starter.ogg', starter(3), target)
    save('engine_start.ogg', engine_start(), target, loop=False)
