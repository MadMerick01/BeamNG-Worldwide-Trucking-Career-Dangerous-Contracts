#!/usr/bin/env python3
"""Reads a Merick 500 ride log (merick500_logs/ride_*.csv from the game's user folder) and says what the bike did.

    python tools/merick500/analyse_log.py ride_20261230_221500.csv

Made for tuning MadMerick's dirt bike from real rides: it finds any wobble and which part shakes most, how much the
tyres spin and slide on each surface, how much of the suspension travel is used and how often it bottoms out, and how
hard each landing hits. Plain Python, no extra packages.
"""
import csv
import math
import sys
from collections import defaultdict

RATE = 50                       # samples a second, as merick500Logger.lua writes them
FAST = 8.0                      # m/s: wobbles are looked for above this speed
TRAVEL_F, TRAVEL_R = 305.0, 320.0   # mm of wheel travel: front fork, rear wheel (geometry.py)
SHAKERS = ('leanRate', 'chestSway', 'axleFlex', 'forkFlex', 'barSteer')


def read(path):
    with open(path, newline='') as f:
        rows = list(csv.DictReader(f))
    out = []
    for r in rows:
        row = {}
        for k, v in r.items():
            try:
                row[k] = float(v)
            except (TypeError, ValueError):
                row[k] = float('nan')
        out.append(row)
    return out


def finite(xs):
    return [x for x in xs if x == x and abs(x) != math.inf]


def strongest_shake(xs, rate=RATE, lo=1.0, hi=20.0):
    """(frequency in Hz, size) of the strongest steady shake in xs, by a plain Fourier sum over lo..hi Hz."""
    xs = finite(xs)
    n = len(xs)
    if n < rate:                # under a second: nothing to say
        return 0.0, 0.0
    mean = sum(xs) / n
    xs = [x - mean for x in xs]
    best = (0.0, 0.0)
    f = lo
    while f <= hi:
        w = 2 * math.pi * f / rate
        re = sum(x * math.cos(w * i) for i, x in enumerate(xs))
        im = sum(x * math.sin(w * i) for i, x in enumerate(xs))
        size = 2 * math.hypot(re, im) / n
        if size > best[1]:
            best = (round(f, 2), size)
        f += 0.25
    return best


def fast_stretches(rows, key='speed', least=FAST, longest=4 * RATE):
    """Runs of samples above a speed, each cut to at most a few seconds so the Fourier sum stays quick."""
    runs, run = [], []
    for r in rows:
        if abs(r.get(key, 0)) >= least and not r.get('air') and not r.get('crashed'):
            run.append(r)
            if len(run) >= longest:
                runs.append(run)
                run = []
        else:
            if len(run) >= RATE:
                runs.append(run)
            run = []
    if len(run) >= RATE:
        runs.append(run)
    return runs


def landings(rows):
    """Peak upward g for each touchdown after at least 0.3 s in the air."""
    out, airborne, peak, after = [], 0, 0.0, 0
    for r in rows:
        if r.get('air'):
            airborne += 1
            continue
        if airborne >= 0.3 * RATE:
            after, peak = int(0.5 * RATE), 0.0
            out.append(None)
        airborne = 0
        if after:
            peak = max(peak, r.get('upG', 0))
            after -= 1
            if not after:
                out[-1] = peak
    return [p for p in out if p is not None]


def report(rows):
    lines = []
    if not rows:
        return 'The log is empty.'
    t = rows[-1].get('t', 0)
    speeds = finite([abs(r['speed']) for r in rows])
    lines.append(f'Ride: {t:.0f} s, {len(rows)} samples, top speed {max(speeds) * 3.6:.0f} km/h, '
                 f'average {sum(speeds) / len(speeds) * 3.6:.0f} km/h.')
    crashes = sum(1 for a, b in zip(rows, rows[1:]) if not a.get('crashed') and b.get('crashed'))
    lines.append(f'Crashes: {crashes}.')

    # wobble
    runs = fast_stretches(rows)
    if runs:
        lines.append(f'Wobble check over {len(runs)} fast stretch(es) above {FAST * 3.6:.0f} km/h:')
        for key in SHAKERS:
            shakes = [strongest_shake([r[key] for r in run]) for run in runs if key in run[0]]
            if not shakes:
                continue
            f, size = max(shakes, key=lambda s: s[1])
            unit = 'deg/s' if key == 'leanRate' else ('of full steer' if key == 'barSteer' else 'mm')
            lines.append(f'  {key}: strongest shake {size:.2f} {unit} at {f:.2f} Hz')
    else:
        lines.append('Wobble check: no stretch fast enough to check.')

    # tyres
    by_surface = defaultdict(lambda: {'spinR': [], 'slideF': [], 'slideR': []})
    for r in rows:
        if r.get('air') or abs(r.get('speed', 0)) < 2:
            continue
        s = by_surface[int(r.get('surfaceR', -1)) if r.get('surfaceR') == r.get('surfaceR') else -1]
        s['spinR'].append(abs(r.get('spinR', 0)))
        s['slideF'].append(abs(r.get('slideF', 0)))
        s['slideR'].append(abs(r.get('slideR', 0)))
    for surface, s in sorted(by_surface.items()):
        n = len(s['spinR'])
        if not n:
            continue
        lines.append(f'Tyres on surface {surface} ({n / RATE:.0f} s): back wheel spin avg {sum(s["spinR"]) / n:.2f} m/s, '
                     f'front slide avg {sum(s["slideF"]) / n:.1f} deg, back slide avg {sum(s["slideR"]) / n:.1f} deg, '
                     f'worst back slide {max(s["slideR"]):.0f} deg')

    # suspension
    for key, full in (('travelF', TRAVEL_F), ('travelR', TRAVEL_R)):
        xs = finite([r.get(key, 0) for r in rows])
        if not xs:
            continue
        deepest = max(xs)
        bottoms = sum(1 for a, b in zip(xs, xs[1:]) if a < 0.95 * full <= b)
        lines.append(f'{"Front" if key == "travelF" else "Back"} suspension: up to {deepest:.0f} mm '
                     f'({deepest / full * 100:.0f}% of travel), bottomed out {bottoms} time(s)')

    # landings
    hits = landings(rows)
    if hits:
        lines.append(f'Landings: {len(hits)}, hardest {max(hits):.1f} g, average {sum(hits) / len(hits):.1f} g')
    return '\n'.join(lines)


if __name__ == '__main__':
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    print(report(read(sys.argv[1])))
