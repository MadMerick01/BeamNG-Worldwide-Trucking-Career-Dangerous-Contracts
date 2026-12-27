#!/usr/bin/env python3
"""Writes the EF-4 test rocket's frame (ef_rocket.jbeam) and its materials for the game, from the numbers of MadMerick's model.

    python tools/blender/make_rocket_jbeam.py

The hull is stacked rings of eight nodes round a spine, stiff enough to move as one piece. Each leg is a foot and a strut on
soft, well damped beams. The engines, the air and the steering push every node alike (lua/controller/efRocketFlight.lua).
"""
import json
import sys
from math import cos, dist, radians, sin
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rocket_gauges as G  # noqa: E402
from rocket_materials import FLAMES, MATERIALS  # noqa: E402

OUT = Path(__file__).resolve().parents[2] / 'mod/earth_freight/vehicles/ef_rocket'
RINGS = ((3.6, 2.9, 9000), (9.0, 2.62, 8200), (15.0, 2.62, 6000), (20.9, 2.42, 3600))      # height, radius, kilos
NOSE, TIP = (25.0, 1.28, 900), (26.9, 380)
FOOT, STRUT, POD = 60, 60, (120, 120)           # kilos: each foot node, the strut's top, the pod's two ends
LEG_OUT = 5.25
# Nothing bends or breaks for good: the rocket takes no crash damage.
HULL = {'beamSpring': 2.0e7, 'beamDamp': 9000, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}
FINS = {'beamSpring': 1.2e7, 'beamDamp': 4000, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}
FEET = {'beamSpring': 6.0e6, 'beamDamp': 700, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}
LEGS = {'beamSpring': 2.4e5, 'beamDamp': 10000, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}
# The overhead switches the pilots can click (earthFreightRocket/cockpit.lua's checks and coast jobs): its id there to its words
# on the panel. Each is a box round a trio of light nodes, held to the nearest frame nodes, as the Waler's are.
SWITCHES = {'batt1': 'BATT 1', 'busa': 'BUS A', 'cabin': 'CABIN', 'arm': 'ARM', 'fans': 'FANS', 'comms': 'COMMS',
            'vent': 'VENT', 'o2': 'O2', 'heat': 'HEAT', 'rcsb': 'RCS B'}
CLICK_KG, CLICK_ARM, CLICK_SIZE = 2, 0.3, 0.1
CLICKS = {'beamSpring': 1e5, 'beamDamp': 50, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}


def switch_at(words):
    """Where a switch on the overhead panel is, as build_rocket.py's overhead() draws it, a little out from the panel."""
    for r, row in enumerate(G.OVER_ROWS):
        if words in row:
            c = row.index(words)
            return G.on_over(-G.OVER_HALF + 2 * G.OVER_HALF * (c + .5) / len(row), 1 - (r + .5) / len(G.OVER_ROWS), .03)
    raise KeyError(words)


def build():
    nodes, beams, triangles = {}, [], []

    def node(name, x, y, z, kilos, group):
        nodes[name] = (round(x, 4) + 0.0, round(y, 4) + 0.0, z, round(kilos, 2), group)

    def beam(kind, *pairs):
        for a, b in pairs:
            beams.append((kind, a, b))

    def tri(a, b, c, away):
        """Outwards from the point away."""
        p, q, r = (nodes[n][:3] for n in (a, b, c))
        u, v = [q[i] - p[i] for i in range(3)], [r[i] - p[i] for i in range(3)]
        n = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
        triangles.append((a, b, c) if sum(n[i] * (p[i] - away[i]) for i in range(3)) > 0 else (a, c, b))

    place = lambda a, r: (r * sin(radians(a)), -r * cos(radians(a)))          # 0 = front, + = its left
    for i, (z, r, kilos) in enumerate(RINGS):
        node(f'a{i}', 0, 0, z, kilos * .2, 'efr_frame')
        for k in range(8):
            node(f'r{i}_{k}', *place(k * 45, r), z, kilos * .1, 'efr_frame')
    for k in range(4):
        node(f'n{k}', *place(k * 90, NOSE[1]), NOSE[0], NOSE[2] / 4, 'efr_frame')
    node('tip', 0, 0, *TIP, 'efr_frame')
    last = len(RINGS) - 1
    for i in range(len(RINGS)):
        for k in range(8):
            n = (k + 1) % 8
            beam(HULL, (f'r{i}_{k}', f'r{i}_{n}'), (f'r{i}_{k}', f'a{i}'), (f'r{i}_{k}', f'r{i}_{(k + 3) % 8}'))
            if i < last:
                beam(HULL, (f'r{i}_{k}', f'r{i + 1}_{k}'), (f'r{i}_{k}', f'r{i + 1}_{n}'), (f'r{i}_{n}', f'r{i + 1}_{k}'),
                     (f'a{i}', f'r{i + 1}_{k}'), (f'r{i}_{k}', f'a{i + 1}'))
                for t in ((f'r{i}_{k}', f'r{i}_{n}', f'r{i + 1}_{n}'), (f'r{i}_{k}', f'r{i + 1}_{n}', f'r{i + 1}_{k}')):
                    tri(*t, (0, 0, (RINGS[i][0] + RINGS[i + 1][0]) / 2))
            if i == 0:
                tri('a0', 'r0_%d' % k, 'r0_%d' % n, (0, 0, 9))
        if i < last:
            beam(HULL, (f'a{i}', f'a{i + 1}'))
    for k in range(4):
        n, low = (k + 1) % 4, [f'r{last}_{(2 * k + j) % 8}' for j in (-1, 0, 1, 2)]
        beam(HULL, *((f'n{k}', x) for x in low), (f'n{k}', f'a{last}'), (f'n{k}', f'n{n}'), (f'n{k}', 'tip'))
        for t in ((low[1], low[2], f'n{k}'), (low[2], low[3], f'n{n}'), (low[2], f'n{n}', f'n{k}'), (f'n{k}', f'n{n}', 'tip')):
            tri(*t, (0, 0, 20))
    beam(HULL, ('n0', 'n2'), ('n1', 'n3'), ('tip', f'a{last}'))
    for j, a in enumerate((45, 135, -45, -135), 1):
        k = (a // 45) % 8
        near = [f'r0_{(k - 1) % 8}', f'r0_{k}', f'r0_{(k + 1) % 8}']
        high = [f'r1_{(k - 1) % 8}', f'r1_{k}', f'r1_{(k + 1) % 8}']
        node(f'p{j}l', *place(a, LEG_OUT), 2.6, POD[0], 'efr_frame')
        node(f'p{j}h', *place(a, LEG_OUT), 6.3, POD[1], 'efr_frame')
        beam(FINS, *((f'p{j}{e}', x) for e in 'lh' for x in near + high), (f'p{j}l', f'p{j}h'))
        away = tuple(place(a + 90, 5)) + (6,)
        for t in ((near[1], f'p{j}l', f'p{j}h'), (near[1], f'p{j}h', high[1])):
            tri(*t, away)
        x0, y0 = place(a, LEG_OUT)
        for m in range(4):
            x, y = place(a + 45 + m * 90, .6)
            node(f'f{j}{m}', x0 + x, y0 + y, 0, FOOT, f'efr_leg_{j}')
        node(f's{j}', x0, y0, 1.9, STRUT, f'efr_leg_{j}')
        feet = [f'f{j}{m}' for m in range(4)]
        beam(FEET, *((f, f's{j}') for f in feet), *((feet[m], feet[(m + 1) % 4]) for m in range(4)), (feet[0], feet[2]), (feet[1], feet[3]))
        beam(LEGS, *((f, x) for f in feet for x in (f'p{j}h', near[0], near[2])), *((f's{j}', x) for x in near + [f'p{j}h', high[1]]))
        for m in range(4):
            tri(feet[m], feet[(m + 1) % 4], f's{j}', (x0, y0, .5))
        tri(feet[0], feet[1], feet[2], (x0, y0, 1))
        tri(feet[0], feet[2], feet[3], (x0, y0, 1))
    frame = [n for n, v in nodes.items() if v[4] == 'efr_frame']
    for name, words in SWITCHES.items():
        x, y, z = switch_at(words)
        trio = [(f'k_{name}', x, y, z), (f'k_{name}_x', x + CLICK_ARM, y, z), (f'k_{name}_y', x, y, z + CLICK_ARM)]
        for n, *p in trio:
            node(n, *p, CLICK_KG, 'efr_switches')
        near = sorted(frame, key=lambda n: dist(nodes[n][:3], (x, y, z)))[:5]
        beam(CLICKS, (trio[0][0], trio[1][0]), (trio[0][0], trio[2][0]), (trio[1][0], trio[2][0]), *((n[0], f) for n in trio for f in near))
    return nodes, beams, triangles


def clicks():
    """The sections that make the overhead switches clickable."""
    none = {'x': 0, 'y': 0, 'z': 0}
    triggers = [['id', 'label', 'idRef:', 'idX:', 'idY:', 'type', 'size', 'baseRotation', 'rotation', 'translation', 'baseTranslation']]
    links, events = [['triggerId:triggers', 'action', 'targetEventId:events']], [['id', 'title', 'desc']]
    for name, words in SWITCHES.items():
        k = f'k_{name}'
        triggers.append([k, words, k, k + '_x', k + '_y', 'box', {'x': CLICK_SIZE, 'y': CLICK_SIZE, 'z': CLICK_SIZE}, none, none, none, none])
        links.append([k, 'action0', 'flip_' + name])
        events.append(['flip_' + name, 'Switch ' + words, 'Flips the ' + words + ' switch on the overhead panel',
                       {'onDown': f"local c = controller.getController('efRocketFlight') if c and v.mpVehicleType ~= 'R' then c.flip('{name}') end"}])
    return {'triggers': triggers, 'triggerEventLinks': links, 'events': events}


def jbeam(nodes, beams, triangles):
    rows = [['id', 'posX', 'posY', 'posZ'], {'collision': True, 'selfCollision': False, 'frictionCoef': 1.0, 'nodeMaterial': '|NM_METAL'}]
    group = None
    for name, (x, y, z, kilos, g) in nodes.items():
        if g != group:
            if g == 'efr_switches':                 # out of the way of everything: only there to be clicked
                rows.append({'collision': False, 'selfCollision': False})
            rows.append({'group': g})
            group = g
        rows.append([name, x, y, z, {'nodeWeight': kilos}])
    rows.append({'group': ''})
    links, kind = [['id1:', 'id2:']], None
    for k, a, b in beams:
        if k is not kind:
            links.append(k)
            kind = k
        links.append([a, b])
    frame, unseen = ['efr_frame'], {'off': 'efr_unseen'}
    glow = {}
    glow['efr_plasma'] = {'simpleFunction': {'efr_glow': .4}, 'on': 'efr_plasma_on', 'on_intense': 'efr_plasma_hot', **unseen}
    glow |= {f'efr_lamp{i}': {'simpleFunction': {value: 1}, 'off': f'efr_lamp{i}', 'on': 'efr_dials'} for i, (_, _, value) in enumerate(G.LAMPS)}
    still = {'x': 0, 'y': 0, 'z': 0}
    return {'ef_rocket': {
        'information': {'authors': 'MadMerick', 'name': 'EF-4 (test rocket)', 'value': 9000000},
        'slotType': 'main',
        'refNodes': [['ref:', 'back:', 'left:', 'up:'], ['a1', 'r1_4', 'r1_2', 'a2']],
        'cameraExternal': {'distance': 42, 'distanceMin': 14, 'offset': {'x': 0, 'y': 0, 'z': 4.5}, 'fov': 65},
        'camerasInternal': [
            ['type', 'x', 'y', 'z', 'fov', 'id1:', 'id2:', 'id3:', 'id4:', 'id5:', 'id6:'],
            {'nodeWeight': 3}, {'beamSpring': 4000, 'beamDamp': 250}, {'selfCollision': False}, {'collision': False},
            ['driver', .62, -.5, 22.3, 75, 'r3_0', 'r3_2', 'r3_4', 'r3_6', 'n0', 'n2', {'isInside': True, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}]],
        'controller': [['fileName'], ['efRocketFlight', {}]],
        'flexbodies': [['mesh', '[group]:', 'nonFlexMaterials'],
                       *([m, frame] for m in ('efr_body', 'efr_cabin', 'efr_glass', 'efr_glow'))],
        # Every one goes by a node to its left (idX) and one straight up (idY): the game stands a mesh up along idY.
        'props': [['func', 'mesh', 'idRef:', 'idX:', 'idY:', 'baseRotation', 'rotation', 'translation', 'min', 'max', 'offset', 'multiplier'],
                  *([value, 'efr_needle_' + name, 'a3', 'r3_2', 'tip', {**still, 'x': round(G.TILT_DEG, 3)}, {**still, 'y': -1}, still, -20000, 20000, 0, per]
                    for name, value, per, *_ in G.NEEDLES),
                  # The legs slide up and down along the rocket. With these nodes the game slides +y down and +z back, unlike its turning.
                  *([f'efr_leg_{j}', f'efr_leg_{j}', 'a0', 'r0_2', 'a1', still, still, {**still, 'y': -1}, -1, 3, 0, 1] for j in range(1, 5)),
                  # The flames: the controller hides all but one and keeps it turning about the rocket's length.
                  *(['efr_flicker', f'efr_flame_{i + 1}', 'a0', 'r0_2', 'a1', still, {**still, 'z': 1}, still, -400, 400, 0, 1] for i in range(len(FLAMES))),
                  # Their light on the ground and the rocket.
                  ['efr_power', 'POINTLIGHT', 'a0', 'r0_2', 'a1', still, still, still, 0, 0, 0, 1,
                   {'lightBrightness': 6, 'lightRange': 90, 'lightColor': {'r': 255, 'g': 150, 'b': 70, 'a': 255}, 'lightAttenuation': {'x': 0, 'y': 1, 'z': 1},
                    'lightCastShadows': False, 'flareName': 'vehicleDefaultLightflare', 'flareScale': 0, 'lightScaling': {'brightnessMaxInput': 1}}]],
        'glowMap': glow, 'nodes': rows, 'beams': links, **clicks(),
        'triangles': [['id1:', 'id2:', 'id3:'], {'dragCoef': 0, 'liftCoef': 0}, *map(list, triangles)]}}


def materials():
    out, folder = {}, '/vehicles/ef_rocket/textures/'

    def old(name, rgba, picture=None, clear=None, light=True):
        stage = {'diffuseColor': rgba}
        if light:
            stage['emissive'] = True
        if picture:
            stage['colorMap'] = f'{folder}{picture}.color.png'
        out[name] = {'name': name, 'mapTo': name, 'class': 'Material', 'Stages': [stage, {}, {}, {}],
                     **({'translucent': True, 'translucentBlendOp': clear, 'translucentZWrite': False} if clear else {})}

    for key, m in MATERIALS.items():
        name, tint = 'efr_' + key, [round(c ** (1 / 2.2), 4) for c in m['rgb']]
        if m.get('burn'):
            old(name, [1, 1, 1, 1], m['map'], 'AddAlpha')
        elif m.get('air'):                    # hidden until glowMap swaps it for its _on
            old(name, [0, 0, 0, 0], clear='LerpAlpha', light=False)
            old(name + '_on', [1, 1, 1, .6 if key == 'plasma' else 1], m['map'], 'AddAlpha')
        elif m.get('lit'):                  # the dials are lit from behind
            old(name, [m['lit']] * 3 + [1], m['map'])
        elif m.get('glow'):
            old(name, tint + [1])
        elif m.get('alpha'):
            old(name, tint + [m['alpha']], clear='LerpAlpha', light=False)
        else:
            stage = {'baseColorFactor': tint + [1], 'metallicFactor': m['metal'], 'roughnessFactor': m['rough']}
            if m.get('map'):
                stage['baseColorMap'] = f'{folder}{m["map"]}.color.png'
            if key == 'tiles':
                stage['normalMap'] = folder + 'efr_tiles.normal.png'
            out[name] = {'name': name, 'mapTo': name, 'class': 'Material', 'version': 1.5, 'activeLayers': 1, 'Stages': [stage, {}, {}, {}]}
    old('efr_plasma_hot', [1, 1, 1, 1], 'efr_plasma', 'AddAlpha')
    old('efr_unseen', [0, 0, 0, 0], clear='LerpAlpha', light=False)
    return out


def main():
    nodes, beams, triangles = build()
    kilos = sum(n[3] for n in nodes.values())
    middle = sum(n[2] * n[3] for n in nodes.values()) / kilos
    short = min(dist(nodes[a][:3], nodes[b][:3]) for _, a, b in beams)
    for name, what in (('ef_rocket.jbeam', jbeam(nodes, beams, triangles)), ('main.materials.json', materials()),
                       ('test.pc', {'format': 2, 'model': 'ef_rocket', 'mainPartName': 'ef_rocket', 'parts': {}, 'vars': {}})):
        (OUT / name).write_text(json.dumps(what, indent=1) + '\n')
    print(f'{len(nodes)} nodes, {len(beams)} beams, {len(triangles)} triangles, {kilos:.0f} kg, balances {middle:.2f} m up, shortest beam {short:.2f} m')


if __name__ == '__main__':
    main()
