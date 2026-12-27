"""The dash of MadMerick's EF-4 test rocket: where every dial stands and what turns its needle. Shared by the Blender model
(build_rocket.py), the dials' picture (tools/make_rocket_dials.py) and the jbeam script. Plain Python only.

Places are on the dash as the pilots see it: a = right, b = up, in metres from the middle of its lower edge.
"""
import math

DASH, HALF, HIGH = (0.0, -1.28, 21.44), 1.02, 0.47      # the middle of its lower edge, half its width, its height
LEAN = 0.4                          # it leans back this much for each metre up: its normal is (0, 1, LEAN)
TILT_DEG = math.degrees(math.atan(LEAN))

# The faces: name to (a, b, radius). Each pilot has the six big ones, and the small ones are shared.
BIG, SMALL = 0.082, 0.062
FACES = {name + seat: (middle + (i % 3 - 1) * 0.18, 0.35 - i // 3 * 0.18, BIG) for seat, middle in (('', -0.66), ('_2', 0.66))
         for i, name in enumerate(('high', 'low', 'speed', 'climb', 'lean', 'heading'))}
FACES.update({'fuel': (-0.25, 0.36, SMALL), 'power': (-0.25, 0.21, SMALL), 'heat': (0.25, 0.36, SMALL), 'g': (0.25, 0.21, SMALL)})

# Each scale: its electrics value from efRocketFlight.lua, the degrees clockwise for each unit and where the needle points at zero.
_scales = {
    'high': ('efr_km', 0.675, -135),            # 0 to 400 km
    'low': ('efr_low', 0.27, -135),             # 0 to 1,000 m above the ground
    'speed': ('efr_kmh', 0.027, -135),          # 0 to 10,000 km/h
    'climb': ('efr_vsi', 2.7, -90),             # 50 m/s either way
    'lean': ('efr_lean', 1.5, -135),            # 0 to 180 degrees from upright
    'heading': ('efr_heading', 1, 0),
    'fuel': ('efr_fuel', 270, -135),            # empty to full
    'power': ('efr_power', 270, -135),          # 0 to 100%
    'heat': ('efr_heat', 0.135, -135),          # 0 to 2,000 degrees C
    'g': ('efr_g', 16.875, -135),               # 0 to 16
}
# (name, value, degrees for each unit, a, b, radius, zero)
NEEDLES = [(name, value, per, *FACES[name], zero) for name in FACES for value, per, zero in (_scales[name.removesuffix('_2')],)]

# The lights: (words, colour, the electrics value that lights it), down the middle. The last two, side by side below them, are
# the flight mode, with how to change it (the 'mode' plate) underneath.
LAMPS = (('ENGINES', 'green', 'efr_w_engines'), ('SPACE', 'green', 'efr_w_space'), ('BELLY', 'amber', 'efr_w_belly'),
         ('HEAT', 'red', 'efr_w_heat'), ('FUEL LOW', 'red', 'efr_w_fuel'), ('ASSISTED', 'green', 'efr_w_assist'), ('BY HAND', 'amber', 'efr_w_hand'))
LAMP_SIZE = (0.2, 0.048)
LAMP_AT = [(0, 0.415 - i * 0.06) for i in range(5)] + [(-0.107, 0.095), (0.107, 0.095)]
MODE_AT, MODE_SIZE = (0, 0.04), (0.414, 0.04)
MODE_WORDS = 'FLIGHT MODE: PRESS N TO CHANGE'

# One picture holds every face and light: (left, top, width, height) in pixels.
DIAL_SIZE = 2048
PLACES = {name: (4 + (i % 5) * 404, 4 + (i // 5) * 404, 400, 400) for i, name in enumerate(_scales)}
PLACES.update({f'lamp{i}': (4 + (i % 5) * 404, 820 + (i // 5) * 104, 400, 96) for i in range(len(LAMPS))})
PLACES['mode'] = (4, 1040, 1000, 96)
# The cockpit round the dials: two screens, the keypad between the seats, the overhead switch panel and its placards.
PLACES.update({'traj': (4, 1140, 640, 480), 'sys': (648, 1140, 640, 480), 'keypad': (1292, 1140, 360, 300),
               'over': (4, 1624, 828, 420), 'abort': (1292, 1444, 360, 100), 'hatch': (1656, 1140, 388, 100),
               'crew': (1656, 1244, 388, 100)})

# The side panels: one each side of the dash, turned towards the pilots, each with a screen and the keys round it.
WING, WING_HIGH, WING_TURN = 0.52, 0.44, 34      # its width, height and how far it is turned, in degrees
SCREEN_AT, SCREEN_SIZE = (0.26, 0.23), (0.44, 0.33)  # on the side panel, (a from the dash's edge, b), and its size with the bezel
SCREENS = {-1: 'traj', 1: 'sys'}                 # on the pilots' left and right (+a)
# The keys round each screen, on its bezel: (a, b) from the screen's middle, as shares of its size. The screen's picture
# has their words in the same places (make_rocket_dials.py).
KEYS = [((i - 2) * 0.17, -0.43) for i in range(5)] + [(s * 0.455, 0.22 - i * 0.15) for s in (-1, 1) for i in range(4)]
GLASS = (0.84, 0.74)                             # the share of the screen's picture that is glass, inside the bezel

# The overhead panel, above the windscreen and leaning down at the pilots: its lower and upper edge (y, z), half its width.
OVER_LOW, OVER_HIGH, OVER_HALF = (-1.6, 23.16), (-1.28, 23.58), 0.52
OVER_ROWS = (('CABIN', 'O2', 'N2', 'FANS', 'HEAT', 'LIGHTS'), ('RCS A', 'RCS B', 'IGN 1', 'IGN 2', 'ARM', 'VENT'),
             ('BATT 1', 'BATT 2', 'BUS A', 'BUS B', 'COMMS', 'BEACON'))


def on_wing(s, a, b, c):
    """A point of the side panel on side s (1 = the pilots' right, -1 = left): a metres along it from the dash's edge, b up,
    c out towards the pilots."""
    k, t = math.hypot(1, LEAN), math.radians(WING_TURN)
    edge = on_dash(s * HALF, b, 0)
    up = (0, -LEAN / k, 1 / k)
    side = (-s, 0, 0)                            # along the dash, outwards
    face = (0, 1 / k, LEAN / k)                  # the dash's own normal, at the pilots
    along = tuple(math.cos(t) * side[i] + math.sin(t) * face[i] for i in range(3))
    out = tuple(math.cos(t) * face[i] - math.sin(t) * side[i] for i in range(3))
    return tuple(edge[i] + along[i] * a + out[i] * c for i in range(3))


def on_over(a, b, c):
    """A point of the overhead panel: a metres to the pilots' right of its middle, b up it from its lower edge (0 to 1 is
    its whole height), c out towards the pilots."""
    (y0, z0), (y1, z1) = OVER_LOW, OVER_HIGH
    d = math.hypot(y1 - y0, z1 - z0)
    n = ((z1 - z0) / d, -(y1 - y0) / d)          # (y, z) of its normal, down and back at the pilots
    return (-a, y0 + (y1 - y0) * b + n[0] * c, z0 + (z1 - z0) * b + n[1] * c)


def on_dials(name, u, v):
    """Texture coordinates of a place on one of the pictures: u from left to right and v from bottom to top, 0 to 1."""
    x, y, w, h = PLACES[name]
    return (x + u * w) / DIAL_SIZE, 1 - (y + (1 - v) * h) / DIAL_SIZE


def on_dash(a, b, c):
    """A point of the dash on the rocket, c metres out towards the pilots."""
    k = math.hypot(1, LEAN)
    x, y, z = DASH
    return x - a, y + (c - b * LEAN) / k, z + (b + c * LEAN) / k
