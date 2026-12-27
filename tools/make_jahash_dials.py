#!/usr/bin/env python3
"""Draws the EF-3 Jahash's instrument picture for MadMerick's bush plane: dial faces, warning lights, the placard, the radios and
the names of the switches,
laid out by tools/blender/jahash_gauges.py, whose needles the scales match.

    python tools/make_jahash_dials.py [out_dir]

Needs Pillow and the Liberation fonts. It draws with the Waler's pen (make_packhorse_dials.py).
"""
import sys
from pathlib import Path

from PIL import Image

import make_packhorse_dials as W

sys.path.insert(0, str(W.ROOT / 'tools' / 'blender'))
import jahash_gauges as G  # noqa: E402

OUT = W.ROOT / 'mod' / 'earth_freight' / 'vehicles' / 'ef_jahash' / 'textures'
NAME = 'efj_dials.color.png'
W.L = G                                 # the pen works on this aircraft's picture


def dials():
    dial, compass = W.dial, {0: 'N', 90: 'E', 180: 'S', 270: 'W'}
    yield dial('speed', 'SPEED', 'KM/H', 400, 50, 10, bands=((0, 100, 'red'), (120, 240, 'green'), (240, 300, 'amber'), (300, 400, 'red')))
    yield dial('rpm', 'PROP', 'x100 RPM', 25, 5, 1, bands=((10, 20.5, 'green'), (21, 25, 'red')))
    yield dial('alt', 'ALT', '100 M', 10, 1, 0.2, 0, 360, turn=True)
    yield dial('heading', 'HEADING', '', 360, 30, 10, 0, 360, turn=True, numbers=lambda v: compass.get(v, f'{v / 10:g}'))
    yield dial('climb', 'CLIMB', 'M/S', 15, 5, 1, -225, 270, -15, numbers=lambda v: f'{abs(v):g}', bands=((-15, -4, 'amber'),))
    yield dial('power', 'POWER', '%', 120, 20, 5, bands=((0, 90, 'green'), (90, 102, 'amber'), (102, 120, 'red')))
    yield dial('oil_p', 'OIL', 'BAR', 10, 2, 0.5, bands=((0, 2, 'red'), (4, 8, 'green'), (9, 10, 'red')))
    yield dial('oil_t', 'OIL', '°C', 150, 50, 10, bands=((0, 30, 'amber'), (30, 110, 'green'), (130, 150, 'red')))
    yield dial('egt', 'EGT', 'x100 °C', 10, 2, 0.5, bands=((1, 8, 'green'), (8, 9, 'amber'), (9, 10, 'red')))
    yield dial('volts', 'VOLTS', 'DC', 40, 10, 2, bands=((0, 18, 'amber'), (22, 30, 'green'), (32, 40, 'red')))
    yield dial('fuel', 'FUEL', '', 4, 1, 0.25, bands=((0, 0.5, 'red'),), numbers=lambda v: ('E', '¼', '½', '¾', 'F')[round(v)])
    yield dial('turbine', 'TURB', '%', 120, 20, 5, bands=((55, 101, 'green'), (103, 120, 'red')))
    yield dial('flap', 'FLAPS', 'DEG', 40, 10, 5, bands=((0, 35, 'green'),))
    yield dial('clock', 'EF-3', '', 12, 3, 0.2, 0, 360, turn=True, numbers=lambda v: f'{v or 12:g}')


def slip():
    """The curved tube the ball rolls in, with a line either side of the middle."""
    p = W.Pen('slip')
    p.ring(200, 200, 199, (44, 46, 50), 5)
    # Pixels for each metre on the dash: the face is drawn to 0.9 of the dial's radius.
    scale = 200 / (G.BIG * 0.9)
    r, top = G.SLIP_R * scale, 200 - (G.SLIP[4] - G.FACES['slip'][1]) * scale
    tube = [(200 + W.math.sin(W.math.radians(a)) * r, top + W.math.cos(W.math.radians(a)) * r) for a in range(-24, 25)]
    p.line(tube, (170, 178, 160), 58)
    p.line(tube, (214, 222, 200), 44)
    for x in (-1, 1):
        a = W.math.radians(x * 5.6)
        p.line([(200 + W.math.sin(a) * (r + k), top + W.math.cos(a) * (r + k)) for k in (-29, 29)], (14, 14, 12), 6)
    p.text(200, 110, 'SLIP', 30)
    p.text(66, 150, 'L', 34)
    p.text(334, 150, 'R', 34)
    p.text(200, 330, 'STEP ON THE BALL', 21, W.DIM)
    return p


def words():
    for i, (text, colour, _value) in enumerate(G.LAMPS):
        rgb = W.COLOURS[colour]
        for name, lit in ((f'warn{i}', False), (f'lit{i}', True)):
            p = W.Pen(name)
            p.box(0, 0, p.w, p.h, rgb if lit else tuple(round(c * 0.13) for c in rgb))
            p.text(p.w / 2, p.h / 2, text, 46 if len(text) < 7 else 40, (14, 14, 12) if lit else tuple(round(c * 0.5) for c in rgb))
            yield p
    p = W.Pen('placard')
    p.box(0, 0, p.w, p.h, (18, 18, 20), (150, 150, 146), 5, 12)
    p.text(p.w / 2, 46, 'EF-3 JAHASH', 50)
    p.text(p.w / 2, 104, 'FLAPS: 160 KM/H MOST   NEVER ABOVE 300 KM/H', 29, W.AMBER)
    p.text(p.w / 2, 156, 'MADMERICK EARTH FREIGHT', 30, W.DIM)
    yield p


def radios():
    """The faces of the radio and the transponder: lit digits in their windows, and the names of the buttons. The model
    adds the knobs."""
    digits, glass = (120, 235, 140), (6, 12, 9)
    p = W.Pen('comnav')
    p.box(0, 0, p.w, p.h, (30, 32, 36), (70, 72, 76), 3, 8)
    for x0, title, use, standby in ((150, 'COM', '118.300', '121.500'), (470, 'NAV', '110.90', '113.40')):
        p.box(x0, 30, x0 + 290, 112, glass, (10, 10, 10), 3, 4)
        p.text(x0 + 10, 50, title, 18, W.DIM, 'lm')
        p.text(x0 + 70, 86, use, 30, digits, 'mm')
        p.text(x0 + 150, 86, '<>', 18, W.DIM, 'mm')
        p.text(x0 + 222, 86, standby, 26, tuple(round(c * 0.7) for c in digits), 'mm')
        p.text(x0 + 145, 140, title + ' USE    STBY', 16, W.DIM)
    p.text(70, 40, 'EF-RADIO', 16, W.DIM)
    p.text(70, 150, 'VOL', 16, W.DIM)
    yield p
    p = W.Pen('xpdr')
    p.box(0, 0, p.w, p.h, (30, 32, 36), (70, 72, 76), 3, 8)
    p.box(150, 26, 440, 104, glass, (10, 10, 10), 3, 4)
    p.text(164, 46, 'ALT', 18, W.AMBER, 'lm')
    p.text(300, 72, '7000', 46, W.AMBER)
    p.text(410, 46, 'FL 021', 15, W.DIM, 'rm')
    for i in range(8):
        x = 470 + i * 38
        p.box(x, 34, x + 30, 74, (54, 56, 60), (90, 92, 96), 2, 4)
        p.text(x + 15, 54, str(i), 22)
    for i, t in enumerate(('IDENT', 'VFR', 'ON', 'ALT')):
        x = 470 + i * 76
        p.box(x, 96, x + 66, 128, (54, 56, 60), (90, 92, 96), 2, 4)
        p.text(x + 33, 112, t, 15)
    p.text(70, 40, 'XPDR', 18, W.DIM)
    p.text(295, 140, 'TRANSPONDER', 16, W.DIM)
    yield p


def strip(name, items):
    """A black strip with a name spread evenly over each of items' places."""
    p = W.Pen(name)
    p.box(0, 0, p.w, p.h, (8, 8, 9), (60, 60, 60), 2, 6)
    for i, t in enumerate(items):
        p.text(p.w * (i + 0.5) / len(items), p.h / 2 + 1, t, 26 if len(t) < 9 else 21)
    return p


def labels():
    yield strip('switches', G.SWITCHES)
    for i, row in enumerate(G.BREAKERS):
        yield strip(f'breakers{i}', row)
    for i, (t, _a, _b) in enumerate(G.KNOBS):
        yield strip(f'knob{i}', (t,))


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    target.mkdir(parents=True, exist_ok=True)
    sheet = Image.new('RGB', (G.DIAL_SIZE, G.DIAL_SIZE), W.FACE)
    for pen in [*dials(), slip(), W.ball(), *words(), *radios(), *labels()]:
        pen.onto(sheet)
    sheet.save(target / NAME, compress_level=9)
    print(f'{NAME}: {sheet.size[0]} px, {(target / NAME).stat().st_size // 1024} KB')
