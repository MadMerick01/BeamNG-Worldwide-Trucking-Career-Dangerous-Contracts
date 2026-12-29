#!/usr/bin/env python3
"""Paints the Merick 500's textures from scratch: number plates, shroud graphics, the seat and the small tiles.

    python src/textures.py

Needs numpy and Pillow. Names end in .color, .normal or .data so BeamNG knows what each picture is for. Pictures the
game multiplies by a material colour are near white; the graphics carry their own colours.
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = Path(__file__).resolve().parents[2] / 'mod/earth_freight/vehicles/merick500/textures'
BOLD = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
BLACK_ITALIC = '/usr/share/fonts/truetype/freefont/FreeSansBoldOblique.ttf'
RED, BLUE, YELLOW, WHITE, INK = (214, 32, 22), (28, 52, 150), (250, 205, 30), (245, 245, 240), (18, 18, 20)
rng = np.random.default_rng(87)


def noise(h, w, low, high):
    fy, fx = np.fft.fftfreq(h) * h, np.fft.rfftfreq(w) * w
    f = np.hypot(fy[:, None], fx[None, :])
    level = np.where((f >= low) & (f <= high), 1 / np.maximum(f, 1), 0)
    x = np.fft.irfft2(level * np.exp(2j * np.pi * rng.random(level.shape)), (h, w))
    return x / x.std()


def wear(img, amount=0.06):
    """Faint scuffs and dirt, so the plastic doesn't look new from the box."""
    a = np.asarray(img).astype(float)
    n = noise(a.shape[0], a.shape[1], 4, 60)
    dirt = np.clip(n - 2.2, 0, 1)[..., None] * amount * 6
    shade = 1 + n[..., None] * amount * 0.25
    a = a * shade * (1 - dirt) + np.array([70, 58, 42]) * dirt
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


def font(path, px):
    return ImageFont.truetype(path, px)


def centred(draw, xy, text, f, fill, stroke=0, stroke_fill=None):
    box = draw.textbbox((0, 0), text, font=f, stroke_width=stroke)
    w, h = box[2] - box[0], box[3] - box[1]
    draw.text((xy[0] - w / 2 - box[0], xy[1] - h / 2 - box[1]), text, font=f, fill=fill, stroke_width=stroke,
              stroke_fill=stroke_fill)


def plate(colour, number, size=1024):
    """A number plate: the whole picture is the plate, rounded edge darkened a little."""
    img = Image.new('RGB', (size, size), colour)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((20, 20, size - 20, size - 20), radius=size // 5, outline=tuple(int(c * 0.8) for c in colour), width=14)
    centred(d, (size / 2, size * 0.52), number, font(BOLD, int(size * 0.40)), INK)
    return wear(img, 0.05)


def shroud(size=1024, right=False):
    """The radiator shroud: red, a blue and white wedge sweeping back from the front edge, and 500 with MERICK below.
    The left side's front is the picture's left edge; the right side's is its right edge, with the words still reading."""
    wedge = Image.new('RGB', (size, size), RED)
    d = ImageDraw.Draw(wedge)
    # the wedge sweeps up and back from the front edge
    d.polygon([(0, size * 0.42), (size * 0.62, size * 0.18), (size * 0.70, size * 0.24), (0, size * 0.55)], fill=WHITE)
    d.polygon([(0, size * 0.48), (size * 0.66, size * 0.21), (size * 0.69, size * 0.235), (0, size * 0.53)], fill=BLUE)
    img = wedge.transpose(Image.FLIP_LEFT_RIGHT) if right else wedge
    d = ImageDraw.Draw(img)
    centred(d, (size * 0.52, size * 0.50), '500', font(BLACK_ITALIC, int(size * 0.22)), WHITE, stroke=6, stroke_fill=INK)
    centred(d, (size * 0.52, size * 0.66), 'MERICK', font(BLACK_ITALIC, int(size * 0.085)), WHITE)
    return wear(img, 0.03)


def seat(size=1024):
    """Blue vinyl, with MERICK in white near the front. u runs front to back along the top."""
    img = Image.new('RGB', (size, size), BLUE)
    d = ImageDraw.Draw(img)
    centred(d, (size * 0.24, size * 0.5), 'MERICK', font(BLACK_ITALIC, int(size * 0.11)), WHITE)
    img = img.rotate(0)
    return wear(img, 0.03)


def seat_normal(size=512):
    """Fine vinyl grain."""
    h = noise(size, size, 60, 200) * 0.6 + noise(size, size, 8, 30) * 0.2
    gy, gx = np.gradient(h)
    n = np.dstack([-gx * 0.6, -gy * 0.6, np.ones_like(h)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    return Image.fromarray(((n * 0.5 + 0.5) * 255).astype(np.uint8))


def alloy(size=512):
    """Brushed aluminium, near white: streaks along u."""
    n = noise(size, size, 2, 200)
    streak = np.repeat(np.cumsum(rng.normal(0, 1, (size, 1)), axis=0) % 1, size, axis=1)
    v = 225 + n * 8 + (streak - 0.5) * 10
    return Image.fromarray(np.clip(np.dstack([v, v, v * 1.01]), 0, 255).astype(np.uint8))


def swingarm_decal(size=(1024, 256)):
    """The swingarm's side: brushed alloy with Merick 500 LINK in black, like the old factory lettering."""
    img = alloy(1024).resize(size)
    d = ImageDraw.Draw(img)
    centred(d, (size[0] * 0.42, size[1] * 0.5), 'Merick 500 LINK', font(BLACK_ITALIC, int(size[1] * 0.22)), INK)
    return img


def save(name, img):
    OUT.mkdir(parents=True, exist_ok=True)
    img.save(OUT / name)
    print('wrote', OUT / name)


def main():
    save('merick500_sideplate.color.png', plate(YELLOW, '500'))
    save('merick500_frontplate.color.png', plate((236, 196, 82), '500'))
    save('merick500_shroud_l.color.png', shroud())
    save('merick500_shroud_r.color.png', shroud(right=True))
    save('merick500_seat.color.png', seat())
    save('merick500_seat.normal.png', seat_normal())
    save('merick500_alloy.color.png', alloy())


if __name__ == '__main__':
    main()
