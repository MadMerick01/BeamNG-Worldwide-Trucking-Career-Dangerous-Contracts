#!/usr/bin/env python3
"""Draws the EF-4 test rocket's instrument picture for MadMerick: dial faces and warning lights, laid out by
tools/blender/rocket_gauges.py, whose needles the scales match.

    python tools/make_rocket_dials.py [out_dir]

Needs Pillow and the Liberation fonts. It draws with the Waler's pen (make_packhorse_dials.py).
"""
import sys
from pathlib import Path

from PIL import Image

import make_packhorse_dials as W

sys.path.insert(0, str(W.ROOT / 'tools' / 'blender'))
import rocket_gauges as G  # noqa: E402

OUT = W.ROOT / 'mod' / 'earth_freight' / 'vehicles' / 'ef_rocket' / 'textures'
NAME = 'efr_dials.color.png'
W.L = G                                 # the pen works on this rocket's picture


def pictures():
    dial, compass = W.dial, {0: 'N', 90: 'E', 180: 'S', 270: 'W'}
    yield dial('high', 'HEIGHT', 'KM', 400, 100, 20, bands=((100, 390, 'green'), (390, 400, 'amber')))
    yield dial('low', 'GROUND', 'x100 M', 10, 2, 0.5, bands=((0, 0.5, 'amber'),))
    yield dial('speed', 'SPEED', 'x1000 KM/H', 10, 2, 0.5)
    yield dial('climb', 'CLIMB', 'M/S', 50, 10, 5, -225, 270, -50, numbers=lambda v: f'{abs(v):g}', bands=((-50, -15, 'red'), (-15, 0, 'green')))
    yield dial('lean', 'LEAN', 'DEG', 180, 30, 10, bands=((0, 20, 'green'), (80, 100, 'amber')))
    yield dial('heading', 'HEADING', '', 360, 30, 10, 0, 360, turn=True, numbers=lambda v: compass.get(v, f'{v / 10:g}'))
    yield dial('fuel', 'FUEL', '', 4, 1, 0.25, bands=((0, 0.5, 'red'),), numbers=lambda v: ('E', '¼', '½', '¾', 'F')[round(v)])
    yield dial('power', 'POWER', '%', 100, 20, 5, bands=((0, 100, 'green'),))
    yield dial('heat', 'BELLY', 'x100 °C', 20, 5, 1, bands=((0, 5, 'green'), (5, 10, 'amber'), (10, 20, 'red')))
    yield dial('g', 'G-FORCE', '', 16, 4, 1, bands=((0, 5, 'green'), (5, 10, 'amber'), (10, 16, 'red')))
    for i, (words, colour, _value) in enumerate(G.LAMPS):
        p = W.Pen(f'lamp{i}')
        p.box(0, 0, p.w, p.h, W.COLOURS[colour])
        p.text(p.w / 2, p.h / 2, words, 58, (14, 14, 12))
        yield p
    p = W.Pen('mode')
    p.text(p.w / 2, p.h / 2, G.MODE_WORDS, 52, (235, 235, 225))
    yield p


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    target.mkdir(parents=True, exist_ok=True)
    sheet = Image.new('RGB', (G.DIAL_SIZE, G.DIAL_SIZE), W.FACE)
    for pen in pictures():
        pen.onto(sheet)
    sheet.save(target / NAME, compress_level=9)
    print(f'{NAME}: {sheet.size[0]} px, {(target / NAME).stat().st_size // 1024} KB')
