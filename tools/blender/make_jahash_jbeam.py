#!/usr/bin/env python3
"""Writes the EF-3 Jahash's jbeam, materials and configurations for MadMerick's bush plane, by docs/PLANE.md.

    python tools/blender/make_jahash_jbeam.py

Needs numpy. The frame is a stiff truss: rings of six nodes along the body, box spars in the wings, a braced tail and
three sprung wheel legs. The air is not in the jbeam at all: efPlaneFlight.lua works out its forces and pushes the
nodes, so every triangle here is for collisions only. The node weights are worked out so that the empty aircraft has the
weight, balance and inertia the flight maths was made for. The meshes come from export_jahash.py. Axes as in BeamNG:
forward is minus Y, left is plus X, up is plus Z, in metres.
"""
import itertools
import json
import math
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import jahash_gauges as G  # noqa: E402
import jahash_layout as L  # noqa: E402
from jahash_materials import MATERIALS  # noqa: E402
from jahash_skin import textures  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'mod' / 'earth_freight' / 'vehicles' / 'ef_jahash'
BLUR, UNSEEN = 'efj_prop_blur_on', 'efj_unseen'         # what the game swaps in once the propeller is up to speed
# The blur's layers: (material key, electrics value, what the game swaps in). The first disc and ring come in once the
# propeller is up to speed, the others as the power rises (sound.lua's BLUR_MID and BLUR_FULL), so it thickens and its
# yellow tip ring brightens.
BLURS = [('blur', 'efj_blur', BLUR), ('blur_tip', 'efj_blur', 'efj_prop_tip_on'),
         ('blur_mid', 'efj_blur_mid', 'efj_prop_mid_on'), ('blur_mid_tip', 'efj_blur_mid', 'efj_prop_mid_tip_on'),
         ('blur_full', 'efj_blur_full', 'efj_prop_full_on'), ('blur_full_tip', 'efj_blur_full', 'efj_prop_full_tip_on')]
CRACKED = 'efj_glass_cracked'                           # and once the glass has broken: the Waler's cracks

# Weight with the pilot and nothing else, balance point (y, z) and inertia about it (pitch, roll, yaw; kg m2). Weight and
# balance are balance.lua's; the inertia is near docs/PLANE.md's target for the full aircraft less its fuel and freight.
EMPTY_KG, CENTRE = 1490, (-0.02, 1.85)
INERTIA = (11000, 7100, 15500)

# Rings along the body: (name, y, half width, floor height, roof height).
RINGS = [('n0', -4.45, 0.36, 1.10, 1.90), ('n1', -3.55, 0.50, 0.90, 2.05), ('n2', -2.25, 0.72, 0.90, 2.10),
         ('c0', -1.00, 0.95, 0.90, 2.80), ('c1', 0.216, 0.95, 0.90, 2.80), ('c2', 1.30, 0.95, 0.90, 2.80),
         ('c3', 2.60, 0.95, 0.90, 2.65), ('t0', 3.90, 0.80, 1.20, 2.45), ('t1', 5.20, 0.50, 1.95, 2.32), ('t2', 6.80, 0.17, 2.25, 2.52)]
WING_X, SPARS, WING_DEEP = (2.2, 3.75, 5.3, 7.1), (('f', -0.45), ('r', 0.85)), 0.1     # each wing: stations, spars, half its depth
FRAME = {'beamSpring': 4000000, 'beamDamp': 250, 'beamDeform': 90000, 'beamStrength': 'FLT_MAX'}
# The tail's nodes are light, and beams as stiff as the cabin's would shake them apart.
TAIL_BEAM = {**FRAME, 'beamSpring': 1000000, 'beamDamp': 200, 'beamDeform': 45000}
WING_BEAM = {**FRAME, 'beamDamp': 1000}
# Where a wing tip, a whole wing and the tail are joined on. The outer joint gives first. Hit hard enough they bend, and
# efPlaneFlight.lua breaks the joint once one has bent too far (earthFreightPlane/damage.lua): (group, the joint's beams).
TIP_DEFORM = 50000
JOINTS = ('efj_tip_l', 'efj_tip_r', 'efj_wing_l', 'efj_wing_r', 'efj_tail')
MOUNT_BEAM = {'beamSpring': 300000, 'beamDamp': 60, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}

# The wheel legs. As on the Waler, each is a small stiff carrier held by level arms to a ring, low and high, so it can only
# slide straight up and down; two struts from its low corners to a roof carry the weight, and past its stroke a bump stop takes
# over. arms = the ring the arms reach to, strut = the ring whose roof carries the struts. Rates are for a whole leg.
LEG_BEAM = {'beamSpring': 3000000, 'beamDamp': 250, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}
# In a crash the legs give way: newtons on one of a leg's two struts, on its two bump stops, and on the arms that hold it.
STRUT_DEFORM, STOP_DEFORM, ARM_DEFORM = 52000, 45000, 90000
LEGS = {
    'n': {'at': L.NOSE_WHEEL, 'r': L.NOSE_R, 'arms': 'n2', 'strut': 'n1', 'axle': 0.12, 'stroke': 0.13, 'spring': 90000, 'damp': 7000, 'rebound': 10000},
    'l': {'at': L.MAIN_WHEEL, 'r': L.MAIN_R, 'arms': 'c1', 'strut': 'c2', 'axle': 0.19, 'stroke': 0.2, 'spring': 110000, 'damp': 9000, 'rebound': 13000},
    'r': {'at': (-L.MAIN_WHEEL[0], L.MAIN_WHEEL[1]), 'r': L.MAIN_R, 'arms': 'c1', 'strut': 'c2', 'axle': 0.19, 'stroke': 0.2, 'spring': 110000, 'damp': 9000, 'rebound': 13000},
}
STOP_SPRING, STOP_DAMP = 1600000, 12000
CORNER_X, KNUCKLE_Y, FORK_Y = 0.16, -0.3, 0.35
STEER_DEG = 35                          # the nose wheel at full pedal; keep it as in earthFreightPlane/ground.lua
STEER_BEAM = {'beamSpring': 2000000, 'beamDamp': 250, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}


def tyre(rays, hub_kg, tyre_kg, **more):
    """One of the game's own wheels. The springs go with the nodes' weight, by the game's own ratios for a firm tyre."""
    k = tyre_kg / 0.8
    big = {'Deform': 'FLT_MAX', 'Strength': 'FLT_MAX'}
    out = {
        'disableMeshBreaking': True, 'disableHubMeshBreaking': True, 'hasTire': True,
        'enableTireReinfBeams': False, 'enableTireLbeams': True, 'enableTireSideReinfBeams': False,
        'enableTreadReinfBeams': True, 'enableTirePeripheryReinfBeams': True, 'wheelOffset': 0, 'numRays': rays,
        'hubNodeWeight': hub_kg, 'hubNodeMaterial': '|NM_METAL', 'hubFrictionCoef': 0.5,
        'wheelSideBeamSpring': 130000 * k, 'wheelSideBeamDamp': 80 * k, 'wheelSideBeamSpringExpansion': 691500 * k, 'wheelSideBeamDampExpansion': 80 * k,
        'wheelSideTransitionZone': 0.08, 'wheelSideBeamPrecompression': 0.99,
        'wheelReinfBeamSpring': 25000 * k, 'wheelReinfBeamDamp': 190 * k, 'wheelReinfBeamDampCutoffHz': 500, 'wheelReinfBeamPrecompression': 0.99,
        'nodeWeight': tyre_kg, 'nodeMaterial': '|NM_RUBBER', 'triangleCollision': False, 'dragCoef': 0,
        'frictionCoef': 1.0, 'slidingFrictionCoef': 1.0, 'treadCoef': 0.8,
        'noLoadCoef': 1.35, 'loadSensitivitySlope': 0.0001, 'fullLoadCoef': 0.6, 'softnessCoef': 0.7,
        'enableBrakeThermals': False, 'selfCollision': False, 'collision': True,
    }
    for name in ('hubTread', 'hubPeriphery', 'hubSide'):
        out[name + 'BeamSpring'], out[name + 'BeamDamp'] = 1100000 * hub_kg, 6 * hub_kg
    out['hubBeamDeform'] = out['hubBeamStrength'] = 'FLT_MAX'
    for name, spring, damp in (('Tread', 160000, 110), ('TreadReinf', 260000, 85), ('Periphery', 100000, 65), ('PeripheryReinf', 150000, 55)):
        out.update({f'wheel{name}BeamSpring': spring * k, f'wheel{name}BeamDamp': damp * k,
                    f'wheel{name}BeamDampCutoffHz': 500, f'wheel{name}BeamPrecompression': 0.99})
    for name in ('Side', 'Tread', 'Periphery'):
        out.update({f'wheel{name}Beam{what}': value for what, value in big.items()})
    return {n: round(x, 3) if isinstance(x, float) else x for n, x in {**out, **more}.items()}


# Soft bush tyres. Only the main wheels brake: about 0.45 g with a full load.
TYRES = {
    'n': tyre(12, 0.4, 0.3, radius=L.NOSE_R, tireWidth=0.19, hubRadius=0.145, hubWidth=0.17, pressurePSI=45, brakeTorque=0, parkingTorque=0),
    'm': tyre(14, 0.6, 0.45, radius=L.MAIN_R, tireWidth=0.36, hubRadius=0.245, hubWidth=0.33, pressurePSI=32, brakeTorque=2900, parkingTorque=4500),
}


def tyre_of(k):
    return TYRES['n' if k == 'n' else 'm']


def wheel_kg(k):
    return 2 * tyre_of(k)['numRays'] * (tyre_of(k)['hubNodeWeight'] + tyre_of(k)['nodeWeight'])


TANK_LITRES, START_LITRES = 460, 230    # diesel, which turbines burn happily and the pumps sell; its weight is in the wing roots
NONE = {'x': 0, 'y': 0, 'z': 0}
# The turning parts: (electrics value, mesh, axis, degrees at 1), each about its own origin. The nodes they go by give the
# axes left and up, so a turn about x lifts what is behind the hinge.
PROPS = [('efj_prop', 'efj_prop', 'y', -1),                                     # in degrees: clockwise from the seat
         ('efj_flap', 'efj_flap_l', 'x', -L.FLAP_DEG), ('efj_flap', 'efj_flap_r', 'x', -L.FLAP_DEG),
         ('efj_aileron', 'efj_aileron_l', 'x', -L.AILERON_DEG), ('efj_aileron', 'efj_aileron_r', 'x', L.AILERON_DEG),
         ('efj_elevator', 'efj_elevator', 'x', L.ELEVATOR_DEG),
         ('efj_rudder', 'efj_rudder_l', 'z', L.RUDDER_DEG), ('efj_rudder', 'efj_rudder_r', 'z', L.RUDDER_DEG),
         ('efj_hatch', 'efj_hatch', 'x', L.HATCH_OPEN_DEG),
         ('efj_lever', 'efj_power_lever', 'x', L.LEVER_TRAVEL_DEG),                     # 0 at idle, 1 at full, below 0 in reverse
         ('efj_flap_lever', 'efj_flap_lever', 'x', -L.FLAP_LEVER_TRAVEL_DEG)]           # 0 up, 0.5 half, 1 full
# The yokes turn with the ailerons, clockwise from the seat for a right roll, at each of their places.
PROPS += [('efj_aileron', f'efj_yoke_{side}{k}', 'y', -L.YOKE_TURN_DEG) for k in range(L.YOKE_PLACES) for side in 'lr']
# Only the place nearest the elevator's is seen: its materials are swapped for the real ones while efj_yoke_k is 1.
YOKES = [(f'yoke{k}_{part}', f'efj_yoke_{k}', MATERIALS[real][0]) for k in range(L.YOKE_PLACES)
         for part, real in (('metal', 'alloy'), ('grip', 'gasket'), ('mark', 'ivory'))]


def hinge_nodes(mesh):
    """The nodes a turning part goes by (one, one to its left, one above or behind), so that it leaves with its wing or tail."""
    side = mesh[-1]
    if mesh.startswith(('efj_flap', 'efj_aileron')):
        inner, outer = (f'w{side}{i + (0 if "flap" in mesh else 2)}rb' for i in (0, 1))
        right = outer if side == 'r' else inner
        return right, (inner if side == 'r' else outer), right[:-1] + 't'
    if mesh.startswith(('efj_elevator', 'efj_rudder')):
        return 'erb', 'elb', 'ert'
    ring = 'c0' if mesh.startswith(('efj_power_lever', 'efj_flap_lever', 'efj_yoke')) else {'efj_prop': 'n1', 'efj_hatch': 't1'}[mesh]
    return ring + 'fr', ring + 'fl', ring + 'rr'


def ring_nodes():
    out = []
    for name, y, half, floor, roof in RINGS:
        for k, z in (('f', floor), ('r', roof)):
            out += [(name + k + side, x, y, z) for side, x in (('l', half), ('c', 0.0), ('r', -half))]
    return out


def wing_nodes(side):
    s = 1 if side == 'l' else -1
    # The two bottom rear nodes of a piece are level: its flap or aileron takes its axes from them.
    return [(f'w{side}{i}{spar}{k}', s * x, y, L.wing_z(WING_X[i - i % 2] if spar + k == 'rb' else x) + up) for i, x in enumerate(WING_X) for spar, y in SPARS
            for k, up in (('t', WING_DEEP), ('b', -WING_DEEP))]


def piece_of(name):
    """The part of the aircraft a frame node belongs to, which is also its node group."""
    if name[0] == 'w':
        return ('efj_wing_' if name[2] in '01' else 'efj_tip_') + name[1]
    return 'efj_tail' if name[0] == 'e' else 'efj_frame'


def tail_nodes(side):
    s = 1 if side == 'l' else -1
    return [(f'e{side}f', s * 1.92, 6.35, 2.49), (f'e{side}r', s * 1.92, 7.2, 2.49),
            (f'e{side}t', s * 1.92, 6.75, 3.5), (f'e{side}b', s * 1.92, 6.75, 2.3), (f'e{side}m', s * 1.0, 6.7, 2.49)]


def leg_nodes(k, at):
    """One wheel leg: outer and inner axle end ao and ai, the leg's foot p, a top t, two low corners l1 and l2, a fork f and,
    for the nose, the knuckle h that steers with the axle. The low corners and the top stand level with the arms' ring."""
    leg = LEGS[k]
    x, y = leg['at']
    out = leg['axle'] if k != 'r' else -leg['axle']
    low, high = at[leg['arms'] + 'fl'][2], at[leg['arms'] + 'rl'][2]
    nodes = [('ao', x + out, y, leg['r']), ('ai', x - out, y, leg['r']), ('p', x, y, leg['r']), ('t', x, y, high),
             ('l1', x + CORNER_X, y, low), ('l2', x - CORNER_X, y, low), ('f', x, y + FORK_Y, leg['r'])]
    if k == 'n':
        nodes.insert(4, ('h', x, y + KNUCKLE_Y, leg['r']))
    return [(f'g{k}_{n}', *place) for n, *place in nodes]


def leg_carrier(k):
    """The stiff beams of one leg, and its level arms. The nose axle is held only to its knuckle and to the leg's foot and
    top, so it can turn about them."""
    arms = LEGS[k]['arms']
    still = ('p', 'l1', 'l2', 't', 'f') + (() if k == 'n' else ('ao', 'ai'))
    beams = list(itertools.combinations(still, 2))
    if k == 'n':
        beams += [p for p in itertools.combinations(('ao', 'ai', 'h', 'p', 't'), 2) if p != ('p', 't')]
    beams = [(f'g{k}_{a}', f'g{k}_{b}') for a, b in beams]
    sides = 'lcr' if k == 'n' else (k, 'c')
    return beams + [(f'g{k}_{n}', f'{arms}{level}{e}') for n, level in (('l1', 'f'), ('l2', 'f'), ('t', 'r')) for e in sides]


def mounts():
    """Small nodes where the main legs meet the cabin. A leg's mesh hangs between these and its axle, so it follows both."""
    out = []
    for k, s in (('l', 1), ('r', -1)):
        spots = (L.MOUNT, L.DRAG_MOUNT, (0.6, 1.35, 1.0), (0.85, 1.3, 1.4))
        out += [(f'm{k}{i}', s * x, y, z) for i, (x, y, z) in enumerate(spots)]
    return out


def leg_struts(at, weights):
    """The springs, dampers and bump stops, wound up by the newtons each leg carries empty, so the aircraft stands exactly as
    it is drawn and the legs drop when it lifts off."""
    rows = []
    for k, leg in LEGS.items():
        for n, side in (('l1', 'l' if k == 'n' else k), ('l2', 'r' if k == 'n' else k)):
            a, b = f'g{k}_{n}', f"{leg['strut']}r{side}"
            long = math.dist(at[a], at[b])
            up = (at[b][2] - at[a][2]) / long
            spring = leg['spring'] / 2 / up ** 2
            wound = weights[k] / 2 / up / spring
            rows += [{'beamType': '|BOUNDED', 'beamLongBound': 1, 'beamShortBound': 1, 'beamSpring': round(spring),
                      'beamDamp': round(leg['damp'] / 2 / up ** 2), 'beamDampRebound': round(leg['rebound'] / 2 / up ** 2),
                      'beamPrecompression': round(1 + wound / long, 5), 'beamDeform': STRUT_DEFORM, 'beamStrength': 'FLT_MAX'}, [a, b],
                     {'beamType': '|SUPPORT', 'beamSpring': STOP_SPRING // 2, 'beamDamp': STOP_DAMP // 2,
                      'beamDampRebound': STOP_DAMP // 2, 'beamPrecompression': round(1 - leg['stroke'] * up / long, 5), 'beamDeform': STOP_DEFORM}, [a, b]]
    return rows + [{'beamType': '|NORMAL', 'beamPrecompression': 1, 'beamLongBound': 1, 'beamShortBound': 1}]


def steering():
    """The nose wheel's ram. efj_steer (-1 to 1, + = right, from efPlaneFlight.lua) makes it longer, which turns the axle right."""
    axle = LEGS['n']['axle']
    straight, swing = math.hypot(axle, FORK_Y), 2 * axle * FORK_Y * math.sin(math.radians(STEER_DEG))
    limits = {'inLimit': round(math.sqrt(straight ** 2 - swing) / straight, 4), 'outLimit': round(math.sqrt(straight ** 2 + swing) / straight, 4)}
    return [['id1:', 'id2:'], {**STEER_BEAM, **limits, 'inputSource': 'efj_steer', 'inRate': 4, 'outRate': 4}, ['gn_ao', 'gn_f', {'inputFactor': 1}]]


def wheels():
    rows = [['name', 'hubGroup', 'group', 'node1:', 'node2:', 'nodeS', 'nodeArm:', 'wheelDir']]
    for k, name in (('n', 'NW'), ('l', 'ML'), ('r', 'MR')):
        rows += [dict(tyre_of(k)), [name, 'wheel_' + name, 'tire_' + name, f'g{k}_ao', f'g{k}_ai', 9999, f"g{k}_{'h' if k == 'n' else 'f'}", 1 if k == 'r' else -1]]
    return rows


def weigh(first, fixed):
    """Node weights as close as can be to the first guesses that give the whole aircraft its weight, balance and inertia.
    first = [(x, y, z, kg)]; fixed = the wheels' weights, which the game adds, as the same."""
    cy, cz = CENTRE

    def row(x, y, z):
        y, z = y - cy, z - cz
        return [1, y, z, y * y + z * z, x * x + z * z, x * x + y * y]
    a = np.array([row(*n[:3]) for n in first]).T
    want = np.array([EMPTY_KG, 0, 0, *INERTIA], float) - np.array([row(*n[:3]) for n in fixed]).T @ np.array([n[3] for n in fixed])
    guess = np.array([n[3] for n in first], float)
    guess *= want[0] / guess.sum()
    kg, turn = guess, np.zeros(len(want))
    scale = np.abs(a).max(1)
    a, want = a / scale[:, None], want / scale
    for _ in range(60):                 # each weight is its guess times exp(what its place asks for), so none goes negative
        kg = guess * np.exp(a.T @ turn)
        miss = want - a @ kg
        move = np.linalg.solve((a * kg) @ a.T, miss)
        turn += move * min(1, 1 / np.abs(a.T @ move).max())
    if abs(miss).max() > 1e-6 or min(kg / guess) < 0.35 or min(kg) < 2:
        raise SystemExit(f'no sensible weights: {min(kg / guess):.2f} to {max(kg / guess):.2f} of the first guesses, lightest {min(kg):.2f} kg')
    return kg


def skin(ring_at):
    """The outside, for collisions only."""
    tris = []

    def quad(a, b, p, q):               # a = ahead, b = behind; p and q side by side, p to the left when seen from outside
        tris.extend([(a + p, b + p, b + q), (a + p, b + q, a + q)])
    names = [r[0] for r in RINGS]
    for a, b in zip(names, names[1:]):
        for p, q in (('fr', 'fc'), ('fc', 'fl'), ('rl', 'rc'), ('rc', 'rr'), ('fl', 'rl'), ('rr', 'fr')):
            quad(a, b, p, q)
    a = names[0]                        # the nose
    tris += [(a + 'fl', a + 'rl', a + 'rc'), (a + 'fl', a + 'rc', a + 'fc'), (a + 'fc', a + 'rc', a + 'rr'), (a + 'fc', a + 'rr', a + 'fr')]
    for side in 'lr':
        for i in range(len(WING_X) - 1):
            n, o = f'w{side}{i}', f'w{side}{i + 1}'
            for k in 'tb':
                sheet = [(n + 'f' + k, o + 'f' + k, o + 'r' + k), (n + 'f' + k, o + 'r' + k, n + 'r' + k)]
                sheet = sheet if (side == 'l') != (k == 't') else [t[::-1] for t in sheet]
                tris += [{'breakGroup': f'efj_tip_{side}'}] + sheet + [{'breakGroup': ''}] if i == 1 else sheet
        e = 'e' + side
        fin = [(e + 'f', e + 't', e + 'r'), (e + 'f', e + 'r', e + 'b')]
        tris += fin if side == 'l' else [t[::-1] for t in fin]
        tris += [(e + 'f', e + 'm', e + 'r')] if side == 'l' else [(e + 'r', e + 'm', e + 'f')]
    return tris


def build():
    rings = ring_nodes()
    wings = {k: wing_nodes(k) for k in 'lr'}
    tails = {k: tail_nodes(k) for k in 'lr'}
    at = {n[0]: n[1:] for n in rings}
    legs = {k: leg_nodes(k, at) for k in LEGS}
    small = mounts()
    hub = [('hub', *L.PROP_HUB)]
    frame = rings + wings['l'] + wings['r'] + tails['l'] + tails['r'] + hub
    moving = [n for group in legs.values() for n in group]
    every = frame + moving + small
    at = {n[0]: n[1:] for n in every}

    # First guesses, from docs/PLANE.md's weight budget: the engine at the nose, then the cabin, wings and tail.
    def guess(n):
        name = n[0]
        if name == 'hub':
            return 45
        if name[:2] in ('n0', 'n1'):
            return 17
        if name[:2] == 'n2' or name[:2] == 'c0':
            return 28
        if name[0] == 'c':
            return 26 if name[2] == 'f' else 28
        if name[0] == 't':
            return {'0': 7, '1': 5, '2': 3}[name[1]]
        if name[0] == 'w':
            return 11 - 2 * int(name[2])
        return {'e': 5, 'g': 5, 'm': 3}[name[0]]
    fixed = [(leg['at'][0], leg['at'][1], leg['r'], wheel_kg(k)) for k, leg in LEGS.items()]
    kg = dict(zip((n[0] for n in every), weigh([(*n[1:], guess(n)) for n in every], fixed)))

    nose, main = L.NOSE_WHEEL[1], L.MAIN_WHEEL[1]
    share = (main - CENTRE[0]) / (main - nose)
    weights = {k: (EMPTY_KG * (share if k == 'n' else (1 - share) / 2) - wheel_kg(k) - sum(kg[n[0]] for n in legs[k])) * 9.81 for k in LEGS}

    # The frame. Every ring to itself and the next; every wing station to itself and the next.
    beams = set()

    def tie(group, other=None):
        for a, b in itertools.combinations(group, 2) if other is None else itertools.product(group, other):
            beams.add((a, b))
    ring = {r[0]: [r[0] + k + e for k in 'fr' for e in 'lcr'] for r in RINGS}
    order = list(ring)
    for name in order:
        tie(ring[name])
    for a, b in zip(order, order[1:]):
        tie(ring[a], ring[b])
    tie(['hub'], ring['n0'])
    tie(['hub'], ring['n1'])
    for side in 'lr':
        bays = [[n[0] for n in wings[side] if n[0][2] == str(i)] for i in range(len(WING_X))]
        for bay in bays:
            tie(bay)
        for a, b in zip(bays, bays[1:]):
            tie(a, b)
        tie(bays[0], [f'{c}{k}{e}' for c in ('c0', 'c1', 'c2') for k in 'fr' for e in (side, 'c')])
        tie(bays[1], [f'{c}f{side}' for c in ('c0', 'c1', 'c2')])                  # the lift strut
        tie([n for n in bays[2] + bays[1] if n[-1] == 't'], [f'{c}r{side}' for c in ('c0', 'c2')])
        fin = [n[0] for n in tails[side]]
        tie(fin)
        tie(fin, ring['t2'])
        tie(fin, [f't1{k}{e}' for k in 'fr' for e in 'lr'])
    for n in 'frtb':                    # the two fins hold each other upright
        tie(['el' + n], ['er' + n, 'ert' if n != 't' else 'erb'])
    kinds, joints = [(FRAME, []), (WING_BEAM, []), (TAIL_BEAM, [])], {name: [] for name in JOINTS}
    for b in sorted(beams):
        pieces = {piece_of(n) for n in b}
        if len(pieces) == 2:            # held by the outermost of the two
            joints[next(j for j in JOINTS if j in pieces)].append(b)
            continue
        first = {n[0] for n in b} | {n[:2] for n in b}
        kinds[2 if first & {'t1', 't2', 'e'} else 1 if 'w' in first else 0][1].append(b)
    leg_beams = [b for k in LEGS for b in leg_carrier(k)]
    arm_beams = [b for b in leg_beams if b[1][0] != 'g']
    leg_beams = [b for b in leg_beams if b[1][0] == 'g']
    mount_beams = []
    for k in 'lr':
        own = [n[0] for n in small if n[0][1] == k]
        near = [f'{c}{z}{e}' for c in ('c1', 'c2', 'c3') for z in 'fr' for e in (k, 'c')]
        mount_beams += list(itertools.combinations(own, 2)) + [(a, b) for a in own for b in near]

    fuel = {n[0] for k in 'lr' for n in wings[k] if n[0][2:4] == '0f'} | {'c1rl', 'c1rr'}

    def rows(group):
        out = []
        for n in group:
            out.append([n[0], *(round(q, 3) for q in n[1:]), {'nodeWeight': round(float(kg[n[0]]), 3), **({'engineGroup': 'fuel'} if n[0] in fuel else {})}])
        return out
    nodes = [['id', 'posX', 'posY', 'posZ'],
             {'collision': True, 'selfCollision': False, 'frictionCoef': 0.6, 'nodeMaterial': '|NM_METAL'}]
    for piece in ('efj_frame',) + JOINTS:
        nodes += [{'group': piece}] + rows([n for n in frame if piece_of(n[0]) == piece])
    nodes += [{'collision': False}]
    # What moves or can tear off is not in efj_frame: the body's meshes follow every node of that group, and would stretch.
    for k, group in legs.items():
        turning = 5 if k == 'n' else len(group)
        nodes += [{'group': 'efj_axle_' + k}] + rows(group[:turning])
        nodes += [{'group': 'efj_leg_' + k}] + rows(group[turning:]) if turning < len(group) else []
    for k in 'lr':
        nodes += [{'group': 'efj_mount_' + k}] + rows([n for n in small if n[0][1] == k])
    nodes += [{'collision': True, 'group': ''}]

    fitted = ['efj_body', 'efj_glass', 'efj_cockpit', 'efj_cabin', 'efj_dash', 'efj_lining', 'efj_prop_blur']
    camera = [['type', 'x', 'y', 'z', 'fov', 'id1:', 'id2:', 'id3:', 'id4:', 'id5:', 'id6:'],
              {'nodeWeight': 1.5}, {'beamSpring': 500, 'beamDamp': 60}, {'selfCollision': False}, {'collision': False}]
    steady = {'isInside': True, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}
    part = {
        'information': {'authors': 'MadMerick', 'name': 'EF-3 Jahash (test aircraft)', 'value': 900000},
        'slotType': 'main',
        'slots': [['type', 'default', 'description'], ['ef_jahash_load', '', 'Freight Bay']],
        'refNodes': [['ref:', 'back:', 'left:', 'up:'], ['c1fc', 'c2fc', 'c1fl', 'c1rc']],
        'cameraExternal': {'distance': 17, 'distanceMin': 7, 'offset': {'x': 0, 'y': 0.6, 'z': 1.6}, 'fov': 65},
        'camerasInternal': camera + [
            # The pilot sits on the left. 'driver' is the game's own driver camera, as in a car.
            ['driver', *L.EYE, 70, 'n2fl', 'n2rl', 'c0fl', 'c0rl', 'c0rc', 'n2rc', steady],
            # From the back of the freight bay, over the boxes.
            ['cargo', 0.0, 2.35, 2.05, 80, 'c2fl', 'c2rl', 'c2fr', 'c3rr', 'c3fc', 'c3rl', steady]],
        'controller': [['fileName'], ['efPlaneFlight', {}]],
        'flexbodies': [['mesh', '[group]:', 'nonFlexMaterials']] + [[m, ['efj_frame']] for m in fitted] + [[m, [m]] for m in JOINTS]
                      + [['efj_fork_n', ['efj_axle_n']]] + [['efj_leg_' + k, ['efj_axle_' + k, 'efj_mount_' + k]] for k in 'lr']
                      + [['efj_rim_' + k, ['wheel_' + n]] for k, n in (('n', 'NW'), ('l', 'ML'), ('r', 'MR'))]
                      + [['efj_tyre_' + k, ['wheel_' + n, 'tire_' + n]] for k, n in (('n', 'NW'), ('l', 'ML'), ('r', 'MR'))],
        'props': [['func', 'mesh', 'idRef:', 'idX:', 'idY:', 'baseRotation', 'rotation', 'translation', 'min', 'max', 'offset', 'multiplier']]
                 + [[value, mesh, *hinge_nodes(mesh), NONE, {**NONE, axis: 1}, NONE, -360, 360, 0, degrees]
                    + ([{'breakGroup': 'efj_blades'}] if mesh == 'efj_prop' else [])     # taken away when it is smashed
                    for value, mesh, axis, degrees in PROPS]
                 + [[value, 'efj_needle_' + name, 'c0fr', 'c0fl', 'c0rr', {**NONE, 'x': round(G.TILT_DEG, 3)}, {**NONE, axis: way},
                     NONE, -20000, 20000, 0, round(per, 4)]
                    for axis, way, needles in (('y', -1, G.NEEDLES + [G.HORIZON, G.SLIP]), ('x', 1, [G.WINGS])) for name, value, per, *_ in needles],
        # Up to speed, the blades give way to a blur. 'off' is each mesh's own material: the game puts that back itself.
        'glowMap': {MATERIALS[key][0]: {'simpleFunction': {value: 1}, 'off': MATERIALS[key][0], 'on': on}
                    for key, value, on in BLURS + YOKES + [('blade', 'efj_blur', UNSEEN), ('blade_tip', 'efj_blur', UNSEEN)]}
                   | {MATERIALS['glass'][0]: {'simpleFunction': {'efj_lost_glass': 1}, 'off': MATERIALS['glass'][0], 'on': CRACKED}}
                   # A lit warning light shows its place on the dials' picture.
                   | {MATERIALS[f'lamp{i}'][0]: {'simpleFunction': {value: 1}, 'off': MATERIALS[f'lamp{i}'][0], 'on': MATERIALS['dial'][0]}
                      for i, (_words, _colour, value) in enumerate(G.LAMPS)},
        'nodes': nodes,
        'beams': [['id1:', 'id2:']] + [x for kind, own in kinds for x in [dict(kind)] + [list(b) for b in own]]
                 + [x for name, own in joints.items() for x in
                    [{**(TAIL_BEAM if name == 'efj_tail' else WING_BEAM), 'breakGroup': name, **({'beamDeform': TIP_DEFORM} if 'tip' in name else {})}]
                    + [list(b) for b in own]] + [{'breakGroup': ''}]
                 + [dict(MOUNT_BEAM)] + [list(b) for b in mount_beams]
                 + [dict(LEG_BEAM)] + [list(b) for b in leg_beams] + [{'beamDeform': ARM_DEFORM}] + [list(b) for b in arm_beams]
                 + leg_struts(at, weights) + [dict(FRAME)],     # a setting stays on for later beams, so end on the frame's
        'hydros': steering(),
        'pressureWheels': wheels(),
        'energyStorage': [['type', 'name'], ['fuelTank', 'mainTank']],
        'mainTank': {'energyType': 'diesel', 'fuelCapacity': TANK_LITRES, 'startingFuelCapacity': START_LITRES, 'fuel': {'[engineGroup]:': ['fuel']}},
        'triangles': [['id1:', 'id2:', 'id3:'], {'dragCoef': 0, 'liftCoef': 0}] + [t if isinstance(t, dict) else list(t) for t in skin(at)],
    }
    return {'ef_jahash': part}, every, kg, fixed


def load_part():
    """Three of the game's own L cargo boxes, each in its own slot as on the game's pickup, strapped down to the deck. The box
    parts, their meshes and their nodes are the game's; the career (earthFreight/cargo.lua) counts each as an L box."""
    out, straps, beams = [], [], []
    for letter, y in L.BOXES:
        slot, strap = 'cargo_load_box_L_' + letter, f'box_{letter}__crate_Strap'
        out.append([slot, [slot], [], slot, 'Box ' + letter,
                    {'coreSlot': True, 'nodeMove': {'x': 0, 'y': y, 'z': L.BOX_Z}, 'variables': {'$dragCoef': 0}}])
        straps += [{'deformGroup': strap, 'deformMaterialBase': 'woodplanks', 'deformMaterialDamaged': 'invis'},
                   ['woodplanks_straps_boxutility_small', ['box_' + letter], [],
                    {'pos': {'x': 0, 'y': y, 'z': L.BOX_Z + 0.01}, 'rot': NONE, 'scale': {'x': 0.57, 'y': 0.6, 'z': 0.51}}]]
        near = sorted(('c0', 'c1', 'c2', 'c3'), key=lambda c: abs(next(r[1] for r in RINGS if r[0] == c) - y))[:2]
        beams += [{'breakGroup': strap}, {'deformGroup': strap}]
        beams += [[f'box_{letter}_{n}', f'{c}{e}'] for n in (5, 7, 8, 12, 14) for c in near for e in ('fl', 'fr', 'rc')]
    return {'ef_jahash_load_3L': {
        'information': {'authors': 'MadMerick', 'name': 'Three Load Boxes, Strapped', 'value': 0},
        'slotType': 'ef_jahash_load',
        'slots2': [['name', 'allowTypes', 'denyTypes', 'default', 'description']] + out,
        'flexbodies': [['mesh', '[group]:', 'nonFlexMaterials']] + straps + [{'deformGroup': ''}],
        'beams': [['id1:', 'id2:'], {'beamPrecompression': 1, 'beamType': '|NORMAL', 'beamLongBound': 1, 'beamShortBound': 1},
                  {'beamSpring': 750000, 'beamDamp': 100, 'beamDeform': 22000, 'beamStrength': 60000}] + beams
                 + [{'breakGroup': ''}, {'deformGroup': ''}],
    }}


def srgb(c):
    return round(1.055 * c ** (1 / 2.4) - 0.055 if c > 0.0031308 else 12.92 * c, 4)


def materials():
    out = {}

    def flat(name, rgb, alpha, glow=False):
        m = {'name': name, 'mapTo': name, 'class': 'Material', 'Stages': [{'diffuseColor': [srgb(c) for c in rgb] + [alpha]}, {}, {}, {}]}
        if glow:
            m['Stages'][0]['emissive'] = True
        if alpha < 1:
            m.update({'translucent': True, 'translucentBlendOp': 'LerpAlpha', 'translucentZWrite': False})
        out[name] = m
    for key, (name, rgb, rough, metal, alpha, glow) in MATERIALS.items():
        if glow or alpha < 1:
            flat(name, rgb, alpha, glow > 0)
        else:
            out[name] = {'name': name, 'mapTo': name, 'class': 'Material', 'version': 1.5, 'activeLayers': 1,
                         'Stages': [{'baseColorFactor': [srgb(c) for c in rgb] + [1], 'metallicFactor': metal, 'roughnessFactor': rough}, {}, {}, {}]}
            worn = textures(key)
            if worn:
                stage = out[name]['Stages'][0]
                stage.update({'baseColorMap': worn[0], 'normalMap': worn[1]})
                if worn[2]:
                    del stage['roughnessFactor']
                    stage['roughnessMap'] = worn[2]
    for key, _value, on in BLURS:
        flat(on, MATERIALS[key][1], MATERIALS[key][4])
    out[CRACKED] = {**out[MATERIALS['glass'][0]], 'name': CRACKED, 'mapTo': CRACKED,
                    'Stages': [{'colorMap': '/vehicles/ef_packhorse/textures/efp_cracked.color.png', 'diffuseColor': [1, 1, 1, 1]}, {}, {}, {}]}
    flat(UNSEEN, (0, 0, 0), 0)
    for key, _value, _on in BLURS:      # the disc is unseen until it is swapped in
        flat(MATERIALS[key][0], (0, 0, 0), 0)
    for i in range(len(G.LAMPS)):       # and so are the lit warning lights
        flat(MATERIALS[f'lamp{i}'][0], (0, 0, 0), 0)
    name = MATERIALS['dial'][0]         # the instrument faces are lit from behind
    out[name] = {'name': name, 'mapTo': name, 'class': 'Material',
                 'Stages': [{'colorMap': '/vehicles/ef_jahash/textures/efj_dials.color.png', 'emissive': True}, {}, {}, {}]}
    return out


def main():
    jbeam, every, kg, fixed = build()
    OUT.mkdir(parents=True, exist_ok=True)

    def write(name, what):
        (OUT / name).write_text(json.dumps(what, indent=1) + '\n')
    write('ef_jahash.jbeam', jbeam)
    write('ef_jahash_load.jbeam', load_part())
    write('main.materials.json', materials())
    for config, load in (('empty', ''), ('freight', 'ef_jahash_load_3L')):
        write(config + '.pc', {'format': 2, 'model': 'ef_jahash', 'mainPartName': 'ef_jahash', 'parts': {'ef_jahash_load': load}, 'vars': {}})
    lightest = min(kg, key=kg.get)
    print(f'{len(every)} nodes, {sum(kg.values()) + sum(n[3] for n in fixed):.1f} kg with the wheels; lightest {lightest} {kg[lightest]:.2f} kg, heaviest {max(kg.values()):.1f} kg')


if __name__ == '__main__':
    main()
