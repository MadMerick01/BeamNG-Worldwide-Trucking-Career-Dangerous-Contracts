#!/usr/bin/env python3
"""Draws the pictures on the EF-5 Kelpie's bridge screens (docs/KELPIE.md): radar, chart, engines, conning, the alarm
panel, and the controls card over the helm. Plain Python, no libraries: build_kelpie.py and make_kelpie_jbeam.py both call write_all().

    python tools/blender/kelpie_screens.py [folder]
"""
import math
import struct
import sys
import zlib
from pathlib import Path

W, H = 512, 352
SCREENS = ('radar', 'chart', 'engines', 'conning', 'alarms', 'keys')
SIZES = {'keys': (768, 240)}

# A 5 by 7 pixel font for the controls card: each letter is 7 rows of 5 bits, the top row first.
FONT = {
    'A': '01110 10001 10001 11111 10001 10001 10001', 'B': '11110 10001 10001 11110 10001 10001 11110',
    'C': '01110 10001 10000 10000 10000 10001 01110', 'D': '11110 10001 10001 10001 10001 10001 11110',
    'E': '11111 10000 10000 11110 10000 10000 11111', 'F': '11111 10000 10000 11110 10000 10000 10000',
    'G': '01110 10001 10000 10111 10001 10001 01111', 'H': '10001 10001 10001 11111 10001 10001 10001',
    'I': '01110 00100 00100 00100 00100 00100 01110', 'J': '00111 00010 00010 00010 00010 10010 01100',
    'K': '10001 10010 10100 11000 10100 10010 10001', 'L': '10000 10000 10000 10000 10000 10000 11111',
    'M': '10001 11011 10101 10101 10001 10001 10001', 'N': '10001 11001 10101 10011 10001 10001 10001',
    'O': '01110 10001 10001 10001 10001 10001 01110', 'P': '11110 10001 10001 11110 10000 10000 10000',
    'Q': '01110 10001 10001 10001 10101 10010 01101', 'R': '11110 10001 10001 11110 10100 10010 10001',
    'S': '01111 10000 10000 01110 00001 00001 11110', 'T': '11111 00100 00100 00100 00100 00100 00100',
    'U': '10001 10001 10001 10001 10001 10001 01110', 'V': '10001 10001 10001 10001 10001 01010 00100',
    'W': '10001 10001 10001 10101 10101 10101 01010', 'X': '10001 10001 01010 00100 01010 10001 10001',
    'Y': '10001 10001 01010 00100 00100 00100 00100', 'Z': '11111 00001 00010 00100 01000 10000 11111',
    '0': '01110 10001 10011 10101 11001 10001 01110', '1': '00100 01100 00100 00100 00100 00100 01110',
    '2': '01110 10001 00001 00010 00100 01000 11111', '3': '11110 00001 00001 01110 00001 00001 11110',
    '4': '00010 00110 01010 10010 11111 00010 00010', '5': '11111 10000 11110 00001 00001 10001 01110',
    '6': '00110 01000 10000 11110 10001 10001 01110', '7': '11111 00001 00010 00100 01000 01000 01000',
    '8': '01110 10001 10001 01110 10001 10001 01110', '9': '01110 10001 10001 01111 00001 00010 01100',
    '/': '00001 00010 00010 00100 01000 01000 10000', '<': '00010 00100 01000 10000 01000 00100 00010',
    ':': '00000 01100 01100 00000 01100 01100 00000', '-': '00000 00000 00000 11111 00000 00000 00000',
    '.': '00000 00000 00000 00000 00000 01100 01100', ',': '00000 00000 00000 00000 01100 00100 01000',
    ' ': '00000 00000 00000 00000 00000 00000 00000',
}
# The controls card (efKelpieDrive.lua's keys): what MadMerick asked for in the wheelhouse, 28 Dec.
KEYS = (('W', 'JETS AHEAD'), ('S', 'SLOW, ASTERN'), ('A D', 'STEER'), ('O', 'BOW RAMP < 11 KM/H'),
        ('K', 'AUTOPILOT'), ('U', 'WALK THE DECK'), ('C', 'CAMERA VIEWS'), ('', 'STEER TO CANCEL'))


class Canvas:
    def __init__(self, w=W, h=H, rgb=(0, 0, 0)):
        self.w, self.h = w, h
        self.px = [list(rgb) for _ in range(w * h)]

    def dot(self, x, y, rgb, a=1.0):
        x, y = int(x), int(y)
        if 0 <= x < self.w and 0 <= y < self.h:
            p = self.px[y * self.w + x]
            for i in range(3):
                p[i] = p[i] + (rgb[i] - p[i]) * a

    def rect(self, x0, y0, x1, y1, rgb, a=1.0):
        for y in range(max(0, int(y0)), min(self.h, int(y1))):
            for x in range(max(0, int(x0)), min(self.w, int(x1))):
                self.dot(x, y, rgb, a)

    def frame(self, x0, y0, x1, y1, rgb, t=2):
        self.rect(x0, y0, x1, y0 + t, rgb)
        self.rect(x0, y1 - t, x1, y1, rgb)
        self.rect(x0, y0, x0 + t, y1, rgb)
        self.rect(x1 - t, y0, x1, y1, rgb)

    def ring(self, cx, cy, r, rgb, t=1.5, a=1.0, a0=0.0, a1=360.0):
        for y in range(int(cy - r - t - 1), int(cy + r + t + 2)):
            for x in range(int(cx - r - t - 1), int(cx + r + t + 2)):
                d = math.hypot(x - cx, y - cy)
                if abs(d - r) <= t / 2:
                    ang = math.degrees(math.atan2(y - cy, x - cx)) % 360
                    if a0 <= ang <= a1 or (a1 > 360 and ang <= a1 - 360):
                        self.dot(x, y, rgb, a)

    def disc(self, cx, cy, r, rgb, a=1.0):
        for y in range(int(cy - r - 1), int(cy + r + 2)):
            for x in range(int(cx - r - 1), int(cx + r + 2)):
                if math.hypot(x - cx, y - cy) <= r:
                    self.dot(x, y, rgb, a)

    def line(self, x0, y0, x1, y1, rgb, t=1.5, a=1.0):
        n = int(max(abs(x1 - x0), abs(y1 - y0)) * 2) + 1
        for i in range(n + 1):
            x, y = x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n
            if t <= 1.5:
                self.dot(x, y, rgb, a)
            else:
                self.rect(x - t / 2, y - t / 2, x + t / 2, y + t / 2, rgb, a)

    def poly(self, pts, rgb, a=1.0):
        ys = [p[1] for p in pts]
        for y in range(max(0, int(min(ys))), min(self.h, int(max(ys)) + 1)):
            xs = []
            for (xa, ya), (xb, yb) in zip(pts, pts[1:] + pts[:1]):
                if (ya <= y < yb) or (yb <= y < ya):
                    xs.append(xa + (y - ya) * (xb - xa) / (yb - ya))
            xs.sort()
            for xa, xb in zip(xs[::2], xs[1::2]):
                for x in range(int(xa), int(xb) + 1):
                    self.dot(x, y, rgb, a)

    def digits(self, text, x, y, size, rgb):
        """Seven-segment digits (and '.', '-', ' '), size = digit height in pixels."""
        segs = {'0': 'abcdef', '1': 'bc', '2': 'abged', '3': 'abgcd', '4': 'fgbc', '5': 'afgcd', '6': 'afgedc', '7': 'abc',
                '8': 'abcdefg', '9': 'abcdfg', '-': 'g', ' ': ''}
        w, t = size * 0.5, max(2, size * 0.12)
        for ch in text:
            if ch == '.':
                self.rect(x, y + size - t, x + t, y + size, rgb)
                x += t * 2
                continue
            on = segs.get(ch, '')
            h2 = size / 2
            parts = {'a': (x, y, x + w, y + t), 'g': (x, y + h2 - t / 2, x + w, y + h2 + t / 2), 'd': (x, y + size - t, x + w, y + size),
                     'f': (x, y, x + t, y + h2), 'b': (x + w - t, y, x + w, y + h2), 'e': (x, y + h2, x + t, y + size),
                     'c': (x + w - t, y + h2, x + w, y + size)}
            for s in on:
                self.rect(*parts[s], rgb)
            x += w + size * 0.25

    def text(self, x, y, n, rgb, h=6):
        """A row of n short dashes standing in for small words."""
        for i in range(n):
            self.rect(x + i * (h * 1.6), y, x + i * (h * 1.6) + h * (1.0 + (i * 7 % 3) * 0.2), y + h * 0.6, rgb)

    def words(self, text, x, y, scale, rgb):
        """Capital letters in FONT, scale pixels to a font pixel; returns where the next letter would go."""
        for ch in text.upper():
            rows = FONT.get(ch, FONT[' ']).split()
            for r, bits in enumerate(rows):
                for c, bit in enumerate(bits):
                    if bit == '1':
                        self.rect(x + c * scale, y + r * scale, x + (c + 1) * scale, y + (r + 1) * scale, rgb)
            x += 6 * scale
        return x

    def png(self, path):
        raw = b''.join(b'\x00' + bytes(max(0, min(255, int(c))) for p in self.px[y * self.w:(y + 1) * self.w] for c in p)
                       for y in range(self.h))

        def chunk(kind, data):
            return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff)
        Path(path).write_bytes(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', self.w, self.h, 8, 2, 0, 0, 0))
                               + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))


def side_panel(c, x0, rgb_bg, rgb_text, rows=9):
    c.rect(x0, 0, W, H, rgb_bg)
    c.rect(x0, 0, x0 + 2, H, (70, 80, 90))
    for i in range(rows):
        y = 14 + i * 36
        c.text(x0 + 10, y, 4, rgb_text, 6)
        c.digits(f'{(i * 37 + 12) % 360:03d}.{i % 10}', x0 + 10, y + 10, 16, (230, 230, 210))


def radar():
    c = Canvas(rgb=(4, 10, 6))
    cx, cy, r = 176, 176, 160
    for y in range(H):
        for x in range(352):
            d = math.hypot(x - cx, y - cy)
            if d <= r:
                ang = (math.degrees(math.atan2(y - cy, x - cx)) + 90) % 360
                fade = max(0.0, 1 - ((60 - ang) % 360) / 110)          # the sweep's afterglow
                c.dot(x, y, (6, 40 + 60 * fade, 14 + 20 * fade))
    land = [[(30, 60), (90, 30), (150, 50), (130, 110), (70, 120), (40, 100)],
            [(240, 210), (300, 190), (330, 250), (300, 320), (250, 300)],
            [(60, 250), (100, 240), (120, 280), (80, 300)]]
    for pts in land:
        c.poly(pts, (200, 190, 60), 0.75)
    for k in range(1, 5):
        c.ring(cx, cy, r * k / 4, (60, 160, 80), 1.2, 0.8)
    c.ring(cx, cy, r, (120, 220, 140), 2.5)
    for a in range(0, 360, 10):
        q = math.radians(a)
        c.line(cx + math.cos(q) * (r - (8 if a % 30 == 0 else 4)), cy + math.sin(q) * (r - (8 if a % 30 == 0 else 4)),
               cx + math.cos(q) * r, cy + math.sin(q) * r, (140, 230, 150))
    c.line(cx, cy, cx, cy - r, (230, 240, 230), 1.5)                   # heading line
    q = math.radians(60 - 90)
    c.line(cx, cy, cx + math.cos(q) * r, cy + math.sin(q) * r, (170, 255, 180), 2.5)
    for x, y in ((210, 120), (120, 200), (260, 150), (150, 90)):     # echoes of other boats, with their wakes
        c.disc(x, y, 4, (255, 220, 80))
        c.line(x, y, x - 12, y + 14, (255, 220, 80), 1.5, 0.6)
    c.ring(210, 120, 10, (120, 220, 255), 1.5)
    side_panel(c, 352, (10, 16, 14), (90, 200, 120))
    return c


def chart():
    c = Canvas(rgb=(150, 190, 225))
    for y in range(H):
        for x in range(360):
            d = 0.5 + 0.5 * math.sin(x / 40.0 + math.sin(y / 30.0))
            c.dot(x, y, (120 + 50 * d, 170 + 35 * d, 215 + 20 * d))
    land = [[(0, 0), (150, 0), (120, 50), (160, 90), (90, 120), (30, 90), (0, 110)],
            [(260, 352), (240, 280), (290, 230), (360, 250), (360, 352)],
            [(200, 120), (240, 110), (250, 150), (215, 160)]]
    for pts in land:
        c.poly([(x + 6, y + 6) for x, y in pts], (205, 195, 150))      # shallows round the land
        c.poly(pts, (225, 205, 140))
    for k in range(6):                                                 # depth soundings
        c.digits(str(10 + k * 7), 60 + k * 47, 170 + (k % 3) * 40, 9, (40, 60, 90))
    route = [(40, 320), (110, 230), (170, 190), (250, 190), (330, 90)]
    for a, b in zip(route, route[1:]):
        c.line(*a, *b, (200, 30, 160), 3)
    for p in route:
        c.ring(*p, 7, (200, 30, 160), 2)
    c.poly([(170, 175), (178, 200), (162, 200)], (30, 30, 30))          # own ship
    c.line(170, 175, 170, 130, (30, 30, 30), 2)
    for x, y in ((150, 60), (300, 210)):                               # buoys
        c.disc(x, y, 5, (230, 40, 30))
        c.disc(x + 18, y + 6, 5, (40, 170, 60))
    side_panel(c, 360, (24, 30, 40), (180, 200, 230))
    return c


def engines():
    c = Canvas(rgb=(14, 16, 20))
    c.rect(0, 0, W, 24, (30, 34, 42))
    c.text(10, 9, 10, (200, 210, 220), 7)
    for k, cx in enumerate((128, 384)):
        cy, r = 150, 95
        c.ring(cx, cy, r, (70, 76, 86), 10, 1, 135, 405)
        c.ring(cx, cy, r, (40, 200, 90), 10, 1, 135, 135 + 270 * 0.72)
        c.ring(cx, cy, r, (220, 60, 40), 10, 1, 135 + 270 * 0.9, 405)
        for t in range(11):
            q = math.radians(135 + 27 * t)
            c.line(cx + math.cos(q) * (r - 16), cy + math.sin(q) * (r - 16), cx + math.cos(q) * (r - 6), cy + math.sin(q) * (r - 6), (220, 220, 220), 2)
        q = math.radians(135 + 270 * 0.72)
        c.line(cx, cy, cx + math.cos(q) * (r - 20), cy + math.sin(q) * (r - 20), (255, 200, 60), 4)
        c.disc(cx, cy, 8, (200, 200, 200))
        c.digits('1680' if k == 0 else '1675', cx - 44, cy + 34, 26, (240, 240, 230))
        for i in range(4):                                             # temperatures and pressures as bars
            x0 = cx - 100 + i * 52
            c.rect(x0, 270, x0 + 30, 340, (40, 44, 52))
            h = (0.45 + 0.13 * ((i + k) % 4)) * 70
            c.rect(x0, 340 - h, x0 + 30, 340, (60, 170, 230) if i % 2 else (90, 210, 110))
    c.rect(254, 30, 258, H, (40, 44, 52))
    return c


def conning():
    c = Canvas(rgb=(8, 12, 18))
    c.rect(0, 0, W, 28, (24, 30, 40))
    c.text(10, 10, 12, (190, 200, 220), 7)
    c.digits('186', 30, 60, 90, (250, 250, 240))                        # speed
    c.text(30, 165, 3, (120, 200, 255), 8)
    c.digits('072', 300, 60, 60, (120, 220, 255))                       # heading
    c.text(300, 132, 3, (120, 200, 255), 8)
    for k, cx in enumerate((110, 400)):                                # the two jets: nozzle angle and push
        cy = 270
        c.ring(cx, cy, 60, (70, 80, 95), 3, 1, 180, 360)
        q = math.radians(270 + (12 if k else 8))
        c.line(cx, cy, cx + math.cos(q) * 55, cy + math.sin(q) * 55, (255, 190, 40), 5)
        c.rect(cx - 70, cy + 20, cx + 70, cy + 36, (40, 46, 56))
        c.rect(cx - 70, cy + 20, cx + 40, cy + 36, (60, 200, 110))
    c.ring(256, 280, 40, (90, 100, 120), 2)                             # rate of turn
    c.line(256, 280, 280, 250, (255, 255, 255), 3)
    return c


def alarms():
    c = Canvas(rgb=(18, 20, 24))
    colours = [(40, 160, 70), (40, 160, 70), (40, 160, 70), (210, 160, 30), (40, 160, 70), (40, 120, 200)]
    for row in range(4):
        for col in range(6):
            x0, y0 = 12 + col * 83, 14 + row * 84
            rgb = colours[(row * 6 + col) % 6] if (row * 6 + col) % 7 else (70, 74, 82)
            c.rect(x0, y0, x0 + 74, y0 + 72, (34, 38, 44))
            c.rect(x0 + 6, y0 + 6, x0 + 68, y0 + 40, rgb)
            c.text(x0 + 8, y0 + 50, 4, (200, 205, 210), 6)
    return c


def keys():
    w, h = SIZES['keys']
    c = Canvas(w, h, (14, 18, 24))
    c.frame(3, 3, w - 3, h - 3, (60, 150, 200), 3)
    c.words('KELPIE CONTROLS', 18, 14, 3, (120, 200, 240))
    c.rect(18, 42, w - 18, 44, (60, 90, 110))
    for i, (key, what) in enumerate(KEYS):
        x0, y0 = 18 + (i // 4) * (w // 2), 56 + (i % 4) * 44
        if key:
            right = c.words(key, x0 + 6, y0 + 4, 3, (255, 200, 60))
            c.frame(x0, y0, max(right - 3, x0 + 30), y0 + 31, (255, 200, 60), 2)
        c.words(what, x0 + 84, y0 + 6, 3, (225, 232, 238))
    return c


def write_all(folder):
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    out = {}
    for name in SCREENS:
        path = folder / f'efk_screen_{name}.png'
        globals()[name]().png(path)
        out[name] = path
    return out


if __name__ == '__main__':
    print(write_all(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parents[2] / 'mod' / 'earth_freight' / 'vehicles' / 'ef_kelpie' / 'textures'))
