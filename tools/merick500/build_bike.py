#!/usr/bin/env python3
"""Builds the Merick 500's model (merick500.dae), its game materials and its pictures, from numbers alone.

    pip install bpy && python src/textures.py && python src/build_bike.py [preview views...]

Made from scratch for MadMerick's 1987-style 500 cc motocross bike: smooth plastics (subdivided and given thickness),
bevelled metal, every part a motocross bike of the era shows from the side. Each mesh is named after the flexbody that
carries it in make_jbeam.py, so the frame, forks, swingarm, wheels and tyres move with their own nodes. Blender 5 has
no Collada exporter, so write_dae() below writes the file itself, with normals and texture coordinates.
Game axes: x is the bike's left, the front is -y, z is up, metres.
"""
import json
from shutil import copyfile
import sys
from math import atan2, cos, pi, radians, sin
from pathlib import Path

import bpy  # before bmesh, which comes with it
import bmesh
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import geometry as G  # noqa: E402
import make_jbeam as J  # noqa: E402

OUT = HERE.parents[1] / 'mod/earth_freight/vehicles/merick500'
PREVIEWS = HERE.parents[1] / 'dist' / 'merick500-previews'
TEX = '/vehicles/merick500/textures/'
ARGS = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else sys.argv[1:]
VIEWS = ARGS or ['default', 'right', 'left', 'front', 'back', 'top', 'engine']


def P(name):
    return Vector(J.P(name))


def mid(a, b):
    return (P(a) + P(b)) * 0.5


X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
UA, NA = Vector(G.U), Vector(G.N)        # up the forks, and square to them, forwards

# name: sRGB colour, roughness, metal, colour picture, normal picture
MATS = {
    'merick500_red': ((0.86, 0.09, 0.05), 0.32, 0.0, None, None),
    'merick500_frame': ((0.80, 0.07, 0.04), 0.38, 0.15, None, None),
    'merick500_blue': ((0.10, 0.20, 0.62), 0.6, 0.0, None, None),
    'merick500_yellow': ((0.98, 0.80, 0.08), 0.4, 0.0, None, None),
    'merick500_gold': ((0.90, 0.66, 0.20), 0.28, 1.0, None, None),
    'merick500_alloy': ((0.80, 0.80, 0.82), 0.32, 1.0, 'merick500_alloy.color.png', None),
    'merick500_chrome': ((0.92, 0.92, 0.94), 0.06, 1.0, None, None),
    'merick500_case': ((0.30, 0.31, 0.32), 0.45, 0.8, None, None),
    'merick500_black': ((0.035, 0.035, 0.04), 0.45, 0.25, None, None),
    'merick500_satin': ((0.02, 0.02, 0.022), 0.7, 0.1, None, None),
    'merick500_rubber': ((0.022, 0.022, 0.022), 0.92, 0.0, None, None),
    'merick500_white': ((0.92, 0.92, 0.90), 0.4, 0.0, None, None),
    'merick500_gear_navy': ((0.12, 0.28, 0.52), 0.68, 0.0, None, None),
    'merick500_gear_charcoal': ((0.07, 0.08, 0.095), 0.76, 0.0, None, None),
    'merick500_gear_helmet_red': ((0.86, 0.055, 0.025), 0.48, 0.0, None, None),
    'merick500_gear_black': ((0.018, 0.020, 0.024), 0.76, 0.0, None, None),
    'merick500_gear_white': ((0.82, 0.84, 0.83), 0.72, 0.0, None, None),
    'merick500_gear_lens': ((0.008, 0.008, 0.01), 0.3, 0.0, None, None),
    'merick500_gaiter': ((0.12, 0.25, 0.78), 0.55, 0.0, None, None),
    'merick500_steel': ((0.55, 0.56, 0.58), 0.35, 1.0, None, None),
    'merick500_chain': ((0.16, 0.15, 0.14), 0.55, 0.9, None, None),
    'merick500_sideplate_l': ((1, 1, 1), 0.4, 0.0, 'merick500_sideplate.color.png', None),
    'merick500_sideplate_r': ((1, 1, 1), 0.4, 0.0, 'merick500_sideplate.color.png', None),
    'merick500_frontplate': ((1, 1, 1), 0.4, 0.0, 'merick500_frontplate.color.png', None),
    'merick500_shroud_l': ((1, 1, 1), 0.32, 0.0, 'merick500_shroud_l.color.png', None),
    'merick500_shroud_r': ((1, 1, 1), 0.32, 0.0, 'merick500_shroud_r.color.png', None),
    'merick500_seat': ((1, 1, 1), 0.65, 0.0, 'merick500_seat.color.png', 'merick500_seat.normal.png'),
}
PIECES = {}       # flexbody name: its objects


# ------------------------------------------------------------------------------------------------ the mesh kit
def frame_for(axis):
    ax = Vector(axis).normalized()
    ref = Z if abs(ax.z) < 0.9 else X
    u = ax.cross(ref).normalized()
    return u, ax.cross(u)


class Part:
    """One object being built: shapes go in with a material, then it is finished with its modifiers."""

    def __init__(self):
        self.bm = bmesh.new()
        self.mats = []

    def mi(self, mat):
        if mat not in self.mats:
            self.mats.append(mat)
        return self.mats.index(mat)

    def grid(self, rings, mat, closed=True, caps=True, flip=False):
        """Rings of points joined into a skin; closed rings go all the way round."""
        n = len(rings[0])
        vs = [[self.bm.verts.new(Vector(p)) for p in r] for r in rings]
        m = self.mi(mat)
        faces = []
        for a, b in zip(vs, vs[1:]):
            for i in range(n if closed else n - 1):
                j = (i + 1) % n
                f = self.bm.faces.new((a[i], a[j], b[j], b[i]) if not flip else (b[i], b[j], a[j], a[i]))
                f.material_index = m
                faces.append(f)
        if caps and closed:
            for r, rev in ((vs[0], not flip), (vs[-1], flip)):
                f = self.bm.faces.new(list(reversed(r)) if rev else r)
                f.material_index = m
                faces.append(f)
        return faces

    def tube(self, pts, r, mat, n=16, caps=True, radii=None):
        pts = [Vector(p) for p in pts]
        radii = radii or [r] * len(pts)
        rings, u = [], None
        for i, p in enumerate(pts):
            d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            if u is None:
                u, _ = frame_for(d)
            u = (u - d * u.dot(d)).normalized()
            w = d.cross(u)
            rings.append([p + (u * cos(a) + w * sin(a)) * radii[i] for a in (k * 2 * pi / n for k in range(n))])
        return self.grid(rings, mat, caps=caps)

    def lathe(self, origin, axis, prof, mat, n=32):
        """(radius, along) points turned round axis; ends on the axis close it."""
        u, w = frame_for(axis)
        ax, o = Vector(axis).normalized(), Vector(origin)
        rings = [[o + (u * cos(a) + w * sin(a)) * r + ax * t for a in (k * 2 * pi / n for k in range(n))] for r, t in prof]
        return self.grid(rings, mat, caps=False)

    def box(self, c, size, mat, axes=(X, Y, Z)):
        hx, hy, hz = (s / 2 for s in size)
        ax, ay, az = (Vector(a) for a in axes)
        c = Vector(c)
        pts = [c + ax * x + ay * y + az * z for z in (-hz, hz) for x, y in ((-hx, -hy), (hx, -hy), (hx, hy), (-hx, hy))]
        vs = [self.bm.verts.new(p) for p in pts]
        m = self.mi(mat)
        faces = []
        for q in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)):
            f = self.bm.faces.new([vs[i] for i in q])
            f.material_index = m
            faces.append(f)
        return faces

    def bar(self, p0, p1, w, h, mat, up=Z):
        p0, p1 = Vector(p0), Vector(p1)
        ax = (p1 - p0).normalized()
        up = Vector(up)
        if abs(ax.dot(up)) > 0.95:
            up = X
        side = ax.cross(up).normalized()
        return self.box((p0 + p1) / 2, (w, (p1 - p0).length, h), mat, (side, ax, side.cross(ax)))

    def torus(self, c, axis, R, r, mat, n=40, m=10):
        u, w = frame_for(axis)
        ax, c = Vector(axis).normalized(), Vector(c)
        rings = []
        for i in range(n):
            a = i * 2 * pi / n
            d = u * cos(a) + w * sin(a)
            rings.append([c + d * (R + r * cos(b)) + ax * (r * sin(b)) for b in (j * 2 * pi / m for j in range(m))])
        rings.append(rings[0])
        vs = [[self.bm.verts.new(p) for p in r] for r in rings[:-1]]
        vs.append(vs[0])
        mi = self.mi(mat)
        for a, b in zip(vs, vs[1:]):
            for j in range(m):
                k = (j + 1) % m
                f = self.bm.faces.new((a[j], b[j], b[k], a[k]))
                f.material_index = mi

    def shell(self, outline_fn, nu, nv, mat):
        """An open sheet from a function (u, v in 0..1) -> point; given thickness when finished."""
        rings = [[outline_fn(i / (nu - 1), j / (nv - 1)) for j in range(nv)] for i in range(nu)]
        return self.grid(rings, mat, closed=False, caps=False)

    def finish(self, name, piece, subsurf=0, bevel=0.0, segments=2, solidify=0.0, smooth=32, uv=None):
        bmesh.ops.remove_doubles(self.bm, verts=self.bm.verts, dist=1e-6)
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        layer = self.bm.loops.layers.uv.new('UVMap')
        for f in self.bm.faces:
            for loop in f.loops:
                loop[layer].uv = uv(loop.vert.co) if uv else (0.5, 0.5)
        me = bpy.data.meshes.new(name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(BLENDER_MATS[m])
        for p in me.polygons:
            p.use_smooth = True
        me.set_sharp_from_angle(angle=radians(smooth))
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        if solidify:
            md = ob.modifiers.new('thick', 'SOLIDIFY')
            md.thickness, md.offset, md.use_even_offset = solidify, -1, True
        if subsurf:
            md = ob.modifiers.new('smooth', 'SUBSURF')
            md.levels = md.render_levels = subsurf
        if bevel:
            md = ob.modifiers.new('bevel', 'BEVEL')
            md.width, md.segments, md.limit_method = bevel, segments, 'ANGLE'
            md.angle_limit = radians(35)
        PIECES.setdefault(piece, []).append(ob)
        return ob


def project(axis, lo, hi, flip_u=False):
    """Texture coordinates from a flat projection: along axis 'x' the picture lies in (y, z), 'z' in (y, x), 'y' in (x, z)."""
    pick = {'x': (1, 2), 'y': (0, 2), 'z': (1, 0)}[axis]

    def uv(co):
        u = (co[pick[0]] - lo[0]) / (hi[0] - lo[0])
        v = (co[pick[1]] - lo[1]) / (hi[1] - lo[1])
        return (1 - u if flip_u else u, v)
    return uv


def rounded(c, half_w, half_h, n=16, squash=2.6, plane='xz'):
    """A rounded rectangle at c, across the bike (x) and up (z), or flat (x, y)."""
    pts = []
    for k in range(n):
        a = 2 * pi * k / n
        ca, sa = cos(a), sin(a)
        x = half_w * abs(ca) ** (2 / squash) * (1 if ca >= 0 else -1)
        z = half_h * abs(sa) ** (2 / squash) * (1 if sa >= 0 else -1)
        pts.append(Vector(c) + (Vector((x, 0, z)) if plane == 'xz' else Vector((x, z, 0))))
    return pts


def spline(points, steps):
    """A smooth path through points (Catmull-Rom)."""
    pts = [Vector(p) for p in points]
    pts = [pts[0] * 2 - pts[1]] + pts + [pts[-1] * 2 - pts[-2]]
    out = []
    for i in range(1, len(pts) - 2):
        p0, p1, p2, p3 = pts[i - 1:i + 3]
        for s in range(steps):
            t = s / steps
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    out.append(pts[-2])
    return out


def interp(table, t):
    """Linear lookup in [(t, value)...]."""
    for (t0, a), (t1, b) in zip(table, table[1:]):
        if t <= t1:
            k = (t - t0) / (t1 - t0) if t1 > t0 else 0
            return a + (b - a) * k
    return table[-1][1]


# ------------------------------------------------------------------------------------------------ materials
BLENDER_MATS = {}


def make_materials():
    for name, (rgb, rough, metal, tex, nrm) in MATS.items():
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        nt = m.node_tree
        bsdf = nt.nodes.get('Principled BSDF')
        bsdf.inputs['Base Color'].default_value = [c ** 2.2 for c in rgb] + [1]
        bsdf.inputs['Roughness'].default_value = rough
        bsdf.inputs['Metallic'].default_value = metal
        if tex:
            img = nt.nodes.new('ShaderNodeTexImage')
            img.image = bpy.data.images.load(str(OUT / 'textures' / tex))
            if metal or rgb != (1, 1, 1):
                mixn = nt.nodes.new('ShaderNodeMix')
                mixn.data_type, mixn.blend_type = 'RGBA', 'MULTIPLY'
                mixn.inputs['Factor'].default_value = 1
                nt.links.new(img.outputs['Color'], mixn.inputs[6])
                mixn.inputs[7].default_value = [c ** 2.2 for c in rgb] + [1]
                nt.links.new(mixn.outputs[2], bsdf.inputs['Base Color'])
            else:
                nt.links.new(img.outputs['Color'], bsdf.inputs['Base Color'])
        BLENDER_MATS[name] = m


def game_materials():
    out = {}
    for name, (rgb, rough, metal, tex, nrm) in MATS.items():
        stage = {'baseColorFactor': [round(c ** 2.2, 4) for c in rgb] + [1], 'roughnessFactor': rough, 'metallicFactor': metal}
        if tex:
            stage['baseColorMap'] = TEX + tex
        if nrm:
            stage['normalMap'] = TEX + nrm
        out[name] = {'name': name, 'mapTo': name, 'class': 'Material', 'version': 1.5, 'activeLayers': 1,
                     'Stages': [stage, {}, {}, {}]}
    return out


# ------------------------------------------------------------------------------------------------ the frame
def frame():
    t = Part()
    red = 'merick500_frame'
    head0, head1 = P('hb') - UA * 0.03, P('ht') + UA * 0.025
    t.tube([head0, head1], 0.027, red, 20)
    # backbone: off the top of the head tube, back over the engine, splitting into the seat rails
    spine = spline([P('ht') - UA * 0.02 + Y * 0.01, (0, -0.18, 1.02), (0, -0.02, 0.945), (0, 0.06, 0.905)], 6)
    t.tube(spine, 0.021, red, 18)
    # down tube, splitting under the engine into the twin cradle and back up to the pivot
    down = spline([P('hb') + Y * 0.012, (0, -0.37, 0.80), (0, -0.335, 0.64)], 5)
    t.tube(down, 0.020, red, 18)
    for sx in (1, -1):
        cradle = spline([(0, -0.335, 0.64), (sx * 0.05, -0.30, 0.52), (sx * 0.068, -0.235, 0.40), (sx * 0.07, -0.12, 0.352),
                         (sx * 0.072, 0.03, 0.350), (sx * 0.078, 0.115, 0.40), (sx * 0.085, 0.13, 0.50), (sx * 0.083, 0.115, 0.72),
                         (sx * 0.06, 0.08, 0.86), (0, 0.06, 0.905)], 5)
        t.tube(cradle, 0.0165, red, 14)
        rail = spline([(sx * 0.03, 0.07, 0.90), (sx * 0.085, 0.20, 0.885), (sx * 0.10, 0.45, 0.885), (sx * 0.09, 0.70, 0.875)], 5)
        t.tube(rail, 0.013, red, 12)
        lower = spline([(sx * 0.084, 0.14, 0.62), (sx * 0.092, 0.35, 0.74), (sx * 0.093, 0.60, 0.86)], 5)
        t.tube(lower, 0.011, red, 12)
        # pivot plates and the pivot bolt
        t.box((sx * 0.088, 0.125, 0.45), (0.012, 0.10, 0.17), red)
        t.tube([(sx * 0.096, 0.12, 0.44), (sx * 0.112, 0.12, 0.44)], 0.017, 'merick500_steel', 16)
        # foot peg bracket and the toothed peg, folded down
        peg = P('fp' + ('l' if sx > 0 else 'r'))
        t.box((sx * 0.092, peg.y, peg.z + 0.02), (0.025, 0.06, 0.05), red)
        t.box((peg.x - sx * 0.035, peg.y, peg.z), (0.085, 0.05, 0.018), 'merick500_steel')
        for k in range(5):
            t.box((peg.x - sx * (0.0 + k * 0.016), peg.y, peg.z + 0.012), (0.004, 0.05, 0.008), 'merick500_steel')
        # engine mounts
        t.box((sx * 0.075, -0.30, 0.55), (0.008, 0.06, 0.05), red)
        t.box((sx * 0.08, 0.09, 0.70), (0.008, 0.05, 0.05), red)
    # gussets between the head tube, backbone and down tube
    t.box(mid('hb', 'ht') + Y * 0.05 - Z * 0.02, (0.012, 0.09, 0.16), red)
    # shock mount on the backbone
    t.box(P('st') + Z * 0.06, (0.05, 0.05, 0.04), red)
    t.finish('frame', 'merick500_frame', bevel=0.003, segments=1)


def engine():
    case = Part()
    blk, cs = 'merick500_satin', 'merick500_case'
    case.box((0, -0.04, 0.455), (0.19, 0.33, 0.22), blk)
    case.box((0, -0.13, 0.52), (0.17, 0.12, 0.12), blk)
    case.finish('crankcase', 'merick500_frame', bevel=0.025, segments=3)
    covers = Part()
    # right: the clutch cover, a big round dome; left: the ignition cover and the sprocket cover
    covers.lathe((-0.095, -0.02, 0.45), (-1, 0, 0), [(0.0, 0.034), (0.07, 0.033), (0.098, 0.022), (0.105, 0.0), (0.10, -0.004)], cs, 40)
    covers.lathe((0.095, -0.11, 0.45), (1, 0, 0), [(0.0, 0.030), (0.045, 0.029), (0.068, 0.018), (0.072, 0.0)], cs, 36)
    covers.box((0.10, 0.05, 0.43), (0.02, 0.10, 0.08), cs)
    for k in range(8):
        a = 2 * pi * k / 8
        covers.tube([(-0.12, -0.02 + 0.092 * cos(a), 0.45 + 0.092 * sin(a)), (-0.127, -0.02 + 0.092 * cos(a), 0.45 + 0.092 * sin(a))],
                    0.006, 'merick500_steel', 8)
    covers.finish('covers', 'merick500_frame', bevel=0.004, segments=2)

    # the cylinder, leaning forwards 12 degrees, and its water-cooled head
    tilt = Vector((0, -sin(radians(12)), cos(radians(12))))
    side = tilt.cross(X).normalized()
    base = Vector((0, -0.13, 0.575))
    cyl = Part()
    cyl.box(base + tilt * 0.06, (0.13, 0.125, 0.13), blk, (X, side, tilt))
    cyl.box(base + tilt * 0.14, (0.145, 0.14, 0.045), 'merick500_black', (X, side, tilt))
    cyl.box(base + tilt * 0.02 + side * 0.068, (0.07, 0.05, 0.07), blk, (X, side, tilt))       # exhaust port flange
    cyl.finish('cylinder', 'merick500_frame', bevel=0.012, segments=2)
    fins = Part()
    for k in range(4):
        fins.box(base + tilt * (0.125 + k * 0.012), (0.15, 0.145, 0.004), 'merick500_black', (X, side, tilt))
    fins.tube([base + tilt * 0.165, base + tilt * 0.19], 0.011, 'merick500_white', 12)                  # spark plug cap
    fins.tube([base + tilt * 0.17 - side * 0.04, base + tilt * 0.18 - side * 0.09 + Z * 0.0, (0, -0.06, 0.86)], 0.012,
              'merick500_rubber', 10)                                                                    # coolant hose up
    fins.finish('head', 'merick500_frame')

    carb = Part()
    carb.box((0, 0.035, 0.62), (0.07, 0.07, 0.08), 'merick500_alloy')
    carb.tube([(0, 0.035, 0.565), (0, 0.035, 0.535)], 0.025, 'merick500_alloy', 16)                       # float bowl
    carb.tube([(0, -0.01, 0.615), (0, 0.0, 0.62)], 0.035, 'merick500_rubber', 16)
    carb.tube(spline([(0, 0.07, 0.625), (0, 0.11, 0.66), (0, 0.16, 0.70)], 4), 0.036, 'merick500_rubber', 16)  # boot to the airbox
    carb.tube(spline([(0.02, 0.03, 0.665), (0.03, -0.05, 0.80), (0.02, -0.25, 1.06), (-0.15, -0.34, 1.20)], 6), 0.004, 'merick500_black', 6)
    carb.finish('carb', 'merick500_frame', bevel=0.006, segments=2)

    # levers: kickstart (right), gear lever (left), rear brake pedal (right)
    lev = Part()
    lev.bar((-0.12, 0.03, 0.47), (-0.155, 0.17, 0.57), 0.016, 0.02, 'merick500_alloy')
    lev.tube([(-0.155, 0.17, 0.57), (-0.20, 0.17, 0.57)], 0.009, 'merick500_rubber', 10)
    lev.bar((0.11, 0.0, 0.43), (0.15, -0.13, 0.415), 0.014, 0.014, 'merick500_steel')
    lev.tube([(0.15, -0.13, 0.415), (0.19, -0.13, 0.415)], 0.008, 'merick500_rubber', 10)
    lev.bar((-0.12, 0.10, 0.40), (-0.16, -0.08, 0.37), 0.014, 0.02, 'merick500_steel')
    lev.box((-0.175, -0.08, 0.37), (0.04, 0.03, 0.01), 'merick500_steel')
    lev.finish('levers', 'merick500_frame', bevel=0.003, segments=1)

    # radiators, either side of the down tube, behind the shrouds, with their hoses
    rad = Part()
    for sx in (1, -1):
        c = Vector((sx * 0.085, -0.25, 0.75))
        tilt_r = Vector((0, -0.25, 1)).normalized()
        rad.box(c, (0.045, 0.13, 0.22), 'merick500_black', (X, tilt_r.cross(X).normalized(), tilt_r))
        for k in range(10):
            rad.box(c + Vector((sx * 0.024, 0, -0.10 + k * 0.022)), (0.004, 0.125, 0.004), 'merick500_steel')
        rad.tube(spline([c + Vector((0, 0.06, -0.10)), (sx * 0.06, -0.15, 0.56), (sx * 0.04, -0.05, 0.47)], 4), 0.011, 'merick500_rubber', 10)
    rad.finish('radiators', 'merick500_frame', bevel=0.004, segments=1)


def exhaust():
    t = Part()
    path = spline([(0, -0.20, 0.625), (0, -0.265, 0.60), (-0.012, -0.315, 0.545), (-0.03, -0.335, 0.47), (-0.07, -0.315, 0.40),
                   (-0.11, -0.245, 0.365), (-0.135, -0.125, 0.375), (-0.145, -0.005, 0.44), (-0.146, 0.10, 0.55),
                   (-0.142, 0.18, 0.645), (-0.136, 0.25, 0.71)], 6)
    table = [(0, 0.022), (0.08, 0.026), (0.22, 0.042), (0.38, 0.055), (0.55, 0.058), (0.72, 0.046), (0.86, 0.028), (1.0, 0.017)]
    radii = [interp(table, i / (len(path) - 1)) for i in range(len(path))]
    t.tube(path, 0, 'merick500_black', 24, radii=radii)
    t.finish('pipe', 'merick500_frame')
    s = Part()
    can = [Vector((-0.133, 0.27, 0.722)), Vector((-0.12, 0.70, 0.845))]
    d = (can[1] - can[0]).normalized()
    s.lathe(can[0], d, [(0.0, -0.002), (0.018, 0.0), (0.040, 0.03), (0.044, 0.06), (0.044, 0.40), (0.040, 0.43), (0.040, 0.446)],
            'merick500_white', 28)
    s.lathe(can[0], d, [(0.040, 0.43), (0.043, 0.432), (0.043, 0.452), (0.016, 0.455), (0.0, 0.455)], 'merick500_alloy', 28)
    s.tube([can[0] + d * 0.45, can[0] + d * 0.49], 0.012, 'merick500_steel', 12, caps=False)
    for k in (0.06, 0.38):
        s.torus(can[0] + d * k, d, 0.045, 0.003, 'merick500_alloy', 28, 6)
    s.bar(can[0] + d * 0.25 + Z * 0.04, (-0.10, 0.50, 0.87), 0.006, 0.02, 'merick500_steel')
    s.finish('silencer', 'merick500_frame', smooth=40)


def bodywork():
    # tank: mostly under the shrouds, its top shows between them
    tank = Part()
    rings = [rounded((0, y, (top + bot) / 2), hw, (top - bot) / 2, 20) for y, top, bot, hw in
             ((-0.33, 1.05, 0.95, 0.07), (-0.27, 1.085, 0.90, 0.11), (-0.15, 1.095, 0.88, 0.125), (-0.02, 1.07, 0.88, 0.12),
              (0.08, 1.035, 0.90, 0.10), (0.13, 1.005, 0.93, 0.07))]
    tank.grid(rings, 'merick500_red')
    tank.finish('tank', 'merick500_frame', subsurf=2)
    cap = Part()
    cap.lathe((0, -0.17, 1.088), Z, [(0.0, 0.03), (0.028, 0.028), (0.032, 0.018), (0.032, 0.0), (0.02, -0.005)], 'merick500_black', 24)
    cap.tube(spline([(0, -0.17, 1.12), (0, -0.12, 1.15), (0.0, -0.05, 1.10)], 4), 0.003, 'merick500_black', 6)   # breather hose
    cap.finish('cap', 'merick500_frame')

    # radiator shrouds: a curved panel each side, bulging out over the radiator
    for sx, tag in ((1, 'l'), (-1, 'r')):
        def shroud_pt(u, v, sx=sx):
            # u: front (0) to back (1); v: bottom (0) to top (1)
            front = interp([(0, -0.345), (0.5, -0.395), (1, -0.33)], v)
            back = interp([(0, -0.10), (0.6, -0.02), (1, 0.06)], v)
            y = front + (back - front) * u
            bottom = interp([(0, 0.66), (0.6, 0.69), (1, 0.84)], u)
            top = interp([(0, 1.00), (0.35, 1.06), (1, 1.035)], u)
            z = bottom + (top - bottom) * v
            bulge = sin(pi * min(1, u * 1.15)) * sin(pi * v) * 0.03
            x = 0.118 + 0.022 * (1 - v) * (1 - u * 0.6) + bulge - 0.025 * v * v
            return Vector((sx * x, y, z))
        sh = Part()
        sh.shell(shroud_pt, 14, 10, 'merick500_shroud_' + tag)
        flip = sx < 0
        sh.finish('shroud_' + tag, 'merick500_frame', subsurf=2, solidify=0.004,
                  uv=project('x', (-0.40, 0.65), (0.07, 1.07), flip_u=flip))
        # louvres in the lower front of the shroud
        lv = Part()
        for k in range(3):
            y0 = -0.31 + k * 0.035
            p0 = shroud_pt(0.18 + k * 0.12, 0.18)
            p1 = shroud_pt(0.10 + k * 0.12, 0.48)
            lv.bar(p0 + X * sx * 0.003, p1 + X * sx * 0.003, 0.012, 0.006, 'merick500_satin', up=X)
        lv.finish('louvres_' + tag, 'merick500_frame', bevel=0.002, segments=1)

    # seat: high at the front where it runs up the tank, flat and long behind
    seat = Part()
    rings = [rounded((0, y, top - h), hw, h, 20, squash=3.2) for y, top, hw, h in
             ((-0.06, 1.04, 0.06, 0.03), (0.02, 1.035, 0.10, 0.045), (0.12, 1.0, 0.118, 0.05), (0.30, 0.968, 0.12, 0.05),
              (0.52, 0.958, 0.11, 0.05), (0.66, 0.955, 0.095, 0.045), (0.73, 0.952, 0.06, 0.035))]
    seat.grid(rings, 'merick500_seat')
    seat.finish('seat', 'merick500_frame', subsurf=2, uv=project('z', (-0.06, -0.13), (0.73, 0.13)))
    base = Part()
    base.grid([rounded((0, y, z), hw, 0.008, 12, squash=4) for y, z, hw in ((0.0, 0.985, 0.095), (0.30, 0.912, 0.115),
                                                                            (0.72, 0.905, 0.06))], 'merick500_satin')
    base.finish('seatbase', 'merick500_frame', subsurf=1)

    # side plates (number boards) under the seat
    for sx, tag in ((1, 'l'), (-1, 'r')):
        def plate_pt(u, v, sx=sx):
            y = interp([(0, 0.32), (1, 0.64)], u) + interp([(0, -0.02), (1, 0.02)], v) * (1 - u)
            bottom = interp([(0, 0.69), (0.5, 0.66), (1, 0.77)], u)
            top = interp([(0, 0.885), (1, 0.905)], u)
            z = bottom + (top - bottom) * v
            x = 0.122 + 0.016 * sin(pi * u) * sin(pi * v)
            return Vector((sx * x, y, z))
        pl = Part()
        pl.shell(plate_pt, 10, 8, 'merick500_sideplate_' + tag)
        pl.finish('sideplate_' + tag, 'merick500_frame', subsurf=2, solidify=0.004,
                  uv=project('x', (0.31, 0.65), (0.64, 0.91), flip_u=sx < 0))

    # rear fender: long, sweeping up behind the seat
    rf = Part()

    def rear_pt(u, v):
        y = 0.40 + 0.62 * u
        hw = interp([(0, 0.115), (0.5, 0.112), (1, 0.095)], u)
        x = (v * 2 - 1) * hw
        z = interp([(0, 0.88), (0.5, 0.893), (0.8, 0.93), (1, 0.985)], u) - 0.05 * (abs(x) / hw) ** 2.5
        return Vector((x, y, z))
    rf.shell(rear_pt, 14, 9, 'merick500_red')
    rf.finish('rearfender', 'merick500_frame', subsurf=2, solidify=0.004)

    # airbox and its filter cover under the seat
    ab = Part()
    ab.box((0, 0.40, 0.78), (0.18, 0.30, 0.17), 'merick500_satin')
    ab.finish('airbox', 'merick500_frame', bevel=0.03, segments=3)


# ------------------------------------------------------------------------------------------------ forks and bars
def forks():
    top, bottom = mid('ctl', 'ctr'), mid('cbml', 'cbmr')
    side = UA.cross(X).normalized() * -1
    axes = (X, side, UA)
    clamps = Part()
    clamps.box(top + side * 0.012, (0.27, 0.075, 0.032), 'merick500_alloy', axes)
    clamps.box(bottom + side * 0.012, (0.27, 0.08, 0.045), 'merick500_alloy', axes)
    for s in 'lr':
        for c in (P('ct' + s), P('cbm' + s)):
            clamps.tube([c - X * 0.0 - side * 0.04, c - side * 0.05], 0.005, 'merick500_steel', 8)
    clamps.finish('clamps', 'merick500_forkupper', bevel=0.008, segments=2)
    tubes = Part()
    for s in 'lr':
        c0, c1 = P('ct' + s) + UA * 0.035, P('cbm' + s) - UA * 0.04
        tubes.tube([c0, c1], 0.0215, 'merick500_chrome', 20)
        tubes.lathe(c0, UA, [(0.0, 0.018), (0.02, 0.017), (0.024, 0.006), (0.024, -0.004)], 'merick500_alloy', 20)   # fork cap
        tubes.tube([c0 + UA * 0.018, c0 + UA * 0.03], 0.004, 'merick500_steel', 8)                                     # air valve
    tubes.finish('stanchions', 'merick500_forkupper', smooth=50)

    # bars: a braced bend, up and back from the clamps, grips, levers and cables
    bars = Part()
    bm = P('bm')
    for s, sx in (('l', 1), ('r', -1)):
        bars.box(top + UA * 0.03 + X * sx * 0.04 - side * 0.015, (0.03, 0.04, 0.03), 'merick500_alloy', axes)
    path = spline([P('brl') + Z * 0.01, P('brl') * 0.55 + bm * 0.45 + Z * 0.035, bm + Z * -0.01 + Y * 0.0,
                   P('brr') * 0.55 + bm * 0.45 + Z * 0.035, P('brr') + Z * 0.01], 6)
    bars.tube(path, 0.011, 'merick500_chrome', 14)
    cross = [P('brl') * 0.42 + bm * 0.58 + Z * 0.035, P('brr') * 0.42 + bm * 0.58 + Z * 0.035]
    bars.tube(cross, 0.008, 'merick500_chrome', 10)
    bars.tube(cross, 0.022, 'merick500_red', 14, radii=[0.02, 0.02])                                             # bar pad
    bars.finish('bars', 'merick500_forkupper', smooth=50)
    ctrl = Part()
    for s, sx in (('l', 1), ('r', -1)):
        g = P('br' + s) + Z * 0.01
        ctrl.tube([g + X * sx * 0.005, g - X * sx * 0.125], 0.0165, 'merick500_rubber', 16)
        ctrl.lathe(g - X * sx * 0.125, -X * sx, [(0.0, -0.001), (0.022, 0.0), (0.022, 0.006), (0.0, 0.008)], 'merick500_rubber', 16)
        perch = g - X * sx * 0.155
        ctrl.box(perch, (0.03, 0.035, 0.03), 'merick500_black')
        lever = spline([perch - Y * 0.02, perch - Y * 0.04 + X * sx * 0.06, perch - Y * 0.045 + X * sx * 0.16], 4)
        ctrl.tube(lever, 0.0055, 'merick500_alloy', 8)
        ctrl.tube(spline([perch + Y * 0.01, perch + Y * 0.05 + Z * 0.06, top - side * 0.05 + Z * 0.05 + X * sx * 0.06,
                          P('hb') + X * sx * 0.06 + Y * 0.05], 5), 0.0035, 'merick500_black', 6)                  # cable
    ctrl.box(P('brr') + Z * 0.01 + X * 0.14, (0.04, 0.04, 0.035), 'merick500_black')                              # throttle housing
    ctrl.tube([P('brl') + Z * 0.035 - X * 0.17, P('brl') + Z * 0.045 - X * 0.17], 0.008, 'merick500_red', 10)    # kill button
    ctrl.finish('controls', 'merick500_forkupper', bevel=0.002, segments=1)

    # front number plate, in front of the bars, curved round
    c = top + NA * 0.075 + UA * 0.10
    n_ = (NA + Z * 0.2).normalized()
    up = X.cross(n_) * -1
    fp = Part()

    def fplate(u, v):
        a = (u - 0.5) * 2
        b = (v - 0.5) * 2
        r = max(abs(a), abs(b))
        return c + X * (a * 0.13) + up * (b * 0.11) - n_ * (0.03 * a * a)
    fp.shell(fplate, 9, 9, 'merick500_frontplate')
    fp.finish('frontplate', 'merick500_forkupper', subsurf=2, solidify=0.004,
              uv=lambda co: (((Vector(co) - c).dot(X) / 0.26) + 0.5, ((Vector(co) - c).dot(up) / 0.22) + 0.5))

    # the high front fender, under the bottom clamp, long at the front
    ff = Part()
    hub = Vector(G.FRONT_AXLE)

    def fender(u, v):
        deg = interp([(0, -30), (1, 88)], u)
        a = radians(deg)
        r = G.FRONT_TYRE_R + 0.065 + 0.04 * max(0, deg - 35) / 53
        hw = interp([(0, 0.065), (0.4, 0.08), (1, 0.06)], u)
        x = (v * 2 - 1) * hw
        lift = 0.045 * (abs(x) / hw) ** 2
        return hub + Vector((x, -(r - lift) * sin(a), (r - lift) * cos(a) + 0.03))
    ff.shell(fender, 16, 7, 'merick500_red')
    ff.finish('frontfender', 'merick500_forkupper', subsurf=2, solidify=0.004)


# ------------------------------------------------------------------------------------------------ rider: articulated on the existing physical rider nodes
def ellipsoid(part, c, scale, mat, rings=8, sides=12):
    """A small game mesh ellipsoid built from low-sided rings."""
    c, scale = Vector(c), Vector(scale)
    rows = []
    for i in range(1, rings):
        a = -pi / 2 + pi * i / rings
        rows.append([c + Vector((scale.x * cos(a) * cos(2*pi*j/sides),
                                 scale.y * cos(a) * sin(2*pi*j/sides), scale.z * sin(a)))
                     for j in range(sides)])
    part.grid(rows, mat, caps=True)


def rider():
    """Racing kit in the standing pose. Sections are in millimetres, positive Y aft."""
    blue, ink, black, white, red = ['merick500_gear_' + k for k in
                                    ('navy', 'charcoal', 'black', 'white', 'helmet_red')]

    def loft(part, sections, side=1, n=24):
        # Each row sets the fabric colour up to the next seam. Alternate side
        # panels share vertices with the cloth, including through joint bends.
        rings = []
        for z, x, y, width, depth, *_ in sections:
            rings.append([Vector((side*x + width*cos(a), y + depth*sin(a), z)) / 1000
                          for a in (2*pi*j/n for j in range(n))])
        faces = part.grid(rings, sections[0][5])
        for i, face in enumerate(faces):
            row = sections[i//n]
            panel = len(row) > 6 and side*cos(2*pi*(i % n + .5)/n) > .69
            face.material_index = part.mi(row[6] if panel else row[5])

    body, helmet = Part(), Part()
    loft(body, [
        (1145,0,163,90,69,ink), (1175,0,161,151,110,ink),
        (1220,0,145,183,134,ink), (1260,0,121,179,136,black),
        (1293,0,99,168,133,blue), (1305,0,93,178,139,blue),
        (1321,0,84,169,132,blue), (1338,0,78,177,138,blue),
        (1362,0,63,172,137,blue), (1425,0,19,187,154,blue),
        (1490,0,-25,202,164,white), (1504,0,-35,207,165,red),
        (1535,0,-55,214,163,white), (1600,0,-92,223,144,white),
        (1635,0,-109,207,125,blue), (1660,0,-122,156,102,black),
        (1682,0,-146,105,84,black), (1692,0,-149,85,70,black)])
    for tag, s in [('l', 1), ('r', -1)]:
        arms, legs, glove, boot = Part(), Part(), Part(), Part()
        # Rounded deltoid, articulated elbow and tapered forearm.
        loft(arms, [
            (1410,312,6,40,42,ink), (1432,314,9,64,66,ink),
            (1467,312,8,71,78,blue), (1490,303,-4,72,78,blue),
            (1513,289,-17,74,81,white), (1524,282,-24,75,82,red),
            (1550,265,-42,79,88,blue), (1599,228,-78,88,97,white),
            (1634,205,-94,81,89,white), (1664,195,-102,60,68,white),
            (1676,186,-103,32,36,white)], s)
        grip = P('br'+tag) - X*s*.061 + Z*.01
        elbow = Vector((s*.313,.012,1.462))
        for t, u, r, q, mat in [(0,.29,.068,.073,ink),(.29,.36,.073,.071,white),
                                (.36,.67,.071,.053,blue),(.67,.75,.053,.05,red),
                                (.75,.89,.05,.044,black)]:
            arms.tube([elbow.lerp(grip,t), elbow.lerp(grip,u)], 0, mat, 16, radii=[r,q])
        ellipsoid(glove, grip+Y*.015+Z*.018, (.056,.057,.041), red, 9, 16)
        for j in range(4):
            p = grip + X*s*(j-1.5)*.023
            glove.tube([p+Z*.036, p-Y*.029+Z*.02, p-Y*.031-Z*.01, p-Z*.028],
                      .0115, black, 8)
        ellipsoid(glove, grip-X*s*.044+Y*.022, (.019,.036,.029), ink)

        loft(legs, [
            (780,187,0,68,79,black), (860,181,-37,74,86,ink),
            (900,177,-61,76,86,black), (935,173,-87,82,89,black),
            (985,170,-108,89,102,ink,blue), (1030,165,-95,91,108,ink,white),
            (1043,162,-85,92,111,ink,red), (1075,157,-56,94,122,ink,blue),
            (1140,136,18,103,146,ink,blue), (1190,112,91,107,150,ink,blue),
            (1235,95,135,97,116,ink), (1266,83,132,78,85,ink)], s)
        # Boot shell, replaceable sole and stepped buckle straps.
        loft(boot, [
            (408,190,34,62,151,black), (431,190,34,68,155,white),
            (438,190,34,69,155,ink), (466,190,35,68,150,ink),
            (489,190,54,66,126,black), (516,190,96,64,85,white),
            (549,190,92,66,79,ink), (585,190,79,61,74,ink,white),
            (637,190,61,69,83,ink,white), (711,188,29,78,91,ink,white),
            (781,185,-2,83,96,red), (803,184,-10,85,98,black),
            (824,183,-18,81,91,black)], s)
        for z,y,r in [(.565,.085,.064),(.64,.059,.069),(.713,.029,.078),(.766,.005,.083)]:
            p = Vector((s*(.188+r), y, z))
            boot.box(p, (.014,.098,.024), black)
            boot.box(p+X*s*.009-Y*.023, (.012,.046,.015), white)

        for piece, label in [(arms, 'arm'), (legs, 'leg'), (glove, 'glove'), (boot, 'boot')]:
            piece.finish('rider_'+label+tag, 'merick500_rider_'+label+tag, smooth=46)

    mx_helmet(helmet, red, black, white)
    body.finish('rider_body', 'merick500_rider_body', smooth=46)
    helmet.finish('rider_head', 'merick500_rider_head', smooth=46)


def mx_helmet(part, red, black, white):
    # Sweep from one cheek around the rear to the other. Shorter arcs
    # between the jaw and brow leave the aperture open to the padded liner.
    sections = [
        (1667,202,88,112,180), (1681,216,107,143,180),
        (1702,228,121,163,180), (1719,229,125,169,180),
        (1742,222,129,164,180), (1754,207,130,146,180),
        (1766,200,131,139,118), (1781,199,131,139,105),
        (1824,199,132,140,105), (1840,200,133,141,112),
        (1869,210,131,151,180), (1884,209,128,144,180),
        (1910,203,115,122,180), (1930,199,87,91,180),
        (1942,198,50,56,180), (1946,198,3,3,180)]
    rings = []
    for z, y, w, d, limit in sections:
        ring = []
        for j in range(-20,21):
            a = radians(limit*j/20)
            drop = max(0,-cos(a)) * max(0,1766-z)*.24
            ring.append(Vector((w*sin(a), d*cos(a)-y, z-drop))/1000)
        rings.append(ring)
    faces = part.grid(rings, red, closed=False, caps=False)
    for i,f in enumerate(faces):
        row, col = divmod(i,40)
        if row == 0 or (2 <= row <= 10 and abs(col-19.5)<4):
            f.material_index = part.mi(black)
        elif row in (2,11) and 4 < abs(col-19.5) < 12:
            f.material_index = part.mi(white)
    # Recessed lining and rubber beading around the opening.
    part.grid([[Vector((p.x*.91, (p.y+.20)*.86-.20, p.z-.002)) for p in ring]
               for ring in rings], black, closed=False, caps=False, flip=True)
    for edge in (0,-1):
        part.tube([r[edge] for r in rings[5:11]], .006, black, 10)
    # Full goggles across the opening (MadMerick, 30 Dec: you could see straight through the helmet): a dark lens just
    # inside the shell, from cheek to cheek, with a black rubber frame. The helmet camera sits in front of it.
    lens = []
    for z, y, w, d, limit in sections[5:12]:
        lens.append([Vector((.985*w*sin(a), .985*d*cos(a)-y, z))/1000
                     for a in (radians(95 + 170*j/24) for j in range(25))])
    part.grid(lens, 'merick500_gear_lens', closed=False, caps=False)
    # A matte black layer just behind it, facing the other way: in game the glossy lens alone mirrored the sky and
    # read as clear from above (MadMerick, 30 Dec), and this way the opening is black from either side.
    part.grid([[Vector((p.x*.97, (p.y+.20)*.97-.20, p.z)) for p in ring] for ring in lens], black,
              closed=False, caps=False, flip=True)
    for edge in (lens[0], lens[-1]):
        part.tube(edge, .007, black, 8)
    # Arched peak sweeps out from the temples.
    peak = []
    for y,w,z,curve in [(.174,.124,1.931,.077),(.252,.138,1.946,.065),
                        (.331,.137,1.949,.036),(.403,.119,1.953,.021),(.448,.10,1.962,.016)]:
        top = [Vector((w*t,-y+.026*t*t,z-curve*t*t)) for t in (j/10 for j in range(-10,11))]
        peak.append(top+[p-Z*.009 for p in reversed(top)])
    part.grid(peak,red)
    for s in (-1,1):
        ellipsoid(part,(s*.131,-.237,1.885),(.006,.013,.013),black)
        ellipsoid(part,(s*.136,-.237,1.885),(.003,.006,.006),white)
        for k in range(3):
            p = Vector((s*(.016+.014*k),-.397+.005*k,1.713))
            part.bar(p-Z*.009,p+Z*.011-X*s*.006,.009,.007,black,up=Y)


def fork_lowers():
    t = Part()
    for s, sx in (('l', 1), ('r', -1)):
        a, top = P('ax' + s), P('lw' + s)
        t.lathe(a - UA * 0.04, UA, [(0.0, 0.0), (0.026, 0.0), (0.031, 0.03), (0.031, G.LOWER_LEG - 0.03), (0.036, G.LOWER_LEG - 0.01),
                                    (0.036, G.LOWER_LEG + 0.03), (0.028, G.LOWER_LEG + 0.035)], 'merick500_alloy', 22)
        t.box(a + X * sx * 0.002, (0.05, 0.07, 0.06), 'merick500_alloy', (X, UA.cross(X).normalized(), UA))
        for k in (-0.018, 0.018):
            t.tube([a + UA * k + NA * 0.03 + X * sx * 0.02, a + UA * k + NA * 0.03 - X * sx * 0.02], 0.005, 'merick500_steel', 8)
    # the front brake caliper on the left leg, and its hose
    cal = P('axl') - NA * 0.05 + UA * 0.06 - X * 0.03
    t.box(cal, (0.035, 0.07, 0.09), 'merick500_case', (X, UA.cross(X).normalized(), UA))
    t.tube(spline([cal + UA * 0.05, P('lwl') + X * 0.03 - NA * 0.02, P('lwl') + UA * 0.25 + X * 0.04], 4), 0.004, 'merick500_black', 6)
    t.tube([P('axl') + X * 0.03, P('axr') - X * 0.03], 0.009, 'merick500_steel', 10)
    t.finish('lowers', 'merick500_forklower', bevel=0.004, segments=2, smooth=45)
    # ribbed fork boots, between the clamps and the lower legs (stretched by both)
    g = Part()
    for s in 'lr':
        a, b = P('cbm' + s) - UA * 0.045, P('lw' + s) + UA * 0.03
        k = 22
        pts = [a.lerp(b, i / k) for i in range(k + 1)]
        g.tube(pts, 0, 'merick500_gaiter', 16, radii=[0.034 if i % 2 else 0.028 for i in range(k + 1)])
    g.finish('gaiters', 'merick500_gaiters')


# ------------------------------------------------------------------------------------------------ swingarm, shock, chain
def swingarm():
    for sx, tag in ((1, 'l'), (-1, 'r')):
        t = Part()
        p0, p1 = P('pv' + tag), P('ar' + tag)
        d = (p1 - p0).normalized()
        up = X.cross(d).normalized() * (1 if X.cross(d).z > 0 else -1)
        rings = []
        for i in range(9):
            k = i / 8
            c = p0.lerp(p1 + d * 0.03, k)
            h = interp([(0, 0.075), (0.3, 0.07), (1, 0.05)], k)
            w = 0.034
            rings.append([c + X * (sx * w / 2 * a) + up * (h / 2 * b) for a, b in ((1, 1), (-1, 1), (-1, -1), (1, -1))])
        t.grid(rings, 'merick500_alloy')
        lo = (p0.y, p0.z - 0.06)
        hi = (p1.y + 0.03, p1.z + 0.06)
        t.finish('swingarm_' + tag, 'merick500_swingarm', bevel=0.008, segments=2,
                 uv=project('x', lo, hi, flip_u=sx < 0))
    t = Part()
    t.bar(P('pvl').lerp(P('arl'), 0.22), P('pvr').lerp(P('arr'), 0.22), 0.05, 0.05, 'merick500_alloy', up=Y)
    t.tube([P('pvl') + X * 0.0, P('pvr')], 0.024, 'merick500_alloy', 16)
    for tag, sx in (('l', 1), ('r', -1)):
        a = P('ar' + tag)
        t.box(a + Y * 0.02, (0.03, 0.05, 0.045), 'merick500_alloy')                           # axle block
        t.tube([a + Y * 0.05, a + Y * 0.08], 0.005, 'merick500_steel', 8)                      # chain adjuster
    # chain slider and guide, and the Pro-Link rocker under the arm
    t.bar(P('pvl').lerp(P('arl'), 0.05) + X * 0.02 + Z * 0.035, P('pvl').lerp(P('arl'), 0.45) + X * 0.02 + Z * 0.03, 0.012, 0.02, 'merick500_black')
    t.box(P('arl') - Y * 0.17 - Z * 0.07 + X * 0.02, (0.012, 0.09, 0.05), 'merick500_black')
    t.box(P('lk'), (0.07, 0.11, 0.045), 'merick500_alloy')
    t.bar(P('lk') - Y * 0.04, (0, 0.18, 0.37), 0.03, 0.02, 'merick500_alloy')
    t.finish('arm', 'merick500_swingarm', bevel=0.006, segments=2)

    # the chain: from the gearbox sprocket (just ahead of the pivot) to the rear sprocket
    ch = Part()
    front = Vector((0.105, 0.075, 0.43))
    rear = Vector((0.105, G.REAR_AXLE[1], G.REAR_AXLE[2]))
    for zoff, rr in ((0.035, 0.105), (-0.035, 0.105)):
        a0, a1 = front + Z * zoff * 1.0, rear + Z * (rr if zoff > 0 else -rr)
        k = int((a1 - a0).length / 0.0127)
        for i in range(k):
            p = a0.lerp(a1, (i + 0.5) / k)
            ch.box(p, (0.008, 0.011, 0.009), 'merick500_chain', (X, (a1 - a0).normalized(), X.cross((a1 - a0).normalized())))
    ch.finish('chain', 'merick500_swingarm')

    # the shock: body, spring and reservoir, stretched between the frame and the swingarm
    sh = Part()
    top, bot = P('st'), P('lk')
    ax = (bot - top).normalized()
    sh.tube([top, top.lerp(bot, 0.55)], 0.025, 'merick500_alloy', 20)
    sh.tube([top.lerp(bot, 0.5), bot], 0.008, 'merick500_chrome', 10)
    sh.tube([top.lerp(bot, 0.06), top.lerp(bot, 0.09)], 0.042, 'merick500_alloy', 20)
    sh.tube([top.lerp(bot, 0.86), top.lerp(bot, 0.9)], 0.04, 'merick500_alloy', 20)
    u, w = frame_for(ax)
    coil = []
    turns, steps = 8, 8 * 16
    for i in range(steps + 1):
        tt = i / steps
        a = 2 * pi * turns * tt
        p = top.lerp(bot, 0.09 + 0.77 * tt)
        coil.append(p + (u * cos(a) + w * sin(a)) * 0.037)
    sh.tube(coil, 0.0055, 'merick500_yellow', 8)
    sh.tube([top + Vector((0.0, -0.01, 0.0)), top + Vector((0.055, 0.03, 0.01))], 0.02, 'merick500_alloy', 14)
    sh.finish('shock', 'merick500_shock')


# ------------------------------------------------------------------------------------------------ wheels and tyres
def wheel(tag, axle, rim_r, tyre_r, width, hub_half, disc_side, sprocket):
    axle = Vector(axle)
    w = Part()
    rim_w = width * 0.72
    w.lathe(axle, X, [(rim_r - 0.024, -rim_w / 2 + 0.004), (rim_r - 0.016, -rim_w / 2), (rim_r + 0.004, -rim_w / 2 - 0.007),
                      (rim_r + 0.006, -rim_w / 2 - 0.002), (rim_r - 0.006, -rim_w / 2 + 0.006), (rim_r - 0.010, 0.0),
                      (rim_r - 0.006, rim_w / 2 - 0.006), (rim_r + 0.006, rim_w / 2 + 0.002), (rim_r + 0.004, rim_w / 2 + 0.007),
                      (rim_r - 0.016, rim_w / 2), (rim_r - 0.024, rim_w / 2 - 0.004), (rim_r - 0.024, -rim_w / 2 + 0.004)],
            'merick500_gold', 64)
    w.finish('rim_' + tag, f'merick500_wheel_{tag}', smooth=40)
    h = Part()
    h.lathe(axle, X, [(0.0, -hub_half - 0.01), (0.016, -hub_half - 0.01), (0.02, -hub_half), (0.052, -hub_half), (0.052, -hub_half + 0.006),
                      (0.034, -hub_half + 0.012), (0.03, 0.0), (0.034, hub_half - 0.012), (0.052, hub_half - 0.006),
                      (0.052, hub_half), (0.02, hub_half), (0.016, hub_half + 0.01), (0.0, hub_half + 0.01)], 'merick500_alloy', 28)
    disc_x = disc_side * (hub_half + 0.006)
    dr = 0.125 if tag == 'F' else 0.11
    h.lathe(axle + X * disc_x, X, [(0.05, -0.0025), (dr, -0.0025), (dr, 0.0025), (0.05, 0.0025), (0.05, -0.0025)], 'merick500_steel', 40)
    for k in range(5):
        a = 2 * pi * k / 5
        h.tube([axle + X * disc_x + Vector((0, 0.05 * cos(a), 0.05 * sin(a))), axle + X * (disc_x * 0.6) + Vector((0, 0.04 * cos(a), 0.04 * sin(a)))],
               0.006, 'merick500_alloy', 8)
    if sprocket:
        teeth = 48
        sx = -disc_side * (hub_half + 0.012)
        h.lathe(axle + X * sx, X, [(0.05, -0.003), (0.10, -0.003), (0.10, 0.003), (0.05, 0.003), (0.05, -0.003)], 'merick500_black', 48)
        for k in range(teeth):
            a = 2 * pi * k / teeth
            c = axle + X * sx + Vector((0, 0.104 * cos(a), 0.104 * sin(a)))
            h.box(c, (0.006, 0.006, 0.008), 'merick500_black', (X, Vector((0, -sin(a), cos(a))), Vector((0, cos(a), sin(a)))))
    for s in (-1, 1):
        h.lathe(axle + X * s * (hub_half + 0.014), X * s, [(0.0, 0.0), (0.014, 0.0), (0.014, 0.01), (0.0, 0.012)], 'merick500_steel', 6)
    h.finish('hub_' + tag, f'merick500_wheel_{tag}', bevel=0.002, segments=1)
    sp = Part()
    for k in range(36):
        side = 1 if k % 2 else -1
        a = 2 * pi * k / 36
        b = a + side * 0.42 * (1 if (k // 2) % 2 else -1)
        hub_pt = axle + Vector((side * (hub_half - 0.004), 0.046 * sin(a), 0.046 * cos(a)))
        rim_pt = axle + Vector((side * 0.008, (rim_r - 0.022) * sin(b), (rim_r - 0.022) * cos(b)))
        sp.tube([hub_pt, rim_pt], 0.0021, 'merick500_chrome', 5, caps=False)
        sp.tube([rim_pt, rim_pt + (rim_pt - hub_pt).normalized() * 0.012], 0.0035, 'merick500_chrome', 6)      # nipple
    sp.finish('spokes_' + tag, f'merick500_wheel_{tag}', smooth=80)

    t = Part()
    rc, hh, hw = (rim_r + tyre_r - 0.014) / 2, (tyre_r - 0.014 - rim_r) / 2, width / 2
    prof = [(rim_r - 0.004, -hw * 0.66)]
    for k in range(19):
        a = -pi / 2 + pi * k / 18
        prof.append((rc + hh * cos(a), hw * sin(a) * 1.0))
    prof.append((rim_r - 0.004, hw * 0.66))
    t.lathe(axle, X, prof, 'merick500_rubber', 64)
    t.finish('tyre_' + tag, f'merick500_tire_{tag}', smooth=60)
    kn = Part()
    count = 46 if tag == 'F' else 44
    for k in range(count):
        a = 2 * pi * k / count
        rows = ((-0.28, 0.0), (0.28, 0.0)) if k % 2 else ((0.0, 0.0), (-0.78, -0.012), (0.78, -0.012))
        for xo, dz in rows:
            x = xo * hw
            r = tyre_r - 0.010 + dz
            radial = Vector((0, sin(a), cos(a)))
            tang = Vector((0, cos(a), -sin(a)))
            out = (radial + X * (0.6 * xo)).normalized() if abs(xo) > 0.5 else radial
            kn.box(axle + X * x + radial * r, (0.024 if abs(xo) < 0.5 else 0.018, 0.022, 0.017), 'merick500_rubber', (X, tang, out))
    kn.finish('knobs_' + tag, f'merick500_tire_{tag}', bevel=0.002, segments=1)


# ------------------------------------------------------------------------------------------------ export
def write_dae(path):
    deps = bpy.context.evaluated_depsgraph_get()
    mats = sorted(MATS)
    geoms = []
    for piece, objs in PIECES.items():
        verts, index, tris = [], {}, {}
        for ob in objs:
            ev = ob.evaluated_get(deps)
            me = ev.to_mesh()
            me.calc_loop_triangles()
            uvl = me.uv_layers.active.data if me.uv_layers.active else None
            cn = me.corner_normals
            names = [m.name if m else 'merick500_black' for m in me.materials]
            for lt in me.loop_triangles:
                tri = []
                for li in lt.loops:
                    co = me.vertices[me.loops[li].vertex_index].co
                    n = cn[li].vector
                    uv = uvl[li].uv if uvl else (0.5, 0.5)
                    key = (round(co.x, 5), round(co.y, 5), round(co.z, 5), round(n.x, 3), round(n.y, 3), round(n.z, 3),
                           round(uv[0], 4), round(uv[1], 4))
                    if key not in index:
                        index[key] = len(verts)
                        verts.append(key)
                    tri.append(index[key])
                tris.setdefault(names[lt.material_index].split('.')[0], []).append(tri)
            ev.to_mesh_clear()
        geoms.append((piece, verts, tris))
    f = lambda xs: ' '.join(f'{x:g}' for x in xs)
    out = ['<?xml version="1.0" encoding="utf-8"?>',
           '<COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">',
           '<asset><contributor><author>MadMerick</author><authoring_tool>merick500 src/build_bike.py</authoring_tool></contributor>',
           '<unit name="meter" meter="1"/><up_axis>Z_UP</up_axis></asset><library_effects>']
    out += [f'<effect id="{m}-effect"><profile_COMMON><technique sid="common"><lambert><diffuse><color>0.8 0.8 0.8 1</color>'
            f'</diffuse></lambert></technique></profile_COMMON></effect>' for m in mats]
    out.append('</library_effects><library_materials>')
    out += [f'<material id="{m}-material" name="{m}"><instance_effect url="#{m}-effect"/></material>' for m in mats]
    out.append('</library_materials><library_geometries>')
    total = 0
    for g, verts, tris in geoms:
        n = len(verts)
        out.append(f'<geometry id="{g}-mesh" name="{g}"><mesh>')
        for sid, sl, params in (('pos', slice(0, 3), 'XYZ'), ('nor', slice(3, 6), 'XYZ'), ('uv', slice(6, 8), 'ST')):
            vals = f(c for v in verts for c in v[sl])
            ps = ''.join(f'<param name="{p}" type="float"/>' for p in params)
            out.append(f'<source id="{g}-{sid}"><float_array id="{g}-{sid}-array" count="{n * len(params)}">{vals}</float_array>'
                       f'<technique_common><accessor source="#{g}-{sid}-array" count="{n}" stride="{len(params)}">{ps}</accessor>'
                       f'</technique_common></source>')
        out.append(f'<vertices id="{g}-vtx"><input semantic="POSITION" source="#{g}-pos"/></vertices>')
        for m, ts in tris.items():
            total += len(ts)
            idx = ' '.join(f'{i} {i} {i}' for t in ts for i in t)
            out.append(f'<triangles material="{m}-material" count="{len(ts)}"><input semantic="VERTEX" source="#{g}-vtx" offset="0"/>'
                       f'<input semantic="NORMAL" source="#{g}-nor" offset="1"/><input semantic="TEXCOORD" source="#{g}-uv" offset="2" set="0"/>'
                       f'<p>{idx}</p></triangles>')
        out.append('</mesh></geometry>')
    out.append('</library_geometries><library_visual_scenes><visual_scene id="Scene" name="Scene">')
    for g, verts, tris in geoms:
        binds = ''.join(f'<instance_material symbol="{m}-material" target="#{m}-material"><bind_vertex_input semantic="UVMap" '
                        f'input_semantic="TEXCOORD" input_set="0"/></instance_material>' for m in tris)
        out.append(f'<node id="{g}" name="{g}" type="NODE"><matrix sid="transform">1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1</matrix>'
                   f'<instance_geometry url="#{g}-mesh" name="{g}"><bind_material><technique_common>{binds}</technique_common>'
                   f'</bind_material></instance_geometry></node>')
    out.append('</visual_scene></library_visual_scenes><scene><instance_visual_scene url="#Scene"/></scene></COLLADA>')
    Path(path).write_text('\n'.join(out), encoding='utf-8')
    for g, verts, tris in geoms:
        print(f'  {g}: {sum(len(t) for t in tris.values())} triangles')
    print(f'{path}: {total} triangles')


# ------------------------------------------------------------------------------------------------ pictures
CAMS = {  # name: camera, target, lens
    'default': ((2.7, -2.5, 1.7), (0, 0.02, 0.94), 34), 'right': ((-4.4, 0.0, 1.25), (0, 0.0, 1.0), 43),
    'left': ((4.4, 0.0, 1.25), (0, 0.0, 1.0), 43), 'front': ((0.4, -4.4, 1.25), (0, 0.0, 1.0), 43),
    'back': ((-1.6, 3.8, 1.6), (0, 0.0, 1.0), 43), 'top': ((0.0, 0.01, 4.4), (0, 0.0, 0.5), 45),
    'engine': ((-1.3, -0.4, 0.75), (0, -0.05, 0.55), 40),
}


def pictures(views):
    scene = bpy.context.scene
    bpy.ops.mesh.primitive_plane_add(size=40, location=(0, 0, 0))
    floor = bpy.context.object
    fm = bpy.data.materials.new('floor')
    fm.use_nodes = True
    fm.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (0.30, 0.28, 0.25, 1)
    fm.node_tree.nodes['Principled BSDF'].inputs['Roughness'].default_value = 0.9
    floor.data.materials.append(fm)
    sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN'))
    sun.data.energy, sun.data.angle = 3.5, radians(4)
    sun.rotation_euler = (radians(48), radians(8), radians(35))
    scene.collection.objects.link(sun)
    world = bpy.data.worlds.new('w')
    world.use_nodes = True
    world.node_tree.nodes['Background'].inputs['Color'].default_value = (0.62, 0.68, 0.78, 1)
    world.node_tree.nodes['Background'].inputs['Strength'].default_value = 1.0
    scene.world = world
    cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam'))
    scene.collection.objects.link(cam)
    scene.camera = cam
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 48
    # Keep the preview portable to Blender builds without OpenImageDenoise.
    scene.cycles.use_denoising = False
    scene.cycles.device = 'CPU'
    scene.view_settings.view_transform = 'AgX'
    scene.render.resolution_x, scene.render.resolution_y = 1200, 760
    scene.render.image_settings.file_format = 'JPEG'
    PREVIEWS.mkdir(parents=True, exist_ok=True)
    for name in views:
        at, target, lens = CAMS[name]
        cam.location = Vector(at)
        cam.data.lens = lens
        cam.rotation_euler = (Vector(target) - Vector(at)).to_track_quat('-Z', 'Y').to_euler()
        scene.render.filepath = str(PREVIEWS / f'{name}.jpg')
        bpy.ops.render.render(write_still=True)
        if name == 'default':
            for image_name in ('default.jpg', 'merick500.jpg'):
                copyfile(scene.render.filepath, OUT / image_name)
        print('wrote', scene.render.filepath)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    make_materials()
    frame()
    engine()
    exhaust()
    bodywork()
    forks()
    rider()
    fork_lowers()
    swingarm()
    wheel('F', G.FRONT_AXLE, G.FRONT_RIM_R, G.FRONT_TYRE_R, G.FRONT_TYRE_W, G.HUB_HALF_F, 1, False)
    wheel('R', G.REAR_AXLE, G.REAR_RIM_R, G.REAR_TYRE_R, G.REAR_TYRE_W, G.HUB_HALF_R, -1, True)
    write_dae(OUT / 'merick500.dae')
    (OUT / 'main.materials.json').write_text(json.dumps(game_materials(), indent=1))
    if views := [v for v in VIEWS if v in CAMS]:
        pictures(views)


if __name__ == '__main__':
    main()
