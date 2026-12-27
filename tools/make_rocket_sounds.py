#!/usr/bin/env python3
"""Makes the EF-4 test rocket's sounds from scratch for MadMerick: no recordings.

    python tools/make_rocket_sounds.py [out_dir]

Needs numpy and ffmpeg. The rumble and the cockpit's hum join up with themselves. Its wind and landing thump are the
Jahash's (make_jahash_sounds.py). The rest are the cockpit's switches (earthFreightRocket/cockpit.lua): a click, the start-up
sounds of the pre-flight checks, the countdown's beep, the chime of a job in the coast and what its switch does.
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


def _t(seconds):
    return np.arange(int(RATE * seconds)) / RATE


def _edge(t, rise=.005, fall=.02):
    """Soft ends, so nothing clicks but what should."""
    return np.clip(np.minimum(t / rise, (t[-1] - t) / fall), 0, 1)


def _sweep(t, f0, f1, power=1.0):
    """A tone gliding from f0 to f1 Hz over t, slowly first when power > 1."""
    k = (t / t[-1]) ** power
    return np.sin(2 * np.pi * np.cumsum(f0 + (f1 - f0) * k) / RATE)


def switch():
    """A toggle switch thrown: a hard snap and the ring of its spring."""
    t = _t(.14)
    snap = noise(len(t), 1500, 9000) * np.exp(-t / .004)
    ring = np.sin(2 * np.pi * 2600 * t) * np.exp(-t / .02) * .5 + np.sin(2 * np.pi * 900 * t) * np.exp(-t / .03) * .3
    late = np.where(t > .035, noise(len(t), 2000, 8000) * np.exp(-np.maximum(t - .035, 0) / .003) * .5, 0)
    return snap + ring + late


def power():
    """Batteries on: a relay's clunk, then the electrics whining up and settling into a hum."""
    t = _t(2.4)
    clunk = (np.sin(2 * np.pi * 70 * t) * .9 + noise(len(t), 100, 1500) * .5) * np.exp(-t / .05)
    rise = np.clip(t / 1.4, 0, 1)
    whine = _sweep(t, 180, 760, .6) * rise * .35 * np.clip((2.4 - t) / .6, 0, 1)
    hum = (np.sin(2 * np.pi * 100 * t) + .5 * np.sin(2 * np.pi * 200 * t) + .25 * np.sin(2 * np.pi * 400 * t)) * np.clip((t - .2) / 1.2, 0, 1) * .3
    return clunk + whine + hum


def computer():
    """The flight computers starting: a run of beeps going up, quick chirps of data, and a last double beep."""
    t, out = _t(1.9), np.zeros(int(RATE * 1.9))
    def beep(at, f, length=.08, level=.6):
        i, n = int(at * RATE), int(length * RATE)
        u = np.arange(n) / RATE
        out[i:i + n] += np.sin(2 * np.pi * f * u) * _edge(u, .004, .01) * level
    for k, f in enumerate((660, 880, 1100, 1320)):
        beep(.05 + k * .13, f)
    rng = np.random.default_rng(7)
    for k in range(18):
        beep(.62 + k * .045, rng.choice((1800, 2200, 2600, 3000, 2400)), .03, .25)
    beep(1.55, 1760, .07); beep(1.68, 1760, .1)
    return out + noise(len(t), 3000, 9000) * .02


def cabin():
    """Air rushing in: a hiss that swells and settles, with a low whoosh under it."""
    t = _t(2.6)
    shape = np.clip(t / .35, 0, 1) * np.clip((2.6 - t) / 1.2, 0, 1) ** 1.5
    return (noise(len(t), 1500, 9000, -.2) * .7 + noise(len(t), 60, 500) * .5) * shape


def pumps():
    """The fuel pumps spinning up: a whine climbing to a scream, a rumble of flow growing under it."""
    t = _t(3.4)
    rise = np.clip(t / 3.0, 0, 1)
    tone = _sweep(t, 60, 1150, 1.6)
    whine = (tone + .4 * _sweep(t, 120, 2300, 1.6) + .2 * _sweep(t, 180, 3450, 1.6)) * (.2 + .6 * rise)
    flow = noise(len(t), 80, 900, -.3) * rise ** 1.5 * .6
    return (whine + flow) * np.clip((3.4 - t) / .5, 0, 1)


def hum(seconds=4):
    """The cockpit's electrics and fans while the rocket is awake. Every tone fits a whole number of times, so it loops."""
    t = _t(seconds)
    mains = np.sin(2 * np.pi * 100 * t) + .45 * np.sin(2 * np.pi * 200 * t) + .3 * np.sin(2 * np.pi * 400 * t) + .1 * np.sin(2 * np.pi * 800 * t)
    return mains * .5 + noise(len(t), 150, 2500, -.4) * .5


def tick():
    """The countdown's beep, each second."""
    t = _t(.16)
    return (np.sin(2 * np.pi * 1000 * t) + .2 * np.sin(2 * np.pi * 3000 * t)) * _edge(t, .004, .03)


def chime():
    """A job in the coast: a soft two-note chime, high then low."""
    t, out = _t(1.4), np.zeros(int(RATE * 1.4))
    for at, f in ((0, 1318), (.28, 988)):
        u = np.clip(t - at, 0, None)
        out += np.where(t >= at, (np.sin(2 * np.pi * f * u) + .3 * np.sin(4 * np.pi * f * u)) * np.exp(-u / .35) * np.clip(u / .004, 0, 1), 0)
    return out


def fans():
    """Fans spinning up: blades thrumming faster and the air growing to a steady rush."""
    t = _t(2.6)
    rise = np.clip(t / 1.6, 0, 1)
    blades = _sweep(t, 25, 140, .7) * .4 * rise
    return (blades + noise(len(t), 250, 3000, -.3) * (.15 + .6 * rise)) * np.clip((2.6 - t) / .7, 0, 1)


def radio():
    """The radio opening to mission control: a burst of static, the two beeps of an open line, and static fading out."""
    t = _t(1.6)
    static = noise(len(t), 400, 4000) * (np.exp(-t / .12) * .8 + np.where(t > .75, .25 * np.clip((1.6 - t) / .8, 0, 1), 0))
    beeps = sum(np.where((t > a) & (t < a + .22), np.sin(2 * np.pi * 2525 * t) * .6, 0) for a in (.2, .48))
    return static + beeps


def puffs():
    """Small thrusters firing: four short, sharp puffs of gas."""
    t = _t(1.3)
    out = np.zeros(len(t))
    for k in range(4):
        u = t - .05 - k * .27
        out += np.where(u > 0, noise(len(t), 400, 7000, -.2) * np.exp(-np.maximum(u, 0) / .045) * np.clip(u / .003, 0, 1), 0)
    return out


# The flight's big moments (MadMerick, 27 Dec: "lets do all 10"): played from the electrics values, so other players hear
# them too.
def ignition():
    """Seven engines lighting: a hard crack, a ragged bang or two as they catch, and a roar swelling into the rumble."""
    t = _t(3.2)
    crack = noise(len(t), 300, 9000, -.1) * np.exp(-t / .03) * 1.6 + np.sin(2 * np.pi * 45 * t) * np.exp(-t / .25) * 1.4
    catch = sum(noise(len(t), 150, 5000, -.2) * np.exp(-np.maximum(t - a, 0) / .05) * (t > a) * .8 for a in (.12, .27))
    roar = (noise(len(t), 25, 400, -.5) * 1.4 + noise(len(t), 400, 4000, -.3) * .4) * np.clip(t / .6, 0, 1)
    return (crack + catch + roar * np.clip((3.2 - t) / 1.2, 0, 1)) * _edge(t, .001, .1)


def clamps():
    """The hold-downs letting go at lift-off: a heavy metal clunk and the ring of steel."""
    t = _t(1.8)
    clunk = (np.sin(2 * np.pi * 55 * t) * 1.2 + noise(len(t), 80, 2500, -.3) * .8) * np.exp(-t / .08)
    ring = sum(np.sin(2 * np.pi * f * t) * np.exp(-t / d) * a for f, d, a in ((310, .5, .35), (587, .35, .25), (1240, .2, .15)))
    second = np.where(t > .09, (np.sin(2 * np.pi * 70 * t) * .7 + noise(len(t), 100, 2000) * .4) * np.exp(-np.maximum(t - .09, 0) / .06), 0)
    return (clunk + ring + second) * _edge(t, .001, .3)


def boom():
    """Passing the speed of sound: a deep double thud, the cabin rattling for a moment after."""
    t = _t(2.4)
    thud = lambda at: np.where(t > at, (np.sin(2 * np.pi * 38 * (t - at)) * 1.3 + noise(len(t), 30, 600, -.4)) * np.exp(-np.maximum(t - at, 0) / .12), 0)
    rattle = noise(len(t), 600, 6000, -.2) * (np.abs(np.sin(2 * np.pi * 23 * t)) ** 4) * np.exp(-t / .5) * .5
    return (thud(0) + thud(.18) * .8 + rattle) * _edge(t, .002, .4)


def spooldown():
    """The engines cutting: the roar falling away in pitch and power, a last cough, then quiet."""
    t = _t(3.6)
    fall = np.clip(1 - t / 2.6, 0, 1) ** 1.5
    whine = _sweep(t, 900, 120, .5) * .3 * fall
    roar = (noise(len(t), 25, 300, -.5) * 1.2 + noise(len(t), 300, 3000, -.3) * .5 * fall) * fall
    cough = np.where(t > 2.2, noise(len(t), 60, 1500) * np.exp(-np.maximum(t - 2.2, 0) / .07) * .5, 0)
    return (roar + whine + cough) * _edge(t, .01, .3)


def creak():
    """The frame cooling in space: a slow groan of metal and a few sharp ticks."""
    t, out = _t(2.2), np.zeros(int(RATE * 2.2))
    out += _sweep(t, 140, 95, 1.2) * np.sin(np.pi * np.clip(t / 1.4, 0, 1)) ** 2 * .35 * (1 + .5 * np.sin(2 * np.pi * 9 * t))
    for at in (.3, .95, 1.35, 1.9):
        u = t - at
        out += np.where(u > 0, (noise(len(t), 2000, 9000) * .6 + np.sin(2 * np.pi * 3100 * t) * .4) * np.exp(-np.maximum(u, 0) / .006), 0)
    return out * _edge(t, .01, .2)


def plasma(seconds=5):
    """Re-entry: a low roar of air torn apart, with the heat tiles crackling. Loops."""
    n = int(RATE * seconds)
    crackle = noise(n, 800, 7000, -.2)
    crackle = np.sign(crackle) * np.abs(crackle) ** 3 / 6
    return noise(n, 20, 260, -.5) * 1.4 + noise(n, 260, 2200, -.3) * .5 + crackle * .5


def legs():
    """The landing legs coming back out: a hydraulic whine, a slide, and four clunks as they lock."""
    t, out = _t(2.6), np.zeros(int(RATE * 2.6))
    out += (_sweep(t, 300, 520, .8) * .25 + noise(len(t), 400, 3000, -.3) * .3) * np.clip(t / .2, 0, 1) * np.clip((1.9 - t) / .2, 0, 1)
    for k, at in enumerate((1.95, 2.02, 2.1, 2.16)):
        u = t - at
        out += np.where(u > 0, (np.sin(2 * np.pi * (85 + 6 * k) * u) + noise(len(t), 100, 3000) * .5) * np.exp(-np.maximum(u, 0) / .05) * .9, 0)
    return out * _edge(t, .01, .15)


def vent():
    """After touchdown: the tanks venting, a long hiss that rushes out and slowly dies away."""
    t = _t(6.0)
    shape = np.clip(t / .25, 0, 1) * np.exp(-t / 2.4)
    return (noise(len(t), 1200, 10000, -.1) * .8 + noise(len(t), 150, 1200, -.3) * .4) * shape * _edge(t, .01, .5)


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    target.mkdir(parents=True, exist_ok=True)
    save('rumble.ogg', rumble(6), target)
    save('alarm.ogg', alarm(), target)
    save('hum.ogg', hum(), target)
    for name, make in (('switch', switch), ('power', power), ('computer', computer), ('cabin', cabin), ('pumps', pumps),
                       ('tick', tick), ('chime', chime), ('fans', fans), ('radio', radio), ('puffs', puffs)):
        save(name + '.ogg', make(), target, loop=False)
    save('plasma.ogg', plasma(), target)
    for name, make in (('ignition', ignition), ('clamps', clamps), ('boom', boom), ('spooldown', spooldown), ('creak', creak),
                       ('legs', legs), ('vent', vent)):
        save(name + '.ogg', make(), target, loop=False)
