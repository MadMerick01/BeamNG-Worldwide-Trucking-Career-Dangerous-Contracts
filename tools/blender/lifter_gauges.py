"""The gauges that move on the EF-2 Waler's dash (MadMerick's helicopter): shared by the Blender model, which draws
the needles, and the jbeam script, which turns them. Plain Python only.

Places are on the dash, in the pilot's view: a = right, b = up, in metres from the middle of its lower edge.
"""
import math

DASH = (0.0, -6.23, 1.31)           # the dash's origin on the helicopter
LEAN = 0.16                         # it leans back this much for each metre up: its normal is (0, 1, LEAN)
TILT_DEG = math.degrees(math.atan(LEAN))

# (name, electrics value from efHeliFlight.lua, degrees clockwise for each unit, a, b, dial radius, where it points at
#  zero in degrees clockwise from the top, length as a share of the radius, material)
NEEDLES = []
for _s, _k, _e in ((1, 'r', '2'), (-1, 'l', '1')):        # each side shows its own engine: 1 is the left one
    _a = _s * 0.78
    NEEDLES += [
        ('speed_' + _k, 'efh_aspd', 0.9, _a - 0.185, 0.355, 0.07, -135, 0.75, 'mark'),             # 0 to 300 km/h
        ('rpm_' + _k, 'efh_rpm', 0.9, _a - 0.185, 0.19, 0.07, -135, 0.75, 'orange'),               # 0 to 300 rpm
        ('alt_long_' + _k, 'efh_alt', 0.36, _a, 0.165, 0.082, 0, 0.78, 'mark'),                    # 1,000 m a turn
        ('alt_short_' + _k, 'efh_alt', 0.036, _a, 0.165, 0.082, 0, 0.5, 'mark'),                   # 10,000 m a turn
        ('heading_' + _k, 'efh_heading', 1, _a + 0.185, 0.355, 0.07, 0, 0.75, 'mark'),
        ('climb_' + _k, 'efh_vsi', 9, _a + 0.185, 0.19, 0.07, -90, 0.75, 'mark'),                  # 15 m/s either way
        ('power_' + _k, 'efh_power_kw', 0.054, _s * 0.415, 0.1, 0.043, -135, 0.72, 'orange'),      # 0 to 5,000 kW
        ('turbine_' + _k, 'efh_ng' + _e, 270, _s * 0.415, 0.296, 0.043, -135, 0.72, 'mark'),
        ('oil_p_' + _k, 'efh_oil_p' + _e, 27, _s * 1.1, 0.13, 0.045, -135, 0.72, 'mark'),          # 0 to 10 bar
        ('oil_t_' + _k, 'efh_oil_t' + _e, 1.8, _s * 1.1, 0.245, 0.045, -135, 0.72, 'mark'),        # 0 to 150 degrees C
        ('egt_' + _k, 'efh_egt' + _e, 0.27, _s * 1.1, 0.36, 0.045, -135, 0.72, 'orange'),          # 0 to 1,000 degrees C
        ('hyd_' + _k, 'efh_hyd', 0.9, _s * 1.215, 0.13, 0.045, -135, 0.72, 'mark'),                # 0 to 300 bar
        ('volts_' + _k, 'efh_volts', 6.75, _s * 1.215, 0.245, 0.045, -135, 0.72, 'mark'),          # 0 to 40 V
        ('lever_' + _k, 'efh_lever', 270, _s * 0.415, 0.198, 0.043, -135, 0.72, 'mark'),           # collective, 0 to 1
    ]
NEEDLES.append(('fuel', 'efh_fuel', 270, -0.415, 0.394, 0.043, -135, 0.72, 'orange'))                     # empty to full
NEEDLES += [('clock_long', 'efh_clock', 360, 0.415, 0.394, 0.043, 0, 0.75, 'mark'),                       # hours, 0 to 12
            ('clock_short', 'efh_clock', 30, 0.415, 0.394, 0.043, 0, 0.48, 'mark')]
# The artificial horizons: (name, value, degrees clockwise for each unit, a, b, radius). The picture rolls against the lean.
HORIZONS = [('horizon_' + k, 'efh_roll', -1, s * 0.78, 0.36, 0.085) for s, k in ((1, 'r'), (-1, 'l'))]
# The little wings in front of each horizon go up and down with the nose, by turning about a point WINGS_BACK metres
# behind the glass, as far as the pitch ladder painted on the ball asks: 5 degrees are 32 of its 220 pixels from middle to rim.
WINGS_BACK = 0.15
_ladder = 0.085 * 0.9 * 32 / 220 / 5
WINGS = [('wings_' + k, 'efh_nose', math.degrees(_ladder / WINGS_BACK), s * 0.78, 0.36, 0.085) for s, k in ((1, 'r'), (-1, 'l'))]
# The electrics value that lights each warning light, in the order of lifter_layout.WARNINGS. There is no sling hook yet.
LAMPS = ['efh_w_' + n if n else None for n in ('fire1', 'fire2', 'rpm', 'oil', 'fuel', 'hyd', 'ramp', 'doors', None, 'gen1', 'gen2', 'batt')]


def on_dash(a, b, c):
    """A point of the dash on the helicopter, c metres out towards the pilot."""
    k = math.hypot(1, LEAN)
    x, y, z = DASH
    return x - a, y + (c - b * LEAN) / k, z + (b + c * LEAN) / k
