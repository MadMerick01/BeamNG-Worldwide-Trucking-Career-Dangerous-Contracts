#!/usr/bin/env python3
"""Draws the EF-4 test rocket's instrument picture for MadMerick: dial faces, warning lights, the two screens, the keypad
and the overhead panel's words, laid out by tools/blender/rocket_gauges.py, whose needles the scales match.

    python tools/make_rocket_dials.py [out_dir]

Needs Pillow and the Liberation fonts. It draws with the Waler's pen (make_packhorse_dials.py).
"""
import math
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
    yield from cockpit()


BEZEL, GLOW, PALE, LINE = (30, 32, 36), (90, 236, 140), (120, 200, 230), (44, 70, 64)


def screen(name, title, keys, top_right):
    """A screen in its bezel. Its pages show only what never changes, so they are never wrong: the live numbers are on the
    dials. keys = the words by the five keys under it; the four each side have only a mark."""
    p = W.Pen(name)
    w, h = p.w, p.h
    gx, gy = w * (1 - G.GLASS[0]) / 2, h * (1 - G.GLASS[1]) / 2
    p.box(0, 0, w, h, BEZEL)
    p.box(4, 4, w - 4, h - 4, None, (52, 55, 60), 3, 14)
    p.box(gx - 6, gy - 6, w - gx + 6, h - gy + 6, (10, 11, 12), (14, 15, 16), 4, 6)
    p.box(gx, gy, w - gx, h - gy, (5, 12, 14))
    p.box(gx, gy, w - gx, gy + 28, (8, 26, 26))
    p.text(gx + 10, gy + 14, title, 19, GLOW, 'lm')
    p.text(w - gx - 10, gy + 14, top_right, 16, W.INK, 'rm')
    for (a, b), words in zip(G.KEYS, list(keys) + [''] * 8):
        x, y = w / 2 + a * w, h / 2 - b * h
        if words:
            p.text(x, h - gy - 12, words, 14, PALE)
        else:                                           # the side keys: a mark on the glass's edge beside each
            p.line([(gx + 2, y), (gx + 14, y)] if a < 0 else [(w - gx - 14, y), (w - gx - 2, y)], (60, 90, 100), 3)
    return p, (gx, gy + 28, w - gx, h - gy - 26)


def trajectory():
    """The Arc from the side: up from the pad, over the top in space, down through the air and the landing burn."""
    p, (x0, y0, x1, y1) = screen('traj', 'TRAJECTORY', ('ARC', 'PHASE', 'SITE', 'ENTRY', 'MENU'), 'EF-4  ASSISTED')
    ground = y1 - 30
    for i in range(5):                                  # height lines, 100 km apart
        y = ground - i * (ground - y0 - 30) / 4
        p.line([(x0 + 44, y), (x1 - 10, y)], (18, 40, 40), 1)
        if i:
            p.text(x0 + 38, y, f'{i * 100}', 13, W.DIM, 'rm')
    p.text(x0 + 30, y0 + 12, 'KM', 12, W.DIM, 'mm')
    p.shape([(x0, y1), (x0, ground + 4)] + [(x, ground + 4 - 26 * math.sin(math.pi * (x - x0) / (x1 - x0))) for x in range(int(x0), int(x1) + 1, 8)] + [(x1, ground + 4), (x1, y1)], (18, 46, 64))
    a, b = x0 + 70, x1 - 60
    top = y0 + 30

    def arc(t):
        return a + (b - a) * t, ground - (ground - top) * (math.sin(math.pi * t) ** .85) - 26 * math.sin(math.pi * t)
    pts = [arc(i / 60) for i in range(61)]
    p.line(pts[:9], W.AMBER, 4)
    p.line(pts[8:47], GLOW, 3)
    p.line(pts[46:], (230, 110, 60), 4)
    for t, words in ((0.0, 'PAD'), (0.14, 'MECO'), (0.5, 'APOGEE'), (0.78, 'ENTRY'), (0.95, 'BURN'), (1.0, 'SITE')):
        x, y = arc(t)
        p.ring(x, y, 6, W.INK, 3)
        p.text(x + (0 if 0.3 < t < 0.7 else -10 if t > 0.7 else 10), y - 18, words, 13, W.INK, 'mm' if 0.3 < t < 0.7 else 'rm' if t > 0.7 else 'lm')
    p.shape([(b - 8, ground - 4), (b + 8, ground - 4), (b, ground + 10)], (228, 80, 220))
    return p


def systems():
    """The rocket from below: seven engines, the tanks feeding them, the steering jets and the heat shield."""
    p, (x0, y0, x1, y1) = screen('sys', 'PROPULSION', ('PROP', 'ENG', 'RCS', 'LIFE', 'POWER'), 'SYSTEMS')
    cx, cy = x0 + (x1 - x0) * 0.62, (y0 + y1) / 2 + 4
    p.ring(cx, cy, 118, (50, 88, 96), 3)
    p.text(cx, cy - 132, 'ENGINES FROM BELOW', 13, W.DIM)
    for i in range(7):
        x, y = (cx, cy) if i == 0 else (cx + 74 * math.cos(math.radians(60 * i + 30)), cy + 74 * math.sin(math.radians(60 * i + 30)))
        r = 30 if i == 0 else 25
        p.d.ellipse([v * W.UP for v in (x - r, y - r, x + r, y + r)], fill=(20, 40, 34), outline=GLOW, width=3 * W.UP)
        p.ring(x, y, r * 0.45, (60, 120, 90), 2)
        p.text(x, y, str(i + 1), 15, W.INK)
    for k, ang in enumerate((45, 135, 225, 315)):         # the steering jets
        x, y = cx + 108 * math.cos(math.radians(ang)), cy + 108 * math.sin(math.radians(ang))
        p.box(x - 7, y - 7, x + 7, y + 7, None, W.AMBER, 2)
    tx = x0 + 30
    for k, (words, colour) in enumerate((('LOX', PALE), ('FUEL', W.AMBER))):
        y = y0 + 34 + k * 132
        p.box(tx, y, tx + 64, y + 108, (14, 24, 28), colour, 3, 14)
        p.text(tx + 32, y + 54, words, 16, colour)
        p.line([(tx + 64, y + 54), (cx - 120, y + 54), (cx - 120, cy), (cx - 30, cy)], colour, 2)
    p.text(tx + 32, y1 - 14, 'TANKS', 12, W.DIM)
    return p


def keypad():
    """The keypad on the box between the seats, with its three green readout lines."""
    p = W.Pen('keypad')
    w, h = p.w, p.h
    p.box(0, 0, w, h, (64, 66, 70))
    p.box(10, 10, w - 10, 96, (8, 12, 10), (30, 32, 34), 3, 4)
    for i, (a, b) in enumerate((('PROG', '64'), ('VERB', '06'), ('NOUN', '63'))):
        p.text(22 + i * 112, 30, a, 13, (60, 150, 84), 'lm')
        p.text(22 + i * 112, 66, b, 34, (92, 240, 130), 'lm')
    keys = (('VERB', 'NOUN', '+', '7', '8', '9', 'CLR'), ('', '', '-', '4', '5', '6', 'PRO'), ('KEY', 'ENTR', '0', '1', '2', '3', 'RSET'))
    kw, kh = (w - 20) / 7, (h - 112) / 3
    for r, row in enumerate(keys):
        for c, words in enumerate(row):
            x, y = 10 + c * kw, 106 + r * kh
            if not words:
                continue
            p.box(x + 3, y + 3, x + kw - 3, y + kh - 3, (30, 31, 34), (110, 112, 116), 2, 5)
            p.text(x + kw / 2, y + kh / 2, words, 22 if len(words) < 2 else 13)
    return p


def overhead():
    """The words on the overhead panel. The switches stand on it, three rows of six (rocket_gauges.OVER_ROWS)."""
    p = W.Pen('over')
    w, h = p.w, p.h
    p.box(0, 0, w, h, (70, 72, 76))
    p.box(6, 6, w - 6, h - 6, None, (40, 41, 44), 4, 10)
    rows = len(G.OVER_ROWS)
    for r, row in enumerate(G.OVER_ROWS):
        y = h * (r + 0.5) / rows
        p.line([(30, y - h / rows / 2 + 10), (w - 30, y - h / rows / 2 + 10)], (48, 49, 52), 2)
        for c, words in enumerate(row):
            x = w * (c + 0.5) / len(row)
            p.text(x, y + 46, words, 20, (240, 240, 232))
            p.text(x, y - 40, 'ON', 13, (200, 200, 190))
            p.box(x - 32, y - 24, x + 32, y + 24, None, (40, 41, 44), 2, 6)
    return p


def placards():
    p = W.Pen('abort')
    p.box(0, 0, p.w, p.h, (220, 180, 20))
    for i in range(-2, 12):
        p.shape([(i * 36, p.h), (i * 36 + 18, p.h), (i * 36 + 18 + p.h, 0), (i * 36 + p.h, 0)], (24, 24, 24))
    p.box(60, 18, p.w - 60, p.h - 18, (200, 30, 24), (24, 24, 24), 4, 6)
    p.text(p.w / 2, p.h / 2, 'ABORT', 40, (250, 248, 240))
    yield p
    p = W.Pen('hatch')
    p.box(0, 0, p.w, p.h, (30, 30, 32), (200, 200, 190), 3, 8)
    p.text(p.w / 2, 34, 'CREW HATCH', 30)
    p.text(p.w / 2, 72, 'EQUAL PRESSURE BEFORE OPENING', 16, W.AMBER)
    yield p
    p = W.Pen('crew')
    p.box(0, 0, p.w, p.h, (30, 30, 32), (200, 200, 190), 3, 8)
    p.text(p.w / 2, 34, 'EF-4', 30)
    p.text(p.w / 2, 72, 'CREW 2   MADMERICK EARTH FREIGHT', 16, W.DIM)
    yield p


def cockpit():
    yield trajectory()
    yield systems()
    yield keypad()
    yield overhead()
    yield from placards()


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    target.mkdir(parents=True, exist_ok=True)
    sheet = Image.new('RGB', (G.DIAL_SIZE, G.DIAL_SIZE), W.FACE)
    for pen in pictures():
        pen.onto(sheet)
    sheet.save(target / NAME, compress_level=9)
    print(f'{NAME}: {sheet.size[0]} px, {(target / NAME).stat().st_size // 1024} KB')
