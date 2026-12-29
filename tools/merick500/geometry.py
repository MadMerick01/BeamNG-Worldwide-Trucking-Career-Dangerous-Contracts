"""Where everything on the Merick 500 is, in metres, from the 1987 spec sheet (tools/merick500/specs-1987.md).

Game axes: x is the bike's left, y points back (the front is -y), z is up, the ground is z = 0.
Every point is given with the bike standing unloaded, suspension fully out. The model and the frame both read this file.
"""
from math import cos, radians, sin, sqrt

WHEELBASE = 1.500
FRONT_TYRE_R = (21 * 0.0254 + 2 * 0.080) / 2      # 80/100-21: 0.347 m
REAR_TYRE_R = (18 * 0.0254 + 2 * 0.110) / 2       # 110/100-18: 0.339 m
FRONT_RIM_R, REAR_RIM_R = 21 * 0.0254 / 2, 18 * 0.0254 / 2
FRONT_TYRE_W, REAR_TYRE_W = 0.080, 0.110
FRONT_TRAVEL, REAR_TRAVEL = 0.305, 0.320
RAKE = radians(28)          # steering head angle from vertical (typical for the era)
TRAIL = 0.120
FORK_HALF = 0.105           # half the distance between the fork legs
HUB_HALF_F, HUB_HALF_R = 0.055, 0.075

FRONT_AXLE = (0.0, -WHEELBASE / 2, FRONT_TYRE_R)
REAR_AXLE = (0.0, WHEELBASE / 2, REAR_TYRE_R)

# The steering axis: where it meets the ground, and its direction up the forks.
AXIS_GROUND = (0.0, FRONT_AXLE[1] - TRAIL, 0.0)
U = (0.0, sin(RAKE), cos(RAKE))          # up the forks (leans back)
N = (0.0, -cos(RAKE), sin(RAKE))         # square to the forks, forwards


def add(*vs):
    return tuple(sum(c) for c in zip(*vs))


def mul(v, k):
    return tuple(c * k for c in v)


def dist(a, b):
    return sqrt(sum((x - y) ** 2 for x, y in zip(a, b)))


def on_axis(s, ahead=0.0, x=0.0):
    """A point s metres up the steering axis from the ground, ahead metres in front of it, x to the left."""
    return add(AXIS_GROUND, mul(U, s), mul(N, ahead), (x, 0.0, 0.0))


# How far up the axis the axle is, and the fork offset that gives the trail above.
_rel = add(FRONT_AXLE, mul(AXIS_GROUND, -1))
AXLE_S = _rel[1] * U[1] + _rel[2] * U[2]
OFFSET = _rel[1] * N[1] + _rel[2] * N[2]
FORK_LENGTH = 0.930          # axle to top clamp, forks fully out
TOP_S = AXLE_S + FORK_LENGTH
BOTTOM_S = TOP_S - 0.220     # the lower triple clamp
LOWER_LEG = 0.420            # axle to the top of the fork's lower leg

SWINGARM_PIVOT = (0.0, 0.120, 0.440)
SEAT_HEIGHT = 0.950
