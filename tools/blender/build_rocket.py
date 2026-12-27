#!/usr/bin/env python3
"""Builds MadMerick's EF-4 test rocket and the model the game loads, from numbers alone, and takes pictures of it.

    blender -b -P tools/blender/build_rocket.py -- ef_rocket.dae [picture.jpg ...]

A picture's name picks its view: default and test are the selector's tiles, screen looks out from the pilot's seat.
Z up, metres, the front is -Y. The heat tiles are on the front too, round the cabin's tempered glass, so it falls belly first with
the pilots looking down at the Earth. Its frame is make_rocket_jbeam.py, which must
be told of any new mesh.
"""
import math
import re
import sys
from math import cos, pi, sin
from pathlib import Path

import bpy  # before bmesh, which comes with it
import bmesh
from mathutils import Matrix, Vector

ARGS = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else sys.argv[1:]
FOLDER = Path(__file__).resolve().parents[2] / 'mod/earth_freight/vehicles/ef_rocket'
# name: colour (linear), roughness, metal, its picture. The game's own materials file is made from this table too.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import rocket_gauges as G  # noqa: E402
from rocket_materials import MATERIALS, FLAMES  # noqa: E402

Z0, Z1, TOP, SEG = 3.4, 17.5, 27.0, 96
CABIN, ROOF = 20.95, 24.6               # the cabin's floor and ceiling
PANES = ((-54, -29), (-26, -1.5), (1.5, 26), (29, 54))
SILL, HEAD = 21.55, 23.1
rad = math.radians
bpy.ops.wm.read_factory_settings(use_empty=True)
S = bpy.context.scene
PILES, MOVES = {}, {}          # the meshes, and where the ones that turn have their middle


def R(z):
    """The hull's radius: a flared skirt, a straight tank and a round nose."""
    if z < Z0 + 2.2:
        return 2.62 + .38 * (1 - (z - Z0) / 2.2) ** 1.6
    if z < Z1:
        return 2.62
    return max(0, 2.62 * (1 - ((z - Z1) / (TOP - Z1)) ** 2.15) ** .92)


def at(a, z, off=0):
    """A point on the hull at angle a (degrees, 0 = front, + = its left) and height z."""
    r = R(z) + off
    return (r * sin(rad(a)), -r * cos(rad(a)), z)


def add(pile, verts, faces, mats, idx=None, smooth=True, uvs=None, thick=0, bevel=0):
    """Adds a piece to one of the game's meshes. Its pictures are laid round the hull or flat on it, in metres."""
    mats = mats if isinstance(mats, list) else [mats]
    me = bpy.data.meshes.new('piece')
    me.from_pydata(verts, [], faces)
    me.update()
    ob = bpy.data.objects.new('piece', me)
    S.collection.objects.link(ob)
    if thick:
        s = ob.modifiers.new('s', 'SOLIDIFY')
        s.thickness, s.offset = thick, 1
    if bevel:
        b = ob.modifiers.new('b', 'BEVEL')
        b.width, b.segments, b.angle_limit = bevel, 2, rad(50)
    if idx:
        me.polygons.foreach_set('material_index', idx)
    for _ in mats:
        me.materials.append(None)
    out = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    bpy.data.objects.remove(ob)
    bm, slots = PILES.setdefault(pile, (bmesh.new(), []))
    layer = bm.loops.layers.uv.get('UVMap') or bm.loops.layers.uv.new('UVMap')
    vs = [bm.verts.new(v.co) for v in out.vertices]
    for p in out.polygons:
        try:
            f = bm.faces.new([vs[i] for i in p.vertices])
        except ValueError:
            continue
        key = mats[min(p.material_index, len(mats) - 1)]
        if key not in slots:
            slots.append(key)
        f.material_index, f.smooth = slots.index(key), smooth
        c, n = p.center, p.normal
        wrapped = abs(n.z) < .9 and c.xy.length > .8 and abs(c.xy.length - R(c.z)) < .3 and c.z > Z0
        mid = math.atan2(c.x, -c.y)
        size = MATERIALS[key]['size'] if key in MATERIALS else (4, 4)
        for loop, vi in zip(f.loops, p.vertices):
            v = out.vertices[vi].co
            if uvs:
                u, w = uvs[vi]
            elif wrapped:
                a = math.atan2(v.x, -v.y)
                a += 2 * pi * round((mid - a) / (2 * pi))
                u, w = a * 2.62 / size[0], v.z / size[1]
            else:
                x, y = ((v.y, v.z) if abs(n.x) > abs(n.y) else (v.x, v.z)) if abs(n.z) < .7 else (v.x, v.y)
                u, w = x / size[0], y / size[1]
            loop[layer].uv = (u, w)
    if smooth:
        bm.normal_update()
        for e in {e for v in vs for e in v.link_edges}:
            e.smooth = e.calc_face_angle(4) < rad(35)
    bpy.data.meshes.remove(out)


def patch(pile, a0, a1, z0, z1, m, off=.02, thick=0, na=None, nz=None, slant=0, inside=False):
    """A piece of plate that follows the hull. slant leans its sides in toward the top; inside faces it into the cabin."""
    na, nz, mid, v = na or max(1, int(abs(a1 - a0) / 4)), nz or max(1, int((z1 - z0) / .6)), (a0 + a1) / 2, []
    for i in range(nz + 1):
        for j in range(na + 1):
            v.append(at(mid + (a0 + (a1 - a0) * j / na - mid) * (1 - slant * i / nz), z0 + (z1 - z0) * i / nz, off))
    f = [(i * (na + 1) + j, i * (na + 1) + j + 1, (i + 1) * (na + 1) + j + 1, (i + 1) * (na + 1) + j) for i in range(nz) for j in range(na)]
    add(pile, v, [tuple(reversed(q)) for q in f] if inside else f, m, thick=thick)


def frame(a0, a1, z0, z1, w, m, off=.025, pile='efr_body', inside=False):
    wa = math.degrees(w / (R((z0 + z1) / 2) + off))
    for q in ((a0, a1, z0, z0 + w), (a0, a1, z1 - w, z1), (a0, a0 + wa, z0 + w, z1 - w), (a1 - wa, a1, z0 + w, z1 - w)):
        patch(pile, *q, m, off, inside=inside)


def tube(pile, p, q, r, m, r2=None, n=20, bevel=True):
    p, q, r2 = Vector(p), Vector(q), r if r2 is None else r2
    d = (q - p).normalized()
    u = d.orthogonal().normalized()
    w = d.cross(u)
    v = [tuple(c + (u * cos(t) + w * sin(t)) * k) for c, k in ((p, r), (q, r2)) for t in [i * 2 * pi / n for i in range(n)]]
    add(pile, v, [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)] + [tuple(reversed(range(n))), tuple(range(n, 2 * n))], m,
        bevel=min(r, r2) * .18 if bevel else 0)


def box(pile, lo, hi, m, bevel=.01):
    v = [(x, y, z) for z in (lo[2], hi[2]) for y in (lo[1], hi[1]) for x in (lo[0], hi[0])]
    add(pile, v, [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)], m, smooth=False, bevel=bevel)


def hull():
    rows = sorted({round(Z0 + i * .72, 4) for i in range(19)} | {5.6, 15.0, 15.42} | {round(Z1 + (TOP - .004 - Z1) * (1 - (1 - i / 24) ** 1.35), 4) for i in range(25)})
    v = [at(j * 360 / SEG, z) for z in rows for j in range(SEG)]
    f, idx = [], []
    for i in range(len(rows) - 1):
        z = (rows[i] + rows[i + 1]) / 2
        for j in range(SEG):
            k, a = (j + 1) % SEG, (j + .5) * 360 / SEG
            a = a - 360 if a > 180 else a
            f.append((i * SEG + j, i * SEG + k, (i + 1) * SEG + k, (i + 1) * SEG + j))
            edge = max(92 - max(0, z - 19) * 4.2, 38) if z < 26.2 else 0     # the tiles wrap over the nose
            edge += 2.5 if int(z / .72) % 2 else 0
            window = 21.0 < z < 23.65 and abs(a) < 57                        # dark behind the glass
            idx.append(2 if window else 3 if abs(a) < 180 - edge else 2 if z < 5.6 or 21.0 < z < 23.65 else 1 if 15.0 < z < 15.42 else 0)
    add('efr_body', v, f, ['orange', 'cream', 'charcoal', 'tiles'], idx)
    add('efr_body', [(0, 0, Z0 + .25)] + [at(j * 5, Z0) for j in range(72)], [(0, 1 + (j + 1) % 72, 1 + j) for j in range(72)], 'soot')


def port(a, z, r):
    n, v = 24, []
    ring = lambda q, off: [at(a + math.degrees(q * cos(i * 2 * pi / n) / R(z)), z + q * sin(i * 2 * pi / n), off) for i in range(n)]
    add('efr_body', ring(r, .045) + [at(a, z, .05)], [(i, (i + 1) % n, n) for i in range(n)], 'glass')
    for q, off in ((r, .03), (r, .09), (r * 1.25, .09), (r * 1.28, 0)):
        v += ring(q, off)
    add('efr_body', v, [(k * n + i, k * n + (i + 1) % n, (k + 1) * n + (i + 1) % n, (k + 1) * n + i) for k in range(3) for i in range(n)], 'steel')


def text(s, a, z, size, m, up=False, off=.03):
    """Lettering, wrapped round the hull or running up it."""
    cu = bpy.data.curves.new(s, 'FONT')
    cu.body, cu.size, cu.align_x, cu.align_y, cu.offset, cu.resolution_u = s, size, 'CENTER', 'CENTER', size * .018, 4
    o = bpy.data.objects.new(s, cu)
    S.collection.objects.link(o)
    bpy.context.view_layer.update()
    bm = bmesh.new()
    bm.from_mesh(bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get())))
    bpy.data.objects.remove(o)
    for _ in range(3):
        long = [e for e in bm.edges if e.calc_length() > .3]
        if long:
            bmesh.ops.subdivide_edges(bm, edges=long, cuts=1)
            bmesh.ops.triangulate(bm, faces=bm.faces)
    v = []
    bm.verts.ensure_lookup_table()
    for p in bm.verts:
        x, y = (-p.co.y, p.co.x) if up else (p.co.x, p.co.y)
        v.append(at(a + math.degrees(x / R(z + y)), z + y, off))
    add('efr_body', v, [tuple(q.index for q in f.verts) for f in bm.faces], m)
    bm.free()


def slab(outline, thick, m, a, edge):
    """A tapered blade standing out at angle a. outline = (out from the hull's middle, height) round its edge."""
    n, v, f, idx = len(outline), [], [], []
    cx, cz = sum(p[0] for p in outline) / n, sum(p[1] for p in outline) / n
    e, s = Vector((sin(rad(a)), -cos(rad(a)), 0)), Vector((cos(rad(a)), sin(rad(a)), 0))
    for side in (-1, 1):
        for q in (1, .86):
            for x, z in outline:
                v.append(tuple(e * (cx + (x - cx) * q) + s * side * (.03 if q == 1 else thick / 2) + Vector((0, 0, cz + (z - cz) * q))))
    for i in range(n):
        j = (i + 1) % n
        f += [(i, j, n + j, n + i), (2 * n + j, 2 * n + i, 3 * n + i, 3 * n + j), (j, i, 2 * n + i, 2 * n + j)]
        idx += [1, 1, 1]
    f += [tuple(n + i for i in range(n)), tuple(3 * n + i for i in reversed(range(n)))]
    # The outline runs clockwise seen from one side: turn every face outwards from the blade's middle.
    mid = e * cx + Vector((0, 0, cz))
    out = []
    for q in f:
        c, nm = sum((Vector(v[i]) for i in q), Vector()) / len(q), Vector()
        for i in range(len(q)):
            nm += (Vector(v[q[i]]) - c).cross(Vector(v[q[(i + 1) % len(q)]]) - c)
        out.append(q if nm.dot(c - mid) > 0 else tuple(reversed(q)))
    add('efr_body', v, out, [m, edge], idx + [0, 0], smooth=False)


def outside():
    hull()
    for a0, a1 in PANES[1:3]:
        patch('efr_body', a0 + 3, a1 - 3, 23.32, 23.5, 'yellow', slant=.1)
    for a in (-66, -44, -22, 22, 44, 66):
        port(a, 19.7, .27)
    patch('efr_body', 156, 204, 15.75, 18.6, 'cream', .015)                      # the freight door, at the back, off the tiles
    frame(155, 205, 15.65, 18.7, .07, 'line')
    frame(157, 203, 15.85, 18.5, .035, 'line')
    for i in range(14):
        patch('efr_body', 156 + i * 3.43, 156 + (i + .5) * 3.43, 15.76, 15.9, 'line' if i % 2 else 'yellow', .03)
    for a in (160, 200):
        patch('efr_body', a - 1.2, a + 1.2, 18.35, 18.62, 'steel', .05, .06)
    box('efr_body', (-.09, 2.55, 18.95), (.09, 3.6, 19.15), 'yellow')           # its hoist
    for z in (5.6, 8.2, 12.2, 14.9, 15.5, 19.0, 20.9):
        patch('efr_body', -91, 91, z, z + .022, 'line', .006, na=45)
    for a in (-76, -46, 46, 76):
        for z0, z1 in ((5.7, 8.2), (8.3, 12.1), (12.3, 14.8)):
            patch('efr_body', a, a + .45, z0, z1, 'line', .006, na=1)
    for a in (-83, 83):
        patch('efr_body', a - 3, a + 3, 5.7, 18.8, 'charcoal', .02, .1, na=3, nz=16)
    for a, z in ((-62, 24.6), (62, 24.6), (-85, 6.6), (85, 6.6)):               # the small steering jets
        patch('efr_body', a - 5, a + 5, z - .3, z + .3, 'steel', .02, .05)
        for da, dz in ((-2.5, .13), (2.5, .13), (-2.5, -.13), (2.5, -.13)):
            patch('efr_body', a + da - 1.2, a + da + 1.2, z + dz - .07, z + dz + .07, 'line', .08)
    text('EARTH FREIGHT', 0, 10.5, 1.12, 'white', up=True)
    for a in (-64, 64):
        text('EF-4', a, 13.4, .8, 'white')
    text('KEEP CLEAR', 0, 5.05, .3, 'yellow')
    fin = [(2.3, 11.2), (3.1, 9.9), (5.1, 6.0), (5.45, 4.6), (5.45, 2.75), (4.95, 2.75), (3.7, 4.0), (2.5, 4.2)]
    for i, a in enumerate((45, 135, -45, -135)):
        shielded = abs(a) < 90
        slab(fin, .34, 'tiles' if shielded else 'orange', a, 'tiles' if shielded else 'charcoal')
        if not shielded:
            slab([(3.62, 8.9), (4.5, 7.2), (4.5, 4.05), (3.62, 4.4)], .36, 'cream', a, 'cream')
        e, s = Vector((sin(rad(a)), -cos(rad(a)), 0)), Vector((cos(rad(a)), sin(rad(a)), 0))
        top, up = e * 5.25, lambda z: Vector((0, 0, z))
        tube('efr_body', top + up(5.6), top + up(2.3), .3, 'charcoal')
        tube('efr_body', top + up(6.9), top + up(5.6), .04, 'charcoal', .3)
        tube('efr_body', top + up(6.2) + e * .12, top + up(6.35) + e * .3, .06, 'red' if a > 0 else 'green', n=10)
        leg = f'efr_leg_{i + 1}'
        MOVES[leg] = top
        tube(leg, up(3.4), up(.26), .15, 'steel')
        tube(leg, up(.0), up(.28), .62, 'pad', .45)
    for a in (90, -90):
        slab([(1.9, 24.0), (2.5, 23.3), (3.6, 21.6), (3.7, 20.7), (3.2, 20.6), (2.3, 20.9)], .2, 'charcoal', a, 'tiles')
    for x, y, k in ENGINES:
        prof, n = [(.18, 3.75), (.17, 3.55), (.12, 3.4), (.2, 3.2), (.34, 2.9), (.45, 2.55), (.52, 2.15)], 28
        v = [(x + r * k * cos(t), y + r * k * sin(t), 3.75 - (3.75 - z) * k) for r, z in prof for t in [i * 2 * pi / n for i in range(n)]]
        out = [(j * n + i, (j + 1) * n + i, (j + 1) * n + (i + 1) % n, j * n + (i + 1) % n) for j in range(len(prof) - 1) for i in range(n)]
        add('efr_body', v, [tuple(reversed(q)) for q in out], 'soot')           # seen from both sides
        add('efr_body', v, out, 'soot')
        for z, r in ((2.35, .5), (2.7, .415), (3.0, .3)):
            c = Vector((x, y, 3.75 - (3.75 - z) * k))
            tube('efr_body', c - Vector((0, 0, .025)), c + Vector((0, 0, .025)), r * k + .03, 'steel', n=28, bevel=False)


ENGINES = [(0, 0, 1.25)] + [(1.62 * cos(rad(60 * i + 30)), 1.62 * sin(rad(60 * i + 30)), 1.05) for i in range(6)]


def inside():
    """The cabin: a lining with the windscreen cut out of it, a floor, two seats, the dash and everything round it. The hull
    hides nothing from here, as the game does not draw a face from behind."""
    edges = [-180, *(a for p in PANES for a in p), 180]
    for z0, z1 in ((CABIN, SILL), (HEAD, ROOF)):
        patch('efr_cabin', -180, 180, z0, z1, 'lining', -.09, na=72, nz=4, inside=True)
    for i in range(0, len(edges), 2):
        patch('efr_cabin', edges[i], edges[i + 1], SILL, HEAD, 'lining' if i in (0, 8) else 'panel', -.09, nz=3, inside=True)
    for z, face, m in ((CABIN, 1, 'charcoal'), (ROOF, -1, 'lining')):
        ring = [at(j * 5, z, -.08) for j in range(72)]
        add('efr_cabin', [(0, 0, z)] + ring, [(0, 1 + j, 1 + (j + 1) % 72)[::face] for j in range(72)], m)
    for x in (-.62, .62):
        seat(x)
    dash()
    sides()
    pedestal()
    overhead()
    walls()
    for a0, a1 in PANES:
        patch('efr_glass', a0, a1, SILL, HEAD, 'window', .035, na=8, nz=4)
        frame(a0 - 1.2, a1 + 1.2, SILL - .05, HEAD + .05, .075, 'panel', -.105, 'efr_cabin', True)     # each pane's frame
        frame(a0 - .2, a1 + .2, SILL - .01, HEAD + .01, .02, 'steel', -.115, 'efr_cabin', True)


def solid(pile, v, faces, m, bevel=0):
    """A closed shape with every face turned out from its middle, so none is lost from the pilots' side."""
    mid, out = sum((Vector(q) for q in v), Vector()) / len(v), []
    for f in faces:
        c, n = sum((Vector(v[i]) for i in f), Vector()) / len(f), Vector()
        for i in range(len(f)):
            n += (Vector(v[f[i]]) - c).cross(Vector(v[f[(i + 1) % len(f)]]) - c)
        out.append(tuple(f) if n.dot(c - mid) > 0 else tuple(reversed(f)))
    add(pile, v, out, m, smooth=False, bevel=bevel)


BOX = [(0, 1, 3, 2), (4, 5, 7, 6), (0, 1, 5, 4), (2, 3, 7, 6), (0, 2, 6, 4), (1, 3, 7, 5)]


def block(pile, on, a0, a1, b0, b1, c0, c1, m, bevel=0):
    """A box standing on one of the panels: on(a, b, c) is where the panel's own a, b and c are on the rocket."""
    solid(pile, [on(a, b, c) for c in (c0, c1) for b in (b0, b1) for a in (a0, a1)], BOX, m, bevel)


def plate(pile, on, a, b, w, tall, c, m, name=None):
    """A flat piece on one of the panels, facing the pilots, with one of the dials' pictures on it."""
    corners = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
    add(pile, [on(a + i * w / 2, b + j * tall / 2, c) for i, j in corners], [(0, 1, 2, 3)], m, smooth=False,
        uvs=[G.on_dials(name, (i + 1) / 2, (j + 1) / 2) for i, j in corners] if name else None)


def seat(x):
    """A couch: a white shell with a padded seat, back and headrest, side wings, a harness, and a hand controller on the
    outer armrest."""
    s = 1 if x > 0 else -1
    box('efr_cabin', (x - .18, -.62, CABIN), (x + .18, -.3, 21.26), 'steel')
    box('efr_cabin', (x - .27, -.8, 21.26), (x + .27, -.16, 21.36), 'shell', .03)
    box('efr_cabin', (x - .23, -.76, 21.36), (x + .23, -.2, 21.46), 'fabric', .03)
    box('efr_cabin', (x - .28, -.18, 21.3), (x + .28, -.05, 22.4), 'shell', .03)
    box('efr_cabin', (x - .22, -.24, 21.46), (x + .22, -.18, 22.3), 'fabric', .03)
    for k in (-1, 1):                                             # its wings, and the harness over the pads
        box('efr_cabin', (x + k * .22, -.34, 21.5), (x + k * .29, -.14, 22.28), 'shell', .02)
        box('efr_cabin', (x + k * .085 - .022, -.252, 21.62), (x + k * .085 + .022, -.24, 22.3), 'strap')
        box('efr_cabin', (x + k * .085 - .022, -.62, 21.462), (x + k * .085 + .022, -.24, 21.472), 'strap')
    box('efr_cabin', (x - .2, -.25, 21.6), (x + .2, -.24, 21.64), 'strap')
    box('efr_cabin', (x - .05, -.27, 21.58), (x + .05, -.25, 21.66), 'steel', .005)          # the buckle
    box('efr_cabin', (x - .15, -.24, 22.42), (x + .15, -.06, 22.66), 'fabric', .04)          # headrest
    box('efr_cabin', (x - .17, -.06, 22.4), (x + .17, -.02, 22.68), 'shell', .02)
    arm = x + s * .34
    box('efr_cabin', (arm - .05, -.72, 21.56), (arm + .05, -.2, 21.62), 'shell', .015)
    box('efr_cabin', (arm - .03, -.4, 21.3), (arm + .03, -.34, 21.56), 'steel')
    box('efr_cabin', (arm - .035, -.68, 21.62), (arm + .035, -.6, 21.66), 'button', .005)
    tube('efr_cabin', (arm, -.64, 21.66), (arm, -.655, 21.8), .02, 'charcoal', .024, n=10)    # the hand controller
    tube('efr_cabin', (arm, -.655, 21.8), (arm, -.66, 21.84), .026, 'button', .02, n=10)
    tube('efr_cabin', (arm - s * .005, -.68, 21.82), (arm - s * .005, -.69, 21.83), .006, 'red', n=8, bevel=False)


def on_panel(pile, a, b, w, tall, c, m, name=None):
    """A flat piece facing the pilots, with one of the dials' pictures on it."""
    corners = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
    add(pile, [G.on_dash(a + i * w / 2, b + j * tall / 2, c) for i, j in corners], [(0, 1, 2, 3)], m, smooth=False,
        uvs=[G.on_dials(name, (i + 1) / 2, (j + 1) / 2) for i, j in corners] if name else None)


def dash():
    """The leaning panel on its stand, each dial's face, rim and needle, and the lights."""
    h, top = G.HALF, G.HIGH
    shape = [(-h, 0), (h, 0), (h, top - .08), (h - .1, top), (-h + .1, top), (-h, top - .08)]
    n = len(shape)
    v = [G.on_dash(a, b, c) for c in (0, -.05) for a, b in shape]
    add('efr_cabin', v, [tuple(range(n)), tuple(reversed(range(n, 2 * n)))] + [(i, n + i, n + (i + 1) % n, (i + 1) % n) for i in range(n)], 'panel', smooth=False)
    y, z = G.DASH[1:]
    box('efr_cabin', (-.4, y - .3, CABIN), (.4, y - .06, z + .1), 'charcoal', .02)
    block('efr_cabin', G.on_dash, -h - .02, h + .02, top - .02, top + .03, -.06, .15, 'pad', .012)       # the glareshield
    for name, (a, b, r) in G.FACES.items():
        k = 36
        turn = [-i * 2 * pi / k for i in range(k)]
        add('efr_cabin', [G.on_dash(a + r * sin(t), b + r * cos(t), .004) for t in turn], [tuple(range(k))], 'dials', smooth=False,
            uvs=[G.on_dials(name.removesuffix('_2'), .5 + sin(t) / 2, .5 + cos(t) / 2) for t in turn])
        ring = [G.on_dash(a + q * sin(t), b + q * cos(t), c) for q, c in ((r * .97, .005), (r * .99, .016), (r * 1.06, .016), (r * 1.1, 0)) for t in [i * 2 * pi / k for i in range(k)]]
        add('efr_cabin', ring, [(j * k + i, j * k + (i + 1) % k, (j + 1) * k + (i + 1) % k, (j + 1) * k + i) for j in range(3) for i in range(k)], 'steel')
    for name, _value, _per, a, b, r, zero in G.NEEDLES:
        # Drawn upright about its own middle, pointing at zero: the game leans it back with the dash and turns it.
        t = rad(zero)
        along, across = (sin(t), cos(t)), (cos(t), -sin(t))
        at_ = lambda u, w: (-(along[0] * u + across[0] * w) * r, 0, (along[1] * u + across[1] * w) * r)
        spot = [(-(.1 * r) * sin(i * pi / 6), .0015, .1 * r * cos(i * pi / 6)) for i in range(12)]
        pile = 'efr_needle_' + name
        MOVES[pile] = G.on_dash(a, b, .01)
        add(pile, [at_(-.2, -.045), at_(-.2, .045), at_(.76, .012), at_(.76, -.012)], [(0, 1, 2, 3)], 'mark', smooth=False)
        add(pile, spot, [tuple(reversed(range(12)))], 'steel', smooth=False)
    w, tall = G.LAMP_SIZE
    for i, (a, b) in enumerate(G.LAMP_AT):
        on_panel('efr_cabin', a, b, w + .012, tall + .008, .002, 'line')
        on_panel('efr_cabin', a, b, w, tall, .004, f'lamp{i}', f'lamp{i}')
    on_panel('efr_cabin', *G.MODE_AT, *G.MODE_SIZE, .004, 'dials', 'mode')


def sides():
    """A side panel each side of the dash, turned to the pilots: a screen in its bezel with keys round it, and its hood."""
    for s, name in G.SCREENS.items():
        def on(u, b, c, s=s):            # u from the panel's left edge as the pilots see it
            return G.on_wing(s, u if s > 0 else G.WING - u, b, c)
        block('efr_cabin', on, 0, G.WING, 0, G.WING_HIGH, -.05, 0, 'panel', .01)
        block('efr_cabin', on, .08, G.WING - .08, -.5, 0, -.12, -.04, 'charcoal')
        block('efr_cabin', on, -.01, G.WING + .01, G.WING_HIGH - .02, G.WING_HIGH + .03, -.06, .13, 'pad', .012)
        u, b = G.SCREEN_AT
        u = u if s > 0 else G.WING - u
        w, tall = G.SCREEN_SIZE
        plate('efr_cabin', on, u, b, w + .014, tall + .014, .003, 'button')
        plate('efr_cabin', on, u, b, w, tall, .006, 'dials', name)
        for ka, kb in G.KEYS:
            ku, kv = u + ka * w, b + kb * tall
            block('efr_cabin', on, ku - .014, ku + .014, kv - .009, kv + .009, .006, .016, 'button', .002)


def pedestal():
    """The box between the seats: the keypad, the abort handle under its guard, and a plate with the rocket's name."""
    y0, y1, x = -1.22, -.62, .2
    zt = lambda y: 21.5 - (y - y0) / (y1 - y0) * .2
    v = [(sx, y, z) for y in (y0, y1) for sx in (x, -x) for z in (CABIN, zt(y))]
    solid('efr_cabin', [v[0], v[2], v[1], v[3], v[4], v[6], v[5], v[7]], BOX, 'panel', .01)

    def on(a, b, c):                     # on its top: a to the pilots' right, b forward along it, c up
        y = y1 - .02 - b
        k = .2 / (y1 - y0)
        n = math.hypot(1, k)
        return (-a, y - c * k / n, zt(y) + c / n)
    plate('efr_cabin', on, 0, .44, .34, .28, .004, 'dials', 'keypad')
    plate('efr_cabin', on, 0, .21, .25, .07, .004, 'labels', 'abort')
    block('efr_cabin', on, -.11, .11, .04, .16, 0, .012, 'yellow')
    for a in (-.07, .07):
        tube('efr_cabin', on(a, .1, .01), on(a, .1, .07), .008, 'steel', n=8)
    tube('efr_cabin', on(-.09, .1, .07), on(.09, .1, .07), .014, 'redpaint', n=10)
    add('efr_cabin', [(.13, y1 + .002, 21.0), (-.13, y1 + .002, 21.0), (-.13, y1 + .002, 21.067), (.13, y1 + .002, 21.067)],
        [(0, 1, 2, 3)], 'labels', smooth=False, uvs=[G.on_dials('crew', u, w) for u, w in ((0, 0), (1, 0), (1, 1), (0, 1))])


def overhead():
    """The switch panel over the windscreen, leaning down at the pilots: three rows of six switches over their words."""
    h = G.OVER_HALF
    block('efr_cabin', G.on_over, -h - .03, h + .03, -.04, 1.04, -.06, 0, 'panel', .01)
    add('efr_cabin', [G.on_over(a, b, .003) for a, b in ((-h, 0), (h, 0), (h, 1), (-h, 1))], [(0, 1, 2, 3)], 'labels', smooth=False,
        uvs=[G.on_dials('over', u, w) for u, w in ((0, 0), (1, 0), (1, 1), (0, 1))])
    rows = len(G.OVER_ROWS)
    for r, row in enumerate(G.OVER_ROWS):
        b = 1 - (r + .5) / rows
        for c in range(len(row)):
            a = -h + 2 * h * (c + .5) / len(row)
            block('efr_cabin', G.on_over, a - .022, a + .022, b - .035, b + .035, .003, .014, 'button', .003)
            tube('efr_cabin', G.on_over(a, b, .012), G.on_over(a, b + .045, .05), .005, 'steel', .004, n=8)
            tube('efr_cabin', G.on_over(a, b + .045, .05), G.on_over(a, b + .052, .056), .008, 'steel', n=8)
    for a in (-h - .06, h + .06):                                   # its handholds
        tube('efr_cabin', G.on_over(a, .1, .02), G.on_over(a, .9, .02), .014, 'yellow', n=10)


def walls():
    """Handrails along the walls, a hatch at the back, bags strapped to the walls, an extinguisher and the cabin's lights."""
    for s in (1, -1):
        pts = [at(s * a, 22.55, -.24) for a in range(62, 123, 10)]
        for p, q in zip(pts, pts[1:]):
            tube('efr_cabin', p, q, .016, 'yellow', n=10, bevel=False)
        for a in (64, 120):
            tube('efr_cabin', at(s * a, 22.55, -.09), at(s * a, 22.55, -.24), .012, 'steel', n=8)
        for a0 in (126, 147):                                       # the bags, with their straps
            patch('efr_cabin', s * a0, s * (a0 + 18), 21.15, 22.4, 'bag', -.13, na=4, nz=2, inside=s > 0)
            for z in (21.45, 22.05):
                patch('efr_cabin', s * a0, s * (a0 + 18), z, z + .04, 'strap', -.135, na=4, nz=1, inside=s > 0)
        patch('efr_cabin', s * 40, s * 140, 23.95, 24.01, 'light', -.1, na=20, nz=1, inside=s > 0)
    tube('efr_cabin', at(-100, 21.05, -.2), at(-100, 21.5, -.2), .055, 'redpaint', n=14)
    tube('efr_cabin', at(-100, 21.5, -.2), at(-100, 21.58, -.2), .02, 'charcoal', n=8)
    # The hatch: a round door in the back wall, its rim, and a wheel to turn.
    z, r, n = 21.9, .46, 32
    ring = lambda q, off: [at(180 + math.degrees(q * cos(-i * 2 * pi / n) / R(z)), z + q * sin(-i * 2 * pi / n), off) for i in range(n)]
    add('efr_cabin', ring(r, -.11) + [at(180, z, -.11)], [(i, (i + 1) % n, n) for i in range(n)], 'panel')
    rim = ring(r, -.1) + ring(r, -.14) + ring(r + .06, -.14) + ring(r + .08, -.1)
    add('efr_cabin', rim, [(k * n + (i + 1) % n, k * n + i, (k + 1) * n + i, (k + 1) * n + (i + 1) % n) for k in range(3) for i in range(n)], 'steel')
    wheel = ring(.2, -.2)
    for i in range(0, n, 2):
        tube('efr_cabin', wheel[i], wheel[(i + 2) % n], .014, 'steel', n=8, bevel=False)
    for i in range(0, n, 8):
        tube('efr_cabin', wheel[i], at(180, z, -.16), .01, 'steel', n=8, bevel=False)
    tube('efr_cabin', at(180, z, -.11), at(180, z, -.2), .045, 'charcoal', n=12)
    plate('efr_cabin', lambda a, b, c: at(180 + math.degrees(-a / R(22.55)), 22.55 + b, -.12 - c), 0, 0, .36, .093, 0, 'labels', 'hatch')


def sheets(pile, x, y, top, length, wide, strip, planes, turn=0):
    """A soft flame: flat sheets crossing on its middle line, drawn on both sides. wide = its half width at a share of its
    length. strip = which of the flame picture's four strips it wears."""
    rows = 14
    for k in range(planes):
        a = rad(turn + 180 * k / planes)
        v, uv = [], []
        for i in range(rows + 1):
            t = i / rows
            for side in (-1, 1):
                v.append((x + side * wide(t) * cos(a), y + side * wide(t) * sin(a), top - t * length))
                uv.append(((strip + .5 + side * .48) / 4, 1 - .005 - .99 * t))
        f = [(2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2) for i in range(rows)]
        add(pile, v, f, 'flame', uvs=uv)
        add(pile, v, [tuple(reversed(q)) for q in f], 'flame', uvs=uv)


def flames():
    """Every length and shape of flame, one shown at a time (FLAMES). The game turns each a little all the time, so it lives."""
    for k, (kind, power) in enumerate(FLAMES):
        pile, long = f'efr_flame_{k + 1}', .12 + .88 * power
        thin = {'low': 0, 'high': 1, 'space': 2}[kind]
        for i, (x, y, sc) in enumerate(ENGINES):
            # The hot mouth of each nozzle, then its own white jet.
            n = 16
            r = .36 * sc
            add(pile, [(x + r * cos(-j * 2 * pi / n), y + r * sin(-j * 2 * pi / n), 2.75) for j in range(n)], [tuple(range(n))], 'flame', uvs=[(.125, .97)] * n)
            sheets(pile, x, y, 2.6, (17, 13, 7)[thin] * long, lambda t: sc * (.62 + (.5, 1.3, 2.2)[thin] * t), 0, 3, i * 23)
        if thin < 2:
            sheets(pile, 0, 0, 2.5, (33, 36)[thin] * long, lambda t: 2.7 + (1.3, 4.2)[thin] * t ** .7, 1, 5)
            sheets(pile, 0, 0, 2.9, (48, 52)[thin] * long, lambda t: 3.1 + (3.2, 8.5)[thin] * t ** .8, 2, 5, 18)
        else:
            sheets(pile, 0, 0, 2.7, 44 * (.5 + .5 * power), lambda t: 2.3 + 17 * t ** .62, 3, 6)
            sheets(pile, 0, 0, 2.7, 20 * (.5 + .5 * power), lambda t: 2.3 + 6 * t ** .7, 3, 4, 15)


def glow():
    """The air burning on the tiles as it falls: a shell just off the hull, brightest where it meets the wind."""
    n, rows, v, uv = 32, 30, [], []
    for i in range(rows + 1):
        z = Z0 + (TOP - .3 - Z0) * i / rows
        for j in range(n + 1):
            a = -110 + 220 * j / n
            x, y, _ = at(a, z, .22)
            v.append((x, y - .1, z))
            uv.append((.98 * max(0, cos(rad(a))) + .01, i / rows))
    f = [(i * (n + 1) + j, i * (n + 1) + j + 1, (i + 1) * (n + 1) + j + 1, (i + 1) * (n + 1) + j) for i in range(rows) for j in range(n)]
    add('efr_glow', v, f, 'plasma', uvs=uv)


def finish():
    for name, m in MATERIALS.items():
        b = bpy.data.materials.new('efr_' + name)
        b.use_nodes = True
        nodes, links = b.node_tree.nodes, b.node_tree.links
        p = nodes['Principled BSDF'].inputs
        p['Base Color'].default_value, p['Roughness'].default_value, p['Metallic'].default_value = (*m['rgb'], 1), m['rough'], m['metal']
        p['Alpha'].default_value = m.get('alpha', 1)
        if m.get('glow'):
            p['Emission Color'].default_value, p['Emission Strength'].default_value = (*m['rgb'], 1), 2
        if m.get('map') and not (m.get('air') or m.get('burn')):
            t, mix = nodes.new('ShaderNodeTexImage'), nodes.new('ShaderNodeMix')
            t.image = bpy.data.images.load(str(FOLDER / 'textures' / (m['map'] + '.color.png')), check_existing=True)
            mix.data_type, mix.blend_type = 'RGBA', 'MULTIPLY'
            mix.inputs['Factor'].default_value, mix.inputs[6].default_value = 1, (*m['rgb'], 1)
            links.new(t.outputs[0], mix.inputs[7])
            if not m.get('lit'):
                links.new(mix.outputs[2], p['Base Color'])
            else:
                p['Base Color'].default_value = (0, 0, 0, 1)
                links.new(t.outputs[0], p['Emission Color'])
                p['Emission Strength'].default_value = m['lit']
        if m.get('air') or m.get('burn'):
            t = nodes.new('ShaderNodeTexImage')
            t.image = bpy.data.images.load(str(FOLDER / 'textures' / (m['map'] + '.color.png')), check_existing=True)
            p['Base Color'].default_value, p['Emission Strength'].default_value = (0, 0, 0, 1), 4
            links.new(t.outputs[0], p['Emission Color'])
            links.new(t.outputs[1], p['Alpha'])
        if m.get('burn'):                    # light added to what is behind it
            dark, light, both, seen = (nodes.new('ShaderNode' + n) for n in ('BsdfTransparent', 'Emission', 'AddShader', 'Math'))
            seen.operation = 'MULTIPLY'
            seen.inputs[1].default_value = .8
            links.new(t.outputs[1], seen.inputs[0])
            links.new(t.outputs[0], light.inputs[0])
            links.new(seen.outputs[0], light.inputs[1])
            links.new(dark.outputs[0], both.inputs[0])
            links.new(light.outputs[0], both.inputs[1])
            links.new(both.outputs[0], nodes['Material Output'].inputs[0])
            continue
        # Seen from behind there is nothing, as in the game.
        see, back, none = nodes.new('ShaderNodeMixShader'), nodes.new('ShaderNodeNewGeometry'), nodes.new('ShaderNodeBsdfTransparent')
        links.new(back.outputs['Backfacing'], see.inputs[0])
        links.new(nodes['Principled BSDF'].outputs[0], see.inputs[1])
        links.new(none.outputs[0], see.inputs[2])
        links.new(see.outputs[0], nodes['Material Output'].inputs[0])
    for name, (bm, slots) in PILES.items():
        me = bpy.data.meshes.new(name)
        bm.to_mesh(me)
        for key in slots:
            me.materials.append(bpy.data.materials['efr_' + key])
        ob = bpy.data.objects.new(name, me)
        ob.location = MOVES.get(name, (0, 0, 0))
        S.collection.objects.link(ob)
        print(name, len(me.polygons), 'faces')


def export(path):
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.wm.collada_export(filepath=path, apply_modifiers=True, triangulate=True, use_object_instantiation=False,
                              export_global_forward_selection='Y', export_global_up_selection='Z')
    text = re.sub(r'(<float_array[^>]*>)([^<]*)', lambda a: a[1] + ' '.join(f'{round(float(n), 4):g}' for n in a[2].split()), Path(path).read_text(encoding='utf-8'))
    Path(path).write_text(text, encoding='utf-8')


# What the dials read in a picture.
SHOWN = {'efr_km': 120, 'efr_low': 400, 'efr_kmh': 6200, 'efr_vsi': 20, 'efr_lean': 10, 'efr_heading': 45, 'efr_fuel': .75, 'efr_power': .6, 'efr_heat': 700, 'efr_g': 3}
# name: (camera, target, lens, flying). Any other name is the first.
VIEWS = {'default': ((21, -38, 6), (0, 0, 13), 34), 'back': ((-20, 32, 14), (0, 0, 13), 33), 'pilot': ((.62, -.5, 22.3), (.45, -3, 21.9), 16),
         'flying': ((34, -70, 6), (0, 0, -5), 32), 'idle': ((10, -22, 3), (0, 0, 3), 30), 'climbing': ((40, -80, 6), (0, 0, -6), 32), 'space': ((44, -85, 6), (0, 0, -6), 32), 'falling': ((26, -34, 16), (0, 0, 14), 34), 'dash': ((.62, -.55, 22.15), (.45, -1.4, 21.65), 24), 'base': ((7, -9, .8), (0, 0, 4), 30),
         'cabin': ((-.9, -.05, 22.75), (.4, -1.6, 21.7), 14), 'cabin_up': ((.62, -.5, 22.3), (.3, -1.8, 23.6), 16), 'cabin_back': ((0, -1.1, 22.4), (0, 1.5, 21.8), 14)}


def picture(path):
    from_, to, lens = VIEWS.get(Path(path).stem, VIEWS['default'])
    # The needles as the game turns them: leaning with the dash, then clockwise.
    for name, value, per, *_ in G.NEEDLES:
        ob = bpy.data.objects['efr_needle_' + name]
        ob.rotation_mode = 'QUATERNION'
        ob.rotation_quaternion = (Matrix.Rotation(rad(G.TILT_DEG), 3, 'X') @ Matrix.Rotation(rad(SHOWN.get(value, 0) * per), 3, Vector((0, -1, 0)))).to_quaternion()
    if 'ground' not in bpy.data.objects:
        me = bpy.data.meshes.new('ground')
        me.from_pydata([(-400, -400, 0), (400, -400, 0), (400, 400, 0), (-400, 400, 0)], [], [(0, 1, 2, 3)])
        g = bpy.data.materials.new('ground')
        g.use_nodes = True
        g.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (.2, .16, .12, 1)
        me.materials.append(g)
        S.collection.objects.link(bpy.data.objects.new('ground', me))
    seen = {'flying': 'efr_flame_5', 'idle': 'efr_flame_1', 'climbing': 'efr_flame_7', 'space': 'efr_flame_9', 'falling': 'efr_glow'}.get(Path(path).stem)
    for o in S.objects:
        if o.name.startswith(('efr_flame', 'efr_glow')):
            o.hide_render = o.name != seen
        elif o.name == 'ground':
            o.location.z = -60 if seen else 0
        elif o.name.startswith('efr_leg'):
            o.hide_render = bool(seen) and seen != 'efr_flame_1'          # out of sight high up, as LEGS_AWAY in efRocketFlight.lua
    if not S.world:
        w = S.world = bpy.data.worlds.new('w')
        w.use_nodes = True
        sky = w.node_tree.nodes.new('ShaderNodeTexSky')
        sky.sun_elevation, sky.sun_rotation = rad(28), rad(155)
        w.node_tree.links.new(sky.outputs[0], w.node_tree.nodes['Background'].inputs[0])
        w.node_tree.nodes['Background'].inputs[1].default_value = .05
    c = bpy.data.cameras.new('c')
    c.lens, c.clip_start = lens, .02
    o = S.camera = bpy.data.objects.new('c', c)
    S.collection.objects.link(o)
    o.location, o.rotation_euler = from_, (Vector(to) - Vector(from_)).to_track_quat('-Z', 'Y').to_euler()
    S.render.engine, S.cycles.device, S.cycles.samples, S.cycles.use_denoising = 'CYCLES', 'CPU', 24, True
    S.cycles.transparent_max_bounces, S.cycles.max_bounces = 128, 16
    S.render.resolution_x, S.render.resolution_y, S.view_settings.view_transform = 500, 281, 'AgX'
    S.render.image_settings.file_format, S.render.filepath = 'JPEG', str(path)
    bpy.ops.render.render(write_still=True)


outside()
inside()
flames()
glow()
finish()
export(ARGS[0])
for name in ARGS[1:]:
    picture(name)
