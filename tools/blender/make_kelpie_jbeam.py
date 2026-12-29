#!/usr/bin/env python3
"""Writes the EF-5 Kelpie's jbeam, materials, configuration and catalogue files for MadMerick's tug barge, by docs/KELPIE.md.

    python tools/blender/make_kelpie_jbeam.py

The frame is a stiff truss of hull stations, each a ring of eight nodes: deck edges and middle, the sides at the bow
doors' split height, the bilges and the keel. The hull's skin between them is one closed set of triangles in a pressure
group, so the game floats it; its top is the deck that a truck stands on. Bulwarks, the engine-room casing and the
wheelhouse are frame nodes too. The bow doors and the ramp are props on their hinges; the ramp also has solid nodes of
its own, held by struts that efKelpieDrive.lua sets the length of as it moves, so a truck can drive up it. The water
jets are not jbeam: efKelpieDrive.lua works out their push and the water's grip and pushes the nodes, the way the
aircraft are flown. Axes as in BeamNG: forward is minus Y, left is plus X, up is plus Z, in metres; the waterline is z = 0.
"""
import itertools
import json
import math
from pathlib import Path

import kelpie_layout as L
from kelpie_materials import COLOURS, SCREENS

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'mod' / 'earth_freight' / 'vehicles' / 'ef_kelpie'

# Hull stations along the boat, closer together at the raked stern where the bottom rises.
STATION_Y = [-17, -15, -13, -11, -9, -7, -5, -3, -1, 1, 3, 5, 7, 9, 11, 12.5, 14, 15.5, 17, 18]
DECK_Z = L.DECK + 0.02            # the deck plating's top, where tyres sit
BULWARK_TOP = (2.5, 2.3)          # forward of y = 5.5, and aft of it
# The empty boat weighs this share of the water its hull holds below the drawn waterline. The game's water holds a hull
# up harder than real water does: at 0.9 it rode 0.4 m high in the game, the red antifouling out of the water and the jets
# above it (MadMerick, 28 Dec). At this it sits near the line, a truck a little below.
FLOAT_SHARE = 1.15
WATER = 1000                      # kg per cubic metre
# Mass shares of each station's nodes (scaled to the empty weight): the engines and ballast are low, so it sits upright.
RING_KG = {'k': 2.2, 'bl': 1.8, 'br': 1.8, 'wl': 1.0, 'wr': 1.0, 'dl': 0.7, 'dr': 0.7, 'dc': 0.7}
HOUSE_KG, WHEELHOUSE_KG, BULWARK_KG = 2.0, 0.4, 0.15
# Each solid node of the ramp; each node that only says which way a part faces. The second is heavy enough for its stiff
# beams: at 40 kg the game's physics blew the boat apart on spawn (MadMerick's log, 27 Dec).
RAMP_KG, ANCHOR_KG = 260, 300

# A beam pushed harder than its beamDeform (newtons) stays bent. The hull takes a beaching at speed before it gives.
FRAME = {'beamSpring': 100000000, 'beamDamp': 20000, 'beamDeform': 20000000, 'beamStrength': 'FLT_MAX'}
# The ramp's struts: efKelpieDrive.lua sets their lengths as it moves, so they hold it wherever it stands. A truck on it
# bends them by a millimetre or two.
STRUT = {'beamSpring': 30000000, 'beamDamp': 6000, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}

NONE = {'x': 0, 'y': 0, 'z': 0}
CAMERA = (0.0, 9.3, 8.55)        # the helmsman's eyes, in the captain's chair leaning forward (build_kelpie.py's build_bridge)
# On the wheelhouse roof, standing at the rail: all round, over the bow ramp and the deck. The game's camera key cycles to it.
FLYBRIDGE = (2.4, 8.8, L.WH_ROOF + 1.75)   # to port of the radar, which turns 1.4 m round at the roof front


def ring(i, y):
    """Station i's eight nodes: (name, x, y, z)."""
    hw, zb, r = L.hull_at(y)
    deck = L.side_x(y, L.DECK) - 0.05
    wl = L.side_x(y, L.SPLIT_Z)
    bx, bz = L.side_x(y, zb + r) - 0.29 * r, zb + 0.29 * r
    pts = {'dl': (deck, DECK_Z), 'wl': (wl, L.SPLIT_Z), 'bl': (bx, bz), 'k': (0.0, zb),
           'br': (-bx, bz), 'wr': (-wl, L.SPLIT_Z), 'dr': (-deck, DECK_Z), 'dc': (0.0, DECK_Z)}
    return [(f'h{i}{k}', x, y, z) for k, (x, z) in pts.items()]


def role(name):
    """A hull node's place on its ring: h12dl is dl."""
    return name[1:].lstrip('0123456789')


ORDER = ['dl', 'wl', 'bl', 'k', 'br', 'wr', 'dr', 'dc']     # round the ring


def bow_nodes():
    """The fixed forefoot under the doors: its nose at the split, a point halfway down the stem, and its two sides."""
    nose = L.foot_point(1.0, 1.0)
    stem = L.foot_point(1.0, 0.5)
    side = L.foot_point(0.6, 1.0)
    return [('fn', 0.0, nose[1], nose[2]), ('fk', 0.0, stem[1], stem[2]),
            ('fsl', side[0], side[1], side[2]), ('fsr', -side[0], side[1], side[2])]


def house_nodes():
    """Corners of the engine-room casing and of the wheelhouse."""
    out = []
    for k, (x, y) in enumerate(itertools.product((L.H1_X, -L.H1_X), (L.H1_Y0, L.H1_Y1))):
        out += [(f'c{k}b', x, y, DECK_Z), (f'c{k}t', x, y, L.H1_Z)]
    for k, (x, y) in enumerate(itertools.product((3.9, -3.9), (7.4, 11.7))):
        out += [(f'w{k}b', x, y, L.WH_Z0), (f'w{k}t', x, y, L.WH_Z1)]
    return out


def bulwark_nodes():
    out = []
    for i, y in enumerate(STATION_Y):
        if y > 17.75:
            continue
        top = BULWARK_TOP[0] if y < 5.5 else BULWARK_TOP[1]
        x = L.hull_at(y)[0] - 0.1
        out += [(f'u{i}l', x, y, top), (f'u{i}r', -x, y, top)]
    return out


# --- The ramp and the bow doors ----------------------------------------------------------------------------------------
RAMP_X = (L.RAMP_W / 2 - 0.3, 0.0, -(L.RAMP_W / 2 - 0.3))
RAMP_D = (0.25, L.RAMP_SEC / 2, L.RAMP_SEC - 0.2)


def ramp_nodes():
    """The two ramp pieces' solid nodes on their driving faces, shut, and the trio on piece one that carries piece two's
    mesh: a node at the hinge between them, one to its left and one above it. Names start r1 or r2 by piece."""
    _, a1, a2 = L.ramp_pose(0.0)
    out, rows = [], {1: [], 2: []}
    for piece in (1, 2):
        for j, d in enumerate(RAMP_D):
            row = []
            for k, x in enumerate(RAMP_X):
                p = L.ramp_point(piece, x, d, a1, a2)
                name = f'r{piece}{j}{k}'
                out.append((name, *p))
                row.append(name)
            rows[piece].append(row)
    hinge = L.ramp_point(1, 0.0, L.RAMP_SEC, a1, a2)
    trio = [('r1q', *hinge), ('r1qx', hinge[0] + 1.5, hinge[1], hinge[2]), ('r1qy', hinge[0], hinge[1], hinge[2] + 1.2)]
    return out, rows, trio


def turned_out(n, frame):
    """Which way a triangle (three node names) faces away from the inside point, as a list in that order."""
    a, b, c = (frame[k] for k in n)
    ab = [b[i] - a[i] for i in range(3)]
    ac = [c[i] - a[i] for i in range(3)]
    nrm = [ab[1] * ac[2] - ab[2] * ac[1], ab[2] * ac[0] - ab[0] * ac[2], ab[0] * ac[1] - ab[1] * ac[0]]
    return nrm


def outward(tri, frame, inside):
    a, b, c = (frame[k] for k in tri)
    nrm = turned_out(tri, frame)
    mid = [(a[i] + b[i] + c[i]) / 3 - inside[i] for i in range(3)]
    return list(tri) if sum(nrm[i] * mid[i] for i in range(3)) > 0 else [tri[0], tri[2], tri[1]]


def hull_triangles(frame, stations):
    """The closed skin of the hull, every triangle facing out: the sides and bottom between stations, the deck on top,
    the transom at the stern and the forefoot at the bow."""
    tris = []
    for i in range(len(stations) - 1):
        y0, y1 = stations[i], stations[i + 1]
        inside = (0.0, (y0 + y1) / 2, (L.DECK + L.hull_at((y0 + y1) / 2)[1]) / 2)
        for k in range(len(ORDER)):
            a, b = ORDER[k], ORDER[(k + 1) % len(ORDER)]
            q = (f'h{i}{a}', f'h{i}{b}', f'h{i + 1}{b}', f'h{i + 1}{a}')
            tris += [outward((q[0], q[1], q[2]), frame, inside), outward((q[0], q[2], q[3]), frame, inside)]
    last = len(stations) - 1
    inside = (0.0, stations[-1] - 1, 0.0)
    for k in range(1, len(ORDER) - 1):             # the transom, a fan from the deck's middle
        tris.append(outward((f'h{last}dc', f'h{last}{ORDER[k - 1]}', f'h{last}{ORDER[k]}'), frame, inside))
    # The bow: the front of station 0 above the split, then the forefoot's flat top, sides and bottom.
    inside = (0.0, -18.0, -0.3)
    for t in (('h0dl', 'h0dc', 'h0wl'), ('h0dc', 'h0wr', 'h0wl'), ('h0dc', 'h0dr', 'h0wr'),
              ('h0wl', 'fsl', 'fn'), ('h0wl', 'fn', 'h0wr'), ('h0wr', 'fn', 'fsr'),
              ('h0wl', 'h0bl', 'fsl'), ('fsl', 'h0bl', 'fk'), ('fsl', 'fk', 'fn'),
              ('h0wr', 'fsr', 'h0br'), ('fsr', 'fk', 'h0br'), ('fsr', 'fn', 'fk'),
              ('h0bl', 'h0k', 'fk'), ('h0k', 'h0br', 'fk')):
        tris.append(outward(t, frame, inside))
    return tris


def displaced(frame, tris):
    """Cubic metres of the closed hull below z = 0, and their middle: each triangle cut at the waterline, by the
    divergence theorem (the cut face at z = 0 adds nothing)."""
    vol, mid = 0.0, [0.0, 0.0, 0.0]
    for t in tris:
        pts = [frame[k] for k in t]
        poly = []
        for a, b in zip(pts, pts[1:] + pts[:1]):
            if a[2] <= 0:
                poly.append(a)
            if (a[2] < 0) != (b[2] < 0):
                s = a[2] / (a[2] - b[2])
                poly.append(tuple(a[i] + (b[i] - a[i]) * s for i in range(3)))
        for k in range(1, len(poly) - 1):
            p, q, r = poly[0], poly[k], poly[k + 1]
            area_z = ((q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])) / 2
            zc = (p[2] + q[2] + r[2]) / 3
            vol += zc * area_z
            for i in (0, 1):
                mid[i] += zc * area_z * (p[i] + q[i] + r[i]) / 3
    return vol, [m / vol for m in mid[:2]]


# Walking inside (MadMerick, 29 Dec: "walk into the lower decks and up stairs to the bridge, leave doorways open"): the
# walker stands on collision triangles, so the way in and up is triangles too, on light nodes of their own. In at the
# casing's front doorway onto STAIR1, up between the engines to the boat deck inside the crew house; or in at a side
# doorway to the engine room's side aisles. Then STAIR2 up across the back of the crew house onto its roof behind the
# wheelhouse, and in at the wheelhouse's back doorway. kelpie_layout.py has the sizes, which build_kelpie.py shares.
def inside():
    """Nodes and triangles of the walk inside: (nodes, floors, walls)."""
    Z1, Z2, ZW, top = L.H1_Z, L.WH_Z0, L.WH_Z0 + 0.85, L.DECK + L.DOOR_H
    X, Y0 = L.H1_X, L.H1_Y0
    (fx,), (sa, sb) = (L.FRONT_DOOR_X,), L.SIDE_DOOR_Y
    hx, hy0, hy1 = L.HOLE1
    jx0, jx1, jy0, jy1 = L.HOLE2
    dx0, dx1 = L.BACK_DOOR_X
    n = [('ifl_b', fx, Y0, DECK_Z), ('ifl_t', fx, Y0, top), ('ifl_u', fx, Y0, Z1),
         ('ifr_b', -fx, Y0, DECK_Z), ('ifr_t', -fx, Y0, top), ('ifr_u', -fx, Y0, Z1)]
    for s, side in ((1, 'l'), (-1, 'r')):
        for k, y in (('a', sa), ('b', sb)):
            n += [(f'is{side}{k}_b', s * X, y, DECK_Z), (f'is{side}{k}_t', s * X, y, top), (f'is{side}{k}_u', s * X, y, Z1)]
    n += [('ih0', hx, hy0, Z1), ('ih1', hx, hy1, Z1), ('ih2', -hx, hy0, Z1), ('ih3', -hx, hy1, Z1),
          ('is1l', hx, L.STAIR1_FOOT, DECK_Z), ('is1r', -hx, L.STAIR1_FOOT, DECK_Z),
          ('ij0', jx1, jy0, Z2), ('ij1', jx1, jy1, Z2), ('ij2', jx0, jy0, Z2), ('ij3', jx0, jy1, Z2),
          ('ik0', jx0, jy0, Z1), ('ik1', jx0, jy1, Z1),
          ('ia0', 3.6, L.H2_Y1, Z2), ('ia1', -3.6, L.H2_Y1, Z2),
          ('iw0t', 3.9, 7.4, ZW), ('iw1t', 3.9, 11.7, ZW), ('iw2t', -3.9, 7.4, ZW), ('iw3t', -3.9, 11.7, ZW),
          ('id0b', dx0, 11.7, Z2), ('id0t', dx0, 11.7, ZW), ('id1b', dx1, 11.7, Z2), ('id1t', dx1, 11.7, ZW),
          ('ir0', 3.6, L.H2_Y1, Z2 + 1.0), ('ir1', -3.6, L.H2_Y1, Z2 + 1.0)]

    def quad(a, b, c, d):
        return [[a, b, c], [a, c, d]]

    def ring(outer, inner):
        out = []
        for i in range(4):
            j = (i + 1) % 4
            out += [[outer[i], outer[j], inner[j]], [outer[i], inner[j], inner[i]]]
        return out
    floors = ring(['c0t', 'c2t', 'c3t', 'c1t'], ['ih0', 'ih2', 'ih3', 'ih1'])         # the boat deck, its stairwell open
    floors += quad('is1l', 'is1r', 'ih3', 'ih1')                                        # stair one
    floors += quad('w0b', 'w1b', 'w3b', 'w2b')                                          # the wheelhouse floor
    floors += ring(['w1b', 'w3b', 'ia1', 'ia0'], ['ij0', 'ij2', 'ij3', 'ij1'])          # behind it, its stairwell open
    floors += quad('ik0', 'ik1', 'ij1', 'ij0')                                          # stair two
    walls = quad('c0b', 'ifl_b', 'ifl_u', 'c0t') + quad('ifl_t', 'ifr_t', 'ifr_u', 'ifl_u') + quad('ifr_b', 'c2b', 'c2t', 'ifr_u')
    for side, (fwd, aft) in (('l', ('c0', 'c1')), ('r', ('c2', 'c3'))):
        a, b = f'is{side}a', f'is{side}b'
        walls += quad(fwd + 'b', a + '_b', a + '_u', fwd + 't') + quad(a + '_t', b + '_t', b + '_u', a + '_u')
        walls += quad(b + '_b', aft + 'b', aft + 't', b + '_u')
    walls += quad('c1b', 'c3b', 'c3t', 'c1t')                                           # the casing's back wall
    # The wheelhouse below its windows, with the back doorway; the rail round the roof behind it.
    walls += quad('w0b', 'w2b', 'iw2t', 'iw0t') + quad('w0b', 'w1b', 'iw1t', 'iw0t') + quad('w2b', 'w3b', 'iw3t', 'iw2t')
    walls += quad('w3b', 'id0b', 'id0t', 'iw3t') + quad('id1b', 'w1b', 'iw1t', 'id1t')
    walls += quad('w1b', 'ia0', 'ir0', 'iw1t') + quad('ia0', 'ia1', 'ir1', 'ir0') + quad('ia1', 'w3b', 'iw3t', 'ir1')
    return n, floors, walls


def nearest(node, pool, n):
    return sorted(pool, key=lambda p: (p[1] - node[1]) ** 2 + (p[2] - node[2]) ** 2 + (p[3] - node[3]) ** 2)[:n]


def build():
    stations = [ring(i, y) for i, y in enumerate(STATION_Y)]
    hull = [n for s in stations for n in s]
    bow, house, bulwark = bow_nodes(), house_nodes(), bulwark_nodes()
    ramp, rows, trio = ramp_nodes()
    walk, walk_floors, walk_walls = inside()
    house = house + walk                                # light nodes, weighed as the wheelhouse's
    up = ('aup', 0.0, L.BOW, 2.6)                       # above h0dc: the props' frame says which way is up
    frame = {n[0]: n[1:] for n in hull + bow + house + bulwark + ramp + trio + [up]}

    skin = hull_triangles(frame, STATION_Y)
    volume, (mx, my) = displaced(frame, skin)
    empty = round(volume * WATER * FLOAT_SHARE / 1000) * 1000

    # Weights: shares by role, scaled so the frame weighs the empty boat less the ramp and the light nodes.
    shares = {n[0]: RING_KG[role(n[0])] for n in hull}
    shares.update({n[0]: 1.2 for n in bow})
    shares.update({n[0]: HOUSE_KG if n[0][0] == 'c' else WHEELHOUSE_KG for n in house})
    shares.update({n[0]: BULWARK_KG for n in bulwark})
    light = RAMP_KG * len(ramp) + ANCHOR_KG * (len(trio) + 1)
    scale = (empty - light) / sum(shares.values())
    # Then leaned along the boat, so the frame's middle sits over the hull's middle under water and it floats level.
    at = {n[0]: n[2] for n in hull + bow + house + bulwark}
    lean = 0.0
    for _ in range(40):
        w = {k: v * max(0.2, 1 - lean * (at[k] - my)) for k, v in shares.items()}
        k = (empty - light) / sum(w.values())
        heavy = (sum(k * w[n] * at[n] for n in w) + sum(RAMP_KG * n[2] for n in ramp)) / (empty - light + RAMP_KG * len(ramp))
        lean += (heavy - my) / 300
    shares = w
    scale = (empty - light) / sum(shares.values())
    kg = {k: round(v * scale, 1) for k, v in shares.items()}
    kg.update({n[0]: RAMP_KG for n in ramp})
    kg.update({n[0]: ANCHOR_KG for n in trio + [up]})

    # Beams. The hull: every node of a station to every other, and to every node of the next one.
    beams = []
    for s in stations:
        beams += itertools.combinations([n[0] for n in s], 2)
    for a, b in zip(stations, stations[1:]):
        beams += [(p[0], q[0]) for p in a for q in b]
    near_bow = stations[0] + stations[1]
    beams += itertools.combinations([n[0] for n in bow], 2)
    beams += [(b[0], n[0]) for b in bow for n in near_bow]
    for n in bulwark:                                   # each top to its own station and the next ones
        i = int(n[0][1:-1])
        side = n[0][-1]
        for j in (i - 1, i, i + 1):
            if 0 <= j < len(stations):
                beams += [(n[0], f'h{j}d{side}'), (n[0], f'h{j}w{side}'), (n[0], f'h{j}dc')]
        if f'u{i + 1}{side}' in frame:
            beams.append((n[0], f'u{i + 1}{side}'))
    casing = [n for n in house if n[0][0] == 'c']
    wheel = [n for n in house if n[0][0] == 'w']
    beams += itertools.combinations([n[0] for n in casing], 2)
    # The walk's nodes: each to the frame nodes nearest it, and to its nearest neighbours.
    for n in walk:
        beams += [(n[0], h[0]) for h in nearest(n, hull + casing + wheel, 6)]
        beams += [(n[0], h[0]) for h in nearest(n, [w for w in walk if w[0] != n[0]], 3)]
        # and across the boat, as the frame nodes nearest a wall's top can all lie in that wall
        beams += [(n[0], h[0]) for h in nearest(n, [h for h in hull + casing + wheel if abs(h[1] - n[1]) > 2], 2)]
    beams += [(c[0], h[0]) for c in casing if c[0].endswith('b') for h in nearest(c, hull, 6)]
    beams += itertools.combinations([n[0] for n in wheel], 2)
    beams += [(w[0], c[0]) for w in wheel for c in casing if c[0].endswith('t')]
    beams += [(up[0], h[0]) for h in nearest(up, near_bow, 6)]
    # Duplicates out, keeping the order.
    seen, frame_beams = set(), []
    for a, b in beams:
        key = tuple(sorted((a, b)))
        if a != b and key not in seen:
            seen.add(key)
            frame_beams.append([a, b])

    # The ramp: stiff within each piece, and struts from every solid node to the bow's fixed nodes.
    holders = [n for n in near_bow if role(n[0]) in ('dl', 'dr', 'dc', 'wl', 'wr', 'k')] + bow + [n for n in bulwark if n[0] in ('u0l', 'u0r', 'u1l', 'u1r')]
    piece = {1: [n for n in ramp if n[0].startswith('r1')], 2: [n for n in ramp if n[0].startswith('r2')]}
    ramp_beams = [list(p) for k in (1, 2) for p in itertools.combinations([n[0] for n in piece[k]], 2)]
    # The trio rides on piece one by a few beams to its nearest nodes and to each other, not by every pair: thirty stiff
    # beams on one small node are more than a physics step can hold.
    ramp_beams += [list(p) for p in itertools.combinations([n[0] for n in trio], 2)]
    ramp_beams += [[t[0], n[0]] for t in trio for n in nearest(t, piece[1], 4)]
    struts = [[n[0], h[0]] for k in (1, 2) for n in piece[k] for h in holders]
    # The ramp's nodes lie in one flat face, and so does the trio, so beams among them cannot hold the trio across that
    # face: on four beams alone it swung about and piece two flopped (MadMerick, 27 Dec). Struts to the bow's fixed
    # nodes, set like the others, hold it.
    struts += [[t[0], h[0]] for t in trio for h in nearest(t, holders, 6)]

    # Triangles: the hull (floats), then what only collides: bulwarks, the casing and the ramp's driving faces.
    walls = []
    for i in range(len(STATION_Y) - 1):
        for side in 'lr':
            a, b = f'u{i}{side}', f'u{i + 1}{side}'
            if a in frame and b in frame:
                walls += [[f'h{i}d{side}', f'h{i + 1}d{side}', b], [f'h{i}d{side}', b, a]]
    # The casing's walls with their doorways, its roof (the boat deck) with the stairwell, the stairs and the wheelhouse
    # floor: inside(). c0 = +x fwd, c1 = +x aft, c2 = -x fwd, c3 = -x aft.
    walls += walk_walls + walk_floors
    ramp_tris = []
    for k in (1, 2):
        g = rows[k]
        for a, b in zip(g, g[1:]):
            for j in range(len(a) - 1):
                ramp_tris += [[a[j], a[j + 1], b[j + 1]], [a[j], b[j + 1], b[j]]]

    def node_rows(group):
        out = []
        for weight in sorted({kg[n[0]] for n in group}, reverse=True):
            out.append({'nodeWeight': weight})
            out += [[n[0], round(n[1], 4), round(n[2], 4), round(n[3], 4)] for n in group if kg[n[0]] == weight]
        return out

    nodes = [['id', 'posX', 'posY', 'posZ'],
             {'collision': True, 'selfCollision': False, 'frictionCoef': 0.7, 'nodeMaterial': '|NM_METAL', 'group': 'efk_frame'}]
    nodes += node_rows(hull + bow + house + bulwark)
    nodes += [{'group': 'efk_ramp'}] + node_rows(ramp)
    nodes += [{'collision': False}] + node_rows(trio + [up]) + [{'collision': True}, {'group': ''}]

    ref, left, rise = 'h0dc', 'h0dl', 'aup'
    props = [['func', 'mesh', 'idRef:', 'idX:', 'idY:', 'baseRotation', 'rotation', 'translation', 'min', 'max', 'offset', 'multiplier'],
             ['efk_door', 'efk_bowdoor_l', ref, left, rise, NONE, {**NONE, 'z': 1}, NONE, -360, 360, 0, 1],
             ['efk_door', 'efk_bowdoor_r', ref, left, rise, NONE, {**NONE, 'z': 1}, NONE, -360, 360, 0, -1],
             ['efk_ramp1', 'efk_ramp_1', ref, left, rise, NONE, {**NONE, 'x': 1}, NONE, -360, 360, 0, 1],
             # Piece two hangs on piece one: its frame is the trio that moves with piece one.
             ['efk_ramp2', 'efk_ramp_2', 'r1q', 'r1qx', 'r1qy', NONE, {**NONE, 'x': 1}, NONE, -360, 360, 0, 1],
             # The radar scanner turns all the time (efKelpieDrive.lua). It hangs on the wheelhouse's own nodes, under it: on
             # the bow's, 25 m away, the frame's small flexing there swung it off its post (MadMerick, 29 Dec).
             ['efk_radar', 'efk_radar', 'w2b', 'w0b', 'w2t', NONE, {**NONE, 'z': 1}, NONE, -720, 720, 0, -1]]

    near_cam = [n[0] for n in nearest(('cam', *CAMERA), wheel, 6)]
    near_top = [n[0] for n in nearest(('cam', *FLYBRIDGE), wheel, 6)]
    part = {
        'information': {'authors': 'MadMerick', 'name': 'EF-5 Kelpie Tug Barge', 'value': 3800000},
        'slotType': 'main',
        'refNodes': [['ref:', 'back:', 'left:', 'up:'], ['h9k', 'h10k', 'h9bl', 'h9dc']],
        'cameraExternal': {'distance': 55, 'distanceMin': 20, 'offset': {'x': 0, 'y': 2, 'z': 5}, 'fov': 65},
        'camerasInternal': [
            ['type', 'x', 'y', 'z', 'fov', 'id1:', 'id2:', 'id3:', 'id4:', 'id5:', 'id6:'],
            {'nodeWeight': 1.5}, {'beamSpring': 500, 'beamDamp': 60}, {'selfCollision': False}, {'collision': False},
            ['driver', *CAMERA, 80, *near_cam, {'isInside': True, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}],
            ['flybridge', *FLYBRIDGE, 80, *near_top, {'isInside': False, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}],
        ],
        'controller': [['fileName'], ['efKelpieDrive', {}]],
        'flexbodies': [['mesh', '[group]:', 'nonFlexMaterials'], ['efk_body', ['efk_frame']], ['efk_glass', ['efk_frame']]],
        'props': props,
        'nodes': nodes,
        'beams': [['id1:', 'id2:'], dict(FRAME)] + frame_beams
                 + [dict(STRUT)] + ramp_beams + struts
                 + [dict(FRAME)],
        # The hull keeps the game's own triangle drag: the game's water forces work through it, and with dragCoef 0 the
        # hull sat on the sea floor (MadMerick, 28 Dec), where the flat_top_barge that does float leaves it alone. What
        # stands above the water makes no air forces.
        'triangles': [['id1:', 'id2:', 'id3:'], {'groundModel': 'metal'},
                      {'pressureGroup': 'efk_hull'}] + skin
                     + [{'pressureGroup': '', 'dragCoef': 0, 'liftCoef': 0}] + walls + ramp_tris,
    }
    every = hull + bow + house + bulwark + ramp + trio + [up]
    total = sum(kg[n[0]] for n in every)
    cog = [sum(n[k] * kg[n[0]] for n in every) / total for k in (1, 2, 3)]
    return {'ef_kelpie': part}, total, cog, volume, (mx, my)


def srgb(c):
    return round(1.055 * c ** (1 / 2.4) - 0.055 if c > 0.0031308 else 12.92 * c, 4)


def materials():
    out = {}
    for name, (rgb, rough, metal, alpha, glow) in COLOURS.items():
        stage = {'baseColorFactor': [srgb(c) for c in rgb] + [alpha], 'roughnessFactor': rough, 'metallicFactor': metal}
        if glow:                         # lamps and screens show in the dark
            stage['emissiveFactor'] = [srgb(c) for c in rgb]
        m = {'name': name, 'mapTo': name, 'class': 'Material', 'version': 1.5, 'activeLayers': 1, 'Stages': [stage, {}, {}, {}]}
        if alpha < 1:
            m['translucent'] = True
            m['translucentBlendOp'] = 'LerpAlpha'
            m['translucentZWrite'] = False
        out[name] = m
    for name in SCREENS:                 # the bridge screens' pictures, from kelpie_screens.py
        key = 'efk_screen_' + name
        path = f'/vehicles/ef_kelpie/textures/{key}.png'
        out[key] = {'name': key, 'mapTo': key, 'class': 'Material', 'version': 1.5, 'activeLayers': 1,
                    'Stages': [{'baseColorMap': path, 'emissiveMap': path, 'emissiveFactor': [1, 1, 1], 'roughnessFactor': 0.15,
                                'metallicFactor': 0, 'useAnisotropic': True}, {}, {}, {}]}
    return out


def main():
    jbeam, total, cog, volume, mid = build()
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / 'ef_kelpie.jbeam').write_text(json.dumps(jbeam, indent=1) + '\n')
    (OUT / 'main.materials.json').write_text(json.dumps(materials(), indent=1) + '\n')
    (OUT / 'kelpie.pc').write_text(json.dumps({'format': 2, 'model': 'ef_kelpie', 'mainPartName': 'ef_kelpie', 'parts': {}, 'vars': {}}, indent=2) + '\n')
    part = jbeam['ef_kelpie']
    print(f'{sum(1 for r in part["nodes"] if isinstance(r, list)) - 1} nodes, {len(part["beams"])} beam rows, '
          f'{sum(1 for r in part["triangles"] if isinstance(r, list)) - 1} triangles')
    print(f'{total / 1000:.1f} t empty; hull below the waterline {volume:.0f} m3 ({volume * WATER / 1000:.0f} t), '
          f'its middle y {mid[1]:.2f}; centre of mass x {cog[0]:.2f} y {cog[1]:.2f} z {cog[2]:.2f}')


if __name__ == '__main__':
    main()
