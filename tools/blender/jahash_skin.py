"""How the pictures lie on MadMerick's EF-3 Jahash: one picture of paint wear and panel lines for the whole outside, and the
Waler's small repeating tiles for the rest. Shared by the model and tools/make_jahash_textures.py. Plain Python only."""

SIZE, SCALE = 2048, 160                 # the paint picture, and its pixels for each metre
# Each view: (left, top, width, height) in pixels, then the metres at its left and top edges. Both sides share one view,
# and both wings share another, so nothing here carries words.
VIEWS = {
    'side': (0, 0, 2048, 480, -4.75, 3.75),         # y across, z up
    'top': (0, 484, 2048, 336, -4.75, 1.05),        # y across, x up
    'under': (0, 824, 2048, 336, -4.75, 1.05),
    'wing_top': (0, 1164, 1184, 324, 0.0, 1.42),    # x across, y up
    'wing_under': (0, 1492, 1184, 324, 0.0, 1.42),
    'stab_top': (1190, 1164, 664, 324, -2.07, 8.0),
    'stab_under': (1190, 1492, 664, 324, -2.07, 8.0),
    'front': (0, 1820, 336, 226, -1.05, 2.2),       # x across, z up
}
PAINTED = ('orange', 'graphite')
# Which tile each material wears, and how many metres one tile covers.
TILE_OF = {'alloy': 'metal', 'cabin': 'worn', 'inner': 'worn', 'yellow': 'worn', 'red': 'worn', 'deck': 'plate', 'seat': 'cloth', 'quilt': 'cloth', 'strap': 'cloth',
           'rubber': 'grain'}
TILE = {'metal': 0.6, 'worn': 0.9, 'plate': 0.24, 'cloth': 0.16, 'grain': 0.4}


def kind_of(mesh):
    """Which part of the aircraft a mesh is, as far as its paint goes."""
    part = mesh.removeprefix('efj_').split('_')[0]
    return 'wing' if part in ('wing', 'tip', 'flap', 'aileron') else 'tail' if part in ('tail', 'elevator', 'rudder') else 'body'


def uv(key, kind, p, n):
    """Texture coordinates for a point of a face with normal n, in the material called key."""
    x, y, z = p
    ax, ay, az = abs(n[0]), abs(n[1]), abs(n[2])
    if key in PAINTED:
        high = n[2] >= 0
        if kind == 'wing':
            view, a, b = 'wing_top' if high else 'wing_under', abs(x), y
        elif kind == 'tail' and ax < 0.7:
            view, a, b = 'stab_top' if high else 'stab_under', x, y
        elif kind == 'body' and ay > ax and ay > az:
            view, a, b = 'front', x, z
        elif kind == 'body' and az > ax:
            view, a, b = 'top' if high else 'under', y, x
        else:
            view, a, b = 'side', y, z
        left, top, w, h, a0, b0 = VIEWS[view]
        u = left + min(max((a - a0) * SCALE, 1), w - 1)
        v = top + min(max((b0 - b) * SCALE, 1), h - 1)
        return u / SIZE, 1 - v / SIZE
    size = TILE.get(TILE_OF.get(key), 1.0)
    a, b = (x, y) if az > ax and az > ay else (x, z) if ay > ax else (y, z)
    return a / size, b / size


def textures(key):
    """The pictures a material wears, each tinted by its colour: (colour, bumps, roughness or None), or None."""
    ours, waler = '/vehicles/ef_jahash/textures/efj_paint', '/vehicles/ef_packhorse/textures/efp_'
    if key in PAINTED:
        return ours + '.color.png', ours + '.normal.png', ours + '_rough.data.png'
    if key in TILE_OF:
        return waler + TILE_OF[key] + '.color.png', waler + TILE_OF[key] + '.normal.png', None
    return None
