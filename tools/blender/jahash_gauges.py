"""The dash of MadMerick's EF-3 Jahash: where every dial stands and what turns its needle. Shared by the Blender model
(jahash_dash.py), the dials' picture (tools/make_jahash_dials.py) and the jbeam script. Plain Python only.

Places are on the dash as the pilot sees it: a = right, b = up, in metres from the middle of its lower edge.
"""
import math

DASH, HALF, HIGH = (0.0, -1.90, 1.80), 0.75, 0.37    # the middle of its lower edge on the aircraft, half its width, its height
LEAN = 0.2                          # it leans back this much for each metre up: its normal is (0, 1, LEAN)
TILT_DEG = math.degrees(math.atan(LEAN))

# The faces: name to (a, b, radius). The pilot sits on the left, behind the six big ones.
BIG, SMALL, SPARE = 0.056, 0.036, 0.05
FACES = {'speed': (-0.53, 0.275, BIG), 'horizon': (-0.41, 0.275, BIG), 'alt': (-0.29, 0.275, BIG),
         'slip': (-0.53, 0.15, BIG), 'heading': (-0.41, 0.15, BIG), 'climb': (-0.29, 0.15, BIG)}
FACES.update({name: (-0.165 + i % 3 * 0.082, 0.295 - i // 3 * 0.082, SMALL) for i, name in
              enumerate(('rpm', 'power', 'turbine', 'egt', 'oil_t', 'oil_p', 'fuel', 'volts', 'flap'))})
FACES.update({'speed_2': (0.3, 0.27, SPARE), 'alt_2': (0.41, 0.27, SPARE), 'clock': (0.52, 0.27, SPARE)})      # the passenger's

# Each scale: its electrics value from efPlaneFlight.lua and the degrees clockwise for each unit, then where the needle
# points at zero (degrees clockwise from the top), its length as a share of the radius and its material.
_scales = {
    'speed': [('', 'efj_aspd', 0.675, -135, 0.75, 'mark')],                     # 0 to 400 km/h
    'alt': [('_long', 'efj_alt', 0.36, 0, 0.78, 'mark'), ('_short', 'efj_alt', 0.036, 0, 0.5, 'mark')],         # 1,000 and 10,000 m a turn
    'heading': [('', 'efj_heading', 1, 0, 0.75, 'mark')],
    'climb': [('', 'efj_vsi', 9, -90, 0.75, 'mark')],                           # 15 m/s either way
    'rpm': [('', 'efj_rpm', 0.108, -135, 0.72, 'needle')],                      # 0 to 2,500 rpm
    'power': [('', 'efj_power', 225, -135, 0.72, 'needle')],                    # 0 to 120%
    'turbine': [('', 'efj_ng', 225, -135, 0.72, 'mark')],
    'egt': [('', 'efj_egt', 0.27, -135, 0.72, 'needle')],                       # 0 to 1,000 degrees C
    'oil_t': [('', 'efj_oil_t', 1.8, -135, 0.72, 'mark')],                      # 0 to 150 degrees C
    'oil_p': [('', 'efj_oil_p', 27, -135, 0.72, 'mark')],                       # 0 to 10 bar
    'fuel': [('', 'efj_fuel', 270, -135, 0.72, 'needle')],                      # empty to full
    'volts': [('', 'efj_volts', 6.75, -135, 0.72, 'mark')],                     # 0 to 40 V
    'flap': [('', 'efj_flap', 236.25, -135, 0.72, 'mark')],                     # 0 to 40 degrees; all of it is 35
    'clock': [('_long', 'efj_clock', 360, 0, 0.75, 'mark'), ('_short', 'efj_clock', 30, 0, 0.48, 'mark')],      # hours, 0 to 12
}
# (name, value, degrees for each unit, a, b, radius, zero, length, material)
NEEDLES = [(name + hand, value, per, *place, zero, length, mat) for name, place in FACES.items()
           for hand, value, per, zero, length, mat in _scales.get(name.removesuffix('_2'), ())]
# The artificial horizon's ball rolls against the bank, and the little wings in front rise and fall with the nose by turning
# about a point WINGS_BACK metres behind the glass: 5 degrees are 32 of the ball's 220 pixels from middle to rim.
HORIZON, WINGS_BACK = ('horizon', 'efj_roll', -1, *FACES['horizon']), 0.15
WINGS = ('wings', 'efj_nose', math.degrees(BIG * 0.9 * 32 / 220 / 5 / WINGS_BACK), *FACES['horizon'])
# The slip ball hangs in a curved tube, SLIP_R metres below the point it swings about, one degree for each degree of slip.
SLIP_R, SLIP_MOST = 0.085, 20
SLIP = ('slip', 'efj_slip', -1, FACES['slip'][0], FACES['slip'][1] - 0.012 + SLIP_R)

# The warning lights: (words, colour, the electrics value that lights it), down the middle beside the engine's dials.
LAMPS = (('STALL', 'red', 'efj_stall'), ('ENGINE', 'red', 'efj_w_engine'), ('OIL', 'red', 'efj_w_oil'),
         ('FUEL LOW', 'amber', 'efj_w_fuel'), ('HATCH', 'amber', 'efj_w_hatch'), ('BRAKE', 'amber', 'efj_w_brake'))
LAMP_SIZE = (0.078, 0.027)
LAMP_AT = [(0.13, 0.322 - i * 0.0385) for i in range(len(LAMPS))]

# The rest of a real panel, for looks: the radios under the engine's dials, a row of switches and the circuit breakers on
# the panel below, each with its name on a black strip. (name, a, b, width, height) of each face on the panel.
RADIOS = (('comnav', -0.06, 0.07, 0.19, 0.0425), ('xpdr', -0.06, 0.0235, 0.19, 0.0425))
LOW = -0.13                         # the lower panel reaches this far below the dash, either side of the pedestal
SWITCHES = ('BATT', 'GEN', 'FUEL PUMP', 'IGNITION', 'AVIONICS', 'BEACON', 'NAV', 'STROBE', 'LAND', 'TAXI', 'PITOT HEAT')
SWITCH_ROW = (-0.72, -0.17, -0.07)  # from a to a, at b
BREAKERS = (('FLAP', 'TRIM', 'XPDR', 'COM', 'NAV', 'GPS', 'INST', 'WARN'), ('GEN', 'BATT', 'FUEL', 'START', 'IGN', 'LIGHTS', 'PITOT', 'HEAT'))
BREAKER_ROWS = (0.2, 0.68, -0.035, -0.088)          # from a to a, the first row's b and the second's
KNOBS = (('PARK BRAKE', -0.66, 0.045), ('CABIN HEAT', -0.53, 0.045), ('CABIN AIR', -0.29, 0.045))

# One picture holds every face and label: (left, top, width, height) in pixels.
DIAL_SIZE = 2048
DIALS = ('speed', 'rpm', 'alt', 'heading', 'climb', 'power', 'slip', 'oil_p', 'oil_t', 'egt', 'flap', 'volts', 'fuel', 'turbine', 'clock')
PLACES = {name: (4 + (i % 5) * 404, 4 + (i // 5) * 404, 400, 400) for i, name in enumerate(DIALS)}
PLACES.update({'ball': (4, 1220, 440, 440), 'placard': (456, 1220, 760, 200)})
PLACES.update({f'{kind}{i}': (456 + i * 262, 1440 + j * 100, 254, 88) for i in range(len(LAMPS)) for j, kind in enumerate(('warn', 'lit'))})
PLACES.update({'comnav': (1224, 1222, 784, 176), 'xpdr': (4, 1668, 784, 176), 'switches': (4, 1856, 1600, 56),
               'breakers0': (4, 1920, 1600, 56), 'breakers1': (4, 1984, 1600, 56)})
PLACES.update({f'knob{i}': (800, 1668 + i * 62, 300, 56) for i in range(len(KNOBS))})


def on_dials(name, u, v):
    """Texture coordinates of a place on one of the pictures: u from left to right and v from bottom to top, 0 to 1."""
    x, y, w, h = PLACES[name]
    return (x + u * w) / DIAL_SIZE, 1 - (y + (1 - v) * h) / DIAL_SIZE


def on_dash(a, b, c):
    """A point of the dash on the aircraft, c metres out towards the pilot."""
    k = math.hypot(1, LEAN)
    x, y, z = DASH
    return x - a, y + (c - b * LEAN) / k, z + (b + c * LEAN) / k
