#!/usr/bin/env python3
"""Paints the outside of MadMerick's EF-3 Jahash from scratch: panel lines, rivets, dust, soot and wear.

    python tools/make_jahash_textures.py [out_dir]

Needs numpy and Pillow. The colour picture is near white: the game multiplies it by each paint's colour, so orange and
graphite share it. tools/blender/jahash_skin.py says where each part of the aircraft is on it.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / 'tools' / 'blender'), str(ROOT / 'tools')]
import jahash_layout as J  # noqa: E402
import jahash_skin as K  # noqa: E402
import make_packhorse_textures as W  # noqa: E402  the Waler's noise and wear helpers

OUT = ROOT / 'mod' / 'earth_freight' / 'vehicles' / 'ef_jahash' / 'textures'
N, FINE = K.SIZE, 2                     # drawn at twice the size, then shrunk
RIVET = 0.045                           # metres between rivets


class Lines:
    """Grooves and rivets, drawn in metres on a view."""
    def __init__(self):
        self.groove, self.rivet = (Image.new('L', (N * FINE, N * FINE), 0) for _ in range(2))
        self.g, self.r = ImageDraw.Draw(self.groove), ImageDraw.Draw(self.rivet)

    def at(self, view, a, b):
        left, top, _w, _h, a0, b0 = K.VIEWS[view]
        return (left + (a - a0) * K.SCALE) * FINE, (top + (b0 - b) * K.SCALE) * FINE

    def inside(self, view, p):
        left, top, w, h, *_ = K.VIEWS[view]
        return left * FINE <= p[0] < (left + w) * FINE and top * FINE <= p[1] < (top + h) * FINE

    def seam(self, view, a, b, rivets=(-0.022, 0.022), line=True):
        p, q = self.at(view, *a), self.at(view, *b)
        if line:
            self.g.line([p, q], fill=255, width=3)
        long = np.hypot(b[0] - a[0], b[1] - a[1])
        d = np.array([b[0] - a[0], b[1] - a[1]]) / long
        for off in rivets:
            for t in np.arange(RIVET / 2, long, RIVET):
                x, y = self.at(view, a[0] + d[0] * t - d[1] * off, a[1] + d[1] * t + d[0] * off)
                if self.inside(view, (x, y)):
                    self.r.ellipse((x - 1.6, y - 1.6, x + 1.6, y + 1.6), fill=255)

    def hatch(self, view, a, b, w, h):
        """A small service hatch: a line round it and a screw in each corner."""
        x, y = self.at(view, a - w / 2, b + h / 2)
        x1, y1 = self.at(view, a + w / 2, b - h / 2)
        self.g.rounded_rectangle((x, y, x1, y1), radius=8, outline=255, width=3)
        for p in ((x + 8, y + 8), (x1 - 8, y + 8), (x + 8, y1 - 8), (x1 - 8, y1 - 8)):
            self.r.ellipse((p[0] - 2, p[1] - 2, p[0] + 2, p[1] + 2), fill=255)

    def done(self):
        return [np.asarray(i.resize((N, N), Image.BOX)).astype(np.float32) / 255 for i in (self.groove, self.rivet)]


def draw():
    d = Lines()
    # The fuselage: frames across it and stringers along it, on its sides, its back and its belly.
    for y in (-4.22, -3.52, -2.82, -2.48, -2.0, -1.07, 0.02, 1.35, 2.65, 3.42, 4.04, 4.96, 5.7, 6.38):
        side_top = 1.98 if y < -1.8 else 3.0
        d.seam('side', (y, 0.86), (y, side_top))
        for view in ('top', 'under'):
            d.seam(view, (y, -1.0), (y, 1.0))
    for z in (1.08, 2.46):
        d.seam('side', (-1.07, z), (3.6, z), rivets=(0.022,))
    d.seam('side', (-4.6, 1.12), (-1.1, 1.0), rivets=())
    d.seam('side', (3.6, 2.2), (7.0, 2.42), rivets=(0.0,), line=False)
    for x in (-0.55, 0.0, 0.55):
        d.seam('top', (-1.07, x), (6.4, x * 0.3 if x else 0), rivets=(0.0,), line=False)
        d.seam('under', (-3.0, x), (3.7, x), rivets=(0.02,))
    for y, z, w, h in ((-3.15, 1.25, 0.34, 0.2), (0.7, 1.26, 0.3, 0.22), (3.05, 1.45, 0.24, 0.24), (5.3, 2.16, 0.2, 0.12), (5.95, 2.2, 0.18, 0.1)):
        d.hatch('side', y, z, w, h)
    for y in (-3.4, -1.2, 0.5, 2.1):
        d.hatch('under', y, 0.28, 0.26, 0.2)
    # Fins: ribs and a spar.
    for z in (2.55, 2.9, 3.25):
        d.seam('side', (6.15, z), (7.6, z), rivets=(0.0,), line=False)
    d.seam('side', (6.6, 2.4), (6.72, 3.5), rivets=(0.0,), line=False)
    # Wings: ribs and spars, tanks and access plates.
    for view in ('wing_top', 'wing_under'):
        for x in np.arange(1.15, 7.0, 0.42):
            d.seam(view, (x, -0.42), (x, 1.36), rivets=(0.0,), line=False)
        for x in (1.02, 2.9, J.TIP_X, 6.2):
            d.seam(view, (x, -0.5), (x, 1.36))
        for y in (-0.2, 0.45, 0.86):
            d.seam(view, (1.02, y), (7.05, y), rivets=(-0.02, 0.02) if y < 0.8 else (0.0,), line=y < 0.8)
    for x in (1.6, 2.4, 3.5, 5.3, 6.0):
        d.hatch('wing_under', x, 0.13, 0.24, 0.16)
    for view in ('stab_top', 'stab_under'):
        for x in np.arange(-1.7, 1.8, 0.34):
            d.seam(view, (x, 6.2), (x, 7.55), rivets=(0.0,), line=False)
        d.seam(view, (-1.9, 6.62), (1.9, 6.62), rivets=(0.02,))
    return d.done()


def places():
    """Where on the aircraft each pixel is: across and up its view, and which view."""
    a, b = np.zeros((N, N), np.float32), np.zeros((N, N), np.float32)
    which = np.full((N, N), '', dtype='U10')
    for view, (left, top, w, h, a0, b0) in K.VIEWS.items():
        box = np.s_[top:top + h, left:min(N, left + w)]
        shape = a[box].shape
        a[box] = a0 + np.arange(shape[1])[None, :] / K.SCALE
        b[box] = b0 - np.arange(shape[0])[:, None] / K.SCALE
        which[box] = view
    return a, b, which


def paint():
    groove, rivet = draw()
    a, b, which = places()
    broad, fine = W.noise(N, N, 4, 60), W.noise(N, N, 60, 500)
    down, along = W.noise(N, N, 40, 900, (12, 0.6)), W.noise(N, N, 40, 900, (0.6, 12))
    side, belly, wing = which == 'side', which == 'under', np.char.startswith(which, 'wing')
    # Dust and mud: thick at the belly, thrown up behind the wheels, thinning up the sides.
    low = side * np.exp(-np.maximum(b - 0.9, 0) / 0.22) * (a < 4.2)
    splash = side * (W.near(a, 2.6, 0.9) + 0.7 * W.near(a, -2.6, 0.7)) * np.exp(-np.maximum(b - 0.95, 0) / 0.35)
    under = belly * (0.25 + 0.35 * W.near(a, 2.4, 1.2) + 0.3 * W.near(a, -2.4, 0.8))
    mud = np.clip(1 - np.exp(-(low * 0.55 + splash * 0.6 + under) * np.exp(0.5 * broad + 0.3 * fine)), 0, 0.8)
    # The exhausts stain the sides behind them, and oil runs back along the belly.
    soot = side * (a > -2.5) * np.exp(-np.maximum(a + 2.5, 0) / 1.5) * W.near(b, 1.33 - 0.03 * (a + 2.5), 0.09 + 0.045 * np.maximum(a + 2.5, 0))
    oil = belly * (a > -4.4) * np.exp(-np.maximum(a + 4.4, 0) / 2.2) * W.near(b, 0, 0.3) * 0.6
    soot = np.clip((soot * 0.85 + oil) * (0.85 + 0.2 * broad + 0.12 * along), 0, 0.85)
    # Rain draws the dirt down from the seams; the wind draws it back over the wings.
    run = np.clip(W.ramp(np.where(side | wing, down, along), 0.7, 2.6) * 0.3, 0, 0.3)
    edge = wing * W.near(b, -0.53, 0.07) + side * W.near(a, -4.6, 0.2) + (which == 'front') * 0.7
    chips = (W.noise(N, N, 150, 700) + 0.8 * broad) > 4.4 - 1.9 * np.clip(edge, 0, 1)
    fade = 0.5 + 0.5 * np.tanh(broad * 0.5)
    wide = np.asarray(Image.fromarray((groove * 255).astype(np.uint8)).resize((N // 4, N // 4), Image.BOX).resize((N, N), Image.BILINEAR)).astype(np.float32) / 255
    img = np.empty((N, N, 3), np.float32)
    img[:] = 236
    img *= (0.93 + 0.1 * fade)[..., None]
    img = W.mix(img, (150, 138, 122), run + 0.35 * wide)
    img = W.mix(img, (252, 250, 245), W.ramp(along + broad, 3.0, 4.2) * 0.4)
    img = W.mix(img, (128, 110, 92), mud)
    img = W.mix(img, (34, 30, 27), soot)
    img = W.mix(img, (120, 118, 114), chips * 0.8)
    img = W.mix(img, (45, 42, 40), groove * 0.75)
    img = W.mix(img, (150, 145, 138), rivet * 0.45)
    rough = 0.34 + 0.08 * fade + 0.45 * mud + 0.5 * soot + 0.3 * run + 0.25 * chips
    return img, rough, rivet * 0.8 - groove


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    target.mkdir(parents=True, exist_ok=True)
    colour, rough_, height = paint()
    W.save('efj_paint.color.png', colour, target)
    W.save('efj_paint.normal.png', W.normal(height, 0.55), target)
    W.save('efj_paint_rough.data.png', rough_ * 255, target, 1024)
