"""The EF-5 Kelpie's sizes and shapes, shared by build_kelpie.py (the model, in Blender) and make_kelpie_jbeam.py (the
physics frame, plain Python), so the two always agree. MadMerick's landing-craft tug, by docs/KELPIE.md.

Axes as in BeamNG: forward is minus Y, left is plus X, up is plus Z, in metres. The waterline is z = 0.
"""
import math

# --- Main sizes ------------------------------------------------------------------------------------------------------
BOW, STERN = -17.0, 18.0          # the hull body; the ship bow runs on to BOW_TIP
BOW_TIP = -23.4                   # 41.4 m long overall
HW = 5.2                          # 10.4 m beam
DECK = 1.2                        # main deck above the waterline
KEEL = -1.8                       # draught 1.8 m
FLARE = 0.35
RAMP_W, RAMP_SEC = 6.4, 2.9       # two-piece folding ramp: width, and the length of each piece
H1_Y0, H1_Y1, H1_Z, H1_X = 6.0, 15.4, 4.2, 4.3    # engine-room casing
H2_Y0, H2_Y1, H2_Z = 7.0, 13.5, 6.7               # crew deck house
WH_Z0, WH_Z1, WH_ROOF = 6.7, 9.1, 9.32            # wheelhouse
# Walking inside (MadMerick, 29 Dec): open doorways, no doors, and two stairs up to the bridge.
DOOR_H = 2.1                      # doorways this high
FRONT_DOOR_X = 0.5                # the casing's front doorway, either side of the middle
SIDE_DOOR_Y = (6.55, 7.45)        # its side doorways, into the engine room's side aisles
# Stair one comes up short of stair two, with a landing between them to walk round to stair two's foot: when they were
# 0.4 m apart, stair two hung over stair one's top and the walker could not get off it (MadMerick, 29 Dec).
STAIR1_FOOT = 6.4                 # stair one: from the main deck between the engines, aft up to the boat deck
HOLE1 = (0.75, 7.3, 11.2)         # its stairwell in the boat deck: half width, forward and aft ends
HOLE2 = (-1.6, 2.4, 12.4, 13.4)   # stair two's in the crew house roof behind the wheelhouse: x from, x to, y from, y to
LANDING = 1.1                     # at least this much floor between stair one's top and stair two
BACK_DOOR_X = (2.5, 3.4)          # the wheelhouse's back doorway, from that roof
STACK_Y, STACK_X = 14.55, 2.65
SPLIT_Z = 0.72                    # the bow doors sit on the fixed forefoot here


def hull_at(y):
    """Half beam, bottom height and bilge radius at y: a forefoot rising to the bow, a raked stern."""
    hw, zb, r = HW, KEEL, 0.55
    if y < -13:
        t = (-13 - y) / 5
        hw -= 0.5 * t * t
    if y > 14:
        t = (y - 14) / 4
        hw -= 0.35 * t * t
    if y > 12.5:
        t = (y - 12.5) / 5.5
        zb = KEEL + 1.05 * t ** 1.6
    r = min(r, (DECK - zb) * 0.55)
    return hw, zb, r


def side_x(y, z):
    """The hull side's half width at y and height z, above the bilge: it leans in towards the keel by FLARE."""
    return hull_at(y)[0] - FLARE * (DECK - z) / (DECK - KEEL)


def hull_ring(y):
    """The hull's cross-section at y as (x, z) points, from the port deck edge round the bottom to the starboard one."""
    hw, zb, r = hull_at(y)
    left = [(side_x(y, z), z) for z in (DECK + (zb + r - DECK) * i / 5 for i in range(6))]
    xc = side_x(y, zb + r) - r
    for i in range(1, 7):
        a = -math.pi / 2 * i / 6
        left.append((xc + r * math.cos(a), zb + r + r * math.sin(a)))
    left.append((xc * 0.5, zb - 0.02))
    return left + [(0.0, zb - 0.035)] + [(-x, z) for x, z in reversed(left)]


def hull_half(z):
    """The body's half width at its forward end, at height z."""
    left = sorted([p for p in hull_ring(BOW) if p[0] >= 0], key=lambda p: p[1])
    if z <= left[0][1]:
        return left[0][0]
    for a, b in zip(left, left[1:]):
        if a[1] <= z <= b[1] and b[1] > a[1]:
            return a[0] + (b[0] - a[0]) * (z - a[1]) / (b[1] - a[1])
    return left[-1][0]


def foot_point(u, t, side=1):
    """A point on the fixed deep-V forefoot under the doors: u from the hinge line (0) to the stem (1), t from the keel
    (0) to the split (1)."""
    z = KEEL + 0.04 + t * (SPLIT_Z - KEEL - 0.04)
    length = ((BOW - BOW_TIP) - 2.2) * max(t, 0.02) ** 0.55
    y = BOW - u * length
    x = hull_half(z) * max(0.0, 1 - u * u) ** 0.72 * (1 - u * 0.3 * (1 - t) ** 0.5 - u * 0.3 * (1 - t))
    return side * x, y, z


# --- The bow doors and the ramp ----------------------------------------------------------------------------------------
# Each bow door swings out on a vertical hinge at the forward corner of the deck, DOOR_OPEN degrees (plus for the port
# door, minus for the starboard one: turning about +z). The ramp's first piece is hinged across the deck's forward edge;
# the second hangs from the first piece's far end. Angles turn about +x, as Blender and the game both turn: shut, the
# first piece stands up (RAMP1_SHUT) with the second folded down on its driving face, the deck side (RAMP2_SHUT, from the
# first); open, both lie out in one line over the forefoot, sloping down by RAMP1_OPEN.
DOOR_OPEN = 108.0
DOOR_HINGE_Y = BOW + 0.15
RAMP_HINGE = (0.0, BOW, DECK)
RAMP1_SHUT, RAMP1_OPEN = -88.0, 6.0
RAMP2_SHUT, RAMP2_OPEN = 183.0, 360.0     # it swings up over the first piece's top, as a ramp's flap does
DOORS_SHARE = 0.3                 # the first part of opening is the doors; the ramp waits until they are out of its way


def door_hinge(side):
    return side * hull_half(DECK), DOOR_HINGE_Y


def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def ramp_pose(open_):
    """Where everything is once the bow is open_ (0 shut, 1 open): door degrees, ramp piece one and two in degrees.
    The same sums are in earthFreightKelpie/drive.lua."""
    doors = DOOR_OPEN * smooth(open_ / DOORS_SHARE)
    s = smooth((open_ - DOORS_SHARE) / (1 - DOORS_SHARE))
    return doors, RAMP1_SHUT + (RAMP1_OPEN - RAMP1_SHUT) * s, RAMP2_SHUT + (RAMP2_OPEN - RAMP2_SHUT) * s


def turn_x(p, centre, degrees):
    a = math.radians(degrees)
    c, s = math.cos(a), math.sin(a)
    y, z = p[1] - centre[1], p[2] - centre[2]
    return p[0], centre[1] + y * c - z * s, centre[2] + y * s + z * c


def ramp_point(piece, x, d, a1, a2, up=0.0):
    """A point on a ramp piece (1 or 2), x across and d along it from its hinge, up above its top face, with the pieces
    at a1 and a2 degrees."""
    local = (x, RAMP_HINGE[1] - d, RAMP_HINGE[2] + up)
    if piece == 1:
        return turn_x(local, RAMP_HINGE, a1)
    hinge2 = turn_x((0.0, RAMP_HINGE[1] - RAMP_SEC, RAMP_HINGE[2]), RAMP_HINGE, a1)
    p = (x, hinge2[1] - d, hinge2[2] + up)
    return turn_x(p, hinge2, a1 + a2)
