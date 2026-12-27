"""Where the EF-2 Waler's surfaces sit on its textures (MadMerick's helicopter). Shared by the Blender model, which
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
    'metal': ('metal', 'dark', 'blade'),
    'plate': ('floor', 'ramp'),
    'worn': ('cabin', 'cabin2', 'yellow', 'white', 'red', 'instr'),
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


# --- The cargo hold ------------------------------------------------------------------------------------------------
# Three places for an XL cargo box, along the middle of the hold and balanced about the helicopter's middle: the place
# and the y of its centre. The box is the game's own, the one trucks and trailers carry: XL_BOX is the size (width,
# length, height, in metres) of its mesh XL_MESH, turned XL_TURN degrees as on the trailers, standing on the floor at HOLD_Z.
HOLD = (('front', -0.2), ('middle', 1.3), ('rear', 2.8))
HOLD_Z, XL_BOX = 0.975, (1.0, 1.18, 1.034)
XL_MESH, XL_TURN = 'cargo_load_box_xl', 90


# --- The instrument picture ----------------------------------------------------------------------------------------
# One picture holds every dial face, screen, warning light and label of the cockpit: (left, top, width, height) in
# pixels. Dials are round and fill their square.
DIAL_SIZE = 2048
DIALS = ('speed', 'rpm', 'alt', 'heading', 'climb', 'power', 'lift', 'oil_p', 'oil_t', 'egt', 'hyd', 'volts', 'fuel', 'turbine', 'clock')
PLACES = {name: (4 + (i % 5) * 404, 4 + (i // 5) * 404, 400, 400) for i, name in enumerate(DIALS)}
PLACES.update({'map': (4, 1220, 520, 572), 'systems': (532, 1220, 520, 572), 'ball': (1060, 1220, 440, 440),
               'radio': (1508, 1220, 340, 200), 'checklist': (1508, 1428, 230, 320), 'chart': (1746, 1428, 290, 230),
               'placard': (1060, 1668, 440, 124)})
WARNINGS = (('FIRE 1', 'red'), ('FIRE 2', 'red'), ('LOW RPM', 'red'), ('OIL', 'red'), ('FUEL LOW', 'amber'), ('HYD', 'amber'),
            ('RAMP', 'amber'), ('DOORS', 'amber'), ('SLING', 'amber'), ('GEN 1', 'green'), ('GEN 2', 'green'), ('BATT', 'green'))
PLACES.update({f'warn{i}': (4 + i * 168, 1804, 160, 72) for i in range(12)})          # dark
PLACES.update({f'lit{i}': (4 + i * 128, 1990, 124, 56) for i in range(12)})
WORDS = ('BATT', 'GEN 1', 'GEN 2', 'INV', 'FUEL 1', 'FUEL 2', 'X-FEED', 'PUMP 1', 'PUMP 2', 'IGN 1', 'IGN 2', 'START',
         'BLEED', 'DE-ICE', 'PITOT', 'WIPER', 'HYD 1', 'HYD 2', 'SAS', 'TRIM', 'NAV LT', 'STROBE', 'LAND LT', 'TAXI LT',
         'CABIN', 'DOME', 'PANEL', 'FLOOD', 'VHF 1', 'VHF 2', 'ICS', 'XPDR', 'GPS', 'RADAR', 'HOOK', 'WINCH',
         'CUT', 'RAMP', 'HEAT', 'FAN', 'FIRE 1', 'FIRE 2', 'TEST', 'RESET', 'ARM', 'FEED', 'AUX', 'HORN')
PLACES.update({f'word{i}': (4 + (i % 16) * 127, 1886 + (i // 16) * 34, 123, 30) for i in range(48)})


def on_dials(name, u, v):
    """Texture coordinates of a place on one of the pictures: u from left to right and v from bottom to top, 0 to 1."""
    x, y, w, h = PLACES[name]
    return (x + u * w) / DIAL_SIZE, 1 - (y + (1 - v) * h) / DIAL_SIZE


# The pilots' controls, which move with the flight controls (lifter_interior.py, efHeliFlight.lua). Each pilot's seat is at
# x = +-SEAT_X. The cyclic leans about a point just above the floor, CYCLIC_DEG at full stick each way. The game can only turn
# a part with one value, so the stick is drawn at CYCLIC_PLACES places along its fore and aft lean, each one turning with the
# roll by itself, and only the one nearest the stick's lean is seen (efh_cyc_0 and on).
SEAT_X = 0.75
CYCLIC_PIVOT_Y, CYCLIC_PIVOT_UP = -5.68, 0.07        # its pivot, and how far above the floor
CYCLIC_DEG, CYCLIC_PLACES = 12, 9
# The collective rises about its back end, COLLECTIVE_DEG from fully down to fully up, by the lever the rotors are set to.
COLLECTIVE_PIVOT, COLLECTIVE_LOW_DEG, COLLECTIVE_DEG, COLLECTIVE_LONG = (0.37, -4.95, 1.24), 8, 22, 0.6
# The pedals slide this far fore and aft at full pedal: push right and the right one goes forward.
PEDAL_TRAVEL = 0.06
