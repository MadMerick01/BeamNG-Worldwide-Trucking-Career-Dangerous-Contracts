"""Where things are on MadMerick's EF-3 Jahash, shared by its game model, its jbeam and its pictures.

Metres, as in BeamNG: forward is minus Y, left is plus X, up is plus Z from the ground.
"""
import math

PROP_HUB = (0.0, -4.70, 1.605)
WING_HINGE_Y, TAIL_HINGE_Y = 0.92, 7.0
FLAP_X, AILERON_X = (1.02, 4.73), (4.77, 6.98)
TIP_X = 4.75                            # where a wing's outer part can tear off, between the flap and the aileron


def wing_z(x):
    """The height of the wing's middle at x."""
    return 2.856 + abs(x) * 0.018


HATCH_HINGE = (0.0, 4.96, 1.796)
HATCH_OPEN_DEG = round(180 - math.degrees(math.atan(0.65)) - 6, 1)      # as build_jahash.py's last frame
FLAP_DEG, AILERON_DEG, ELEVATOR_DEG, RUDDER_DEG = 35, 20, 25, 25

# Each moving part's hinge: (mesh, x, y, z). Every one but the rudders turns about a line across the aircraft.
SURFACES = {
    **{f'efj_flap_{k}': (s * sum(FLAP_X) / 2, WING_HINGE_Y, wing_z(sum(FLAP_X) / 2)) for k, s in (('l', 1), ('r', -1))},
    **{f'efj_aileron_{k}': (s * sum(AILERON_X) / 2, WING_HINGE_Y, wing_z(sum(AILERON_X) / 2)) for k, s in (('l', 1), ('r', -1))},
    'efj_elevator': (0.0, TAIL_HINGE_Y, 2.491),
    'efj_rudder_l': (1.925, TAIL_HINGE_Y, 2.9), 'efj_rudder_r': (-1.925, TAIL_HINGE_Y, 2.9),
}

# The power lever: where it turns, and how far it leans back at idle and forward at full (degrees about x; forward is +).
POWER_LEVER = (0.065, -1.7, 1.73)
LEVER_IDLE_DEG, LEVER_TRAVEL_DEG = -26, 52
# The flap lever: where it turns, how far it leans forward with the flaps up, and how far back it goes to full flap.
FLAP_LEVER = (-0.075, -1.73, 1.73)
FLAP_LEVER_UP_DEG, FLAP_LEVER_TRAVEL_DEG = 12, 44
# The yokes: each one's hub, centred (x for the pilot's, on the left; the other is mirrored), how far it slides fore and
# aft with the elevator, how far it turns with the ailerons, and how many places it can stand in along its travel: the
# game can only turn a part with one value, so each place is a yoke of its own that turns with the ailerons, and only one
# is seen (efj_yoke_0 and on).
YOKE = (0.415, -1.585, 1.863)
YOKE_SLIDE, YOKE_TURN_DEG, YOKE_PLACES = 0.06, 45, 13

EYE = (0.41, -1.22, 2.39)               # the pilot's, on the left
NOSE_WHEEL, MAIN_WHEEL = (0.0, -3.61), (1.5, 1.25)
NOSE_R, MAIN_R = 0.275, 0.472
MOUNT = (0.87, 0.92, 1.09)              # where a main leg meets the cabin
DRAG_MOUNT = (0.81, 1.84, 0.94)         # and the strut behind it

# The game's own L cargo boxes, in a row down the middle of the deck: (the letter in its slot's name, y). The middle of
# the row is at the balance point's freight station (balance.lua). The size is for the pictures only.
BOX_Z, L_BOX = 0.99, (0.6, 0.6, 0.5)
BOXES = [('B', -0.434), ('C', 0.216), ('D', 0.866)]
