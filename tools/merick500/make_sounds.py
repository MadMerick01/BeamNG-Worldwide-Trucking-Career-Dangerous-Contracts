#!/usr/bin/env python3
"""Makes the Merick 500's sound from scratch: a 500 cc two-stroke single on an expansion chamber. No recordings are used.

    python tools/merick500/make_sounds.py

Needs numpy. Writes short loops the game blends by revs and load (art/sound/blends/*.sfxBlend2D.json): the exhaust
(the pipe's crack and ring, the bark when it comes on the pipe near 6000 rpm, and the ring-ding burble off the throttle)
and the engine itself (piston clatter, intake honk), plus the kick start, the shut-off and a demo to listen to.

Each loop holds a whole number of firings (a two-stroke fires every turn), so it repeats with no click, and every
sound in it wraps round from its end to its start.
"""
import json
import wave
from pathlib import Path

import numpy as np

RATE = 44100
ROOT = Path(__file__).resolve().parents[2]
MOD = ROOT / 'mod' / 'earth_freight'
SND = 'art/sound/merick500'
rng = np.random.default_rng(500)

ON_RPM = [1500, 2000, 2600, 3200, 3900, 4600, 5300, 5900, 6500, 7100, 7700]
OFF_RPM = [1500, 2400, 3400, 4400, 5400, 6400, 7700]


def bandnoise(n, low, high):
    f = np.fft.rfftfreq(n, 1 / RATE)
    level = 1 / (1 + (low / np.maximum(f, 1)) ** 4) / (1 + (f / high) ** 4)
    x = np.fft.irfft(level * np.exp(2j * np.pi * rng.random(len(f))), n)
    return x / (np.sqrt(np.mean(x ** 2)) + 1e-12)


def circ_conv(a, b):
    n = len(a)
    return np.fft.irfft(np.fft.rfft(a) * np.fft.rfft(b, n), n)


def pulses(n, times, widths, amps):
    """Narrow pulses at fractional sample times, wrapping round the loop."""
    x = np.zeros(n)
    idx = np.arange(n)
    for t, w, a in zip(times, widths, amps):
        d = (idx - t + n / 2) % n - n / 2
        x += a * np.exp(-0.5 * (d / w) ** 2)
    return x


def modes(n, table):
    """An impulse response: damped ringing at each (frequency, decay seconds, amplitude)."""
    t = np.arange(n) / RATE
    h = np.zeros(n)
    for f, tau, a in table:
        h += a * np.exp(-t / tau) * np.sin(2 * np.pi * f * t + 0.3)
    return h


def lowpass(x, cut, order=2):
    f = np.fft.rfftfreq(len(x), 1 / RATE)
    return np.fft.irfft(np.fft.rfft(x) / (1 + (f / cut) ** (2 * order)) ** 0.5, len(x))


def highpass(x, cut, order=2):
    f = np.fft.rfftfreq(len(x), 1 / RATE)
    return np.fft.irfft(np.fft.rfft(x) / (1 + (cut / np.maximum(f, 1)) ** (2 * order)) ** 0.5, len(x))


def on_pipe(rpm):
    """How far the expansion chamber is working: nothing low down, full from about 5600 rpm, fading past 7600."""
    return float(np.clip((rpm - 4200) / 1400, 0, 1) * np.clip((8400 - rpm) / 1200, 0.35, 1))


def loop_frame(rpm):
    """Firings in the loop, its length in samples, and the revs it really plays at."""
    fires_per_s = rpm / 60
    n_fire = max(10, int(round(fires_per_s * 0.6)))
    n = int(round(n_fire * RATE / fires_per_s))
    return n_fire, n, n_fire * RATE / n * 60


def read_loop(name, rpm, kind):
    with wave.open(str(MOD / SND / name / f'{rpm}{kind}.wav'), 'rb') as w:
        if w.getframerate() != RATE or w.getsampwidth() != 2:
            raise ValueError('Expected 44.1 kHz PCM16')
        return np.frombuffer(w.readframes(w.getnframes()), '<i2')[::w.getnchannels()] / 32768.


def recorded_bark(n, times, amps, rpm):
    """Retrigger individual idle cracks at firing speed, keeping their acoustic pitch nearly fixed."""
    idle = highpass(read_loop('exhaust', 1500, 'on'), 155)
    length = int(RATE * .032)
    strongest = np.argmax(abs(idle))
    peaks = []
    for centre in range(strongest % 1764, len(idle), 1764):
        window = np.arange(centre-440, centre+440)
        peak = window[np.argmax(abs(idle[window % len(idle)]))]
        if abs(idle[peak % len(idle)]) > .35 * abs(idle[strongest]):
            peaks.append(peak)
    # Use a local seed so changes here cannot alter the engine or starter samples.
    pick = np.random.default_rng(500 + rpm)
    out = np.zeros(n)
    offset = np.arange(length) - 145
    taper = np.minimum(1, np.arange(length)/130) * np.cos(np.linspace(0, np.pi/2, length))**2
    for t, amp in zip(times, amps):
        speed = 1 + .16 * on_pipe(rpm) + pick.uniform(-.025, .025)
        src = pick.choice(peaks) + offset * speed
        idx = np.floor(src).astype(int)
        grain = idle[idx % len(idle)] * (1-(src-idx)) + idle[(idx+1) % len(idle)] * (src-idx)
        out[(round(t)+offset) % n] += grain * taper * amp
    return out / max(out.std(), 1e-9)


def exhaust(rpm, load):
    n_fire, n, real = loop_frame(rpm)
    gap = n / n_fire
    pipe = on_pipe(rpm)
    # firing strength: steady and hard on the throttle; off it, weak, uneven, and missing some turns (the ring-ding)
    if load > 0.5:
        amps = 1 + 0.12 * rng.standard_normal(n_fire)
    else:
        fire = rng.random(n_fire) > (0.45 if rpm < 5000 else 0.3)
        fire[0] = True
        amps = np.where(fire, 0.28 + 0.12 * rng.random(n_fire), 0.03)
    times = np.arange(n_fire) * gap + rng.normal(0, gap * (0.006 if load > 0.5 else 0.02), n_fire)
    width = 0.00028 * RATE * (1.25 - 0.4 * pipe)
    drive = pulses(n, times, [width] * n_fire, amps)
    hl = min(n, int(0.09 * RATE))
    body = [(92, 0.030, 1.0), (185, 0.020, 0.85), (290, 0.014, 0.6), (430, 0.010, 0.45), (640, 0.008, 0.32)]
    bark = [(980, 0.006, 0.55), (1450, 0.0045, 0.5), (2150, 0.0035, 0.38), (3100, 0.0025, 0.22)]
    table = body + [(f, tau, a * (0.25 + 1.6 * pipe * load)) for f, tau, a in bark]
    if load <= 0.5:
        table += [(1650, 0.018, 0.35), (2480, 0.012, 0.2)]          # the cylinder's metallic ring off the throttle
    h = np.zeros(n)
    h[:hl] = modes(hl, table)
    y = circ_conv(drive, h)
    # the gas rushing out: a noise burst each firing, harder and brighter on the pipe
    env = np.zeros(n)
    idx = np.arange(n)
    for t, a in zip(times, amps):
        d = (idx - t) % n
        env += a * np.exp(-d / (RATE * (0.0025 + 0.002 * load)))
    hiss = bandnoise(n, 250, 2500 + 3500 * pipe * load) * env
    y = y / (np.std(y) + 1e-12) + hiss * (0.35 + 0.45 * load)
    if rpm > 1500:
        crack = recorded_bark(n, times, amps, rpm)
        blend = np.interp(rpm, [1500, 2600, 5600, 7700], [.95, .78, .49, .38])
        y = (1-blend)*y + blend*crack
        y = np.tanh(.56*y)
    y = lowpass(highpass(y, 45), 6500 if load > 0.5 else 4200)
    loud = (0.30 + 0.70 * load) * (0.55 + 0.45 * rpm / 7700) * (1 + 0.45 * pipe * load)
    if rpm > 1500:
        # Match the recorded tail on lift-off, with more body under engine braking.
        loud = np.interp(rpm, [1500, 3000, 4600, 5900, 7100, 7700],
                         [.074,.091,.115,.16,.174,.155] if load else [.048,.043,.047,.052,.054,.05])
    return y / (np.std(y) + 1e-12) * loud, real


def engine(rpm, load):
    n_fire, n, real = loop_frame(rpm)
    gap = n / n_fire
    times = np.arange(n_fire) * gap
    idx = np.arange(n)
    # piston slap and clatter: a sharp tick each turn, high and metallic
    tick_env = np.zeros(n)
    for t in times:
        d = (idx - t - gap * 0.08) % n
        tick_env += np.exp(-d / (RATE * 0.0012))
    clatter = bandnoise(n, 2500, 9000) * tick_env * (0.6 + 0.4 * rpm / 7700)
    # the reed valve and intake honk, half a turn after the firing
    drive = pulses(n, times + gap * 0.5, [0.0005 * RATE] * n_fire, np.ones(n_fire))
    hl = min(n, int(0.05 * RATE))
    h = np.zeros(n)
    h[:hl] = modes(hl, [(240, 0.012, 1.0), (510, 0.007, 0.5), (1150, 0.004, 0.25)])
    honk = circ_conv(drive, h)
    honk /= np.std(honk) + 1e-12
    roar = bandnoise(n, 400, 3000) * (0.3 + 0.7 * load)
    # gearbox and primary drive whine, faint
    t = idx / RATE
    whine = 0.12 * np.sin(2 * np.pi * (real / 60 * 21) * t)
    y = clatter * 0.8 + honk * (0.25 + 0.6 * load) + roar * 0.25 + whine
    y = lowpass(highpass(y, 80), 9000)
    loud = (0.35 + 0.4 * load) * (0.5 + 0.5 * rpm / 7700)
    return y / (np.std(y) + 1e-12) * loud, real


def kickstart():
    """The kick: lever thump, the gears' ratchet, two turns of compression, and the catch."""
    n = int(1.1 * RATE)
    y = np.zeros(n)
    t = np.arange(n) / RATE
    y += 0.9 * np.exp(-t / 0.05) * np.sin(2 * np.pi * 70 * t) * (t < 0.3)
    for k in range(6):
        s = int((0.02 + k * 0.025) * RATE)
        y[s:s + 300] += 0.25 * bandnoise(300, 2000, 7000) * np.exp(-np.arange(300) / 60)
    for k, at in enumerate((0.25, 0.45, 0.62)):
        s = int(at * RATE)
        m = int(0.12 * RATE)
        y[s:s + m] += (0.5 + 0.2 * k) * np.exp(-np.arange(m) / (0.03 * RATE)) * bandnoise(m, 80, 900)
    return lowpass(y, 7000) / np.max(np.abs(y)) * 0.8


def shutoff():
    """Coughs dying away as the engine stops."""
    n = int(0.9 * RATE)
    y = np.zeros(n)
    at, gap, a = 0.0, 0.05, 1.0
    while at < 0.75:
        s = int(at * RATE)
        m = min(n - s, int(0.08 * RATE))
        y[s:s + m] += a * np.exp(-np.arange(m) / (0.015 * RATE)) * bandnoise(m, 70, 1200)
        at += gap
        gap *= 1.35
        a *= 0.72
    return lowpass(y, 5000) / np.max(np.abs(y)) * 0.7


def save_wav(path, mono, width=0.004):
    """16-bit stereo, the right channel a hair later so it isn't flat in the middle."""
    path.parent.mkdir(parents=True, exist_ok=True)
    shift = int(width * RATE)
    stereo = np.stack([mono, np.roll(mono, shift)], axis=1)
    data = (np.clip(stereo, -1, 1) * 32000).astype('<i2')
    with wave.open(str(path), 'wb') as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data.tobytes())


# Loops made from a real recording (make_idle.py) instead of synthesised here.
RECORDED = {('exhaust', 1500)}


def make_blend(name, maker):
    loops = {'off': [], 'on': []}
    for kind, rpms, load in (('off', OFF_RPM, 0.0), ('on', ON_RPM, 1.0)):
        for rpm in rpms:
            y, real = maker(rpm, load)
            loops[kind].append((y, int(round(real)), rpm))
    peak = max(np.max(np.abs(y)) for k in loops.values() for y, _, _ in k)
    rows = {'off': [], 'on': []}
    for kind, items in loops.items():
        for y, real, rpm in items:
            rel = f'{SND}/{name}/{rpm}{kind}.wav'
            if (name, rpm) not in RECORDED:          # MadMerick's recording, cut by make_idle.py: left as it is
                if name == 'exhaust':
                    # Preserve mono compatibility when BeamNG spatialises the exhaust.
                    save_wav(MOD / rel, y * min(32768/32000, .94/max(abs(y))), width=0)
                else:
                    save_wav(MOD / rel, y / peak * .92)
            rows[kind].append([rel, real])
    blend = {'header': {'version': 1}, 'eventName': 'event:>Engine>default', 'samples': [rows['off'], rows['on']]}
    out = MOD / 'art/sound/blends' / f'merick500_{name}.sfxBlend2D.json'
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(blend, indent=1))
    print('wrote', out, len(rows['off']) + len(rows['on']), 'loops')


def demo():
    """Offline audition of the actual files. Use gear ratios to set RPM after each shift."""
    ratios = [16.16, 12.76, 10.55, 8.74, 7.25]
    plan = [(0,1500,0),(1.35,1500,0),(1.55,2300,1)]
    for gear, ratio in enumerate(ratios):
        t = plan[-1][0] + 1.3 + gear*.11
        plan.append((t,7100,1))
        if gear+1 < len(ratios):
            plan.extend([(t+.045,7050,0),(t+.135,7100*ratios[gear+1]/ratio,0),
                         (t+.19,7100*ratios[gear+1]/ratio,1)])
    plan.extend([(t+.09,7000,0),(t+3,1500,0),(t+4,1500,0)])
    seconds, revs, loads = np.array(plan).T
    clock = np.arange(int(seconds[-1]*RATE))/RATE
    rpm = np.interp(clock, seconds, revs)
    load = np.interp(clock, seconds, loads)
    phase = np.cumsum(rpm)
    mix = np.zeros_like(clock)
    for kind, bank, gain in [('off',OFF_RPM,1-load), ('on',ON_RPM,load)]:
        pos = np.interp(rpm, bank, np.arange(len(bank)))
        for i, speed in enumerate(bank):
            weight = np.maximum(0, 1-abs(pos-i))*gain
            active = weight > 0
            for name, level in [('exhaust',1), ('engine',.24)]:
                x = read_loop(name, speed, kind)
                mix[active] += level*weight[active]*np.interp(phase[active]/speed,
                    np.arange(len(x)), x, period=len(x))
    return mix*np.clip(np.minimum(clock, seconds[-1]-clock)/.04, 0, 1)


def main():
    make_blend('exhaust', exhaust)
    make_blend('engine', engine)
    save_wav(MOD / SND / 'kickstart.wav', kickstart())
    save_wav(MOD / SND / 'shutoff.wav', shutoff())
    save_wav(ROOT / 'dist' / 'merick500-sound-demo.wav', demo(), width=0)
    print('wrote the kick start, the shut-off and dist/merick500-sound-demo.wav')


if __name__ == '__main__':
    main()
