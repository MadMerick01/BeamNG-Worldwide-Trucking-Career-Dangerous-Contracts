"""Where the EF-2 Packhorse's surfaces sit on its textures (MadMerick's helicopter). Shared by the Blender model, which
gives each face its place, and tools/make_packhorse_textures.py, which paints the pictures. Plain Python only.

The outside paint has one picture for the whole helicopter: each face is looked at from the side it faces most, and
lands where that view is drawn. Everything else uses small tiles that repeat every TILE metres.
"""
SIZE = 2048
Y0, Y1 = -7.6, 8.6              # nose to tail, metres
# view: (left, top in pixels, pixels a metre, lowest and highest value up the picture, metres across)
VIEWS = {
    'left': (0, 0, 126, 0.0, 5.8, Y1 - Y0),
    'right': (0, 735, 126, 0.0, 5.8, Y1 - Y0),
    'top': (0, 1470, 126, -2.2, 2.2, Y1 - Y0),
    'front': (4, 2, 82, 0.5, 3.5, 4.4),      # in the empty sky over the cab
    'back': (1700, 737, 50, 0.5, 5.7, 4.4),
}
PAINTED = ('paint', 'tower', 'stripe', 'pod')
# tile picture: the materials that wear it
TILES = {
    'metal': ('metal', 'dark', 'chrome', 'blade'),
    'plate': ('floor', 'ramp'),
    'worn': ('cabin', 'cabin2', 'yellow', 'white', 'red'),
    'grain': ('trim', 'panel', 'rubber', 'seal'),
    'cloth': ('fabric', 'belt'),
}
TILE = {'metal': 0.8, 'plate': 0.6, 'worn': 1.6, 'grain': 0.25, 'cloth': 0.12}
TILE_OF = {key: tile for tile, keys in TILES.items() for key in keys}


def view_of(n):
    ax, ay, az = abs(n[0]), abs(n[1]), abs(n[2])
    if az > ax and az > ay:
        return 'top'
    if ay > ax:
        return 'front' if n[1] < 0 else 'back'
    return 'left' if n[0] > 0 else 'right'


def across_up(view, p):
    """A point as metres from the view's left edge, and its value up the view. Lettering reads the right way round."""
    x, y, z = p
    return {'left': (y - Y0, z), 'right': (Y1 - y, z), 'top': (y - Y0, x), 'front': (x + 2.2, z), 'back': (2.2 - x, z)}[view]


def pixel(view, p):
    left, top, scale, _low, high, _width = VIEWS[view]
    a, b = across_up(view, p)
    return left + a * scale, top + (high - b) * scale


def uv(key, p, n):
    """Texture coordinates for a point of a face with normal n, in the material called key."""
    view = view_of(n)
    if key in PAINTED:
        u, v = pixel(view, p)
        return u / SIZE, 1 - v / SIZE
    size = TILE.get(TILE_OF.get(key), 1.0)
    a, b = across_up(view, p)
    return a / size, b / size
