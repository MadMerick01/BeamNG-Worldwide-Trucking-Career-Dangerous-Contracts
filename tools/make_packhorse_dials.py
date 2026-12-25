#!/usr/bin/env python3
"""Draws the EF-2 Packhorse's instrument picture for MadMerick's helicopter: dial faces, screens, warning lights and
switch labels, laid out by tools/blender/lifter_layout.py.

    python tools/make_packhorse_dials.py [out_dir]

Needs Pillow and the Liberation fonts. The scales match the needles in tools/blender/lifter_gauges.py.
"""
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools' / 'blender'))
import lifter_layout as L  # noqa: E402

OUT = ROOT / 'mod' / 'earth_freight' / 'vehicles' / 'ef_packhorse' / 'textures'
FONTS = '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf'
UP = 2                                  # drawn twice as big, then shrunk for smooth edges
INK, DIM, FACE = (236, 236, 226), (150, 152, 150), (13, 14, 16)
GREEN, AMBER, RED = (58, 190, 92), (245, 170, 30), (226, 44, 34)
COLOURS = {'green': GREEN, 'amber': AMBER, 'red': RED}


def font(size):
    return ImageFont.truetype(FONTS, round(size * UP))


class Pen:
    """Draws on one picture's own patch, in its pixels from the top left."""

    def __init__(self, name):
        self.name = name
        _x, _y, self.w, self.h = L.PLACES[name]
        self.img = Image.new('RGB', (self.w * UP, self.h * UP), FACE)
        self.d = ImageDraw.Draw(self.img)

    def line(self, pts, colour, width):
        self.d.line([(x * UP, y * UP) for x, y in pts], fill=colour, width=round(width * UP), joint='curve')

    def shape(self, pts, colour):
        self.d.polygon([(x * UP, y * UP) for x, y in pts], fill=colour)

    def box(self, x0, y0, x1, y1, colour=None, outline=None, width=2, round_=0):
        self.d.rounded_rectangle([v * UP for v in (x0, y0, x1, y1)], round_ * UP, fill=colour, outline=outline, width=round(width * UP))

    def ring(self, x, y, r, colour, width):
        self.d.ellipse([v * UP for v in (x - r, y - r, x + r, y + r)], outline=colour, width=round(width * UP))

    def text(self, x, y, words, size, colour=INK, anchor='mm'):
        self.d.text((x * UP, y * UP), words, font=font(size), fill=colour, anchor=anchor)

    def onto(self, sheet):
        x, y, w, h = L.PLACES[self.name]
        sheet.paste(self.img.resize((w, h), Image.LANCZOS), (x, y))


def at(angle, r, c=200):
    """A point r from a dial's middle, at an angle clockwise from the top."""
    return c + math.sin(math.radians(angle)) * r, c - math.cos(math.radians(angle)) * r


def dial(name, title, unit, top, big, small, zero=-135, sweep=270, low=0, bands=(), numbers=None, turn=False):
    """A round face: from low to top over sweep degrees, a number every big, a mark every small, coloured bands (from,
    to, colour) round the rim. turn = the scale goes all the way round, so its end is its start."""
    p = Pen(name)
    def angle(v):
        return zero + (v - low) / (top - low) * sweep
    p.ring(200, 200, 199, (44, 46, 50), 5)
    for a, b, colour in bands:
        p.d.arc([v * UP for v in (12, 12, 388, 388)], angle(a) - 90, angle(b) - 90, fill=COLOURS[colour], width=15 * UP)
    count = round((top - low) / small)
    for i in range(count + (0 if turn else 1)):
        v = low + i * small
        main = abs(v / big - round(v / big)) < 1e-6
        p.line([at(angle(v), 186), at(angle(v), 152 if main else 168)], INK if main else DIM, 6 if main else 3)
        if main:
            words = numbers(v) if numbers else f'{v:g}'
            x, y = at(angle(v), 122)
            p.text(x, y, words, 38 if len(words) < 3 else 31)
    p.text(200, 244 if name == 'climb' else 268 if not turn else 262, title, 25)
    if unit:
        p.text(200, 270 if name == 'climb' else 296 if not turn else 288, unit, 19, DIM)
    return p


def dials():
    compass = {0: 'N', 90: 'E', 180: 'S', 270: 'W'}
    yield dial('speed', 'SPEED', 'KM/H', 300, 50, 10, bands=((0, 220, 'green'), (220, 270, 'amber'), (270, 300, 'red')))
    yield dial('rpm', 'ROTOR', 'RPM', 300, 50, 10, bands=((0, 200, 'red'), (200, 225, 'amber'), (225, 255, 'green'), (255, 300, 'red')))
    alt = dial('alt', 'ALT', '100 M', 10, 1, 0.2, 0, 360, turn=True)
    yield alt
    yield dial('heading', 'HEADING', '', 360, 30, 10, 0, 360, turn=True, numbers=lambda v: compass.get(v, f'{v / 10:g}'))
    yield dial('climb', 'CLIMB', 'M/S', 15, 5, 1, -225, 270, -15, numbers=lambda v: f'{abs(v):g}', bands=((-15, -8, 'amber'),))
    yield dial('power', 'POWER', 'x100 KW', 50, 10, 2, bands=((0, 40, 'green'), (40, 46, 'amber'), (46, 50, 'red')))
    yield dial('lift', 'LIFT', '%', 100, 20, 5, bands=((0, 85, 'green'), (85, 100, 'amber')))
    yield dial('oil_p', 'OIL', 'BAR', 10, 2, 0.5, bands=((0, 2, 'red'), (4, 8, 'green'), (9, 10, 'red')))
    yield dial('oil_t', 'OIL', '°C', 150, 50, 10, bands=((0, 30, 'amber'), (30, 110, 'green'), (130, 150, 'red')))
    yield dial('egt', 'EGT', 'x100 °C', 10, 2, 0.5, bands=((1, 7.5, 'green'), (7.5, 9, 'amber'), (9, 10, 'red')))
    yield dial('hyd', 'HYD', 'BAR', 300, 100, 20, bands=((0, 120, 'red'), (170, 240, 'green'), (270, 300, 'red')))
    yield dial('volts', 'VOLTS', 'DC', 40, 10, 2, bands=((0, 18, 'amber'), (22, 30, 'green'), (32, 40, 'red')))
    yield dial('fuel', 'FUEL', '', 4, 1, 0.25, bands=((0, 0.5, 'red'),), numbers=lambda v: ('E', '¼', '½', '¾', 'F')[round(v)])
    yield dial('turbine', 'TURB', '%', 100, 20, 5, bands=((0, 90, 'green'), (90, 100, 'red')))
    yield dial('clock', 'EF-2', '', 12, 3, 0.2, 0, 360, turn=True, numbers=lambda v: f'{v or 12:g}')


def ball():
    """The artificial horizon: sky over earth, pitch ladder and the roll marks round the top."""
    p = Pen('ball')
    c = 220
    for y in range(440):                                    # paler towards the horizon
        t = abs(y - c) / c
        a, b = (((118, 182, 232), (24, 92, 176)) if y < c else ((150, 98, 52), (78, 46, 22)))
        p.d.rectangle((0, y * UP, 440 * UP, y * UP + UP), fill=tuple(round(m + (n - m) * t) for m, n in zip(a, b)))
    p.line([(0, c), (440, c)], INK, 5)
    for k in range(1, 5):
        for s in (1, -1):
            y, half = c + s * k * 32, 58 if k % 2 == 0 else 30
            p.line([(c - half, y), (c + half, y)], INK, 3.5)
            if k % 2 == 0:
                for e in (1, -1):
                    p.text(c + e * (half + 20), y, str(k * 5), 19)
    for a in (-60, -45, -30, -20, -10, 0, 10, 20, 30, 45, 60):
        p.line([at(a, 218, c), at(a, 188 if a % 30 == 0 else 200, c)], INK, 5 if a % 30 == 0 else 3)
    for x in (60, 130, 310, 380):                           # field lines running to the horizon
        p.line([(c + (x - c) * 0.35, c + 4), (c + (x - c) * 1.5, 440)], (120, 76, 40), 2)
    return p


def map_page():
    p = Pen('map')
    w, h = p.w, p.h
    p.box(0, 0, w, h, (20, 38, 30))
    for x, y, a, b, colour in ((30, 70, 150, 90, (26, 54, 36)), (330, 60, 170, 130, (25, 50, 38)), (40, 370, 190, 140, (28, 56, 36)), (330, 360, 170, 90, (30, 52, 34))):
        p.shape([(x, y), (x + a, y + 14), (x + a - 18, y + b), (x + 12, y + b - 10)], colour)
    p.shape([(0, 300), (90, 285), (190, 330), (300, 318), (400, 260), (w, 250), (w, 276), (408, 288), (306, 346), (186, 358), (86, 312), (0, 328)], (28, 78, 128))
    for i in range(1, 6):
        p.line([(i * w / 6, 0), (i * w / 6, h)], (34, 60, 48), 1)
        p.line([(0, i * h / 6), (w, i * h / 6)], (34, 60, 48), 1)
    for pts, width in (([(0, 470), (120, 420), (250, 286), (380, 180), (w, 110)], 7), ([(180, 0), (250, 286), (290, h)], 5), ([(0, 170), (140, 190), (250, 286)], 3)):
        p.line(pts, (228, 214, 150), width)
    p.line([(262, 420), (250, 286), (390, 120)], (228, 80, 220), 4)
    for x, y, name in ((140, 190, 'MILLBROOK'), (388, 176, 'HARLOW'), (120, 420, 'PORT EDEN')):
        p.box(x - 7, y - 7, x + 7, y + 7, INK)
        p.text(x + 14, y - 16, name, 17, INK, 'lm')
    p.ring(390, 120, 13, (228, 80, 220), 4)
    p.text(408, 104, 'DROP', 18, (240, 130, 235), 'lm')
    for r in (90, 180):
        p.ring(262, 420, r, (110, 150, 130), 2)
    p.shape([(262, 396), (280, 440), (262, 429), (244, 440)], AMBER)
    p.box(0, 0, w, 36, (8, 12, 12))
    p.text(12, 18, 'MAP', 22, GREEN, 'lm')
    p.text(w - 12, 18, 'RNG 10 KM', 20, INK, 'rm')
    p.box(0, h - 34, w, h, (8, 12, 12))
    for i, t in enumerate(('ZOOM+', 'ZOOM-', 'ROUTE', 'TOWNS', 'MENU')):
        p.text(w * (i + 0.5) / 5, h - 17, t, 17, DIM)
    return p


def systems_page():
    """The helicopter from above with its two rotors, engines, tanks and hook. Only things that never change, so the
    page is never wrong."""
    p = Pen('systems')
    w, h = p.w, p.h
    p.box(0, 0, w, h, (7, 10, 13))
    x = 260
    for y in (170, 398):
        p.ring(x, y, 118, (50, 88, 96), 3)
        for k in range(3):
            a = k * 120 + (0 if y < 200 else 60)
            p.line([(x, y), (x + at(a, 118, 0)[0], y + at(a, 118, 0)[1])], (78, 126, 134), 5)
    p.shape([(x - 20, 82), (x + 20, 82), (x + 34, 110), (x + 34, 440), (x + 26, 466), (x - 26, 466), (x - 34, 440), (x - 34, 110)], (24, 34, 40))
    p.line([(x - 20, 82), (x + 20, 82), (x + 34, 110), (x + 34, 440), (x + 26, 466), (x - 26, 466), (x - 34, 440), (x - 34, 110), (x - 20, 82)], GREEN, 3)
    p.line([(x, 170), (x, 398)], AMBER, 5)
    for y in (170, 398):
        p.ring(x, y, 11, AMBER, 5)
    for s in (1, -1):
        p.box(x + s * 52 - 13, 350, x + s * 52 + 13, 430, (24, 34, 40), GREEN, 3, 6)
        p.box(x + s * 52 - 12, 240, x + s * 52 + 12, 330, (18, 48, 30), GREEN, 2, 4)
        p.line([(x + s * 52, 350), (x + s * 52, 330)], GREEN, 3)
    p.ring(x, 284, 9, INK, 4)
    for tx, ty, words, to in ((66, 285, 'TANK L', (195, 285)), (456, 285, 'TANK R', (325, 285)), (66, 430, 'ENG 1', (195, 400)),
                              (456, 430, 'ENG 2', (325, 400)), (66, 120, 'GEARBOX', (249, 168)), (456, 120, 'SHAFT', (264, 210))):
        p.line([(tx + (44 if tx < x else -44), ty), to], (70, 84, 90), 2)
        p.text(tx, ty, words, 19)
    p.text(x + 18, 284, 'HOOK', 14, DIM, 'lm')
    p.box(0, 0, w, 36, (12, 18, 22))
    p.text(12, 18, 'SYSTEMS', 22, GREEN, 'lm')
    p.text(w - 12, 18, 'EF-2 PACKHORSE', 18, INK, 'rm')
    p.box(0, h - 34, w, h, (12, 18, 22))
    for i, t in enumerate(('ENG', 'FUEL', 'HYD', 'ELEC', 'SLING')):
        p.text(w * (i + 0.5) / 5, h - 17, t, 17, GREEN if i == 0 else DIM)
    return p


def papers():
    p = Pen('radio')
    p.box(0, 0, p.w, p.h, (4, 14, 9))
    for i, (a, b) in enumerate((('COM 1', '122.80'), ('COM 2', '126.70'), ('NAV', '113.40'), ('XPDR', '1200'))):
        p.text(14, 27 + i * 48, a, 25, (60, 150, 84), 'lm')
        p.text(p.w - 14, 27 + i * 48, b, 38, (92, 240, 130), 'rm')
    yield p
    p = Pen('checklist')
    p.box(0, 0, p.w, p.h, (226, 222, 206))
    p.box(0, 0, p.w, 40, (196, 84, 26))
    p.text(p.w / 2, 20, 'BEFORE TAKE-OFF', 18, (250, 248, 240))
    for i, t in enumerate(('Doors ....... SHUT', 'Ramp ......... UP', 'Fuel ........ CHECK', 'Rotors ...... 240 RPM', 'Oil ......... GREEN', 'Assists ..... SET', 'Load ........ TIED', 'Lift ........ SLOW')):
        p.box(12, 55 + i * 32, 26, 69 + i * 32, None, (60, 60, 58), 2)
        p.text(36, 62 + i * 32, t, 15, (34, 34, 36), 'lm')
    yield p
    p = Pen('chart')
    p.box(0, 0, p.w, p.h, (222, 216, 190))
    for i in range(7):
        r = 26 + i * 17
        p.line([(96 + math.cos(k / 8) * r * 1.3 + math.sin(k / 3) * 7, 100 + math.sin(k / 8) * r) for k in range(51)], (176, 146, 104), 1.5)
    p.line([(0, 200), (90, 176), (160, 190), (290, 130)], (82, 132, 178), 6)
    p.line([(10, 20), (120, 90), (210, 110), (280, 210)], (190, 60, 46), 3)
    p.line([(30, 210), (250, 30)], (40, 40, 44), 2)
    for x in (97, 193):                                     # the folds
        p.line([(x, 0), (x, p.h)], (196, 190, 166), 2)
    yield p
    p = Pen('placard')
    p.box(0, 0, p.w, p.h, (18, 18, 20), (150, 150, 146), 3, 8)
    p.text(p.w / 2, 34, 'EF-2 PACKHORSE', 32)
    p.text(p.w / 2, 70, 'MAX TAKE-OFF 18 000 KG', 23, AMBER)
    p.text(p.w / 2, 101, 'MADMERICK EARTH FREIGHT', 20, DIM)
    yield p


def labels():
    for i, (words, colour) in enumerate(L.WARNINGS):
        p = Pen(f'warn{i}')
        lit = colour == 'green'                             # the green ones are lit; warnings stay dark
        rgb = COLOURS[colour]
        p.box(0, 0, p.w, p.h, tuple(round(c * (0.75 if lit else 0.13)) for c in rgb))
        p.text(p.w / 2, p.h / 2, words, 29 if len(words) < 7 else 25, (8, 20, 10) if lit else tuple(round(c * 0.62) for c in rgb))
        yield p
    for i, words in enumerate(L.WORDS):
        p = Pen(f'word{i}')
        p.box(0, 0, p.w, p.h, (24, 25, 27))
        p.text(p.w / 2, p.h / 2, words, 25)
        yield p


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    sheet = Image.new('RGB', (L.DIAL_SIZE, L.DIAL_SIZE), FACE)
    for pen in [*dials(), ball(), map_page(), systems_page(), *papers(), *labels()]:
        pen.onto(sheet)
    sheet.save(target / 'efp_dials.color.png', compress_level=9)
    print(f"efp_dials.color.png: {sheet.size[0]} px, {(target / 'efp_dials.color.png').stat().st_size // 1024} KB")
