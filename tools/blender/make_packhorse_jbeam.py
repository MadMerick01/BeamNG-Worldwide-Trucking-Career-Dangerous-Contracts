#!/usr/bin/env python3
"""Writes the EF-2 Waler's jbeam and materials (milestone 1) for MadMerick's helicopter, by docs/HELICOPTER.md.

    python tools/blender/make_packhorse_jbeam.py

The frame is a box truss: six stations along the body, each with three floor and three roof nodes, a pylon under
the front rotor, a tower under the rear one and four sprung wheel legs. Every beam of the body is stiff: it does not
bend in milestone 1. The rotors are not jbeam at all: efHeliFlight.lua works out their forces and pushes the nodes. The
meshes come from tools/blender/build_lifter.py and all hang on the frame. Axes as in BeamNG: forward is minus Y, left
is plus X, up is plus Z, in metres.
"""
import itertools
import json
import math
from pathlib import Path

from lifter_gauges import HORIZONS, LAMPS, NEEDLES, TILT_DEG, WINGS
import lifter_layout as L
from lifter_layout import HOLD, HOLD_Z, XL_BOX, XL_MESH, XL_TURN
from lifter_materials import CYCLIC_REAL, MATERIALS, textures

# What the game swaps in: the spinning rotors' blur, and the glass once it has cracked.
BLUR, CRACKED = 'efp_rotor_blur', 'efp_glass_cracked'

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'mod' / 'earth_freight' / 'vehicles' / 'ef_packhorse'
TEXTURES = '/vehicles/ef_packhorse/textures/'

EMPTY_KG = 9500
# Stations along the body (y) and their half width and roof height; the cab at the nose is narrower and lower.
STATIONS = [(-6.6, 1.4, 2.9), (-4.6, 1.6, 3.2), (-2.0, 1.6, 3.2), (1.0, 1.6, 3.2), (4.0, 1.6, 3.2), (6.8, 1.6, 3.2)]
FLOOR_Z = 0.65
FRONT_HUB, REAR_HUB = (0.0, -4.3, 4.0), (0.0, 7.2, 5.6)
GEAR = {'fl': (1.3, -4.5), 'fr': (-1.3, -4.5), 'rl': (1.6, 4.6), 'rr': (-1.6, 4.6)}
# Mass shares (kg a node, scaled to EMPTY_KG): floor, roof, each pylon corner, each tower corner (the two engines and
# the main gearbox sit in the tower), each hub (rotor head), each gear pad. The engines aft put the centre of mass near
# the middle between the two rotors, over the cargo hook, as on a real tandem.
FLOOR_KG, ROOF_KG, CORNER_KG, TOWER_KG, HUB_KG, GEAR_KG = 250, 130, 120, 700, 400, 115

# A beam pushed or pulled harder than its beamDeform (newtons) stays bent; one past its beamStrength snaps. Nothing here
# reaches them in flight or in a landing at 3 m/s with a full load.
FRAME = {'beamSpring': 20000000, 'beamDamp': 1500, 'beamDeform': 140000, 'beamStrength': 'FLT_MAX'}
# The skin: lighter nodes on the nose and halfway up the sides, held to the frame by weaker beams, so a knock dents the
# panel it hits before it bends the frame. (name, x, y, z, the frame nodes that hold it)
SKIN = {'beamSpring': 3000000, 'beamDamp': 3000, 'beamDeform': 20000, 'beamStrength': 'FLT_MAX'}
SKIN_KG, NOSE_Y, SIDE_Z = 22, -7.3, 1.9
# The wheel legs. Each is a small stiff carrier (an axle, two low corners, a top and a fork) held by level arms
# to the next station, low and high, so it can only slide straight up and down. A spring and damper strut from the low
# corners to the roof carries the weight; past STROKE a bump stop takes over. Rates are for a whole leg.
LEG_BEAM = {'beamSpring': 4000000, 'beamDamp': 400, 'beamDeform': 110000, 'beamStrength': 'FLT_MAX'}
LEGS = {   # by axle: the station the arms reach to, the station whose roof carries the strut, N/m, N s/m squashing and stretching
    'f': {'arms': 's0', 'strut': 's1', 'spring': 190000, 'damp': 16500, 'rebound': 26000},
    'r': {'arms': 's3', 'strut': 's4', 'spring': 330000, 'damp': 28500, 'rebound': 45500},
}
STROKE = 0.16                 # metres a leg squashes from standing empty to its bump stop
STOP_SPRING, STOP_DAMP = 1200000, 15000
STOP_DEFORM = 52000           # newtons on each of a leg's two stops before the leg gives way
CORNER_X, AXLE_X, AXLE_Z = 0.16, 0.2, 0.45   # low corners and axle ends, either side of the leg; axle height
# The front axles also turn about the leg, on a knuckle: a steering ram from the fork to the outer axle end turns each
# STEER_DEG either way (keep it as in earthFreightHeli/ground.lua).
STEER_DEG, KNUCKLE_Y, FORK_Y = 35, -0.3, 0.35
STEER_BEAM = {'beamSpring': 3000000, 'beamDamp': 600, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}
# The tyres: one of the game's own wheels a leg, as wide as the pair. The spring and friction numbers follow the game's
# heavy twin tyres, firmer for this weight.
WHEEL_RAYS, HUB_NODE_KG, TYRE_NODE_KG = 16, 1.8, 0.8
WHEEL_KG = 2 * WHEEL_RAYS * (HUB_NODE_KG + TYRE_NODE_KG)
WHEEL = {
    'disableMeshBreaking': True, 'disableHubMeshBreaking': True, 'hasTire': True,
    'enableTireReinfBeams': False, 'enableTireLbeams': True, 'enableTireSideReinfBeams': False,
    'enableTreadReinfBeams': True, 'enableTirePeripheryReinfBeams': True,
    'radius': 0.45, 'tireWidth': 0.54, 'hubRadius': 0.26, 'hubWidth': 0.5, 'wheelOffset': 0, 'numRays': WHEEL_RAYS,
    'hubTreadBeamSpring': 2001000, 'hubTreadBeamDamp': 10, 'hubPeripheryBeamSpring': 2001000, 'hubPeripheryBeamDamp': 10,
    'hubSideBeamSpring': 2001000, 'hubSideBeamDamp': 10, 'hubBeamDeform': 'FLT_MAX', 'hubBeamStrength': 'FLT_MAX',
    'hubNodeWeight': HUB_NODE_KG, 'hubNodeMaterial': '|NM_METAL', 'hubFrictionCoef': 0.5,
    'wheelSideBeamSpring': 130000, 'wheelSideBeamDamp': 80, 'wheelSideBeamSpringExpansion': 691500, 'wheelSideBeamDampExpansion': 80,
    'wheelSideTransitionZone': 0.08, 'wheelSideBeamPrecompression': 0.99,
    'wheelReinfBeamSpring': 25000, 'wheelReinfBeamDamp': 190, 'wheelReinfBeamDampCutoffHz': 500, 'wheelReinfBeamPrecompression': 0.99,
    'wheelTreadBeamSpring': 160000, 'wheelTreadBeamDamp': 110, 'wheelTreadBeamDampCutoffHz': 500, 'wheelTreadBeamPrecompression': 0.99,
    'wheelTreadReinfBeamSpring': 260000, 'wheelTreadReinfBeamDamp': 85, 'wheelTreadReinfBeamDampCutoffHz': 500, 'wheelTreadReinfBeamPrecompression': 0.99,
    'wheelPeripheryBeamSpring': 100000, 'wheelPeripheryBeamDamp': 65, 'wheelPeripheryBeamDampCutoffHz': 500, 'wheelPeripheryBeamPrecompression': 0.99,
    'wheelPeripheryReinfBeamSpring': 150000, 'wheelPeripheryReinfBeamDamp': 55, 'wheelPeripheryReinfBeamDampCutoffHz': 500,
    'wheelPeripheryReinfBeamPrecompression': 0.99,
    'nodeWeight': TYRE_NODE_KG, 'nodeMaterial': '|NM_RUBBER', 'triangleCollision': False, 'pressurePSI': 100, 'dragCoef': 0,
    'frictionCoef': 1.0, 'slidingFrictionCoef': 1.0, 'treadCoef': 0.7,
    'noLoadCoef': 1.35, 'loadSensitivitySlope': 0.00005, 'fullLoadCoef': 0.6, 'softnessCoef': 0.7,
    'wheelSideBeamDeform': 'FLT_MAX', 'wheelSideBeamStrength': 'FLT_MAX', 'wheelTreadBeamDeform': 'FLT_MAX', 'wheelTreadBeamStrength': 'FLT_MAX',
    'wheelPeripheryBeamDeform': 'FLT_MAX', 'wheelPeripheryBeamStrength': 'FLT_MAX',
    'brakeTorque': 8000, 'parkingTorque': 10000, 'enableBrakeThermals': False, 'selfCollision': False, 'collision': True,
}
# The fuel tank (litres): the game's own kind, so its fuel gauge, pumps and Refuel work. The fuel's weight goes on these
# floor nodes, near the middle between the rotors. Turbines burn diesel happily, and truck stops sell it.
TANK_LITRES, START_LITRES, TANK_NODES = 3800, 1900, ('s3fl', 's3fr', 's4fl', 's4fr')
LATCH_BEAM = {'beamSpring': 100000, 'beamDamp': 50, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}
SOLID = {   # the doors give a little when they hit something, then tear off; the ramp and floor carry a loaded truck
    'DOOR_BEAM': {'beamSpring': 400000, 'beamDamp': 100, 'beamDeform': 'FLT_MAX', 'beamStrength': 40000},
    'RAMP_BEAM': {'beamSpring': 2500000, 'beamDamp': 1000, 'beamDeform': 'FLT_MAX', 'beamStrength': 450000},
    'DECK_BEAM': {'beamSpring': 2500000, 'beamDamp': 1000, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'},
}

MESHES = ['efp_cab', 'efp_cab_fine', 'efp_cockpit', 'efp_body', 'efp_body_fine', 'efp_cabin', 'efp_tower', 'efp_tower_fine', 'efp_hook_c', 'efp_gear_fl', 'efp_gear_fr', 'efp_gear_rl', 'efp_gear_rr',
          'efp_rotor_f_blur', 'efp_rotor_r_blur']
# The turning parts: (electrics value, mesh, station whose nodes carry it, axis, degrees at 1). Each turns about its own
# origin. The blades turn about the hub by efh_rotor (degrees, from efHeliFlight.lua): a floor node, the
# one to its left and the one above it give the axes left and up, so turning about z is turning about the mast. The rear rotor turns
# the other way. The doors and the ramp go from 0 shut to 1 open (efHeliDoors.lua); the angles match build_lifter.py's
# DOOR_OPEN_DEG and RAMP_OPEN_DEG.
# The ramp's gears turn the other way, by build_lifter.py's ARM_R + 0.012 over PINION_R for each degree of the ramp.
RAMP_GEARS_DEG = round(115 * 0.512 / 0.045)
PROPS = [('efh_rotor', 'efp_rotor_f_head', 's1', 'z', 1), ('efh_rotor', 'efp_rotor_r_head', 's5', 'z', -1),
         ('efh_rotor', 'efp_rotor_f_blades', 's1', 'z', 1), ('efh_rotor', 'efp_rotor_r_blades', 's5', 'z', -1),
         ('efh_door_l', 'efp_door_l', 's0', 'z', -72), ('efh_door_r', 'efp_door_r', 's0', 'z', 72),
         ('efh_ramp', 'efp_ramp', 's5', 'x', -115), ('efh_ramp', 'efp_ramp_gears', 's5', 'x', RAMP_GEARS_DEG)]
# The pilots' controls (lifter_interior.py), turned and slid by what efHeliFlight.lua says the pilot is doing. The cockpit's
# nodes give the axes left and back, so a turn about y with a minus rolls the cyclic to the right, a turn about x with a
# minus lifts the collective's front, and a minus y slides a pedal forward. Each cyclic place rolls by itself; only the one
# nearest the stick's lean is seen, its materials swapped for the real ones while efh_cyclic_k is 1.
CONTROLS = ([('efh_cyc_r', f'efp_cyclic_{side}{k}', 'y', -L.CYCLIC_DEG) for side in 'lr' for k in range(L.CYCLIC_PLACES)]
            + [('efh_lever', f'efp_collective_{side}', 'x', -L.COLLECTIVE_DEG) for side in 'lr'])
PEDALS = [('efh_ped', f'efp_pedal_{side}{which}', way * L.PEDAL_TRAVEL) for side in 'lr' for which, way in (('l', 1), ('r', -1))]
CYCLICS = [(f'cyc{k}_{part}', f'efh_cyclic_{k}', MATERIALS[real][0]) for k in range(L.CYCLIC_PLACES) for part, real in CYCLIC_REAL.items()]
# What the player can click: (id, words, x, y, z, door). Each has a light node right at the latch, with one to its left
# and one above it to say which way is which, so the click box needs no offset.
LATCHES = [('dl_out', 'Left door latch', 1.73, -5.04, 1.33, 'l'), ('dl_in', 'Left door handle', 1.53, -5.16, 1.29, 'l'),
           ('dr_out', 'Right door latch', -1.73, -5.04, 1.33, 'r'), ('dr_in', 'Right door handle', -1.53, -5.16, 1.29, 'r'),
           ('ramp_back', 'Rear ramp latch', 0.0, 7.18, 1.8, 'ramp'), ('ramp_side', 'Rear ramp control', 1.78, 6.62, 1.6, 'ramp'),
           ('ramp_cabin', 'Rear ramp control', 1.41, 5.65, 1.95, 'ramp'), ('ramp_pilot', 'Rear ramp switch', 0.0, -5.24, 1.26, 'ramp')]
# What the pilots can click in the cockpit, the same way: (id, words, x, y, z, function in efHeliFlight.lua). They are the red
# engine levers and the switches left of them on the pedestal, and the dash's right centre screen (lifter_interior.py).
PANEL = [('engines', 'Start or stop the engines', -0.095, -5.47, 1.34, 'toggleEngines'),
         ('assists', 'Assisted flight on or off', 0.13, -5.46, 1.25, 'toggleAssists'),
         ('systems', 'Read out the flight status', -0.165, -6.23, 1.565, 'showStatus')]
LATCH_KG, LATCH_ARM = 2, 0.3
# The solid parts of the doors and the ramp, shut: (name, mass, beam, frame nodes that hold it, rows of points). Beams
# to the frame hold every node by itself, and efHeliDoors.lua sets their lengths as the part swings, so it is solid
# wherever it stands. The names' first letters are how that script finds them.
RAMP_Y, RAMP_HINGE_Z = 6.97, 0.95
PANELS = [
    ('dlp', 4, 'DOOR_BEAM', ('s0fl', 's0rl', 's1fl', 's1rl', 's0fc', 's1rc'),
     [[(1.69, y, z) for y in (-5.96, -4.88)] for z in (1.04, 1.95, 2.84)]),
    ('drp', 4, 'DOOR_BEAM', ('s0fr', 's0rr', 's1fr', 's1rr', 's0fc', 's1rc'),
     [[(-1.69, y, z) for y in (-5.96, -4.88)] for z in (1.04, 1.95, 2.84)]),
    ('rmp', 12, 'RAMP_BEAM', ('s4fl', 's4fr', 's4rl', 's4rr', 's5fl', 's5fr', 's5rl', 's5rr'),
     [[(x, RAMP_Y, RAMP_HINGE_Z + r) for x in (1.42, 0.0, -1.42)] for r in (0.04, 0.72, 1.4, 2.08)]),
]
# One beam of a door or the ramp snapping tears the whole of it off: its beams, its triangles and its mesh.
TORN = {'dlp': 'efp_door_l', 'drp': 'efp_door_r', 'rmp': 'efp_ramp'}
# The break group that takes each of these meshes away. efHeliFlight.lua breaks the blades' when a rotor hits something.
LOSES = {**{mesh: mesh for mesh in TORN.values()}, 'efp_rotor_f_blades': 'efp_blades_f', 'efp_rotor_r_blades': 'efp_blades_r'}
# The cargo floor, solid so that what drives up the ramp has something to stand on.
DECK_Z, DECK_KG, DECK_Y = 0.95, 12, (-4.5, -2.0, 1.0, 4.0, 6.95)
XL_KG, XL_VALUE = 46, 250       # an empty XL box: its weight and its price in the parts menu, the same as a truck's
# Softer than the deck: the box's nodes are light, and stiffer beams would come close to shaking them apart.
XL_BEAM = {'beamSpring': 1500000, 'beamDamp': 600, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}
NONE = {'x': 0, 'y': 0, 'z': 0}


def grid(name, rows):
    """Node names and two triangles for each square of a rows-by-columns sheet."""
    ids = [[f'{name}{i}{j}' for j in range(len(row))] for i, row in enumerate(rows)]
    tris = []
    for a, b in zip(ids, ids[1:]):
        for j in range(len(a) - 1):
            tris += [(a[j], a[j + 1], b[j + 1]), (a[j], b[j + 1], b[j])]
    return ids, tris


def solid_parts(stations):
    """The doors, the ramp and the cargo floor: nodes, beams by kind, and collision triangles."""
    nodes, tris = [], []
    beams = {'DOOR_BEAM': [], 'RAMP_BEAM': [], 'DECK_BEAM': []}
    for name, kg, kind, holders, rows in PANELS:
        ids, sheet = grid(name, rows)
        tris += [{'breakGroup': TORN[name]}] + sheet + [{'breakGroup': ''}]
        flat = [(i, *p, kg) for row, pts in zip(ids, rows) for i, p in zip(row, pts)]
        nodes += flat
        beams[kind] += [{'breakGroup': TORN[name]}] + [(n[0], h) for n in flat for h in holders] + [{'breakGroup': ''}]
    rows = [[(x, y, DECK_Z) for x in (1.48, 0.0, -1.48)] for y in DECK_Y]
    ids, sheet = grid('deck', rows)
    tris += sheet
    flat = [(i, *p, DECK_KG) for row, pts in zip(ids, rows) for i, p in zip(row, pts)]
    nodes += flat
    for n in flat:
        near = sorted(stations, key=lambda s: (s[1] - n[1]) ** 2 + (s[2] - n[2]) ** 2 + (s[3] - n[3]) ** 2)[:8]
        beams['DECK_BEAM'] += [(n[0], s[0]) for s in near]
    return nodes, beams, tris


def latches(stations):
    """The latches' nodes, the beams that hold them, and the sections that make them clickable."""
    nodes, beams = [], []
    triggers = [['id', 'label', 'idRef:', 'idX:', 'idY:', 'type', 'size', 'baseRotation', 'rotation', 'translation',
                 'baseTranslation']]
    links = [['triggerId:triggers', 'action', 'targetEventId:events']]
    events = [['id', 'title', 'desc']]
    for name, words, x, y, z, method in PANEL:
        events.append(['toggle_' + method, words, words,
                       {'onDown': f"local c = controller.getController('efHeliFlight') if c and v.mpVehicleType ~= 'R' then c.{method}() end"}])
    for name, words, x, y, z, door in LATCHES + PANEL:
        trio = [(name, x, y, z, LATCH_KG), (name + '_x', x + LATCH_ARM, y, z, LATCH_KG), (name + '_y', x, y, z + LATCH_ARM, LATCH_KG)]
        nodes += trio
        beams += itertools.combinations([n[0] for n in trio], 2)
        near = sorted(stations, key=lambda n: (n[1] - x) ** 2 + (n[2] - y) ** 2 + (n[3] - z) ** 2)[:5]
        beams += [(n[0], s[0]) for n in trio for s in near]
        size = 0.12 if name in ('ramp_pilot', 'engines', 'assists') else 0.2
        triggers.append([name, words, name, name + '_x', name + '_y', 'box', {'x': size, 'y': size, 'z': size}, NONE, NONE, NONE, NONE])
        links.append([name, 'action0', 'toggle_' + door])
    for door, words in (('l', 'left cockpit door'), ('r', 'right cockpit door'), ('ramp', 'rear ramp')):
        events.append(['toggle_' + door, 'Open or close the ' + words, 'Opens or closes the ' + words,
                       {'onDown': f"local c = controller.getController('efHeliDoors') if c then c.toggle('{door}') end"}])
    return nodes, beams, {'triggers': triggers, 'triggerEventLinks': links, 'events': events}


def leg_nodes(k, stations):
    """One wheel leg's nodes: outer and inner axle end ao and ai, the leg's foot p between them, low corners l, top t, fork f and, on
    the front legs, the knuckle h that steers with the axle. The corners stand level with the arms' station, floor and
    roof, so the arms swing the whole leg straight up."""
    x, y = GEAR[k]
    out = math.copysign(AXLE_X, x)
    top = next(n[3] for n in stations if n[0] == LEGS[k[0]]['arms'] + 'rl')
    nodes = [('ao', x + out, y, AXLE_Z), ('ai', x - out, y, AXLE_Z), ('p', x, y, AXLE_Z), ('t', x, y, top),
             ('l1', x + CORNER_X, y, FLOOR_Z), ('l2', x - CORNER_X, y, FLOOR_Z), ('f', x, y + FORK_Y, AXLE_Z)]
    if k[0] == 'f':
        nodes.insert(4, ('h', x, y + KNUCKLE_Y, AXLE_Z))
    return [(f'g{k}_{n}', *place, GEAR_KG / len(nodes)) for n, *place in nodes]


def leg_carrier(k):
    """The stiff beams of one leg: every node to every other, and the arms. A front axle is held only to its knuckle and
    to the leg's foot and top, so it can turn about them."""
    side, far = k[1], LEGS[k[0]]['arms']
    still = ('p', 'l1', 'l2', 't', 'f') + (() if k[0] == 'f' else ('ao', 'ai'))
    beams = [(f'g{k}_{a}', f'g{k}_{b}') for a, b in itertools.combinations(still, 2)]
    if k[0] == 'f':
        beams += [(f'g{k}_{a}', f'g{k}_{b}') for a, b in itertools.combinations(('ao', 'ai', 'h', 'p', 't'), 2) if (a, b) != ('p', 't')]
    beams += [(f'g{k}_{n}', f'{far}f{e}') for n in ('l1', 'l2') for e in (side, 'c')]
    return beams + [(f'g{k}_t', f'{far}r{e}') for e in (side, 'c')]


def steering():
    """The two steering rams. efh_steer (-1 to 1, + = right, from efHeliFlight.lua) makes the left one longer and the right
    one shorter, each by what turns its axle STEER_DEG."""
    straight = math.hypot(AXLE_X, FORK_Y)
    swing = 2 * AXLE_X * FORK_Y * math.sin(math.radians(STEER_DEG))
    limits = {'inLimit': round(math.sqrt(straight ** 2 - swing) / straight, 4), 'outLimit': round(math.sqrt(straight ** 2 + swing) / straight, 4)}
    return [['id1:', 'id2:'], {**STEER_BEAM, **limits, 'inputSource': 'efh_steer', 'inRate': 4, 'outRate': 4}] + \
           [['g' + k + '_ao', 'g' + k + '_f', {'inputFactor': 1 if k == 'fl' else -1}] for k in ('fl', 'fr')]


def wheels():
    """The four wheels, on their axles. The brakes push against the knuckle in front and the fork at the back."""
    rows = [['name', 'hubGroup', 'group', 'node1:', 'node2:', 'nodeS', 'nodeArm:', 'wheelDir'], dict(WHEEL)]
    for k in GEAR:
        n = k.upper()
        rows.append([n, 'wheel_' + n, 'tire_' + n, f'g{k}_ao', f'g{k}_ai', 9999, f"g{k}_{'h' if k[0] == 'f' else 'f'}", 1 if k[1] == 'r' else -1])
    return rows


def leg_struts(pos, weights):
    """The springs, dampers and bump stops, with their settings between them. weights = the newtons each leg carries empty:
    the springs are wound up by that much, so the helicopter stands exactly as it is drawn and the legs drop when it lifts."""
    rows = []
    for k in GEAR:
        leg, side = LEGS[k[0]], k[1]
        for n in ('l1', 'l2'):
            a, b = f'g{k}_{n}', f"{leg['strut']}r{side}"
            long = math.dist(pos[a], pos[b])
            up = (pos[b][2] - pos[a][2]) / long                    # how much of the strut's push is straight up
            spring = leg['spring'] / 2 / up ** 2
            wound = weights[k] / 2 / up / spring
            rows += [{'beamType': '|BOUNDED', 'beamLongBound': 1, 'beamShortBound': 1, 'beamSpring': round(spring),
                      'beamDamp': round(leg['damp'] / 2 / up ** 2), 'beamDampRebound': round(leg['rebound'] / 2 / up ** 2),
                      'beamPrecompression': round(1 + wound / long, 5), 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}, [a, b],
                     {'beamType': '|SUPPORT', 'beamSpring': STOP_SPRING // 2, 'beamDamp': STOP_DAMP // 2,
                      'beamDampRebound': STOP_DAMP // 2, 'beamPrecompression': round(1 - STROKE * up / long, 5),
                      'beamDeform': STOP_DEFORM}, [a, b], {'beamDeform': 'FLT_MAX'}]
    return rows + [{'beamType': '|NORMAL', 'beamPrecompression': 1, 'beamLongBound': 1, 'beamShortBound': 1}]


def hold_part(place):
    return 'ef_packhorse_cargo_load_box_XL_' + place


def cargo_parts(stations):
    """The parts that go in the hold: an XL cargo box for each of its three places. The names matter: the career
    (earthFreight/cargo.lua) counts a part as an XL box by the cargo, box and XL in its name, and puts a load's weight on
    the part's own nodes. The box is drawn with the game's own mesh, as on a truck; the straps are ours."""
    parts = {}
    w, long, high = XL_BOX
    for place, y in HOLD:
        nodes = [(f'xl{place[0]}{i}{j}{k}', x, y + (j - 0.5) * long, HOLD_Z + k * high)
                 for i, x in enumerate((w / 2, -w / 2)) for j in (0, 1) for k in (0, 1)]
        ids = [n[0] for n in nodes]
        beams = list(itertools.combinations(ids, 2))
        for n in nodes:
            near = sorted(stations, key=lambda s: (s[1] - n[1]) ** 2 + (s[2] - n[2]) ** 2 + (s[3] - n[3]) ** 2)[:6]
            beams += [(n[0], s[0]) for s in near]
        corner = {n[0][-3:]: n[0] for n in nodes}
        tris = []
        for q in (('000', '010', '011', '001'), ('100', '101', '111', '110'), ('000', '001', '101', '100'),
                  ('010', '110', '111', '011'), ('001', '011', '111', '101')):
            a, b, c, d = (corner[i] for i in q)
            tris += [[a, b, c], [a, c, d]]
        parts[hold_part(place)] = {
            'information': {'authors': 'MadMerick', 'name': f'Cargo Load Box XL ({place})', 'value': XL_VALUE},
            'slotType': 'ef_packhorse_hold_' + place,
            'flexbodies': [['mesh', '[group]:', 'nonFlexMaterials'], [XL_MESH, ['efp_xl_' + place], [], {'pos': {'x': 0, 'y': y, 'z': HOLD_Z}, 'rot': {'x': 0, 'y': 0, 'z': XL_TURN},
                                                                   'scale': {'x': 1, 'y': 1, 'z': 1}}],
                           ['efp_straps_' + place, ['efp_xl_' + place]]],
            'nodes': [['id', 'posX', 'posY', 'posZ'],
                      {'nodeWeight': XL_KG / 8, 'collision': True, 'selfCollision': False, 'frictionCoef': 0.7,
                       'nodeMaterial': '|NM_METAL', 'group': 'efp_xl_' + place}]
                     + [[n[0], *(round(q, 3) for q in n[1:])] for n in nodes] + [{'group': ''}],
            'beams': [['id1:', 'id2:'], dict(XL_BEAM)] + [list(b) for b in beams] + [dict(FRAME)],
            'triangles': [['id1:', 'id2:', 'id3:'], {'dragCoef': 0, 'liftCoef': 0}] + tris,
        }
    return parts


def skin_nodes():
    """The nose and side panels: nodes, and the frame nodes that hold each."""
    out = []
    for name, x, z in (('nll', 1.2, 0.85), ('nlr', -1.2, 0.85), ('nml', 1.3, 1.7), ('nmr', -1.3, 1.7), ('nmc', 0.0, 1.3)):
        out.append(((name, x, NOSE_Y, z, SKIN_KG), ('s0fl', 's0fr', 's0rl', 's0rr', 's0fc', 's0rc', 's1fc', 's1rc')))
    for side, s in (('l', 1), ('r', -1)):
        far = 'r' if side == 'l' else 'l'
        for i, (y, half, _roof) in enumerate(STATIONS[1:], 1):               # at the stations, then between them
            # Its own station holds it in and out and up and down; the next ones along stop it sliding fore and aft.
            near = [f's{i}{k}{e}' for k in 'fr' for e in (side, 'c', far)]
            near += [f's{j}{k}{side}' for j in (i - 1, i + 1) if j < len(STATIONS) for k in 'fr']
            out.append(((f'w{i}{side}', s * half, y, SIDE_Z, SKIN_KG), near))
            if i < len(STATIONS) - 1:
                holders = [f's{j}{k}{e}' for j in (i, i + 1) for k in 'fr' for e in (side, 'c')]
                out.append(((f'v{i}{side}', s * half, (y + STATIONS[i + 1][0]) / 2, SIDE_Z, SKIN_KG), holders))
    return out


def station_nodes():
    nodes = []
    for i, (y, half, roof) in enumerate(STATIONS):
        for side, x in (('l', half), ('c', 0.0), ('r', -half)):
            nodes.append((f's{i}f{side}', x, y, FLOOR_Z, FLOOR_KG))
            nodes.append((f's{i}r{side}', x, y, roof, ROOF_KG))
    return nodes


def build():
    stations = station_nodes()
    pylon = [('pfl', 0.5, -4.8, 3.6, CORNER_KG), ('pfr', -0.5, -4.8, 3.6, CORNER_KG),
             ('pbl', 0.5, -3.8, 3.6, CORNER_KG), ('pbr', -0.5, -3.8, 3.6, CORNER_KG),
             ('hubf', *FRONT_HUB, HUB_KG)]
    tower = [('tfl', 0.7, 5.6, 4.4, TOWER_KG), ('tfr', -0.7, 5.6, 4.4, TOWER_KG),
             ('tbl', 0.7, 7.0, 4.4, TOWER_KG), ('tbr', -0.7, 7.0, 4.4, TOWER_KG),
             ('hubr', *REAR_HUB, HUB_KG)]
    legs = {k: leg_nodes(k, stations) for k in GEAR}
    gear = [n for group in legs.values() for n in group]
    latch_nodes, latch_beams, clicks = latches(stations)
    solid_nodes, solid_beams, solid_tris = solid_parts(stations)
    skin = skin_nodes()
    panels = [n for n, _held in skin]
    every = stations + panels + pylon + tower + gear + latch_nodes + solid_nodes
    total = sum(n[4] for n in every)
    dry = EMPTY_KG - WHEEL_KG * len(GEAR)                 # the game adds the wheels' own nodes to these
    scale = dry / total
    pos = {n[0]: (n[1], n[2], n[3]) for n in every}

    middle = sum(n[2] * n[4] for n in every) / total
    front, rear = GEAR['fl'][1], GEAR['rl'][1]
    share = {'f': (rear - middle) / (rear - front) / 2, 'r': (middle - front) / (rear - front) / 2}
    weights = {k: (EMPTY_KG * share[k[0]] - WHEEL_KG - GEAR_KG * scale) * 9.81 for k in GEAR}      # what each spring holds up

    beams = []
    # Each station braced across, and every node joined to every node of the next station.
    for i in range(len(STATIONS)):
        here = [n[0] for n in stations if n[0].startswith(f's{i}')]
        beams += list(itertools.combinations(here, 2))
        if i + 1 < len(STATIONS):
            nxt = [n[0] for n in stations if n[0].startswith(f's{i + 1}')]
            beams += [(a, b) for a in here for b in nxt]
    # The pylon and tower: braced among themselves and down to the roof nodes of the stations round them.
    for group, roofs in ((pylon, ('s1', 's2')), (tower, ('s4', 's5'))):
        ids = [n[0] for n in group]
        beams += list(itertools.combinations(ids, 2))
        roof = [n[0] for n in stations if n[0][:2] in roofs and n[0][2] == 'r']
        beams += [(a, b) for a in ids for b in roof]
    leg_beams = []
    for k in GEAR:
        leg_beams += leg_carrier(k)

    skin_beams = [(n[0], h) for n, held in skin for h in held]
    skin_beams += [(a, b) for a, b in itertools.combinations([n[0] for n in panels if n[0][0] == 'n'], 2)]

    # Skin: the outside of the box, for collisions with other vehicles (no air drag: the flight script does the air).
    tris = []
    for i in range(len(STATIONS) - 1):
        a, b = f's{i}', f's{i + 1}'
        for p, q in (('fr', 'fc'), ('fc', 'fl'), ('rl', 'rc'), ('rc', 'rr')):
            tris += [(a + p, b + p, b + q), (a + p, b + q, a + q)]
        for side in 'lr':                      # each side is a fan round its panel node
            ring = [a + 'f' + side, b + 'f' + side, f'w{i + 1}{side}', b + 'r' + side, a + 'r' + side] + ([f'w{i}{side}'] if i else [])
            hub = f'v{i}{side}' if i else ring.pop(2)
            fan = [(hub, p, q) for p, q in zip(ring, ring[1:] + ring[:1])]
            if not i:
                fan.pop(1)                     # its panel node stands on that edge
            tris += fan if side == 'l' else [(t[0], t[2], t[1]) for t in fan]
    # The nose: round its panel nodes to the first station. The front face, then the sides, the top and under the chin.
    tris += [('nmc', 'nll', 'nml'), ('nmc', 'nml', 'nmr'), ('nmc', 'nmr', 'nlr'), ('nmc', 'nlr', 'nll'),
             ('nml', 's0rl', 's0rc'), ('nml', 's0rc', 'nmr'), ('nmr', 's0rc', 's0rr'),
             ('nll', 's0fl', 's0rl'), ('nll', 's0rl', 'nml'), ('nlr', 's0rr', 's0fr'), ('nlr', 'nmr', 's0rr'),
             ('nll', 's0fc', 's0fl'), ('nll', 'nlr', 's0fc'), ('nlr', 's0fr', 's0fc')]
    # The bulkhead behind the pilots. The tail is open: the ramp closes it.
    for s, flip in (('s1', False),):
        for t in ((s + 'fl', s + 'fc', s + 'rc'), (s + 'fl', s + 'rc', s + 'rl'),
                  (s + 'fc', s + 'fr', s + 'rr'), (s + 'fc', s + 'rr', s + 'rc')):
            tris.append(tuple(reversed(t)) if flip else t)

    tris += solid_tris

    def node_rows(group):
        return [[n[0], round(n[1], 3), round(n[2], 3), round(n[3], 3)] + ([{'engineGroup': 'fuel'}] if n[0] in TANK_NODES else []) for n in group]

    nodes = [['id', 'posX', 'posY', 'posZ'],
             {'collision': True, 'selfCollision': False, 'frictionCoef': 0.7, 'nodeMaterial': '|NM_METAL',
              'group': 'efp_frame'}]
    for group in (stations, panels, pylon, tower):
        for kg in sorted({n[4] for n in group}, reverse=True):
            nodes.append({'nodeWeight': round(kg * scale, 2)})
            nodes += node_rows([n for n in group if n[4] == kg])
    # The legs, doors and ramp are not in efp_frame: the body's meshes follow every node of that group, so a part that moves
    # would stretch them. Each axle has its own group, which its fork and brakes follow; a front one steers, so the rest of its leg is apart.
    nodes += [{'collision': False}]
    for k, group in legs.items():
        turning = 5 if k[0] == 'f' else len(group)
        nodes += [{'nodeWeight': round(group[0][4] * scale, 2)}, {'group': 'efp_axle_' + k}] + node_rows(group[:turning])
        nodes += [{'group': 'efp_leg_' + k}] + node_rows(group[turning:]) if turning < len(group) else []
    nodes += [{'collision': True}]
    nodes += [{'group': 'efp_solid'}, {'nodeWeight': round(LATCH_KG * scale, 2)}, {'collision': False}] + node_rows(latch_nodes) + [{'collision': True}]
    for kg in sorted({n[4] for n in solid_nodes}):
        nodes.append({'nodeWeight': round(kg * scale, 2)})
        nodes += node_rows([n for n in solid_nodes if n[4] == kg])
    nodes += [{'frictionCoef': 0.7, 'nodeMaterial': '|NM_METAL'}, {'group': ''}]

    part = {
        'information': {'authors': 'MadMerick', 'name': 'EF-2 Waler Lifter (test frame)', 'value': 2400000},
        'slotType': 'main',
        'slots': [['type', 'default', 'description']]
                 + [['ef_packhorse_hold_' + place, '', f'Cargo Hold ({place})'] for place, _y in HOLD],
        'refNodes': [['ref:', 'back:', 'left:', 'up:'], ['s3fc', 's4fc', 's3fl', 's3rc']],
        'cameraExternal': {'distance': 26, 'distanceMin': 12, 'offset': {'x': 0, 'y': 0.5, 'z': 2.5}, 'fov': 65},
        'camerasInternal': [
            # The type 'driver' makes it the game's own driver camera, as in a car: it moves with the seat keys, leans with
            # the helicopter and looks over the shoulder. Without a type it was a fixed one. The pilot sits on the right.
            ['type', 'x', 'y', 'z', 'fov', 'id1:', 'id2:', 'id3:', 'id4:', 'id5:', 'id6:'],
            {'nodeWeight': 1.5}, {'beamSpring': 500, 'beamDamp': 60}, {'selfCollision': False}, {'collision': False},
            {'rightHandCamera': True},
            ['driver', -0.75, -5.22, 2.22, 70, 's0fr', 's0rr', 's0fc', 's1fr', 's1rr', 's0rc',
             {'isInside': True, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}],
        ],
        'controller': [['fileName'], ['efHeliFlight', {}], ['efHeliDoors', {}]],
        'flexbodies': [['mesh', '[group]:', 'nonFlexMaterials']] + [[m, ['efp_frame']] for m in MESHES]
                       + [['efp_wheels_' + k, ['efp_axle_' + k]] for k in GEAR]
                       + [['efp_rim_' + k, ['wheel_' + k.upper()]] for k in GEAR]
                       + [['efp_tyre_' + k, ['wheel_' + k.upper(), 'tire_' + k.upper()]] for k in GEAR],
        'props': [['func', 'mesh', 'idRef:', 'idX:', 'idY:', 'baseRotation', 'rotation', 'translation', 'min', 'max',
                   'offset', 'multiplier']]
                 + [[value, mesh, s + 'fr', s + 'fl', s + 'rr', NONE, {**NONE, axis: 1}, NONE, -max(360, abs(degrees)), max(360, abs(degrees)), 0, degrees]
                    + ([{'breakGroup': LOSES[mesh]}] if mesh in LOSES else [])
                    for value, mesh, s, axis, degrees in PROPS]
                 + [[value, mesh, 's0fr', 's0fl', 's0rr', NONE, {**NONE, axis: 1}, NONE, -abs(degrees), abs(degrees), 0, degrees] for value, mesh, axis, degrees in CONTROLS]
                 + [[value, mesh, 's0fr', 's0fl', 's0rr', NONE, NONE, {**NONE, 'y': metres}, -1, 1, 0, 1] for value, mesh, metres in PEDALS]
                 + [[value, 'efp_needle_' + name, 's0fr', 's0fl', 's0rr', {**NONE, 'x': round(TILT_DEG, 3)}, {**NONE, 'y': -1},
                     NONE, -20000, 20000, 0, per] for name, value, per, *_ in NEEDLES + HORIZONS]
                 + [[value, 'efp_needle_' + name, 's0fr', 's0fl', 's0rr', {**NONE, 'x': round(TILT_DEG, 3)}, {**NONE, 'x': 1},
                     NONE, -360, 360, 0, round(per, 4)] for name, value, per, *_ in WINGS],
        **clicks,
        # The blur discs show only once the rotors are up to speed, and broken glass turns white with cracks. A
        # lit warning light shows its place on the dials' picture. 'off' is each
        # mesh's own material: the game puts that back by itself when the value is 0.
        'glowMap': {MATERIALS[key][0]: {'simpleFunction': {value: 1}, 'off': MATERIALS[key][0], 'on': on}
                    for key, value, on in (('blur_f', 'efh_blur_f', BLUR), ('blur_r', 'efh_blur_r', BLUR), ('glass', 'efh_glass_cab', CRACKED),
                                           ('glass_l', 'efh_glass_l', CRACKED), ('glass_r', 'efh_glass_r', CRACKED),
                                           *((f'lamp{i}', value, MATERIALS['dial'][0]) for i, value in enumerate(LAMPS) if value), *CYCLICS)},
        'nodes': nodes,
        'beams': [['id1:', 'id2:'], dict(FRAME)] + [list(b) for b in beams]
                 + [dict(SKIN)] + [list(b) for b in skin_beams]
                 + [dict(LEG_BEAM)] + [list(b) for b in leg_beams]
                 + [dict(LATCH_BEAM)] + [list(b) for b in latch_beams]
                 + [x for kind, group in solid_beams.items() for x in [dict(SOLID[kind])] + [b if isinstance(b, dict) else list(b) for b in group]]
                 + leg_struts(pos, weights),              # last, so their settings reach no other beam
        'hydros': steering(),
        'pressureWheels': wheels(),
        'energyStorage': [['type', 'name'], ['fuelTank', 'mainTank']],
        'mainTank': {'energyType': 'diesel', 'fuelCapacity': TANK_LITRES, 'startingFuelCapacity': START_LITRES, 'fuel': {'[engineGroup]:': ['fuel']}},
        'triangles': [['id1:', 'id2:', 'id3:'], {'dragCoef': 0, 'liftCoef': 0}] + [t if isinstance(t, dict) else list(t) for t in tris],
    }
    # A beam option set inside the list stays set for later beams in the same section; end on the frame's values.
    part['beams'].append(dict(FRAME))
    return {'ef_packhorse': part}, pos, every, scale


def srgb(c):
    return round(1.055 * c ** (1 / 2.4) - 0.055 if c > 0.0031308 else 12.92 * c, 4)


def materials():
    out = {}
    for key, (name, rgb, rough, metal, alpha, glow) in MATERIALS.items():
        names = textures(key)
        if key == 'dial':               # the instrument faces and screens are lit from behind
            out[name] = {'name': name, 'mapTo': name, 'class': 'Material',
                         'Stages': [{'colorMap': TEXTURES + names[0], 'emissive': True}, {}, {}, {}]}
            continue
        if names:                       # painted and textured surfaces use the game's newer, physical materials
            colour, bumps, roughness, tint = names
            stage = {'baseColorMap': TEXTURES + colour, 'metallicFactor': metal}
            if tint:
                stage['baseColorFactor'] = [srgb(c) for c in rgb] + [1]
            if bumps:
                stage['normalMap'] = TEXTURES + bumps
            stage.update({'roughnessMap': TEXTURES + roughness} if roughness else {'roughnessFactor': rough})
            out[name] = {'name': name, 'mapTo': name, 'class': 'Material', 'version': 1.5, 'activeLayers': 1,
                         'Stages': [stage, {}, {}, {}]}
            continue
        m = {'name': name, 'mapTo': name, 'class': 'Material',
             'Stages': [{'diffuseColor': [srgb(c) for c in rgb] + [alpha]}, {}, {}, {}]}
        if glow >= 0.5:                 # lamps, screens and gauge marks show in the dark
            m['Stages'][0]['emissive'] = True
        if alpha < 1:
            m['translucent'] = True
            m['translucentBlendOp'] = 'LerpAlpha'
            m['translucentZWrite'] = False
        out[name] = m
    # The blur discs' own materials can't be seen; the one swapped in when they spin can.
    out[BLUR] = {**out[MATERIALS['blur_f'][0]], 'name': BLUR, 'mapTo': BLUR}
    for key in ('blur_f', 'blur_r', *(f'lamp{i}' for i, value in enumerate(LAMPS) if value)):
        out[MATERIALS[key][0]]['Stages'] = [{'diffuseColor': [0, 0, 0, 0]}, {}, {}, {}]
    out[CRACKED] = {**out[MATERIALS['glass'][0]], 'name': CRACKED, 'mapTo': CRACKED,
                    'Stages': [{'colorMap': TEXTURES + 'efp_cracked.color.png', 'diffuseColor': [1, 1, 1, 1]}, {}, {}, {}]}
    return out


def main():
    jbeam, pos, every, scale = build()
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / 'ef_packhorse.jbeam').write_text(json.dumps(jbeam, indent=1) + '\n')
    (OUT / 'ef_packhorse_cargo.jbeam').write_text(json.dumps(cargo_parts(station_nodes()), indent=1) + '\n')
    for config, fitted in (('lifter', False), ('freight', True)):
        parts = {'ef_packhorse_hold_' + place: hold_part(place) if fitted else '' for place, _y in HOLD}
        (OUT / f'{config}.pc').write_text(json.dumps({'format': 2, 'model': 'ef_packhorse', 'mainPartName': 'ef_packhorse', 'parts': parts, 'vars': {}}, indent=2) + '\n')
    (OUT / 'main.materials.json').write_text(json.dumps(materials(), indent=1) + '\n')
    total = sum(n[4] * scale for n in every)               # without the wheels
    mid = [sum(n[k] * n[4] * scale for n in every) / total for k in (1, 2, 3)]
    print(f'{len(every)} nodes, {total:.0f} kg, centre of mass x {mid[0]:.2f} y {mid[1]:.2f} z {mid[2]:.2f}')


if __name__ == '__main__':
    main()
