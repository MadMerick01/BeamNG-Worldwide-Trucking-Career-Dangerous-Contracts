"""Drawing helpers for MadMerick's EF-2 Waler model: simple solids gathered into one mesh, each with a material.

A Mesh collects shapes in BeamNG's axes (metres) and becomes one Blender object at the end. Shapes keep hard edges
where faces meet sharply and smooth ones elsewhere.
"""
import math
import os

import bpy
import bmesh
from mathutils import Matrix, Vector

from lifter_layout import on_dials, uv
from lifter_materials import MATERIALS, textures

MAT = {}
PICTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'mod', 'earth_freight', 'vehicles',
                        'ef_packhorse', 'textures')


def wear(key):
    """Puts a material's pictures on it, the way the game will. For the preview only, after the export: the game's own
    materials file names the pictures, so the model file should not."""
    names = textures(key)
    if not names:
        return
    m, rgb = MAT[key], MATERIALS[key][1]
    colour, bumps, rough, tint = names
    nodes, links = m.node_tree.nodes, m.node_tree.links
    p = nodes['Principled BSDF']

    def picture(name, data):
        n = nodes.new('ShaderNodeTexImage')
        n.image = bpy.data.images.load(os.path.join(PICTURES, name), check_existing=True)
        if data:
            n.image.colorspace_settings.name = 'Non-Color'
        return n.outputs['Color']
    out = picture(colour, False)
    if tint:
        mix = nodes.new('ShaderNodeMix')
        mix.data_type, mix.blend_type = 'RGBA', 'MULTIPLY'
        mix.inputs['Factor'].default_value = 1
        mix.inputs[7].default_value = (*rgb, 1)
        links.new(out, mix.inputs[6])
        out = mix.outputs[2]
    links.new(out, p.inputs['Base Color'])
    if bumps:
        n = nodes.new('ShaderNodeNormalMap')
        links.new(picture(bumps, True), n.inputs['Color'])
        links.new(n.outputs['Normal'], p.inputs['Normal'])
    if rough:
        links.new(picture(rough, True), p.inputs['Roughness'])


def make_materials():
    for key, (name, rgb, rough, metal, alpha, glow) in MATERIALS.items():
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        p = m.node_tree.nodes['Principled BSDF']
        p.inputs['Base Color'].default_value = (*rgb, 1)
        p.inputs['Roughness'].default_value = rough
        p.inputs['Metallic'].default_value = metal
        if alpha < 1:
            p.inputs['Alpha'].default_value = alpha
            m.blend_method = 'BLEND'
        if glow:
            p.inputs['Emission Color'].default_value = (*rgb, 1)
            p.inputs['Emission Strength'].default_value = glow
        MAT[key] = m


def profile(half, z0, z1, r_bottom, r_top, side_z=(), n=5):
    """A rounded rectangle as (x, z) points, left-right symmetric: starts bottom right of centre and goes round by the
    left (plus x) side up and back down, with extra points on the sides at the heights in side_z."""
    pts = []
    for i in range(n + 1):
        a = -math.pi / 2 + i * math.pi / 2 / n
        pts.append((half - r_bottom + math.cos(a) * r_bottom, z0 + r_bottom + math.sin(a) * r_bottom))
    pts += [(half, z) for z in side_z]
    for i in range(n + 1):
        a = i * math.pi / 2 / n
        pts.append((half - r_top + math.cos(a) * r_top, z1 - r_top + math.sin(a) * r_top))
    return pts + [(-x, z) for x, z in reversed(pts)]


# A piece of the model smaller than this (metres), or thinner than this, is fine detail: only shown close up.
# Lamps and white lettering catch the eye, so only the really small ones count.
FINE_SIZE, FINE_WIDTH, BRIGHT, BRIGHT_SIZE = 0.38, 0.07, ('white', 'lamp'), 0.12


class Mesh:
    def __init__(self):
        self.verts, self.faces, self.mats = [], [], []
        self.uvs = {}                    # face number: its own texture coordinates, for faces that show a picture

    # --- Building blocks
    def raw(self, verts, faces, mat):
        base = len(self.verts)
        self.verts += [Vector(v) for v in verts]
        for f in faces:
            self.faces.append([base + i for i in f])
            self.mats.append(mat)
        return self

    def solid(self, verts, faces, mat):
        """Like raw, with every face turned to point outward."""
        bm = bmesh.new()
        vs = [bm.verts.new(v) for v in verts]
        for f in faces:
            bm.faces.new([vs[i] for i in f])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        return self.from_bm(bm, mat)

    def from_bm(self, bm, mat):
        bm.verts.index_update()
        self.raw([v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], mat)
        bm.free()
        return self

    def add(self, other, matrix=None):
        """Another Mesh's shapes, moved by matrix."""
        base = len(self.verts)
        self.uvs.update({len(self.faces) + i: c for i, c in other.uvs.items()})
        self.verts += [(matrix @ v) if matrix else v.copy() for v in other.verts]
        self.faces += [[base + i for i in f] for f in other.faces]
        self.mats += other.mats
        return self

    def split_fine(self):
        """Takes the small and thin pieces (rivets, seams, handles, pipes) out of this Mesh and returns them as another, so
        the game can leave them out from far away."""
        parent = list(range(len(self.verts)))

        def root(i):
            while parent[i] != i:
                parent[i] = parent[parent[i]]
                i = parent[i]
            return i
        for f in self.faces:
            for i in f[1:]:
                parent[root(i)] = root(f[0])
        low, high = {}, {}
        for i, v in enumerate(self.verts):
            r = root(i)
            low[r] = [min(a, b) for a, b in zip(low.get(r, v), v)]
            high[r] = [max(a, b) for a, b in zip(high.get(r, v), v)]
        fine, bright = set(), {root(f[0]) for f, mat in zip(self.faces, self.mats) if mat in BRIGHT}
        for r in low:
            size = sorted(b - a for a, b in zip(low[r], high[r]))
            if size[2] < BRIGHT_SIZE or r not in bright and (size[2] < FINE_SIZE or size[1] < FINE_WIDTH):
                fine.add(r)
        parts = [Mesh(), Mesh()]
        for n, (f, mat) in enumerate(zip(self.faces, self.mats)):
            m = parts[root(f[0]) in fine]
            if n in self.uvs:
                m.uvs[len(m.faces)] = self.uvs[n]
            m.faces.append(f)
            m.mats.append(mat)
        for m in parts:
            used = {i: k for k, i in enumerate(sorted({i for f in m.faces for i in f}))}
            m.verts = [self.verts[i] for i in used]
            m.faces = [[used[i] for i in f] for f in m.faces]
        self.verts, self.faces, self.mats, self.uvs = parts[0].verts, parts[0].faces, parts[0].mats, parts[0].uvs
        return parts[1]

    def take(self, ob):
        """A Blender object's faces with their materials; the object is removed."""
        keys = {m: k for k, m in MAT.items()}
        slots = [keys[m] for m in ob.data.materials]
        base = len(self.verts)
        self.verts += [ob.matrix_world @ v.co for v in ob.data.vertices]
        for p in ob.data.polygons:
            self.faces.append([base + i for i in p.vertices])
            self.mats.append(slots[p.material_index])
        bpy.data.objects.remove(ob)
        return self

    def picture(self, name, a, b, w, h, z, mat='dial'):
        """A flat rectangle at height z showing one of the instrument pictures (lifter_layout.py)."""
        self.uvs[len(self.faces)] = [on_dials(name, u, v) for u, v in ((0, 0), (1, 0), (1, 1), (0, 1))]
        return self.raw([(a - w / 2, b - h / 2, z), (a + w / 2, b - h / 2, z), (a + w / 2, b + h / 2, z), (a - w / 2, b + h / 2, z)], [(0, 1, 2, 3)], mat)

    def disc(self, name, a, b, r, z, n=32):
        """A round instrument picture."""
        ring = [(math.cos(i * 2 * math.pi / n), math.sin(i * 2 * math.pi / n)) for i in range(n)]
        self.uvs[len(self.faces)] = [on_dials(name, 0.5 + x / 2, 0.5 + y / 2) for x, y in ring]
        return self.raw([(a + x * r, b + y * r, z) for x, y in ring], [tuple(range(n))], 'dial')

    # --- Shapes
    def box(self, x0, x1, y0, y1, z0, z1, mat):
        v = [(x, y, z) for z in (z0, z1) for x, y in ((x0, y0), (x1, y0), (x1, y1), (x0, y1))]
        return self.solid(v, [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], mat)

    def bevel_box(self, x0, x1, y0, y1, z0, z1, mat, width=0.02, segments=1):
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1)
        for v in bm.verts:
            v.co = Vector((x0 + (x1 - x0) * (v.co.x + 0.5), y0 + (y1 - y0) * (v.co.y + 0.5), z0 + (z1 - z0) * (v.co.z + 0.5)))
        if min(abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)) < 0.045 and segments == 1:     # too thin for a bevel to show
            return self.box(x0, x1, y0, y1, z0, z1, mat)
        width = min(width, abs(x1 - x0) * 0.45, abs(y1 - y0) * 0.45, abs(z1 - z0) * 0.45)
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=width, segments=segments, profile=0.5, affect='EDGES')
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        return self.from_bm(bm, mat)

    def prism(self, outline, along, mat):
        """A flat outline pushed along a vector."""
        n, d = len(outline), Vector(along)
        v = [Vector(p) for p in outline] + [Vector(p) + d for p in outline]
        return self.solid(v, [tuple(range(n)), tuple(range(n, 2 * n))] + [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)], mat)

    def sheet(self, outline, mat):
        """A flat face seen from both sides."""
        n = len(outline)
        self.raw(outline, [tuple(range(n))], mat)
        return self.raw(outline, [tuple(reversed(range(n)))], mat)

    def frame(self, outline, width, depth, mat):
        """A flat border inside an outline of corners, standing depth/2 proud either side of it."""
        p = [Vector(q) for q in outline]
        n = len(p)
        normal = (p[1] - p[0]).cross(p[2] - p[0]).normalized()
        inner = []
        for i in range(n):
            a, b = (p[i - 1] - p[i]).normalized(), (p[(i + 1) % n] - p[i]).normalized()
            s = max(0.3, a.cross(b).length)
            inner.append(p[i] + (a + b) * (width / s))
        d = normal * depth / 2
        for i in range(n):
            j = (i + 1) % n
            self.solid([p[i] - d, p[j] - d, inner[j] - d, inner[i] - d, p[i] + d, p[j] + d, inner[j] + d, inner[i] + d],
                       [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], mat)
        return self

    def loft(self, rings, mat, caps=True):
        """Skin over a row of outlines with the same number of points."""
        n, k = len(rings[0]), len(rings)
        faces = [(r * n + i, r * n + (i + 1) % n, (r + 1) * n + (i + 1) % n, (r + 1) * n + i) for r in range(k - 1) for i in range(n)]
        if caps:
            faces += [tuple(range(n)), tuple(range((k - 1) * n, k * n))]
        return self.solid([p for r in rings for p in r], faces, mat)

    def ring(self, outer, inner, y0, y1, mat, keep=None):
        """A hoop between two (x, z) outlines from y0 to y1; keep(x, z) leaves out parts of it."""
        n = len(outer)
        v = [(x, y0, z) for x, z in outer] + [(x, y0, z) for x, z in inner] + [(x, y1, z) for x, z in outer] + [(x, y1, z) for x, z in inner]
        for i in range(n):
            j = (i + 1) % n
            if keep and not (keep(*inner[i]) and keep(*inner[j])):
                continue
            q = [v[i], v[j], v[n + j], v[n + i], v[2 * n + i], v[2 * n + j], v[3 * n + j], v[3 * n + i]]
            self.solid(q, [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (2, 3, 7, 6)], mat)
        return self

    AXES = {'x': Matrix.Rotation(math.pi / 2, 4, 'Y'), 'y': Matrix.Rotation(-math.pi / 2, 4, 'X'), 'z': Matrix.Identity(4)}

    def cylinder(self, centre, radius, depth, axis, mat, segments=24):
        c = Vector(centre)
        segments = min(segments, 6 if radius < 0.025 else 10 if radius < 0.06 else 16 if radius < 0.12 else 24)
        v = [c + self.AXES[axis] @ Vector((math.cos(a) * radius, math.sin(a) * radius, z)) for z in (-depth / 2, depth / 2)
             for a in (i * 2 * math.pi / segments for i in range(segments))]
        n = segments
        return self.solid(v, [tuple(range(n)), tuple(range(n, 2 * n))] + [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)], mat)

    def pipe(self, centre, outer, inner, depth, axis, mat, inside, segments=24):
        """An open tube with its inside in another material."""
        c = Vector(centre)
        def circle(r, z):
            return [c + self.AXES[axis] @ Vector((math.cos(i * 2 * math.pi / segments) * r, math.sin(i * 2 * math.pi / segments) * r, z)) for i in range(segments)]
        n, h = segments, depth / 2
        q = [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
        self.raw(circle(outer, -h) + circle(outer, h), q, mat)
        self.raw(circle(inner, h) + circle(inner, -h), q, inside)
        self.raw(circle(outer, h) + circle(inner, h), q, mat)
        return self.raw(circle(inner, -h) + circle(outer, -h), q, mat)

    def lathe(self, centre, outline, axis, mat, segments=32, flip=False):
        """An outline of (along, radius) points spun round an axis."""
        c = Vector(centre)
        k = -1 if flip else 1
        v = [c + self.AXES[axis] @ Vector((math.cos(a) * r, math.sin(a) * r, k * z)) for z, r in outline
             for a in (i * 2 * math.pi / segments for i in range(segments))]
        n = segments
        f = [(r * n + i, r * n + (i + 1) % n, (r + 1) * n + (i + 1) % n, (r + 1) * n + i) for r in range(len(outline) - 1) for i in range(n)]
        bm = bmesh.new()
        vs = [bm.verts.new(p) for p in v]
        for q in f:
            bm.faces.new([vs[i] for i in q])
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        return self.from_bm(bm, mat)

    def tube(self, path, radius, mat, segments=8):
        """A round bar along a path of points."""
        p = [Vector(q) for q in path]
        segments = min(segments, 4 if radius < 0.012 else 6 if radius < 0.03 else 10)
        rings, up = [], None
        for i, q in enumerate(p):
            d = ((p[i + 1] - q).normalized() if i + 1 < len(p) else Vector()) + ((q - p[i - 1]).normalized() if i else Vector())
            d.normalize()
            if up is None:
                up = d.orthogonal().normalized()
            up = (up - d * up.dot(d)).normalized()
            side = d.cross(up)
            rings.append([q + (up * math.cos(a) + side * math.sin(a)) * radius for a in (k * 2 * math.pi / segments for k in range(segments))])
        return self.loft(rings, mat)

    # --- Details
    def rivets(self, points, out, radius=0.009, mat='paint'):
        d = Vector(out)
        u = d.orthogonal().normalized()
        w = d.cross(u)
        for p in points:
            p = Vector(p)
            ring = [p + (u * math.cos(a) + w * math.sin(a)) * radius for a in (k * math.pi / 2 for k in range(4))]
            self.raw([q + d * radius * 0.4 for q in ring], [(0, 1, 2, 3)], mat)
        return self

    def louvre(self, centre, width, height, side, mat='paint'):
        """A slatted vent on a side wall."""
        x, y, z = centre
        self.box(x, x + side * 0.02, y - width / 2, y + width / 2, z - height / 2, z + height / 2, 'seal')
        o = [(x + side * 0.02, y - width / 2, z - height / 2), (x + side * 0.02, y + width / 2, z - height / 2),
             (x + side * 0.02, y + width / 2, z + height / 2), (x + side * 0.02, y - width / 2, z + height / 2)]
        self.frame(o, 0.025, 0.03, mat)
        n = max(3, int(height / 0.05))
        for i in range(n):
            q = z - height / 2 + 0.03 + i * (height - 0.05) / n
            self.prism([(x + side * 0.02, y - width / 2 + 0.02, q + 0.025), (x + side * 0.04, y - width / 2 + 0.02, q),
                        (x + side * 0.034, y - width / 2 + 0.02, q - 0.004), (x + side * 0.02, y - width / 2 + 0.02, q + 0.012)], (0, width - 0.04, 0), mat)
        return self

    def panel(self, centre, width, height, side, mat='paint'):
        """A service panel: a raised plate with a dark seam and corner screws."""
        x, y, z = centre
        self.box(x, x + side * 0.008, y - width / 2, y + width / 2, z - height / 2, z + height / 2, 'seal')
        self.bevel_box(x, x + side * 0.016, y - width / 2 + 0.01, y + width / 2 - 0.01, z - height / 2 + 0.01, z + height / 2 - 0.01, mat, 0.004)
        for a in (-1, 1):
            for b in (-1, 1):
                self.cylinder((x + side * 0.018, y + a * (width / 2 - 0.035), z + b * (height / 2 - 0.035)), 0.012, 0.01, 'x', 'metal', 6)
        return self

    FACING = {'left': (math.pi / 2, 0, math.pi / 2), 'right': (math.pi / 2, 0, -math.pi / 2), 'front': (math.pi / 2, 0, 0),
              'back': (math.pi / 2, 0, math.pi), 'flat': (0, 0, 0)}

    def text(self, words, size, location, facing, mat, thick=0.01, smooth=2):
        curve = bpy.data.curves.new('words', 'FONT')
        curve.body, curve.size, curve.extrude, curve.offset, curve.resolution_u = words, size, thick, size * 0.008, smooth
        curve.align_x, curve.align_y = 'CENTER', 'CENTER'
        curve.shear, curve.space_character = 0.12, 1.12
        curve.materials.append(MAT[mat])
        ob = bpy.data.objects.new('words', curve)
        bpy.context.collection.objects.link(ob)
        ob.location, ob.rotation_euler = location, self.FACING[facing]
        bpy.context.view_layer.update()
        me = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        flat = bpy.data.objects.new('words_mesh', me)
        bpy.context.collection.objects.link(flat)
        flat.matrix_world = ob.matrix_world.copy()
        bpy.data.objects.remove(ob)
        return self.take(flat)

    # --- Out to Blender
    def to_pivot(self, name, pivot, in_place=True):
        """An object with its origin at pivot, for a part the game turns about that point. in_place = it is drawn where
        it goes on the helicopter; otherwise it is drawn round 0, 0, 0."""
        back = Vector(pivot)
        if in_place:
            self.verts = [v - back for v in self.verts]
        ob = self.to_object(name, back)
        ob.location = back
        return ob

    def to_object(self, name, moved=Vector()):
        me = bpy.data.meshes.new(name)
        me.from_pydata(self.verts, [], self.faces)
        used = sorted(set(self.mats))
        for k in used:
            me.materials.append(MAT[k])
        for p, k in zip(me.polygons, self.mats):
            p.material_index = used.index(k)
        ob = bpy.data.objects.new(name, me)
        bpy.context.collection.objects.link(ob)
        if name.startswith('efp_'):
            finish(ob, used, moved, self.uvs)
        return ob


def finish(ob, keys, moved, pictures):
    """Smooth shading with hard edges kept, and every face laid on its texture (lifter_layout.py). moved = where the
    object's origin sits on the helicopter, pictures = the faces with coordinates of their own."""
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    bpy.ops.object.shade_smooth()
    ob.data.set_sharp_from_angle(angle=math.radians(35))
    layer = ob.data.uv_layers.new(name='UVMap').data
    for p in ob.data.polygons:
        if p.index in pictures:
            for i, c in zip(p.loop_indices, pictures[p.index]):
                layer[i].uv = c
            continue
        for i in p.loop_indices:
            layer[i].uv = uv(keys[p.material_index], ob.data.vertices[ob.data.loops[i].vertex_index].co + moved, p.normal)


def loft_object(name, rings, mat, mirror_cap=False):
    """A closed solid over outlines, as its own object for cutting. mirror_cap closes the last outline in level strips
    from side to side, so a bent front stays clean."""
    m = Mesh()
    if not mirror_cap:
        return m.loft(rings, mat).to_object(name)
    n, k = len(rings[0]), len(rings)
    faces = [(r * n + i, r * n + (i + 1) % n, (r + 1) * n + (i + 1) % n, (r + 1) * n + i) for r in range(k - 1) for i in range(n)]
    faces.append(tuple(range(n)))
    e = (k - 1) * n
    faces += [(e + i, e + i + 1, e + n - 2 - i, e + n - 1 - i) for i in range(n // 2 - 1)]
    return m.solid([p for r in rings for p in r], faces, mat).to_object(name)


def cut(ob, cutters, operation='DIFFERENCE'):
    """Takes the cutters out of ob (or with INTERSECT keeps only what is inside them); the cut faces get the cutters' materials."""
    for c in cutters:
        for mat in c.data.materials:
            if mat.name not in [q.name for q in ob.data.materials]:
                ob.data.materials.append(mat)
        mod = ob.modifiers.new('cut', 'BOOLEAN')
        mod.operation, mod.solver, mod.object, mod.material_mode = operation, 'EXACT', c, 'TRANSFER'
        bpy.context.view_layer.update()
        me = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        ob.modifiers.clear()
        ob.data = me
        bpy.data.objects.remove(c)
    return ob
