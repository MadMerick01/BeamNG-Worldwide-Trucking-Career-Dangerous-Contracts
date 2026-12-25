#!/usr/bin/env python3
"""Paints the EF-2 Packhorse's textures from scratch for MadMerick's helicopter: nothing is borrowed.

    python tools/make_packhorse_textures.py [out_dir]

Needs numpy and Pillow, and the Liberation fonts for the stencils. Two pictures cover the whole outside (orange paint
and charcoal paint), laid out by tools/blender/lifter_layout.py; small repeating tiles do the rest. The tiles are near
white: the game multiplies them by each material's colour. The .color, .normal and .data endings tell BeamNG what each
picture is for.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools' / 'blender'))
import lifter_layout as L  # noqa: E402

OUT = ROOT / 'mod' / 'earth_freight' / 'vehicles' / 'ef_packhorse' / 'textures'
FONT = '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf'
ORANGE, CHARCOAL = (232, 101, 28), (50, 51, 54)
rng = np.random.default_rng(2)


def noise(h, w, low, high, stretch=(1, 1)):
    """Smooth noise that repeats, from low to high waves across the picture; a bigger number in stretch (down, across) draws it out that way, to make streaks."""
    fy, fx = np.fft.fftfreq(h) * h * stretch[0], np.fft.rfftfreq(w) * w * stretch[1]
    f = np.hypot(fy[:, None], fx[None, :])
    level = np.where((f >= low) & (f <= high), 1 / np.maximum(f, 1), 0)
    x = np.fft.irfft2(level * np.exp(2j * np.pi * rng.random(level.shape)), (h, w))
    return x / x.std()


def ramp(x, a, b):
    return np.clip((x - a) / (b - a), 0, 1)


def near(x, centre, width):
    return np.exp(-((x - centre) / width) ** 2)


def places():
    """For every pixel of the outside picture: which view it is in, and where on the helicopter (x, y, z)."""
    n = L.SIZE
    x, y, z = (np.zeros((n, n), np.float32) for _ in range(3))
    side = np.zeros((n, n), bool)
    for view in ('left', 'right', 'top', 'front', 'back'):       # front and back lie over the sides' empty corners
        left, top, scale, low, high, width = L.VIEWS[view]
        h, w = int((high - low) * scale), min(int(width * scale), n - left)
        a = np.arange(w)[None, :] / scale
        b = high - np.arange(h)[:, None] / scale
        box = np.s_[top:top + h, left:left + w]
        side[box] = view != 'top'
        if view in ('left', 'right'):
            x[box], y[box], z[box] = (1.7, a + L.Y0, b) if view == 'left' else (-1.7, L.Y1 - a, b)
        elif view == 'top':
            x[box], y[box], z[box] = b, a + L.Y0, 3.3
        else:
            x[box], y[box], z[box] = (a - 2.2, -7.0, b) if view == 'front' else (2.2 - a, 7.4, b)
    return x, y, z, side


def wear():
    """Layers from 0 to 1 over the outside picture: dirt, soot, streaks, chips and scuffs."""
    n = L.SIZE
    x, y, z, side = places()
    broad, fine = noise(n, n, 4, 60), noise(n, n, 60, 500)
    streak = noise(n, n, 40, 900, (12, 0.6))
    # Road dirt: thick at the belly, thrown up behind each wheel, thinning by the stripe.
    low = side * np.exp(-np.maximum(z - 0.55, 0) / 0.42)
    splash = side * (near(y, -3.7, 0.7) + near(y, 5.7, 0.9)) * np.exp(-np.maximum(z - 0.7, 0) / 0.5)
    dirt = np.clip(1 - np.exp(-(low * 0.8 + splash * 0.55) * np.exp(0.45 * broad + 0.25 * fine)) + 0.05 * ramp(broad, 0.3, 2), 0, 0.85)
    # Soot from the exhausts and the engines, over the tail and the back of the tower.
    soot = side * ramp(y, 6.0, 7.5) * near(z, 4.2, 0.55) * 0.75 + (~side) * ramp(y, 5.0, 8.0) * 0.35
    soot = np.clip(soot * (0.85 + 0.2 * broad + 0.08 * fine), 0, 0.8)
    # Rain streaks running down from the roof seam, the window line and the stripe.
    run = np.zeros_like(z)
    for top, long, k in ((2.82, 0.9, 1.0), (1.42, 0.45, 0.7), (3.7, 0.5, 0.6)):
        run = np.maximum(run, side * (z < top) * np.exp(-(top - z) / long) * k)
    run = np.clip(run * ramp(streak, 0.5, 2.4) * 0.45, 0, 0.45)
    # Chips on the leading edges and round the doors, and longer scuffs where people climb and load.
    edges = near(y, -7.0, 0.35) * 1.0 + near(y, -5.98, 0.04) + near(y, -4.86, 0.05) + 0.6 * near(y, -3.85, 0.05) \
        + 0.6 * near(y, -1.85, 0.05) + near(y, 6.95, 0.12) + 0.5 * near(z, 0.9, 0.2) * (y > -5.9) * (y < -4.9)
    chips = (noise(n, n, 150, 700) + 0.8 * broad) > 4.3 - 1.9 * np.clip(edges, 0, 1)
    scuff = ramp(noise(n, n, 30, 900, (0.6, 12)) + noise(n, n, 5, 40), 3.2, 4.4) * 0.35
    fade = 0.5 + 0.5 * np.tanh(broad * 0.5)
    return dirt, soot, run, chips, scuff, fade


def mix(img, colour, amount):
    return img + (np.array(colour, np.float32) - img) * amount[..., None]


def stencil(draw, view, p, words, metres, colour, box=False):
    """Words centred at a point of a view, metres high."""
    scale = L.VIEWS[view][2]
    font = ImageFont.truetype(FONT, max(7, round(metres * scale * 1.35)))
    at = L.pixel(view, p)
    if box:
        a, b, c, d = draw.textbbox(at, words, font=font, anchor='mm', align='center')
        draw.rectangle((a - 4, b - 3, c + 4, d + 3), outline=colour, width=1)
    draw.multiline_text(at, words, font=font, fill=colour, anchor='mm', align='center')


def arrow(draw, view, p, metres, colour, way=1):
    scale = L.VIEWS[view][2] * metres
    x, y = L.pixel(view, p)
    pts = ((-0.5, -0.15), (0.1, -0.15), (0.1, -0.4), (0.5, 0), (0.1, 0.4), (0.1, 0.15), (-0.5, 0.15))
    draw.polygon([(x + way * a * scale, y + b * scale) for a, b in pts], fill=colour)


def decals(img):
    """The small print of a working helicopter, painted under the dirt."""
    picture = Image.fromarray(img.astype(np.uint8))
    d = ImageDraw.Draw(picture)
    white, black = (232, 230, 222), (28, 28, 30)
    for view, s in (('left', 1), ('right', -1)):
        x = 1.7 * s
        stencil(d, view, (x, 5.35, 3.0), 'EF-2 PACKHORSE', 0.13, white)
        stencil(d, view, (x, 5.35, 2.89), 'MADMERICK EARTH FREIGHT', 0.06, white)
        stencil(d, view, (x, 6.35, 3.6), 'DANGER', 0.12, white)
        stencil(d, view, (x, 6.35, 3.46), 'HOT EXHAUST', 0.08, white)
        stencil(d, view, (x, -5.55, 1.17), 'RESCUE', 0.1, black)
        arrow(d, view, (x, -5.08, 1.17), 0.18, black, s)
        stencil(d, view, (x, 4.05, 1.95), 'JET A-1\n3 900 L', 0.07, black)
        stencil(d, view, (x, -1.25, 1.33), 'GROUND POWER 28 V', 0.05, black)
        stencil(d, view, (x, 0.55, 1.33), 'HYDRAULICS', 0.05, black)
        stencil(d, view, (x, -6.45, 1.05), 'TOW HERE', 0.06, black)
        for y in (-4.3, -0.4, 3.0, 6.6):
            stencil(d, view, (x, y, 0.8), 'LIFT', 0.055, black)
        # The company badge on the tower: a globe crossed by a road.
        cx, cy = L.pixel(view, (x, 5.45, 4.02))
        r = 30
        d.ellipse((cx - r, cy - r, cx + r, cy + r), outline=white, width=4)
        d.ellipse((cx - r * 0.45, cy - r, cx + r * 0.45, cy + r), outline=white, width=2)
        for k in (-0.5, 0, 0.5):
            half = r * (1 - k * k) ** 0.5
            d.line((cx - half, cy + k * r, cx + half, cy + k * r), fill=white, width=2)
    for y in (-3.3, 3.2):
        for x in (1.35, -1.35):
            stencil(d, 'top', (x, y, 3.3), 'NO STEP', 0.09, black)
    stencil(d, 'front', (0, -7, 3.1), 'EARTH FREIGHT', 0.13, white)
    return np.asarray(picture).astype(np.float32)


def outside(base, layers, words):
    dirt, soot, run, chips, scuff, fade = layers
    img = np.empty((L.SIZE, L.SIZE, 3), np.float32)
    img[:] = base
    if words:
        img = decals(img)
    img *= (0.93 + 0.12 * fade)[..., None]
    img = mix(img, [min(255, c * 0.75 + 62) for c in base], scuff)
    img = mix(img, (150, 146, 138) if words else (120, 120, 120), chips * 0.75)
    img = mix(img, (66, 48, 34), run)
    img = mix(img, (98, 78, 58), dirt * 0.85)
    return mix(img, (24, 21, 19), soot)


def normal(height, strength):
    """A normal map from a height picture, for lighting the bumps."""
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * strength
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * strength
    n = np.dstack([-dx, dy, np.ones_like(dx)])
    return (n / np.linalg.norm(n, axis=2, keepdims=True) * 127.5 + 127.5)


def tiles():
    """Each tile as (colour, height, bump strength)."""
    n = 512
    y, x = np.mgrid[0:n, 0:n] / n
    grime = noise(n, n, 2, 14)
    speck = noise(n, n, 40, 250)
    # Bare metal: brushed along one way, with smudges.
    brush = noise(n, n, 8, 250, (0.6, 12))
    metal = 0.88 + 0.018 * brush + 0.04 * grime
    # Anti-slip plate: raised lozenges in alternating directions, worn bright on top.
    k = 6
    cx, cy = (x * k) % 1 - 0.5, (y * k) % 1 - 0.5
    turn = np.where((np.floor(x * k) + np.floor(y * k)) % 2 == 0, 1, -1)
    along, over = (cx + turn * cy) * 0.707, (cx - turn * cy) * 0.707
    bump = ramp(1 - np.hypot(along / 0.36, over / 0.1), 0, 0.5)
    plate = 0.74 + 0.2 * bump + 0.05 * grime + 0.02 * speck
    # Worn paint: clean with handling marks and small chips.
    marks = ramp(noise(n, n, 10, 200, (0.6, 8)) + 0.6 * grime, 1.8, 3.6)
    worn = 0.93 + 0.03 * grime - 0.16 * marks - 0.35 * (speck + 0.7 * grime > 4.0)
    grain = 0.88 + 0.05 * speck + 0.05 * grime
    weave = np.sin(2 * np.pi * 24 * x) * np.sin(2 * np.pi * 24 * y)
    cloth = 0.84 + 0.11 * weave + 0.04 * grime
    return {'metal': (metal, brush, 0.045), 'plate': (plate, bump, 2.5), 'worn': (worn, -marks, 0.5),
            'grain': (grain, speck, 0.25), 'cloth': (cloth, weave, 0.9)}


def cracked():
    """Smashed safety glass that still hangs in its frame: clear between white cracks that spread from each knock. It
    repeats every metre."""
    n = 1024
    picture = Image.new('L', (n, n), 0)
    d = ImageDraw.Draw(picture)
    for cx, cy, size in ((0.3, 0.35, 0.5), (0.78, 0.7, 0.42), (0.12, 0.85, 0.3)):
        rays = np.sort(rng.uniform(0, 2 * np.pi, 22))
        rings = size * np.array([0.03, 0.07, 0.13, 0.22, 0.34, 0.5, 0.72, 1.0])
        web = [[(cx + r * np.cos(a + rng.normal(0, 0.05)), cy + r * np.sin(a + rng.normal(0, 0.05))) for r in rings * rng.uniform(0.85, 1.15)] for a in rays]
        lines = [[(cx, cy)] + ray[:rng.integers(4, 9)] for ray in web]
        lines += [[web[i][k], web[(i + 1) % len(web)][k]] for i in range(len(web)) for k in range(7) if rng.random() < 0.85 - 0.09 * k]
        for line in lines:
            for ox in (-1, 0, 1):
                for oy in (-1, 0, 1):
                    d.line([((x + ox) * n, (y + oy) * n) for x, y in line], fill=int(rng.uniform(150, 255)), width=int(rng.integers(2, 5)))
    lines = np.asarray(picture).astype(np.float32) / 255
    mist = ramp(noise(n, n, 2, 20), -1, 2.5) * 0.25
    alpha = np.clip(0.18 + mist + lines * 0.75, 0, 0.95)
    grey = 60 + 180 * np.clip(lines + mist, 0, 1)
    return np.dstack([grey, grey * 1.01, grey * 1.02, alpha * 255])


def save(name, img, out, size=None):
    img = np.clip(img, 0, 255).astype(np.uint8)
    picture = Image.fromarray(img)
    if size:
        picture = picture.resize((size, size), Image.LANCZOS)
    picture.save(out / name, compress_level=9)
    print(f'{name}: {picture.size[0]} px, {(out / name).stat().st_size // 1024} KB')


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    target.mkdir(parents=True, exist_ok=True)
    layers = wear()
    save('efp_orange.color.png', outside(ORANGE, layers, True), target)
    save('efp_charcoal.color.png', outside(CHARCOAL, layers, False), target, 1024)
    dirt_, soot_, run_, chips_, scuff_, fade_ = layers
    rough = 0.36 + 0.08 * fade_ + 0.5 * dirt_ + 0.5 * soot_ + 0.3 * run_ + 0.25 * chips_ + 0.3 * scuff_
    save('efp_paint_rough.data.png', rough * 255, target, 1024)
    for tile, (colour, height, strength) in tiles().items():
        save(f'efp_{tile}.color.png', np.repeat((colour * 255)[..., None], 3, 2), target)
        save(f'efp_{tile}.normal.png', normal(height, strength), target)
    save('efp_cracked.color.png', cracked(), target, 512)
