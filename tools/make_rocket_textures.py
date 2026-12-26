#!/usr/bin/env python3
"""Paints the EF-4 test rocket's pictures from scratch for MadMerick: worn paint, heat tiles, flame and re-entry glow.

    python tools/make_rocket_textures.py [out_dir]

Needs numpy and Pillow. The paint and the tiles repeat without a seam (sizes in tools/blender/rocket_materials.py).
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parents[1] / 'mod/earth_freight/vehicles/ef_rocket/textures'
rng = np.random.default_rng(4)


def cloud(n, tilt, across=1.0):
    """Noise that repeats, 0 to 1. A higher tilt is softer; across stretches it down the picture."""
    y, x = np.meshgrid(np.fft.fftfreq(n) * n, np.fft.fftfreq(n) * n, indexing='ij')
    far = np.maximum(1, np.hypot(x, y * across))
    a = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((n, n))) * far ** -tilt))
    return np.clip((a - a.mean()) / a.std() / 5 + .5, 0, 1)


def save(name, a, out):
    Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8)).save(out / name)


def srgb(x):
    return np.clip(x, 0, 1) ** (1 / 2.2)


def paint(n=1024):
    wear = 1 - .3 * np.clip(cloud(n, 1.5, 3.5) - .5, 0, 1) * 2 - .16 * cloud(n, 1.0)      # streaks run down it
    return np.repeat(srgb(wear)[..., None], 3, 2)


def tiles(n=1024, across=8, up=8):
    y, x = np.mgrid[0:n, 0:n] / n
    row = np.floor(y * up).astype(int)
    u = x * across + .5 * (row % 2)
    col = np.floor(u).astype(int) % across
    shade = rng.uniform(.55, 1, (up, across))[row, col]
    edge = np.minimum(np.minimum(u % 1, 1 - u % 1) / across, np.minimum(y * up % 1, 1 - y * up % 1) / up) * n
    gap = np.clip((edge - 1.5) / 2, 0, 1)
    face = shade * (.8 + .2 * cloud(n, 1.2)) * (.15 + .85 * gap)
    tall = np.clip(edge / 7, 0, 1)
    gy, gx = np.gradient(tall)
    nm = np.dstack([-gx * 5, gy * 5, np.ones_like(gx)])
    nm /= np.linalg.norm(nm, axis=2, keepdims=True)
    return np.repeat(srgb(face)[..., None], 3, 2), nm * .5 + .5


def flame(n=256):
    """Left half the sheath, right half the core. The top is the nozzle."""
    y, x = np.mgrid[0:n, 0:n] / n
    grain = .75 + .5 * (cloud(n, 1.1, .35) - .5)
    hot, cold = np.array([1, .62, .3]), np.array([1, .2, .05])
    sheath = hot * (1 - y[..., None]) ** 1.5 + cold * (1 - (1 - y[..., None]) ** 1.5)
    core = np.array([1, .95, .85]) * (1 - y[..., None]) + np.array([1, .6, .25]) * y[..., None]
    right = (x >= .5)[..., None]
    alpha = np.where(x >= .5, .85 * (1 - y) ** .7, .5 * (1 - y) ** 1.3) * grain
    return np.dstack([srgb(np.where(right, core, sheath)), alpha])


def plasma(n=256):
    y, x = np.mgrid[0:n, 0:n] / n
    grain = .7 + .6 * (cloud(n, 1.2, .3) - .5)
    rgb = np.array([1, .06, .02]) * (1 - x[..., None]) + np.array([1, .3, .08]) * x[..., None]
    ends = np.clip(np.minimum(y, 1 - y) / .08, 0, 1)
    return np.dstack([srgb(rgb), np.clip(x ** 1.3 * grain * ends * .6, 0, 1)])


if __name__ == '__main__':
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    out.mkdir(parents=True, exist_ok=True)
    save('efr_paint.color.png', paint(), out)
    colour, bumps = tiles()
    save('efr_tiles.color.png', colour, out)
    save('efr_tiles.normal.png', bumps, out)
    save('efr_flame.color.png', flame(), out)
    save('efr_plasma.color.png', plasma(), out)
