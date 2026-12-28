"""EF-5 Kelpie: MadMerick's self-propelled tug barge for the Earth Freight mod (docs/KELPIE.md). The model and its pictures.

The game's model, with Blender 4.5 (Blender 5 has no Collada exporter):
    blender --background --factory-startup --python tools/blender/build_kelpie.py -- export mod/earth_freight/vehicles/ef_kelpie/ef_kelpie.dae
The concept pictures, with Blender 4.5 or 5:
    blender --background --factory-startup --python tools/blender/build_kelpie.py -- <render_dir> [shot ...] [draft]

BeamNG's axes, in metres: forward is minus Y, left is plus X, up is plus Z. The waterline is z = 0.
Our own design: a ferry's flared bow that opens on two doors, a folding ramp, an open well deck that takes a semi, a
tug's stepped house and wheelhouse aft, twin big diesels under twin stacks, and two water jets. Nothing here comes from
any other mod. The sizes and the bow's hinges are in kelpie_layout.py, which the physics frame shares.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kelpie_layout as L  # noqa: E402
import kelpie_screens  # noqa: E402

import bpy
import bmesh
from mathutils import Matrix, Vector

# --- Main sizes (kelpie_layout.py) -------------------------------------------------------------------------------------
BOW, STERN, BOW_TIP, HW, DECK, KEEL, FLARE = L.BOW, L.STERN, L.BOW_TIP, L.HW, L.DECK, L.KEEL, L.FLARE
RAMP_W, RAMP_SEC = L.RAMP_W, L.RAMP_SEC
H1_Y0, H1_Y1, H1_Z = L.H1_Y0, L.H1_Y1, L.H1_Z
H2_Y0, H2_Y1, H2_Z = L.H2_Y0, L.H2_Y1, L.H2_Z
WH_Z0, WH_Z1, WH_ROOF = L.WH_Z0, L.WH_Z1, L.WH_ROOF
STACK_Y, STACK_X = L.STACK_Y, L.STACK_X
QUAY_Y = -22.6
MATS = {}
GAME = False                       # building the game's model: lighter bevels
FONT = None


# --- Materials -------------------------------------------------------------------------------------------------------
def _nodes(m):
    m.use_nodes = True
    return m.node_tree.nodes, m.node_tree.links, m.node_tree.nodes['Principled BSDF']


def mix_rgb(nodes, links, fac, a, b):
    mx = nodes.new('ShaderNodeMix')
    mx.data_type = 'RGBA'
    if isinstance(fac, (int, float)):
        mx.inputs[0].default_value = fac
    else:
        links.new(fac, mx.inputs[0])
    for idx, v in ((6, a), (7, b)):
        if isinstance(v, tuple):
            mx.inputs[idx].default_value = (*v, 1) if len(v) == 3 else v
        else:
            links.new(v, mx.inputs[idx])
    return mx.outputs[2]


def math_node(nodes, links, op, a, b=None):
    n = nodes.new('ShaderNodeMath')
    n.operation = op
    for i, v in enumerate((a, b)):
        if v is None:
            continue
        if isinstance(v, (int, float)):
            n.inputs[i].default_value = v
        else:
            links.new(v, n.inputs[i])
    return n.outputs[0]


def grime(nodes, links, colour, dirt, streak=0.0, scale=1.0):
    """Paint with gentle colour variation, dirt in the corners and rust streaks running down."""
    tc = nodes.new('ShaderNodeTexCoord')
    noise = nodes.new('ShaderNodeTexNoise')
    noise.inputs['Scale'].default_value = 0.9 * scale
    noise.inputs['Detail'].default_value = 6
    links.new(tc.outputs['Object'], noise.inputs['Vector'])
    var = math_node(nodes, links, 'MULTIPLY', noise.outputs['Fac'], 0.35)
    col = mix_rgb(nodes, links, var, colour, tuple(c * 0.62 for c in colour))
    if dirt:
        ao = nodes.new('ShaderNodeAmbientOcclusion')
        ao.inputs['Distance'].default_value = 0.45
        ao.samples = 8
        inv = math_node(nodes, links, 'SUBTRACT', 1.0, ao.outputs['AO'])
        f = math_node(nodes, links, 'MULTIPLY', inv, dirt)
        col = mix_rgb(nodes, links, math_node(nodes, links, 'MINIMUM', f, 0.85), col, (0.035, 0.03, 0.022))
    if streak:
        mp = nodes.new('ShaderNodeMapping')
        mp.inputs['Scale'].default_value = (7, 7, 0.35)
        links.new(tc.outputs['Object'], mp.inputs['Vector'])
        n2 = nodes.new('ShaderNodeTexNoise')
        n2.inputs['Scale'].default_value = 3.5
        n2.inputs['Detail'].default_value = 8
        links.new(mp.outputs['Vector'], n2.inputs['Vector'])
        ramp = nodes.new('ShaderNodeValToRGB')
        ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[1].position = 0.58, 0.78
        links.new(n2.outputs['Fac'], ramp.inputs['Fac'])
        f = math_node(nodes, links, 'MULTIPLY', ramp.outputs['Color'], streak)
        col = mix_rgb(nodes, links, f, col, (0.20, 0.065, 0.02))
    return col, noise


def material(key, rgb, rough=0.5, metal=0.0, dirt=0.0, streak=0.0, emit=0.0, kind=None):
    m = bpy.data.materials.new('efk_' + key)
    nodes, links, p = _nodes(m)
    p.inputs['Roughness'].default_value = rough
    p.inputs['Metallic'].default_value = metal
    if kind == 'glass':
        p.inputs['Base Color'].default_value = (*rgb, 1)
        p.inputs['Transmission Weight'].default_value = 1.0
        p.inputs['IOR'].default_value = 1.45
        out = nodes['Material Output']
        lp, tr, mix = nodes.new('ShaderNodeLightPath'), nodes.new('ShaderNodeBsdfTransparent'), nodes.new('ShaderNodeMixShader')
        tr.inputs['Color'].default_value = (0.75, 0.85, 0.85, 1)
        links.new(lp.outputs['Is Shadow Ray'], mix.inputs[0])
        links.new(p.outputs['BSDF'], mix.inputs[1])
        links.new(tr.outputs['BSDF'], mix.inputs[2])
        links.new(mix.outputs[0], out.inputs['Surface'])
    elif kind == 'hull':
        # One paint scheme by height: red antifouling below the waterline, a charcoal boot-top, ferry-green topsides
        # and a charcoal sheer band on the bulwark top.
        tc, sep = nodes.new('ShaderNodeTexCoord'), nodes.new('ShaderNodeSeparateXYZ')
        links.new(tc.outputs['Object'], sep.inputs['Vector'])
        z = sep.outputs['Z']
        below = math_node(nodes, links, 'LESS_THAN', z, -0.05)
        boot = math_node(nodes, links, 'LESS_THAN', z, 0.72)
        sheer = math_node(nodes, links, 'GREATER_THAN', z, 2.18 if key == 'hull' else 99.0)
        green, char, red = (0.012, 0.13, 0.05), (0.03, 0.032, 0.035), (0.30, 0.035, 0.025)
        c = mix_rgb(nodes, links, boot, green, char)
        c = mix_rgb(nodes, links, sheer, c, char)
        base = mix_rgb(nodes, links, below, c, red)
        col, noise = grime(nodes, links, (0.5, 0.5, 0.5), 0, 0)
        mul = nodes.new('ShaderNodeMix')
        mul.data_type, mul.blend_type = 'RGBA', 'MULTIPLY'
        mul.inputs[0].default_value = 1
        links.new(base, mul.inputs[6])
        links.new(col, mul.inputs[7])
        bright = nodes.new('ShaderNodeMix')
        bright.data_type, bright.blend_type = 'RGBA', 'MULTIPLY'
        bright.inputs[0].default_value = 1
        bright.inputs[7].default_value = (2.0, 2.0, 2.0, 1)
        links.new(mul.outputs[2], bright.inputs[6])
        ao = nodes.new('ShaderNodeAmbientOcclusion')
        ao.inputs['Distance'].default_value = 0.6
        inv = math_node(nodes, links, 'MULTIPLY', math_node(nodes, links, 'SUBTRACT', 1.0, ao.outputs['AO']), 0.8)
        c2 = mix_rgb(nodes, links, inv, bright.outputs[2], (0.04, 0.03, 0.02))
        mp = nodes.new('ShaderNodeMapping')
        mp.inputs['Scale'].default_value = (5, 5, 0.3)
        links.new(tc.outputs['Object'], mp.inputs['Vector'])
        n2 = nodes.new('ShaderNodeTexNoise')
        n2.inputs['Scale'].default_value = 3.0
        n2.inputs['Detail'].default_value = 8
        links.new(mp.outputs['Vector'], n2.inputs['Vector'])
        ramp = nodes.new('ShaderNodeValToRGB')
        ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[1].position = 0.6, 0.8
        links.new(n2.outputs['Fac'], ramp.inputs['Fac'])
        f = math_node(nodes, links, 'MULTIPLY', ramp.outputs['Color'], 0.55)
        links.new(mix_rgb(nodes, links, f, c2, (0.17, 0.06, 0.02)), p.inputs['Base Color'])
        links.new(math_node(nodes, links, 'ADD', math_node(nodes, links, 'MULTIPLY', noise.outputs['Fac'], 0.2), 0.32), p.inputs['Roughness'])
    elif kind == 'deck':
        tc = nodes.new('ShaderNodeTexCoord')
        mp = nodes.new('ShaderNodeMapping')
        mp.inputs['Scale'].default_value = (0.16, 0.5, 0.5)
        links.new(tc.outputs['Object'], mp.inputs['Vector'])
        br = nodes.new('ShaderNodeTexBrick')
        br.inputs['Color1'].default_value = (*rgb, 1)
        br.inputs['Color2'].default_value = (*(c * 0.85 for c in rgb), 1)
        br.inputs['Mortar'].default_value = (0.02, 0.02, 0.02, 1)
        br.inputs['Mortar Size'].default_value = 0.008
        br.inputs['Brick Width'].default_value = 1.0
        br.inputs['Row Height'].default_value = 1.0
        br.offset = 0.5
        links.new(mp.outputs['Vector'], br.inputs['Vector'])
        col, noise = grime(nodes, links, (1, 1, 1), 1.4, 0, 0.7)
        mul = nodes.new('ShaderNodeMix')
        mul.data_type, mul.blend_type = 'RGBA', 'MULTIPLY'
        mul.inputs[0].default_value = 1
        links.new(br.outputs['Color'], mul.inputs[6])
        links.new(col, mul.inputs[7])
        rust = nodes.new('ShaderNodeTexNoise')
        rust.inputs['Scale'].default_value = 0.6
        rust.inputs['Detail'].default_value = 10
        links.new(tc.outputs['Object'], rust.inputs['Vector'])
        rr = nodes.new('ShaderNodeValToRGB')
        rr.color_ramp.elements[0].position, rr.color_ramp.elements[1].position = 0.6, 0.72
        links.new(rust.outputs['Fac'], rr.inputs['Fac'])
        links.new(mix_rgb(nodes, links, math_node(nodes, links, 'MULTIPLY', rr.outputs['Color'], 0.6), mul.outputs[2], (0.16, 0.07, 0.03)), p.inputs['Base Color'])
        bump = nodes.new('ShaderNodeBump')
        bump.inputs['Strength'].default_value = 0.4
        links.new(br.outputs['Fac'], bump.inputs['Height'])
        links.new(bump.outputs['Normal'], p.inputs['Normal'])
        links.new(math_node(nodes, links, 'ADD', math_node(nodes, links, 'MULTIPLY', rust.outputs['Fac'], 0.3), 0.5), p.inputs['Roughness'])
    elif kind == 'hazard':
        tc = nodes.new('ShaderNodeTexCoord')
        w = nodes.new('ShaderNodeTexWave')
        w.bands_direction = 'DIAGONAL'
        w.inputs['Scale'].default_value = 1.1
        links.new(tc.outputs['Object'], w.inputs['Vector'])
        r = nodes.new('ShaderNodeValToRGB')
        r.color_ramp.interpolation = 'CONSTANT'
        r.color_ramp.elements[0].color = (0.02, 0.02, 0.02, 1)
        r.color_ramp.elements[1].position = 0.5
        r.color_ramp.elements[1].color = (0.85, 0.5, 0.01, 1)
        links.new(w.outputs['Fac'], r.inputs['Fac'])
        col, _ = grime(nodes, links, (1, 1, 1), 1.0, 0.4)
        mul = nodes.new('ShaderNodeMix')
        mul.data_type, mul.blend_type = 'RGBA', 'MULTIPLY'
        mul.inputs[0].default_value = 1
        links.new(r.outputs['Color'], mul.inputs[6])
        links.new(col, mul.inputs[7])
        links.new(mul.outputs[2], p.inputs['Base Color'])
    elif kind == 'container':
        tc = nodes.new('ShaderNodeTexCoord')
        w = nodes.new('ShaderNodeTexWave')
        w.bands_direction = 'Y'
        w.inputs['Scale'].default_value = 7.0
        w.inputs['Distortion'].default_value = 0
        links.new(tc.outputs['Object'], w.inputs['Vector'])
        bump = nodes.new('ShaderNodeBump')
        bump.inputs['Strength'].default_value = 0.6
        links.new(w.outputs['Fac'], bump.inputs['Height'])
        links.new(bump.outputs['Normal'], p.inputs['Normal'])
        col, _ = grime(nodes, links, rgb, 1.0, 0.5)
        links.new(col, p.inputs['Base Color'])
    elif kind == 'water':
        p.inputs['Base Color'].default_value = (*rgb, 1)
        p.inputs['IOR'].default_value = 1.33
        tc = nodes.new('ShaderNodeTexCoord')
        n1, n2 = nodes.new('ShaderNodeTexNoise'), nodes.new('ShaderNodeTexWave')
        n1.inputs['Scale'].default_value = 0.5
        n1.inputs['Detail'].default_value = 12
        n1.inputs['Roughness'].default_value = 0.6
        n2.inputs['Scale'].default_value = 0.05
        n2.inputs['Distortion'].default_value = 9
        n2.inputs['Detail'].default_value = 6
        for n in (n1, n2):
            links.new(tc.outputs['Object'], n.inputs['Vector'])
        h = math_node(nodes, links, 'ADD', n1.outputs['Fac'], math_node(nodes, links, 'MULTIPLY', n2.outputs['Fac'], 0.6))
        bump = nodes.new('ShaderNodeBump')
        bump.inputs['Strength'].default_value = 0.45
        bump.inputs['Distance'].default_value = 0.3
        links.new(h, bump.inputs['Height'])
        links.new(bump.outputs['Normal'], p.inputs['Normal'])
    elif kind == 'land':
        tc = nodes.new('ShaderNodeTexCoord')
        n = nodes.new('ShaderNodeTexNoise')
        n.inputs['Scale'].default_value = 0.01
        n.inputs['Detail'].default_value = 10
        links.new(tc.outputs['Object'], n.inputs['Vector'])
        sep = nodes.new('ShaderNodeSeparateXYZ')
        links.new(tc.outputs['Object'], sep.inputs['Vector'])
        rock = math_node(nodes, links, 'GREATER_THAN', math_node(nodes, links, 'ADD', math_node(nodes, links, 'MULTIPLY', sep.outputs['Z'], 0.006), n.outputs['Fac']), 1.05)
        c = mix_rgb(nodes, links, n.outputs['Fac'], (0.05, 0.09, 0.04), (0.14, 0.17, 0.09))
        c = mix_rgb(nodes, links, rock, c, (0.15, 0.15, 0.14))
        lp = nodes.new('ShaderNodeLightPath')
        haze = math_node(nodes, links, 'MINIMUM', math_node(nodes, links, 'MULTIPLY', lp.outputs['Ray Length'], 1 / 7000), 0.45)
        c = mix_rgb(nodes, links, haze, c, (0.3, 0.38, 0.46))
        links.new(c, p.inputs['Base Color'])
    elif kind == 'screen':
        p.inputs['Base Color'].default_value = (0.01, 0.01, 0.01, 1)
        tc = nodes.new('ShaderNodeTexCoord')
        if key == 'screen_radar':
            mp = nodes.new('ShaderNodeMapping')
            mp.inputs['Location'].default_value = (-0.5, -0.5, 0)
            links.new(tc.outputs['Generated'], mp.inputs['Vector'])
            w = nodes.new('ShaderNodeTexWave')
            w.wave_type, w.wave_profile = 'RINGS', 'SAW'
            w.inputs['Scale'].default_value = 3
            links.new(mp.outputs['Vector'], w.inputs['Vector'])
            ring = math_node(nodes, links, 'GREATER_THAN', w.outputs['Fac'], 0.93)
            n = nodes.new('ShaderNodeTexNoise')
            n.inputs['Scale'].default_value = 9
            links.new(tc.outputs['Generated'], n.inputs['Vector'])
            blob = math_node(nodes, links, 'GREATER_THAN', n.outputs['Fac'], 0.66)
            c = mix_rgb(nodes, links, ring, (0.0, 0.02, 0.005), (0.05, 0.6, 0.15))
            c = mix_rgb(nodes, links, blob, c, (0.9, 0.75, 0.1))
        else:
            n = nodes.new('ShaderNodeTexNoise')
            n.inputs['Scale'].default_value = 3
            n.inputs['Detail'].default_value = 6
            links.new(tc.outputs['Generated'], n.inputs['Vector'])
            land = math_node(nodes, links, 'GREATER_THAN', n.outputs['Fac'], 0.56)
            br = nodes.new('ShaderNodeTexBrick')
            br.inputs['Scale'].default_value = 6
            br.inputs['Mortar Size'].default_value = 0.01
            br.inputs['Color1'].default_value = br.inputs['Color2'].default_value = (0, 0, 0, 1)
            br.inputs['Mortar'].default_value = (1, 1, 1, 1)
            br.inputs['Brick Width'].default_value = br.inputs['Row Height'].default_value = 0.25
            br.offset = 0
            links.new(tc.outputs['Generated'], br.inputs['Vector'])
            c = mix_rgb(nodes, links, land, (0.02, 0.08, 0.25), (0.55, 0.45, 0.25))
            c = mix_rgb(nodes, links, math_node(nodes, links, 'MULTIPLY', br.outputs['Fac'], 0.4), c, (0.6, 0.7, 0.9))
        links.new(c, p.inputs['Emission Color'])
        p.inputs['Emission Strength'].default_value = emit
    else:
        if dirt or streak:
            col, noise = grime(nodes, links, rgb, dirt, streak)
            links.new(col, p.inputs['Base Color'])
            links.new(math_node(nodes, links, 'ADD', math_node(nodes, links, 'MULTIPLY', noise.outputs['Fac'], 0.18), rough - 0.06), p.inputs['Roughness'])
        else:
            p.inputs['Base Color'].default_value = (*rgb, 1)
        if emit:
            p.inputs['Emission Color'].default_value = (*rgb, 1)
            p.inputs['Emission Strength'].default_value = emit
    MATS[key] = m
    return m


def make_materials():
    material('hull', (1, 1, 1), kind='hull')
    material('hullbow', (1, 1, 1), kind='hull')
    material('green', (0.012, 0.13, 0.05), 0.42, dirt=0.9, streak=0.35)
    material('charcoal', (0.03, 0.032, 0.035), 0.5, dirt=0.6, streak=0.25)
    material('white', (0.82, 0.82, 0.8), 0.45, dirt=0.8, streak=0.3)
    material('roofgrey', (0.42, 0.43, 0.43), 0.55, dirt=1.0, streak=0.3)
    material('deck', (0.13, 0.135, 0.14), kind='deck')
    material('grate', (0.09, 0.09, 0.095), kind='deck')
    material('steel', (0.32, 0.33, 0.34), 0.38, 0.85, dirt=0.8)
    material('dark', (0.05, 0.05, 0.055), 0.45, 0.6, dirt=0.5)
    material('chrome', (0.75, 0.75, 0.77), 0.1, 1.0)
    material('rubber', (0.016, 0.016, 0.016), 0.88)
    material('soot', (0.01, 0.009, 0.008), 0.95)
    material('yellow', (0.85, 0.52, 0.01), 0.5, dirt=0.9, streak=0.2)
    material('letters', (0.88, 0.88, 0.86), 0.4)
    material('hazard', (1, 1, 1), 0.5, kind='hazard')
    material('glass', (0.55, 0.68, 0.68), 0.02, kind='glass')
    material('darkglass', (0.008, 0.012, 0.014), 0.04, 0.0)
    material('nav_red', (0.9, 0.02, 0.01), 0.2, emit=3)
    material('nav_green', (0.02, 0.8, 0.1), 0.2, emit=3)
    material('lamp', (1.0, 0.95, 0.85), 0.2, emit=1.5)
    material('lamp_off', (0.85, 0.85, 0.8), 0.1, 0.3)
    material('red', (0.5, 0.01, 0.01), 0.4)
    material('engine', (0.06, 0.085, 0.085), 0.45, 0.3, dirt=1.2)
    material('seam', (0.018, 0.055, 0.028), 0.72, metal=0.15, dirt=0.35)
    material('hose', (0.16, 0.018, 0.012), 0.78, metal=0.0, dirt=0.4)
    material('interior', (0.55, 0.56, 0.54), 0.6, dirt=0.6)
    material('panel', (0.11, 0.115, 0.12), 0.55, dirt=0.5)
    material('fabric', (0.06, 0.062, 0.07), 0.95)
    for key, path in kelpie_screens.write_all(TEX_DIR).items():
        image_material('screen_' + key, path)
    material('screen_glow', (1.0, 0.55, 0.1), 0.3, emit=2.0)
    material('ceiling_light', (1.0, 0.93, 0.8), 0.3, emit=12)
    material('container', (0.03, 0.18, 0.36), 0.5, kind='container')
    material('truckpaint', (0.85, 0.85, 0.83), 0.3, dirt=0.4)
    material('cab_glass', (0.01, 0.014, 0.016), 0.05)
    material('concrete', (0.2, 0.195, 0.185), 0.85, dirt=1.5, streak=0.6)
    material('land', (0.12, 0.16, 0.1), 0.9, kind='land')
    material('wood', (0.25, 0.14, 0.06), 0.8, dirt=0.8)
    material('water', (0.004, 0.025, 0.03), 0.04, kind='water')


# --- Geometry builder ------------------------------------------------------------------------------------------------
class Mesh:
    def __init__(self):
        self.bm = bmesh.new()
        self.mats = []

    def _mi(self, mat):
        if mat not in self.mats:
            self.mats.append(mat)
        return self.mats.index(mat)

    def solid(self, verts, faces, mat, recalc=True):
        vs = [self.bm.verts.new(Vector(v)) for v in verts]
        fs = []
        mi = self._mi(mat)
        for f in faces:
            ff = self.bm.faces.new([vs[i] for i in f])
            ff.material_index = mi
            fs.append(ff)
        if recalc:
            bmesh.ops.recalc_face_normals(self.bm, faces=fs)
        return fs

    def box(self, x0, x1, y0, y1, z0, z1, mat):
        v = [(x, y, z) for z in (z0, z1) for x, y in ((x0, y0), (x1, y0), (x1, y1), (x0, y1))]
        return self.solid(v, [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], mat)

    def cbox(self, c, size, mat, rot=None):
        """A box by centre and size, turned by a matrix."""
        hx, hy, hz = (s / 2 for s in size)
        r = rot or Matrix.Identity(3)
        v = [Vector(c) + r @ Vector((x, y, z)) for z in (-hz, hz) for x, y in ((-hx, -hy), (hx, -hy), (hx, hy), (-hx, hy))]
        return self.solid(v, [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], mat)

    def beam(self, p0, p1, w, h, mat, up=(0, 0, 1)):
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        if d.length < 1e-6:
            return
        ax = d.normalized()
        upv = Vector(up)
        if abs(ax.dot(upv)) > 0.95:
            upv = Vector((1, 0, 0))
        side = ax.cross(upv).normalized()
        top = side.cross(ax).normalized()
        v = []
        for p in (p0, p1):
            for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                v.append(p + side * (a * w / 2) + top * (b * h / 2))
        return self.solid(v, [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], mat)

    def cyl(self, p0, p1, r, mat, n=20, r1=None):
        p0, p1 = Vector(p0), Vector(p1)
        ax = (p1 - p0).normalized()
        ref = Vector((0, 0, 1)) if abs(ax.z) < 0.9 else Vector((1, 0, 0))
        u = ax.cross(ref).normalized()
        w = ax.cross(u)
        r1 = r if r1 is None else r1
        v = [p0 + (u * math.cos(a) + w * math.sin(a)) * r for a in (i * 2 * math.pi / n for i in range(n))]
        v += [p1 + (u * math.cos(a) + w * math.sin(a)) * r1 for a in (i * 2 * math.pi / n for i in range(n))]
        faces = [tuple(range(n)), tuple(range(n, 2 * n))] + [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
        return self.solid(v, faces, mat)

    def lathe(self, origin, axis, prof, mat, n=28):
        """A closed (r, t) outline turned round an axis."""
        o, ax = Vector(origin), Vector(axis).normalized()
        ref = Vector((0, 0, 1)) if abs(ax.z) < 0.9 else Vector((1, 0, 0))
        u = ax.cross(ref).normalized()
        w = ax.cross(u)
        k = len(prof)
        v = []
        for i in range(n):
            a = i * 2 * math.pi / n
            d = u * math.cos(a) + w * math.sin(a)
            v += [o + d * r + ax * t for r, t in prof]
        faces = [(i * k + j, i * k + (j + 1) % k, ((i + 1) % n) * k + (j + 1) % k, ((i + 1) % n) * k + j) for i in range(n) for j in range(k)]
        return self.solid(v, faces, mat)

    def torus(self, c, axis, R, r, mats, n=24, m=10):
        """A ring; mats may be a list used in turn round it (a lifebuoy's stripes)."""
        mats = mats if isinstance(mats, list) else [mats]
        o, ax = Vector(c), Vector(axis).normalized()
        ref = Vector((0, 0, 1)) if abs(ax.z) < 0.9 else Vector((1, 0, 0))
        u = ax.cross(ref).normalized()
        w = ax.cross(u)
        v = []
        for i in range(n):
            a = i * 2 * math.pi / n
            d = u * math.cos(a) + w * math.sin(a)
            for j in range(m):
                b = j * 2 * math.pi / m
                v.append(o + d * (R + r * math.cos(b)) + ax * (r * math.sin(b)))
        vs = [self.bm.verts.new(p) for p in v]
        fs = []
        for i in range(n):
            mi = self._mi(mats[(i * len(mats)) // n])
            for j in range(m):
                f = self.bm.faces.new([vs[i * m + j], vs[i * m + (j + 1) % m], vs[((i + 1) % n) * m + (j + 1) % m], vs[((i + 1) % n) * m + j]])
                f.material_index = mi
                fs.append(f)
        bmesh.ops.recalc_face_normals(self.bm, faces=fs)

    def loft(self, rings, mat, caps=True):
        n, k = len(rings[0]), len(rings)
        faces = [(r * n + i, r * n + (i + 1) % n, (r + 1) * n + (i + 1) % n, (r + 1) * n + i) for r in range(k - 1) for i in range(n)]
        if caps:
            faces += [tuple(range(n)), tuple(range((k - 1) * n, k * n))]
        return self.solid([p for r in rings for p in r], faces, mat)

    def prism(self, outline, z0, z1, mat):
        n = len(outline)
        v = [(x, y, z0) for x, y in outline] + [(x, y, z1) for x, y in outline]
        return self.solid(v, [tuple(range(n)), tuple(range(n, 2 * n))] + [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)], mat)

    def rail(self, pts, h, mat, post_every=1.6, r=0.03):
        """A handrail along a line of (x, y, z) points: posts, top and middle rails."""
        pts = [Vector(p) for p in pts]
        for a, b in zip(pts, pts[1:]):
            for z in (h, h * 0.5):
                self.cyl(a + Vector((0, 0, z)), b + Vector((0, 0, z)), r, mat, 8)
            k = max(1, round((b - a).length / post_every))
            for i in range(k + 1):
                p = a.lerp(b, i / k)
                self.cyl(p, p + Vector((0, 0, h)), r * 1.1, mat, 8)

    def ladder(self, x, y0, z0, z1, mat, width=0.5, along='y', lean=0.0):
        for s in (-1, 1):
            a = Vector((x, y0, z0)) + (Vector((0, s * width / 2, 0)) if along == 'y' else Vector((s * width / 2, 0, 0)))
            b = a + Vector((0, 0, z1 - z0)) + (Vector((lean, 0, 0)) if along == 'y' else Vector((0, lean, 0)))
            self.cyl(a, b, 0.03, mat, 8)
        z = z0 + 0.3
        while z < z1:
            t = (z - z0) / (z1 - z0)
            c = Vector((x, y0, z)) + (Vector((lean * t, 0, 0)) if along == 'y' else Vector((0, lean * t, 0)))
            d = Vector((0, width / 2, 0)) if along == 'y' else Vector((width / 2, 0, 0))
            self.cyl(c - d, c + d, 0.018, mat, 6)
            z += 0.3

    def to_object(self, name, bevel=0.0, smooth=35, parent=None):
        me = bpy.data.meshes.new(name)
        self.bm.to_mesh(me)
        self.bm.free()
        for k in self.mats:
            me.materials.append(MATS[k])
        for p in me.polygons:
            p.use_smooth = True
        try:
            me.set_sharp_from_angle(angle=math.radians(smooth))
        except Exception:
            pass
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        if bevel:
            md = ob.modifiers.new('bevel', 'BEVEL')
            md.width, md.segments, md.limit_method = bevel, 1 if GAME else 2, 'ANGLE'   # one is plenty at the game's distances
            md.angle_limit = math.radians(40)
            md.harden_normals = False
        if parent:
            ob.parent = parent
        return ob


def text(body, size, loc, cols, mat='letters', extrude=0.012, name='text', shear=0.12):
    cu = bpy.data.curves.new(name, 'FONT')
    cu.body, cu.size, cu.extrude, cu.shear = body, size, extrude, shear
    cu.align_x, cu.align_y = 'CENTER', 'CENTER'
    if FONT:
        cu.font = FONT
    ob = bpy.data.objects.new(name, cu)
    rot = Matrix((cols[0], cols[1], cols[2])).transposed().to_4x4()
    ob.matrix_world = Matrix.Translation(loc) @ rot
    cu.materials.append(MATS[mat])
    bpy.context.scene.collection.objects.link(ob)
    return ob


FACE_LEFT = ((0, 1, 0), (0, 0, 1), (1, 0, 0))       # read from the +x side
FACE_RIGHT = ((0, -1, 0), (0, 0, 1), (-1, 0, 0))
FACE_AFT = ((-1, 0, 0), (0, 0, 1), (0, 1, 0))
FACE_FWD = ((1, 0, 0), (0, 0, 1), (0, -1, 0))
FACE_UP = ((0, -1, 0), (1, 0, 0), (0, 0, 1))        # on the deck, read from the starboard side


# --- Hull ------------------------------------------------------------------------------------------------------------
hull_at, hull_half = L.hull_at, L.hull_half


def hull_ring(y):
    return [Vector((x, y, z)) for x, z in L.hull_ring(y)]


def build_hull():
    ys = [BOW + i * 0.5 for i in range(11)] + [-11.5 + i * 1.5 for i in range(16)] + [12.5 + i * 0.5 for i in range(12)]
    ys = sorted(set(round(y, 3) for y in ys if BOW <= y <= STERN)) + [STERN]
    ys = sorted(set(ys))
    m = Mesh()
    m.loft([hull_ring(y) for y in ys], 'hull')
    hull = m.to_object('efk_hull', bevel=0.05, smooth=30)

    # Deck plating over the hull's own deck, so it can wear the plate pattern.
    d = Mesh()
    outline = [(hull_at(y)[0] - 0.22, y) for y in ys] + [(-(hull_at(y)[0] - 0.22), y) for y in reversed(ys)]
    d.prism(outline, DECK - 0.02, DECK + 0.015, 'deck')
    d.to_object('efk_deck')

    # Bulwarks, split so the cutaway picture can leave out the starboard one beside the engine room.
    def top(y):
        return 2.5 if y < 5.5 else 2.3
    for side in (1, -1):
        for name, y0, y1 in (('fwd', BOW, 5.8), ('aft', 5.8, 17.7)):
            yy = [y0 + (y1 - y0) * i / 24 for i in range(25)]
            rings = []
            for y in yy:
                hw = hull_at(y)[0]
                rings.append([Vector((side * x, y, z)) for x, z in ((hw + 0.01, DECK - 0.05), (hw + 0.01, top(y)), (hw - 0.22, top(y)), (hw - 0.22, DECK - 0.05))])
            m = Mesh()
            m.loft(rings, 'hull')
            # Brackets inside the bulwark and freeing ports at the deck.
            y = y0 + 0.75
            while y < y1 - 0.4:
                hw = hull_at(y)[0]
                m.solid([(side * (hw - 0.22), y - 0.05, DECK), (side * (hw - 0.22), y + 0.05, DECK), (side * (hw - 0.22), y + 0.05, top(y) - 0.08),
                         (side * (hw - 0.22), y - 0.05, top(y) - 0.08), (side * (hw - 0.62), y - 0.05, DECK), (side * (hw - 0.62), y + 0.05, DECK)],
                        [(0, 1, 2, 3), (0, 4, 5, 1), (3, 2, 5, 4), (0, 3, 4), (1, 5, 2)], 'green')
                y += 1.5
            # Steel cap rail.
            m.loft([[Vector((side * x, y, z)) for x, z in ((hull_at(y)[0] + 0.06, top(y)), (hull_at(y)[0] + 0.06, top(y) + 0.08),
                                                             (hull_at(y)[0] - 0.3, top(y) + 0.08), (hull_at(y)[0] - 0.3, top(y)))] for y in yy], 'charcoal')
            m.to_object(f'efk_bulwark_{"l" if side > 0 else "r"}_{name}', bevel=0.03)
        # Heavy rubber rubbing strake round the sheer, and a lower one at the boot-top.
        for z0, k in ((1.28, 0.32), (0.45, 0.24)):
            yy = [BOW + 0.05 + i * 0.8 for i in range(44)]
            prof = [(0, -k / 2), (k * 0.6, -k * 0.42), (k, -k * 0.15), (k, k * 0.15), (k * 0.6, k * 0.42), (0, k / 2)]
            rings = []
            for y in yy:
                hw = hull_at(y)[0] - FLARE * (DECK - z0) / (DECK - KEEL)
                rings.append([Vector((side * (hw - 0.03 + a), y, z0 + b)) for a, b in prof])
            m = Mesh()
            m.loft(rings, 'rubber')
            m.to_object(f'efk_strake_{side}_{z0}')
    return hull


SPLIT_Z = L.SPLIT_Z                   # the bow doors sit on the fixed forefoot here
NU = 18


def bow_point(u, t, side=1):
    """A point on the flared ship bow: u from the hinge line (0) to the stem (1), t from the split (0) to the top (1)."""
    top = 2.5 + 2.0 * u ** 1.8
    z = SPLIT_Z + t * (top - SPLIT_Z)
    length = (BOW - BOW_TIP) - (1 - t) * 2.2
    y = BOW - u * length
    hw0 = hull_half(min(z, DECK))
    flare = 1.05 * math.sin(math.pi * min(u, 1)) * t ** 1.2
    x = (hw0 + flare) * max(0.0, 1 - u * u) ** 0.72 * (1 - u * (1 - t) * 0.3)
    return Vector((side * x, y, z))


def foot_point(u, t, side=1):
    return Vector(L.foot_point(u, t, side))


def build_bow():
    us = [i / NU for i in range(NU + 1)]
    f = Mesh()
    rings = []
    for k in range(9):
        t = k / 8
        rings.append([foot_point(u, t, 1) for u in us] + [foot_point(u, t, -1) for u in reversed(us[1:-1])])
    f.loft(rings, 'hull')
    f.to_object('efk_forefoot', bevel=0.03)
    for side in (1, -1):
        m = Mesh()
        rings = []
        for k in range(10):
            t = k / 9
            outer = [bow_point(u, t, side) for u in us]
            inner = [Vector((side * max(0.0, abs(p.x) - 0.28), p.y + 0.05, p.z)) for p in reversed(outer)]
            rings.append(outer + inner)
        m.loft(rings, 'hullbow')
        top = [bow_point(u, 1.0, side) for u in us[:-1]] + [bow_point(0.985, 1.0, side)]
        for a, b in zip(top, top[1:]):
            m.beam(a + Vector((-side * 0.12, 0, 0.04)), b + Vector((-side * 0.12, 0, 0.04)), 0.34, 0.08, 'charcoal')
        for tz in (0.2, 0.66):
            pts = [bow_point(u, tz, side) for u in us[:-2]]
            for a, b in zip(pts, pts[1:]):
                m.beam(a + Vector((side * 0.1, 0, 0)), b + Vector((side * 0.1, 0, 0)), 0.22, 0.3 if tz < 0.5 else 0.2, 'rubber')
        # A ferry's anchor in its pocket low on the bow, and a porthole high up, both on the door.
        def out_at(u, t):
            p = bow_point(u, t, side)
            n = (bow_point(u + 0.01, t, side) - p).cross(bow_point(u, t + 0.01, side) - p).normalized()
            return p, (n if n.x * side > 0 else -n)
        p, n = out_at(0.62, 0.3)
        up = Vector((0, 0, 1))
        along = n.cross(up).normalized()
        m.solid([p + along * a + up * b + n * c for c in (-0.02, 0.03) for a, b in ((-0.45, -0.4), (0.45, -0.4), (0.45, 0.4), (-0.45, 0.4))],
                [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], 'charcoal')
        a0 = p + n * 0.06 + up * 0.3
        m.beam(a0, a0 - up * 0.55, 0.08, 0.06, 'dark', n)                                   # shank
        m.beam(a0 - up * 0.55 + along * 0.3 + up * 0.12, a0 - up * 0.55, 0.09, 0.06, 'dark', n)   # flukes
        m.beam(a0 - up * 0.55 - along * 0.3 + up * 0.12, a0 - up * 0.55, 0.09, 0.06, 'dark', n)
        m.torus(a0 + up * 0.06, n, 0.07, 0.02, 'dark', 12, 6)
        p, n = out_at(0.2, 0.78)
        m.torus(p + n * 0.03, n, 0.2, 0.035, 'chrome', 20, 8)
        m.cyl(p, p + n * 0.025, 0.19, 'darkglass', 20)
        ob = m.to_object(f'efk_bowdoor_{"l" if side > 0 else "r"}', bevel=0.03)
        piv = Vector((*L.door_hinge(side), 0))
        for v in ob.data.vertices:
            v.co -= piv
        ob.location = piv
        cols = FACE_LEFT if side > 0 else FACE_RIGHT
        tx = text('EF-5 KELPIE', 0.34, Vector((0, 0, 0)), cols, name=f'efk_txt_bow_{side}')
        p0, p1 = bow_point(0.24, 0.42, side), bow_point(0.42, 0.42, side)
        p = p0.lerp(p1, 0.5)
        ang = math.atan2(abs(p1.x - p0.x), abs(p1.y - p0.y))
        tx.parent = ob
        tx.matrix_parent_inverse = Matrix.Identity(4)
        tx.matrix_basis = (Matrix.Translation(p + Vector((side * 0.03, 0, 0)) - piv) @ Matrix.Rotation(-side * ang, 4, 'Z')
                           @ Matrix((cols[0], cols[1], cols[2])).transposed().to_4x4())
    m = Mesh()
    for s in (1, -1):
        x = s * hull_half(DECK)
        m.cyl((x, L.DOOR_HINGE_Y, SPLIT_Z), (x, L.DOOR_HINGE_Y, 2.65), 0.2, 'charcoal', 16)
        m.cbox((s * (hull_half(DECK) - 0.25), BOW + 0.6, 2.75), (0.25, 0.3, 0.22), 'nav_green' if s > 0 else 'nav_red')
        m.cbox((s * (hull_half(DECK) - 0.3), BOW + 1.2, 2.2), (0.45, 1.3, 0.3), 'charcoal')
    for i in range(7):
        x = -RAMP_W / 2 + 0.45 + i * (RAMP_W - 0.9) / 6
        m.cyl((x - 0.22, BOW + 0.12, DECK - 0.05), (x + 0.22, BOW + 0.12, DECK - 0.05), 0.16, 'steel', 14)
    m.to_object('efk_bow_fittings', bevel=0.02)


def ramp_piece(mat_face):
    m = Mesh()
    hw, L = RAMP_W / 2, RAMP_SEC
    m.box(-hw, hw, -L, 0, -0.3, 0.0, 'green')
    m.box(-hw + 0.05, hw - 0.05, -L + 0.05, -0.05, -0.32, -0.29, mat_face)
    for i in range(int(L / 0.35)):
        y = -0.25 - i * 0.35
        m.box(-hw + 0.35, hw - 0.35, y - 0.05, y + 0.05, 0.0, 0.06, 'dark')
    for s in (1, -1):
        m.box(*sorted((s * hw, s * (hw - 0.3))), -L, 0, 0.0, 0.22, 'yellow')
    return m


def build_ramp(pose):
    """pose 'up': doors shut, ramp folded upright behind them. 'down': doors open, ramp laid on the quay."""
    for o in [o for o in bpy.data.objects if o.name.startswith('efk_ramp')]:
        bpy.data.objects.remove(o)
    down = pose == 'down'
    doors, a1, a2 = L.ramp_pose(1.0 if down else 0.0)
    a1, a2 = math.radians(a1), math.radians(a2)
    one = ramp_piece('hazard').to_object('efk_ramp_1', bevel=0.02)
    one.location, one.rotation_euler = (0, BOW, DECK), (a1, 0, 0)
    two = ramp_piece('hazard')
    hw = RAMP_W / 2
    two.solid([(-hw, -RAMP_SEC, -0.3), (hw, -RAMP_SEC, -0.3), (hw, -RAMP_SEC - 0.5, -0.1), (-hw, -RAMP_SEC - 0.5, -0.1),
               (-hw, -RAMP_SEC, 0), (hw, -RAMP_SEC, 0), (hw, -RAMP_SEC - 0.5, -0.08), (-hw, -RAMP_SEC - 0.5, -0.08)],
              [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], 'steel')
    for i in range(5):
        x = -hw + 0.6 + i * (RAMP_W - 1.2) / 4
        two.cyl((x - 0.2, 0, -0.15), (x + 0.2, 0, -0.15), 0.14, 'steel', 12)
    two = two.to_object('efk_ramp_2', bevel=0.02)
    two.parent = one
    two.location, two.rotation_euler = (0, -RAMP_SEC, 0), (a2, 0, 0)
    bpy.context.view_layer.update()
    r = Mesh()
    for s in (1, -1):
        base = Vector((s * 2.7, BOW + 2.6, DECK + 0.25))
        lug = one.matrix_world @ Vector((s * 2.7, -1.5, 0.15))
        mid = base.lerp(lug, 0.55)
        r.cyl(base, mid, 0.13, 'green', 14)
        r.cyl(mid - (lug - base).normalized() * 0.2, lug, 0.07, 'chrome', 12)
        r.cbox(base - Vector((0, 0, 0.15)), (0.4, 0.5, 0.2), 'charcoal')
    r.to_object('efk_ramp_rams')
    for o in bpy.data.objects:
        if o.name.startswith('efk_bowdoor_'):
            s = 1 if o.name.endswith('_l') else -1
            o.rotation_euler = (0, 0, math.radians(s * doors))


# --- Deck fittings ---------------------------------------------------------------------------------------------------
def build_deck_fittings():
    m = Mesh()
    z = DECK + 0.016
    for x in (-3.3, 3.3):                         # yellow lane lines and hatching at the ramp
        m.box(x - 0.06, x + 0.06, BOW + 0.4, 5.4, z, z + 0.004, 'yellow')
    for i in range(6):
        y = BOW + 0.4 + i * 0.32
        m.box(-3.3, 3.3, y, y + 0.12, z, z + 0.004, 'yellow')
    for x in (-4.3, -2.2, 2.2, 4.3):              # lashing pots on a grid
        y = -15.0
        while y < 5.0:
            m.cyl((x, y, DECK), (x, y, DECK + 0.03), 0.11, 'steel', 12)
            m.torus((x, y, DECK + 0.05), (0, 1, 0), 0.07, 0.016, 'steel', 12, 6)
            y += 2.0
    for x, y in ((4.25, -14.2), (-4.25, -14.2), (4.25, 4.6), (-4.25, 4.6), (3.5, 16.0), (-3.5, 16.0)):   # double bitts
        m.box(x - 0.2, x + 0.2, y - 0.55, y + 0.55, DECK, DECK + 0.08, 'charcoal')
        for dy in (-0.32, 0.32):
            m.cyl((x, y + dy, DECK), (x, y + dy, DECK + 0.6), 0.14, 'charcoal', 16)
            m.cyl((x, y + dy, DECK + 0.6), (x, y + dy, DECK + 0.66), 0.19, 'charcoal', 16)
    # Bulwark across the transom, carrying the boat's name.
    hw = hull_at(17.7)[0]
    m.box(-hw, hw, 17.5, 17.72, DECK - 0.05, 2.3, 'green')
    m.box(-hw - 0.06, hw + 0.06, 17.44, 17.78, 2.3, 2.38, 'charcoal')
    # Hanging tyre fenders down both sides of the waist.
    for side in (1, -1):
        y = -12.0
        while y < 15.0:
            hw = hull_at(y)[0]
            m.torus((side * (hw + 0.28), y, 0.95), (1, 0, 0), 0.5, 0.2, 'rubber', 20, 8)
            m.cyl((side * (hw + 0.28), y, 1.62), (side * (hw - 0.05), y, 2.45 if y < 5.5 else 2.25), 0.02, 'dark', 6)
            y += 2.4 if y < 5 else 2.0
    # Big rubber cylinder fender across the stern, chained to the transom.
    m.cyl((-3.6, STERN + 0.45, 1.05), (3.6, STERN + 0.45, 1.05), 0.48, 'rubber', 24)
    for x in (-2.4, 0, 2.4):
        m.torus((x, STERN + 0.45, 1.05), (1, 0, 0), 0.5, 0.03, 'dark', 20, 6)
    m.to_object('efk_deck_fittings', bevel=0.01)


# --- Superstructure --------------------------------------------------------------------------------------------------
def louvre(m, x, y0, y1, z0, z1, side):
    m.box(x - side * 0.02, x + side * 0.06, y0, y1, z0, z1, 'charcoal') if side > 0 else m.box(x - 0.06, x + 0.02, y0, y1, z0, z1, 'charcoal')
    z = z0 + 0.1
    while z < z1 - 0.08:
        m.beam((x + side * 0.08, y0 + 0.05, z), (x + side * 0.08, y1 - 0.05, z), 0.12, 0.025, 'dark', up=(side * 0.5, 0, 1))
        z += 0.11


def holed(m, x0, x1, y0, y1, z0, z1, hole, mat):
    """A slab with a rectangular hole (hx0, hx1, hy0, hy1) through it, for a stairwell."""
    hx0, hx1, hy0, hy1 = hole
    m.box(x0, x1, y0, hy0, z0, z1, mat)
    m.box(x0, x1, hy1, y1, z0, z1, mat)
    m.box(x0, hx0, hy0, hy1, z0, z1, mat)
    m.box(hx1, x1, hy0, hy1, z0, z1, mat)


def stairs(m, foot, top, width, mat='steel', tread='grate'):
    """An open steel stair straight along x or y: foot and top are the middles of its bottom and top edges (x, y, z).
    Its treads sit on the slope that make_kelpie_jbeam.py's collision ramp runs along, a little above it."""
    foot, top = Vector(foot), Vector(top)
    flat = Vector((top.x - foot.x, top.y - foot.y, 0))
    run, rise = flat.length, top.z - foot.z
    ahead = flat.normalized()
    side = Vector((-ahead.y, ahead.x, 0)) * (width / 2)
    n = max(2, round(rise / 0.19))
    for i in range(n):
        a = foot + ahead * (run * i / n)
        b = foot + ahead * (run * (i + 1) / n)
        z = foot.z + rise * (i + 1) / n
        lo, hi = a - side, b + side
        m.box(min(lo.x, hi.x), max(lo.x, hi.x), min(lo.y, hi.y), max(lo.y, hi.y), z - 0.05, z, tread)
        m.box(min(lo.x, hi.x), max(lo.x, hi.x), min(lo.y, hi.y), max(lo.y, hi.y), z - 0.06, z - 0.05, mat)
    for s in (1, -1):
        p0, p1 = foot + side * s * 1.04, top + side * s * 1.04
        m.beam(p0 + Vector((0, 0, 0.05)), p1 + Vector((0, 0, -0.1)), 0.06, 0.24, mat)          # stringer
        m.cyl(p0 + Vector((0, 0, 0.95)), p1 + Vector((0, 0, 0.95)), 0.025, 'yellow', 8)        # handrail
        for t in (0.15, 0.5, 0.85):
            p = p0.lerp(p1, t)
            m.cyl(p, p + Vector((0, 0, 0.95)), 0.02, 'yellow', 8)


def door(m, x, y, z, side, mat='charcoal'):
    """A steel door in a side wall (x = wall face), opening outward."""
    m.box(*sorted((x, x + side * 0.06)), y - 0.42, y + 0.42, z, z + 2.0, mat)
    m.box(*sorted((x + side * 0.06, x + side * 0.075)), y - 0.18, y + 0.18, z + 1.35, z + 1.8, 'darkglass')
    m.beam((x + side * 0.11, y + 0.28, z + 1.0), (x + side * 0.11, y + 0.28, z + 1.15), 0.04, 0.04, 'chrome')


def build_house():
    # Engine-room casing: four walls and a roof, the starboard wall its own object for the cutaway.
    t = 0.12
    xw = 4.3
    m = Mesh()
    # Open doorways, no doors (MadMerick, 29 Dec): one in the front wall onto the stair up, one in each side wall into the
    # engine room's side aisles. Their sizes are kelpie_layout.py's, which the walker's floors and walls share.
    fx, top = L.FRONT_DOOR_X, DECK + L.DOOR_H
    sa, sb = L.SIDE_DOOR_Y
    m.box(fx, xw, H1_Y0, H1_Y0 + t, DECK, H1_Z, 'green')
    m.box(-xw, -fx, H1_Y0, H1_Y0 + t, DECK, H1_Z, 'green')
    m.box(-fx, fx, H1_Y0, H1_Y0 + t, top, H1_Z, 'green')
    m.box(-xw, xw, H1_Y1 - t, H1_Y1, DECK, H1_Z, 'green')

    def side_wall(mesh, x0, x1):
        mesh.box(x0, x1, H1_Y0, sa, DECK, H1_Z, 'green')
        mesh.box(x0, x1, sa, sb, top, H1_Z, 'green')
        mesh.box(x0, x1, sb, H1_Y1, DECK, H1_Z, 'green')
    side_wall(m, xw - t, xw)
    louvre(m, xw, 9.0, 13.8, 2.0, 3.7, 1)
    hole = (-L.HOLE1[0], L.HOLE1[0], L.HOLE1[1], L.HOLE1[2])
    holed(m, -xw - 0.05, xw + 0.05, H1_Y0 - 0.05, H1_Y1 + 0.05, H1_Z - 0.04, H1_Z + 0.12, hole, 'charcoal')    # roof edge band
    # Charcoal frames round the doorways.
    for s in (1, -1):
        m.box(s * fx - 0.06, s * fx + 0.06, H1_Y0 - 0.04, H1_Y0 + t + 0.02, DECK, top, 'charcoal')
        for y in (sa, sb):
            m.box(*sorted((s * (xw + 0.04), s * (xw - t - 0.02))), y - 0.06, y + 0.06, DECK, top, 'charcoal')
        m.box(*sorted((s * (xw + 0.04), s * (xw - t - 0.02))), sa, sb, top, top + 0.1, 'charcoal')
    m.box(-fx, fx, H1_Y0 - 0.04, H1_Y0 + t + 0.02, top, top + 0.1, 'charcoal')
    # Windows either side of the front doorway, looking over the well deck.
    for x in (-2.6, -1.4, 1.4, 2.6):
        m.box(x - 0.42, x + 0.42, H1_Y0 - 0.04, H1_Y0, 2.5, 3.4, 'darkglass')
        m.box(x - 0.48, x + 0.48, H1_Y0 - 0.03, H1_Y0 + 0.01, 2.44, 3.46, 'charcoal')
    # Text across the front of the casing.
    m.to_object('efk_house1', bevel=0.025)
    r = Mesh()
    side_wall(r, -xw, -xw + t)
    louvre(r, -xw, 9.0, 13.8, 2.0, 3.7, -1)
    r.to_object('efk_house1_wall_r', bevel=0.025)
    # Roof of the casing becomes the boat deck, with a walkway round the crew house.
    d = Mesh()
    holed(d, -4.6, 4.6, 5.6, 15.8, H1_Z, H1_Z + 0.16, hole, 'roofgrey')
    # A rail round the stairwell, open at its aft end where stair one comes up.
    hx, hy0, hy1 = L.HOLE1
    d.rail([(hx + 0.05, hy1 - 0.2, H1_Z + 0.16), (hx + 0.05, hy0 - 0.05, H1_Z + 0.16), (-hx - 0.05, hy0 - 0.05, H1_Z + 0.16),
            (-hx - 0.05, hy1 - 0.2, H1_Z + 0.16)], 1.0, 'yellow', 1.4, 0.025)
    pts = [(4.55, 5.65), (4.55, 15.75), (-4.55, 15.75), (-4.55, 5.65)]
    d.rail([(x, y, H1_Z + 0.16) for x, y in pts + [pts[0]]], 1.05, 'white')
    for s in (1, -1):
        d.ladder(s * 4.55, 15.0, DECK, H1_Z + 1.0, 'steel', 0.5, along='y', lean=0)
        d.cbox((s * 4.35, 6.2, 3.85), (0.3, 0.3, 0.25), 'charcoal')      # floodlights over the well deck
        d.cbox((s * 4.35, 6.04, 3.85), (0.24, 0.02, 0.18), 'lamp_off')
    d.to_object('efk_boat_deck', bevel=0.02)

    # Crew deck house.
    # Walls round a room you can walk into, and a roof with stair two's well behind the wheelhouse.
    h = Mesh()
    z0, tw, dz = H1_Z + 0.16, 0.12, H1_Z + 0.16 + L.DOOR_H
    h.box(-3.6, 3.6, H2_Y0, H2_Y0 + tw, z0, H2_Z - 0.12, 'green')
    h.box(-3.6, 3.6, H2_Y1 - tw, H2_Y1, z0, H2_Z - 0.12, 'green')
    for s in (1, -1):
        x0, x1 = sorted((s * 3.6, s * (3.6 - tw)))
        h.box(x0, x1, H2_Y0, 12.08, z0, H2_Z - 0.12, 'green')                   # side doorways open at y 12.5
        h.box(x0, x1, 12.08, 12.92, dz, H2_Z - 0.12, 'green')
        h.box(x0, x1, 12.92, H2_Y1, z0, H2_Z - 0.12, 'green')
        li0, li1 = sorted((s * (3.6 - tw), s * (3.6 - tw - 0.02)))
        h.box(li0, li1, H2_Y0 + tw, 12.08, z0, H2_Z - 0.12, 'interior')
        h.box(li0, li1, 12.92, H2_Y1 - tw, z0, H2_Z - 0.12, 'interior')
    h.box(-3.48, 3.48, H2_Y0 + tw, H2_Y0 + tw + 0.02, z0, H2_Z - 0.12, 'interior')
    h.box(-3.48, 3.48, H2_Y1 - tw - 0.02, H2_Y1 - tw, z0, H2_Z - 0.12, 'interior')
    jx0, jx1, jy0, jy1 = L.HOLE2
    holed(h, -3.65, 3.65, H2_Y0 - 0.05, H2_Y1 + 0.05, H2_Z - 0.12, H2_Z, (jx0, jx1, jy0, jy1), 'charcoal')
    holed(h, -3.48, 3.48, H2_Y0 + tw, H2_Y1 - tw, H2_Z - 0.14, H2_Z - 0.12, (jx0, jx1, jy0, jy1), 'interior')   # ceiling
    for y in (8.6, 10.6):
        h.box(-0.5, 0.5, y - 0.15, y + 0.15, H2_Z - 0.16, H2_Z - 0.14, 'ceiling_light')
    # Stair two, across the back of the room up to the roof behind the wheelhouse, and the rails round its well and that roof.
    stairs(h, (jx0, (jy0 + jy1) / 2, H1_Z + 0.16), (jx1, (jy0 + jy1) / 2, H2_Z), jy1 - jy0 - 0.12)
    h.rail([(jx1 - 0.2, jy0 - 0.05, H2_Z), (jx0 - 0.05, jy0 - 0.05, H2_Z), (jx0 - 0.05, jy1 + 0.02, H2_Z)], 1.0, 'yellow', 1.4, 0.025)
    h.rail([(3.55, 11.85, H2_Z), (3.55, H2_Y1 - 0.05, H2_Z), (-3.55, H2_Y1 - 0.05, H2_Z), (-3.55, 11.85, H2_Z)], 1.0, 'white', 1.4, 0.025)
    for s in (1, -1):
        x = s * 3.6
        for y in (8.0, 9.4, 10.8):
            h.box(*sorted((x, x + s * 0.04)), y - 0.45, y + 0.45, 5.25, 6.15, 'darkglass')
        h.box(*sorted((s * 3.64, s * 3.46)), 12.02, 12.08, z0, dz, 'charcoal')                 # doorway frame
        h.box(*sorted((s * 3.64, s * 3.46)), 12.92, 12.98, z0, dz, 'charcoal')
        h.box(*sorted((s * 3.64, s * 3.46)), 12.02, 12.98, dz, dz + 0.08, 'charcoal')
        h.torus((x + s * 0.12, 12.0 - 0.9, 5.4), (1, 0, 0), 0.32, 0.07, ['green', 'letters'] * 4, 24, 8)   # lifebuoy
    for x in (-2.4, -0.8, 0.8, 2.4):
        h.box(x - 0.5, x + 0.5, H2_Y0 - 0.04, H2_Y0, 5.2, 6.1, 'darkglass')
    h.to_object('efk_house2', bevel=0.03)
    text('EF-5', 0.85, Vector((3.66, 9.4, 4.75)), FACE_LEFT, name='efk_txt_house_l')
    text('EF-5', 0.85, Vector((-3.66, 9.4, 4.75)), FACE_RIGHT, name='efk_txt_house_r')
    text('EARTH FREIGHT', 0.42, Vector((0, H2_Y0 - 0.02, 4.75)), FACE_FWD, name='efk_txt_house_f')
    # Life-raft canisters on cradles.
    lr = Mesh()
    for s in (1, -1):
        for y in (13.9, 15.0):
            lr.box(s * 3.9 - 0.4, s * 3.9 + 0.4, y - 0.35, y + 0.35, H1_Z + 0.16, H1_Z + 0.3, 'steel')
            lr.cyl((s * 3.9 - 0.45, y, H1_Z + 0.62), (s * 3.9 + 0.45, y, H1_Z + 0.62), 0.32, 'letters', 18)
            lr.torus((s * 3.9, y, H1_Z + 0.62), (1, 0, 0), 0.32, 0.03, 'green', 18, 6)
    lr.to_object('efk_liferafts', bevel=0.01)


def offset_ring(ring, d):
    """Moves a counter-clockwise (x, y) outline in by d (out if d is negative)."""
    n, out = len(ring), []
    for i in range(n):
        a, b, c = Vector(ring[i - 1]), Vector(ring[i]), Vector(ring[(i + 1) % n])
        e1, e2 = (b - a).normalized(), (c - b).normalized()
        n1, n2 = Vector((-e1.y, e1.x)), Vector((-e2.y, e2.x))
        k = (n1 + n2).normalized()
        out.append(b + k * d / max(0.4, k.dot(n1)))
    return out


def wheelhouse_rings():
    hx, y0, y1, c, cr = 4.0, 7.3, 11.8, 0.7, 0.45
    # The back doorway's sides are corners of their own, so the wall below the windows can leave it open.
    dx0, dx1 = L.BACK_DOOR_X
    bottom = [(hx - c, y0), (hx, y0 + c), (hx, y1 - cr), (hx - cr, y1), (dx1, y1), (dx0, y1), (-hx + cr, y1), (-hx, y1 - cr),
              (-hx, y0 + c), (-hx + c, y0)]
    # counter-clockwise seen from above: reverse if needed
    area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(bottom, bottom[1:] + bottom[:1]))
    if area < 0:
        bottom.reverse()
    top = offset_ring(bottom, -0.38)
    return [Vector(p) for p in bottom], top


def ring_at(bottom, top, z):
    t = (z - WH_Z0) / (WH_Z1 - WH_Z0)
    return [a.lerp(b, t) for a, b in zip(bottom, top)]


def doorway(bottom):
    """Which side of the wheelhouse ring is the back doorway."""
    dx0, dx1 = L.BACK_DOOR_X
    for i, p in enumerate(bottom):
        q = bottom[(i + 1) % len(bottom)]
        if abs(p.y - q.y) < 1e-6 and {round(p.x, 3), round(q.x, 3)} == {round(dx0, 3), round(dx1, 3)}:
            return i


def band(m, bottom, top, z0, z1, t, mat, skip=None):
    """A wall all round the wheelhouse between two heights, t thick, leaving out side skip."""
    o0, o1 = ring_at(bottom, top, z0), ring_at(bottom, top, z1)
    i0, i1 = offset_ring(o0, t), offset_ring(o1, t)
    n = len(o0)
    for i in range(n):
        if i == skip:
            continue
        j = (i + 1) % n
        v = [(*o0[i], z0), (*o0[j], z0), (*i0[j], z0), (*i0[i], z0), (*o1[i], z1), (*o1[j], z1), (*i1[j], z1), (*i1[i], z1)]
        m.solid(v, [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], mat)


def build_wheelhouse():
    bottom, top = wheelhouse_rings()
    GZ0, GZ1 = 7.55, 9.0
    m = Mesh()
    gap = doorway(bottom)
    band(m, bottom, top, WH_Z0, GZ0, 0.14, 'green', gap)
    band(m, bottom, top, GZ1, WH_Z1, 0.14, 'charcoal')
    lining = Mesh()
    band(lining, [Vector(p) for p in offset_ring(bottom, 0.14)], [Vector(p) for p in offset_ring(top, 0.14)], WH_Z0 + 0.04, GZ0, 0.03, 'interior', gap)
    lining.to_object('efk_wheelhouse_lining')
    # Window posts at every corner and between panes.
    lo, hi = ring_at(bottom, top, GZ0), ring_at(bottom, top, GZ1)
    n = len(lo)
    for i in range(n):
        j = (i + 1) % n
        seg = (lo[j] - lo[i]).length
        k = max(1, math.ceil(seg / 1.35))
        for q in range(k + (0 if True else 1)):
            a0, a1 = lo[i].lerp(lo[j], q / k), hi[i].lerp(hi[j], q / k)
            m.beam((*a0, GZ0), (*a1, GZ1), 0.11, 0.16, 'charcoal')
        # No glass in the frames (MadMerick, 29 Dec: open windows see better): the wheelhouse is open between its posts.
    # Roof with a sun visor all round, and a floor.
    roof = [(p.x, p.y) for p in offset_ring(ring_at(bottom, top, WH_ROOF), -0.35)]
    m.prism(roof, WH_Z1 - 0.02, WH_ROOF, 'roofgrey')
    m.prism([(p.x, p.y) for p in offset_ring(bottom, 0.1)], WH_Z0 - 0.05, WH_Z0 + 0.04, 'panel')
    # Ceiling inside.
    m.prism([(p.x, p.y) for p in offset_ring(ring_at(bottom, top, WH_Z1 - 0.1), 0.14)], WH_Z1 - 0.12, WH_Z1 - 0.02, 'interior')
    # Bridge-wing brackets under the overhang and nav lights on the wings.
    for s in (1, -1):
        m.beam((s * 3.6, 7.6, H2_Z - 0.6), (s * 3.95, 7.6, H2_Z), 0.12, 0.12, 'charcoal')
        m.beam((s * 3.6, 11.4, H2_Z - 0.6), (s * 3.95, 11.4, H2_Z), 0.12, 0.12, 'charcoal')
        m.cbox((s * 4.15, 8.6, 8.6), (0.12, 0.35, 0.2), 'nav_green' if s > 0 else 'nav_red')
    # Wipers on the front panes.
    for x in (-2.2, -0.7, 0.7, 2.2):
        y = 7.3 - 0.38 * (8.7 - WH_Z0) / (WH_Z1 - WH_Z0) - 0.03
        m.beam((x, y, 7.75), (x + 0.35, y - 0.06, 8.7), 0.02, 0.02, 'dark')
    m.to_object('efk_wheelhouse', bevel=0.025)
    # Rail round the roof.
    r = Mesh()
    rp = [Vector((p[0], p[1], WH_ROOF)) for p in offset_ring([Vector(q) for q in roof], 0.12)]
    r.rail(rp + [rp[0]], 0.9, 'white', 1.4, 0.025)
    r.to_object('efk_roof_rail')


def build_mast():
    m = Mesh()
    z = WH_ROOF
    # Tripod mast.
    top = Vector((0, 10.2, z + 4.6))
    for p in ((0.9, 11.0, z), (-0.9, 11.0, z), (0, 8.8, z)):
        m.cyl(p, top, 0.07, 'white', 10)
    m.cyl(top, top + Vector((0, 0, 1.6)), 0.05, 'white', 10)
    m.cyl((-1.6, 10.2, z + 3.2), (1.6, 10.2, z + 3.2), 0.05, 'white', 10)            # yard
    for s in (1, -1):
        m.cbox((s * 1.6, 10.2, z + 3.35), (0.14, 0.14, 0.2), 'lamp')
    m.cbox((0, 10.1, z + 6.25), (0.16, 0.16, 0.25), 'lamp')
    # The radar on its own pedestal at the front of the roof: inside the tripod its 2.8 m scanner swept through the legs
    # (MadMerick, 28 Dec). Here it turns clear of the front leg (1.7 m away at its height) and above the horns, the
    # searchlights, the dome and the rail.
    RY, RZ = 7.5, z + 1.3
    m.cyl((0, RY, z), (0, RY, RZ - 0.15), 0.09, 'white', 12)
    m.cyl((0, RY, RZ - 0.35), (0, RY, RZ - 0.1), 0.2, 'white', 16)
    # The scanner turns (efKelpieDrive.lua): its own object, its origin on its spindle.
    sc = Mesh()
    sc.beam((-1.4, RY, RZ + 0.1), (1.4, RY, RZ + 0.1), 0.2, 0.24, 'white')
    sc.beam((-1.36, RY - 0.12, RZ + 0.1), (1.36, RY - 0.12, RZ + 0.1), 0.03, 0.18, 'dark')
    sc.cyl((0, RY, RZ - 0.1), (0, RY, RZ - 0.02), 0.12, 'dark', 14)
    ob = sc.to_object('efk_radar', bevel=0.01)
    piv = Vector((0, RY, RZ - 0.02))
    for vv in ob.data.vertices:
        vv.co -= piv
    ob.location = piv
    m.cyl((-1.8, 8.2, z), (-1.8, 8.2, z + 0.45), 0.08, 'white', 10)
    m.cyl((-1.8, 8.2, z + 0.45), (-1.8, 8.2, z + 0.75), 0.42, 'white', 24)
    # Searchlights and horns on the front of the roof.
    for s in (1, -1):
        m.cyl((s * 2.8, 7.4, z), (s * 2.8, 7.4, z + 0.35), 0.05, 'steel', 8)
        m.cyl((s * 2.8, 7.55, z + 0.5), (s * 2.8, 7.15, z + 0.5), 0.2, 'charcoal', 18, 0.22)
        m.cyl((s * 2.8, 7.14, z + 0.5), (s * 2.8, 7.13, z + 0.5), 0.19, 'lamp_off', 18)
        m.cyl((s * 0.6, 8.0, z + 0.25), (s * 0.6, 7.3, z + 0.25), 0.04, 'chrome', 10, 0.12)
        # Whip aerials.
        m.cyl((s * 3.3, 11.3, z), (s * 3.3, 11.3, z + 3.2), 0.018, 'white', 6)
    # A floodlight bank on the mast over the deck.
    for x in (-0.5, 0.5):
        m.cbox((x, 9.65, z + 3.9), (0.4, 0.2, 0.3), 'charcoal')
        m.cbox((x, 9.54, z + 3.9), (0.32, 0.02, 0.22), 'lamp_off')
    m.to_object('efk_mast', bevel=0.008)


def stack_ring(z, extra=0.0):
    hx, hy, r = 0.62 + extra, 0.85 + extra, 0.45
    t = (z - H1_Z) / 7.0
    y = STACK_Y + t * 0.45
    pts = []
    for qx, qy, a0 in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
        for i in range(5):
            a = math.radians(a0 + i * 22.5)
            pts.append(((hx - r) * qx + r * math.cos(a), (hy - r) * qy + r * math.sin(a)))
    return [Vector((x, y + yy * (1 - 0.06 * t), z)) for x, yy in pts]


def build_stacks():
    for s in (1, -1):
        m = Mesh()
        x = s * STACK_X

        def rings(z0, z1, extra=0.0):
            return [[p + Vector((x, 0, 0)) for p in stack_ring(z, extra)] for z in (z0, z1)]
        m.loft(rings(H1_Z, 9.5), 'charcoal')
        m.loft(rings(9.5, 10.25, 0.015), 'green')
        m.loft(rings(10.25, 11.0), 'charcoal')
        m.loft(rings(10.95, 11.08, 0.05), 'dark')
        top_y = STACK_Y + (11.0 - H1_Z) / 7.0 * 0.45
        for dy in (-0.33, 0.33):                                  # twin exhaust pipes per engine
            m.cyl((x, top_y + dy, 10.6), (x, top_y + dy, 11.75), 0.2, 'steel', 20)
            m.cyl((x, top_y + dy, 11.74), (x, top_y + dy, 11.76), 0.17, 'soot', 20)
            m.cyl((x, top_y + dy + 0.02, 11.76), (x, top_y + dy + 0.3, 11.9), 0.19, 'dark', 20)   # rain flap
        for z in (6.0, 7.8):                                      # louvres and a ladder
            louvre(m, x + s * 0.62, 14.1, 15.0, z, z + 1.0, s)
        m.ladder(x, STACK_Y + 0.95, H1_Z + 0.16, 10.8, 'steel', 0.4, along='x')
        m.to_object(f'efk_stack_{s}', bevel=0.02)
        text('EF', 0.55, Vector((x + s * 0.64, STACK_Y + (9.87 - H1_Z) / 7 * 0.45, 9.87)), FACE_LEFT if s > 0 else FACE_RIGHT, name=f'efk_txt_stack_{s}')


def build_aft_deck():
    m = Mesh()
    y, zc = 16.65, DECK + 0.85
    # Towing winch: drum, flanges, wire, frames, motor.
    m.cyl((-1.25, y, zc), (1.25, y, zc), 0.38, 'dark', 24)
    m.cyl((-1.1, y, zc), (1.1, y, zc), 0.5, 'steel', 24)
    for x in (-1.3, 1.3):
        m.cyl((x - 0.05, y, zc), (x + 0.05, y, zc), 0.75, 'green', 28)
        m.solid([(x - 0.15, y - 0.7, DECK), (x + 0.15, y - 0.7, DECK), (x + 0.15, y + 0.7, DECK), (x - 0.15, y + 0.7, DECK),
                 (x - 0.15, y - 0.25, zc + 0.3), (x + 0.15, y - 0.25, zc + 0.3), (x + 0.15, y + 0.25, zc + 0.3), (x - 0.15, y + 0.25, zc + 0.3)],
                [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], 'green')
    m.cbox((1.95, y, zc - 0.2), (0.8, 0.9, 0.9), 'green')
    m.cyl((1.5, y, zc - 0.2), (1.35, y, zc), 0.25, 'charcoal', 16)
    # Tow wire led aft over a stern roller.
    m.cyl((-2.0, STERN - 0.3, DECK + 1.05), (2.0, STERN - 0.3, DECK + 1.05), 0.2, 'steel', 20)
    m.beam((0.2, y + 0.4, zc + 0.3), (0.2, STERN - 0.3, DECK + 1.25), 0.06, 0.06, 'dark')
    # Towing hook on a frame over the deck.
    for s in (1, -1):
        m.beam((s * 2.6, 15.6, DECK), (s * 2.6, 15.6, DECK + 2.3), 0.22, 0.22, 'green')
    m.beam((-2.6, 15.6, DECK + 2.3), (2.6, 15.6, DECK + 2.3), 0.25, 0.25, 'green')
    m.cyl((0, 15.6, DECK + 2.15), (0, 15.6, DECK + 1.75), 0.08, 'dark', 10)
    m.torus((0, 15.6, DECK + 1.55), (1, 0, 0), 0.18, 0.05, 'dark', 16, 8)
    m.to_object('efk_aft_deck', bevel=0.02)
    text('KELPIE', 0.62, Vector((0, 17.73, 1.9)), FACE_AFT, name='efk_txt_stern')
    text('EARTH FREIGHT  ·  PORT HAULAGE', 0.28, Vector((0, STERN + 0.005, 0.95)), FACE_AFT, name='efk_txt_stern2') if False else None


def build_thrusters():
    """Twin big water jets out of the transom, for the speed MadMerick wants (about 200 km/h in the game)."""
    m = Mesh()
    zc = -0.05                          # the nozzles' middle at the waterline: half in at rest, clear once under way
    for s in (1, -1):
        x = s * 2.3
        m.cyl((x, STERN - 0.3, zc), (x, STERN + 1.3, zc), 0.68, 'steel', 28, 0.5)          # jet housing
        # The steering nozzle and its reversing deflector turn with the helm (efKelpieDrive.lua): their own object,
        # its origin on the nozzle's pivot.
        j = Mesh()
        j.cyl((x, STERN + 1.3, zc), (x, STERN + 1.75, zc), 0.4, 'chrome', 24, 0.33)
        j.cyl((x, STERN + 1.74, zc), (x, STERN + 1.76, zc), 0.27, 'soot', 24)
        j.lathe((x, STERN + 1.55, zc), (0, 1, 0), [(0.48, 0.0), (0.6, 0.0), (0.6, 0.35), (0.48, 0.35)], 'green', 28)
        for k in (1, -1):
            j.beam((x + k * 0.42, STERN + 1.3, zc), (x + k * 0.6, STERN + 1.6, zc), 0.08, 0.18, 'green')
        for k in (1, -1):
            j.cyl((x, STERN + 1.28, zc + k * 0.38), (x, STERN + 1.32, zc + k * 0.38), 0.07, 'dark', 10)   # pivot pins
        ob = j.to_object('efk_jet_' + ('l' if s > 0 else 'r'), bevel=0.01)
        piv = Vector((x, STERN + 1.3, zc))
        for vv in ob.data.vertices:
            vv.co -= piv
        ob.location = piv
        m.cyl((x, STERN - 0.2, zc + 0.5), (x, STERN + 0.9, zc + 0.5), 0.12, 'steel', 12)   # top fairing
        for k in (1, -1):                                   # the steering rams, to the nozzle's pivot
            m.cyl((x + k * 0.5, STERN + 0.2, zc + 0.4), (x + k * 0.42, STERN + 1.25, zc + 0.12), 0.05, 'chrome', 10)
        # Intake grilles in the bottom ahead of the jets.
        zb = hull_at(15.0)[1]
        m.box(x - 0.55, x + 0.55, 13.2, 16.4, hull_at(16.4)[1] - 0.03, hull_at(13.2)[1] + 0.02, 'dark')
        for i in range(9):
            xx = x - 0.48 + i * 0.12
            m.box(xx - 0.02, xx + 0.02, 13.2, 16.4, hull_at(16.4)[1] - 0.06, hull_at(16.4)[1] - 0.02, 'steel')
    m.solid([(-0.12, 8.0, KEEL), (0.12, 8.0, KEEL), (0.12, 14.6, hull_at(14.6)[1]), (-0.12, 14.6, hull_at(14.6)[1]),
             (-0.08, 10.0, KEEL - 0.35), (0.08, 10.0, KEEL - 0.35), (0.08, 14.6, hull_at(14.6)[1] - 0.35), (-0.08, 14.6, hull_at(14.6)[1] - 0.35)],
            [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], 'hull')
    m.to_object('efk_thrusters', bevel=0.01)


def build_details():
    """Small things round the boat: a flag staff at the stern, mushroom vents on the roofs, fire hose boxes and
    extinguishers on the house, a horn and lights on the stacks' platform."""
    m = Mesh()
    fx, fy = 4.1, 17.35
    m.cyl((fx, fy, 2.38), (fx, fy, 5.6), 0.03, 'white', 8)
    m.cyl((fx, fy, 5.6), (fx, fy, 5.65), 0.05, 'chrome', 8)
    flag = [(fx, fy + 0.02, 5.55), (fx, fy + 1.3, 5.45), (fx, fy + 1.3, 4.75), (fx, fy + 0.02, 4.85)]
    m.solid([Vector(q) + Vector((dx, 0, 0)) for dx in (-0.006, 0.006) for q in flag],
            [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], 'green')
    band_ = [(fx, fy + 0.02, 5.25), (fx, fy + 1.3, 5.15), (fx, fy + 1.3, 5.02), (fx, fy + 0.02, 5.12)]
    m.solid([Vector(q) + Vector((dx, 0, 0)) for dx in (-0.009, 0.009) for q in band_],
            [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], 'white')
    # The two on the crew house roof sit in its back corners, clear of stair two's well and the back doorway.
    for x, y, zz in ((-3.6, 6.6, H1_Z + 0.12), (3.6, 6.6, H1_Z + 0.12), (-3.6, 14.9, H1_Z + 0.12), (3.15, 13.15, H2_Z),
                     (-3.15, 13.15, H2_Z)):
        m.cyl((x, y, zz), (x, y, zz + 0.45), 0.09, 'white', 12)
        m.lathe((x, y, zz + 0.45), (0, 0, 1), [(0.0, 0.0), (0.24, 0.0), (0.24, 0.04), (0.16, 0.16), (0.0, 0.2)], 'white', 18)
    for s in (1, -1):
        x = s * (L.H1_X + 0.01)
        m.box(*sorted((x, x + s * 0.18)), 12.0, 12.6, 1.6, 2.4, 'red')                      # fire hose box
        m.box(*sorted((x + s * 0.18, x + s * 0.19)), 12.05, 12.55, 1.65, 2.35, 'white')
        m.cyl((x + s * 0.12, 10.9, 1.5), (x + s * 0.12, 10.9, 2.05), 0.08, 'red', 12)      # extinguisher on a bracket
        m.box(*sorted((x, x + s * 0.05)), 10.82, 10.98, 1.7, 1.8, 'dark')
        m.cyl((s * 1.2, 14.3, H1_Z + 0.12), (s * 1.2, 14.3, H1_Z + 0.5), 0.04, 'steel', 8)   # air horns
        m.cyl((s * 1.2, 14.3, H1_Z + 0.55), (s * 1.2, 13.7, H1_Z + 0.55), 0.04, 'chrome', 10, 0.12)
    m.to_object('efk_details', bevel=0.008)


def build_finish_details():
    """Subtle plate joints, service runs and working-deck labels, kept clear of doors and routes."""
    seam = Mesh()
    # Fine welded panel joints on the green topsides. They follow the hull flare and stop at both paint breaks.
    for side in (-1, 1):
        for y in (-14.5, -11.5, -8.5, -5.5, -2.5, 0.5, 3.5, 6.5, 9.5, 12.5, 15.0):
            lo, hi = 0.83, 1.98
            x0 = side * (hull_at(y)[0] - FLARE * (DECK - lo) / (DECK - KEEL) + 0.012)
            x1 = side * (hull_at(y)[0] - FLARE * (DECK - hi) / (DECK - KEEL) + 0.012)
            seam.cyl((x0, y, lo), (x1, y, hi), 0.012, 'seam', 6)
        # Continuous, restrained weld lines along the sheer-side plating.
        for z in (0.86, 1.96):
            for a, b in zip(range(-16, 17, 2), range(-14, 19, 2)):
                if b > 17:
                    continue
                xa = side * (hull_at(a)[0] - FLARE * (DECK - z) / (DECK - KEEL) + 0.014)
                xb = side * (hull_at(b)[0] - FLARE * (DECK - z) / (DECK - KEEL) + 0.014)
                seam.cyl((xa, a, z), (xb, b, z), 0.009, 'seam', 6)
    seam.to_object('efk_hull_plate_seams')

    gear = Mesh()
    # Three protected conduits follow the engine casing's outer shoulders, above the side doorways.
    # Small clamps make the run read as serviceable shipboard wiring at close range.
    for side in (-1, 1):
        x = side * (L.H1_X + 0.085)
        for z, mat, radius in ((3.83, 'dark', 0.035), (3.94, 'steel', 0.025), (4.05, 'hose', 0.022)):
            gear.cyl((x, 8.05, z), (x, 13.72, z), radius, mat, 8)
        for y in (8.2, 9.2, 10.2, 11.2, 12.2, 13.2):
            gear.box(x - 0.035, x + 0.035, y - 0.05, y + 0.05, 3.78, 4.1, 'charcoal')
        # Small service access plates with four corner fasteners, away from the louvres and openings.
        for y in (8.45, 13.35):
            gear.box(*sorted((side * 4.315, side * 4.34)), y - 0.28, y + 0.28, 1.45, 1.82, 'green')
            for yy in (y - 0.21, y + 0.21):
                for z in (1.52, 1.75):
                    gear.cyl((side * 4.35, yy, z), (side * 4.38, yy, z), 0.025, 'steel', 8)

    # Add fairlead rollers and segmented cable grooves to the aft towing winch.
    wy, wz = 16.65, DECK + 0.85
    for x in (-1.0, -0.72, -0.44, -0.16, 0.12, 0.4, 0.68, 0.96):
        gear.torus((x, wy, wz), (1, 0, 0), 0.505, 0.014, 'dark', 12, 6)
    for x in (-2.1, 2.1):
        gear.cyl((x, 16.05, DECK + 0.12), (x, 16.05, DECK + 0.72), 0.12, 'steel', 12)
        gear.cyl((x - 0.2, 16.05, DECK + 0.72), (x + 0.2, 16.05, DECK + 0.72), 0.11, 'dark', 12)
    # Restrained green-deck stencils communicate vehicle loading lanes and working zones.
    for side in (-1, 1):
        text('KEEP CLEAR', 0.24, Vector((side * 3.72, 10.0, DECK + 0.025)), FACE_UP, mat='letters', extrude=0.002,
             name=f'efk_txt_keepclear_{side}', shear=0)
        text('TOW LINE', 0.22, Vector((side * 2.85, 14.2, H1_Z + 0.19)), FACE_UP, mat='yellow', extrude=0.002,
             name=f'efk_txt_towline_{side}', shear=0)
    gear.to_object('efk_service_details', bevel=0.004)


def build_hull_text():
    for s, cols in ((1, FACE_LEFT), (-1, FACE_RIGHT)):
        x = s * (HW + 0.012)
        text('EARTH FREIGHT', 0.72, Vector((x, -5.0, 2.02)), cols, name=f'efk_txt_side_{s}')
        # Draught marks at bow and stern.
        for y in (-12.5, 16.5):
            for i, z in enumerate((-0.4, 0.0, 0.4, 0.8)):
                hw = hull_at(y)[0] - FLARE * (DECK - z) / (DECK - KEEL)
                text(str(10 + 4 * i), 0.18, Vector((s * (hw + 0.012), y, z)), cols, name=f'efk_draught_{s}_{y}_{i}', shear=0)


# --- Engine room -----------------------------------------------------------------------------------------------------
def build_engine_room():
    m = Mesh()
    m.box(-4.18, 4.18, H1_Y0 + 0.12, H1_Y1 - 0.12, DECK + 0.02, DECK + 0.08, 'grate')
    for s in (1, -1):
        x = s * 1.7
        y0, y1, zb = 7.6, 12.4, DECK + 0.08
        m.box(x - 0.55, x + 0.55, y0 - 0.1, y1 + 0.1, zb, zb + 0.25, 'charcoal')          # bed
        m.box(x - 0.45, x + 0.45, y0, y1, zb + 0.25, zb + 0.75, 'engine')                  # sump
        m.box(x - 0.65, x + 0.65, y0, y1, zb + 0.75, zb + 1.45, 'engine')                  # crankcase
        for b in (1, -1):
            for i in range(7):
                yy = y0 + 0.15 + i * (y1 - y0 - 0.3) / 6
                m.box(*sorted((x + b * 0.65, x + b * 0.71)), yy - 0.04, yy + 0.04, zb + 0.75, zb + 1.45, 'engine')
            for i in range(6):
                yy = y0 + 0.5 + i * (y1 - y0 - 1.0) / 5
                m.box(*sorted((x + b * 0.65, x + b * 0.69)), yy - 0.2, yy + 0.2, zb + 0.9, zb + 1.3, 'steel')
                m.cyl((x + b * 0.69, yy, zb + 1.1), (x + b * 0.72, yy, zb + 1.1), 0.05, 'chrome', 10)
            m.cyl((x + b * 0.8, y0 + 0.1, zb + 1.5), (x + b * 0.8, y1 - 0.1, zb + 1.5), 0.025, 'yellow', 8)     # fuel rail
            m.cyl((x + b * 0.74, y0 + 0.1, zb + 0.6), (x + b * 0.74, y1 - 0.1, zb + 0.6), 0.03, 'red', 8)
        for b in (1, -1):                                                                  # cylinder banks in a V
            rot = Matrix.Rotation(math.radians(-b * 32), 3, 'Y')
            c = Vector((x + b * 0.42, (y0 + y1) / 2, zb + 1.75))
            m.cbox(c, (0.55, y1 - y0 - 0.2, 0.7), 'engine', rot)
            for i in range(6):                                                             # rocker covers, Earth Freight green
                yy = y0 + 0.45 + i * (y1 - y0 - 0.9) / 5
                cc = Vector((x + b * 0.6, yy, zb + 2.08))
                m.cbox(cc, (0.42, 0.62, 0.16), 'green', rot)
                m.cyl(cc + rot @ Vector((0, 0, 0.08)), cc + rot @ Vector((0, 0, 0.14)), 0.05, 'chrome', 8)
            m.cyl((x + b * 0.95, y0 + 0.2, zb + 1.6), (x + b * 0.95, y1 - 0.2, zb + 1.6), 0.09, 'steel', 12)   # exhaust manifold
        m.cyl((x, y1 + 0.1, zb + 1.0), (x, y1 + 0.35, zb + 1.0), 0.85, 'engine', 28)     # flywheel housing
        m.box(x - 0.55, x + 0.55, y1 + 0.35, y1 + 1.4, zb, zb + 1.5, 'green')            # reduction gearbox
        m.cyl((x, y1 + 1.4, zb + 0.5), (x, H1_Y1 - 0.15, zb + 0.5), 0.12, 'chrome', 14)  # shaft aft to the thruster
        for b in (1, -1):                                                                  # turbochargers at the front
            t = Vector((x + b * 0.45, y0 - 0.35, zb + 2.2))
            m.cyl(t - Vector((0, 0.25, 0)), t + Vector((0, 0.25, 0)), 0.28, 'steel', 20)
            m.cyl(t + Vector((0, -0.3, 0)), t + Vector((0, -0.5, 0)), 0.2, 'chrome', 16)
        m.box(x - 0.5, x + 0.5, y0 - 0.35, y0 - 0.05, zb + 0.6, zb + 1.5, 'steel')        # intercooler
        # Lagged exhaust up through the roof into the stack.
        a = Vector((x, y0 - 0.35, zb + 2.55))
        b2 = Vector((x, y0 - 0.35, H1_Z - 0.35))
        c = Vector((s * STACK_X, STACK_Y, H1_Z - 0.35))
        m.cyl(a, b2, 0.22, 'letters', 16)
        m.cyl(b2, c, 0.22, 'letters', 16)
        m.cyl(c, c + Vector((0, 0, 0.6)), 0.22, 'letters', 16)
        # Catwalk rail beside each engine.
        m.rail([(x + s * 1.05, y0 - 0.6, zb), (x + s * 1.05, y1 + 1.4, zb)], 0.95, 'yellow', 1.3, 0.025)
    # Switchboard, extinguishers, pipe runs, ceiling lights.
    m.box(3.6, 4.15, 13.4, 15.2, DECK + 0.08, 3.4, 'roofgrey')         # aft, clear of the side doorway
    for i in range(6):
        m.cbox((3.58, 13.6 + i * 0.3, 2.9), (0.03, 0.12, 0.12), 'nav_green' if i % 3 else 'nav_red')
    # Stair one: in at the front doorway, up between the engines into the crew house (MadMerick, 29 Dec).
    hx, hy0, hy1 = L.HOLE1
    stairs(m, (0, L.STAIR1_FOOT, DECK + 0.08), (0, hy1, H1_Z + 0.16), 2 * hx - 0.12)
    for y in (8.6, 13.0):
        m.cyl((3.95, y, DECK + 0.08), (3.95, y, DECK + 0.75), 0.13, 'red', 16)
    for z, mat in ((3.6, 'red'), (3.75, 'yellow'), (3.9, 'steel')):
        m.cyl((3.9, 6.4, z), (3.9, 15.0, z), 0.06, mat, 10)
    for y in (8.0, 10.5, 13.0):
        for x in (-1.7, 1.7):
            m.box(x - 0.8, x + 0.8, y - 0.08, y + 0.08, H1_Z - 0.08, H1_Z - 0.03, 'ceiling_light')
    m.to_object('efk_engine_room', bevel=0.012)


# --- Wheelhouse inside -----------------------------------------------------------------------------------------------
TEX_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'mod', 'earth_freight', 'vehicles', 'ef_kelpie', 'textures')


def image_material(key, path):
    """A lit screen showing a picture from kelpie_screens.py."""
    m = bpy.data.materials.new('efk_' + key)
    nodes, links, p = _nodes(m)
    tex = nodes.new('ShaderNodeTexImage')
    tex.image = bpy.data.images.load(os.path.abspath(path))
    links.new(tex.outputs['Color'], p.inputs['Base Color'])
    links.new(tex.outputs['Color'], p.inputs['Emission Color'])
    p.inputs['Emission Strength'].default_value = 1.4
    p.inputs['Roughness'].default_value = 0.15
    MATS[key] = m


def screen(name, corners, key, uvs=((1, 0), (0, 0), (0, 1), (1, 1))):
    """A screen's picture on a flat quad: corners bottom-left, bottom-right, top-right, top-left as seen from in front.
    The console's screens are seen from aft, so their pictures are mirrored; uvs straight for words, which must read."""
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(c) for c in corners], [], [(0, 1, 2, 3)])
    uv = me.uv_layers.new(name='UVMap')
    for loop, c in zip(me.polygons[0].loop_indices, uvs):
        uv.data[loop].uv = c
    me.materials.append(MATS[key])
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def gauge(m, c, normal, r, mat_face='letters'):
    """A round dial on a panel: rim, face and needle, facing along normal."""
    n = Vector(normal).normalized()
    c = Vector(c)
    m.cyl(c, c + n * 0.025, r + 0.012, 'chrome', 20)
    m.cyl(c + n * 0.025, c + n * 0.028, r, mat_face, 20)
    side = n.cross(Vector((0, 0, 1)))
    side = side.normalized() if side.length > 1e-6 else Vector((1, 0, 0))
    up = side.cross(n).normalized()
    tip = c + n * 0.031 + (side * 0.5 + up * 0.6).normalized() * r * 0.8
    m.beam(c + n * 0.031, tip, 0.006, 0.003, 'red', n)


def chair(m, x, y, z, joystick):
    """A helm chair on a column, with armrests; joystick puts the jets' stick on the right arm."""
    for a in range(5):
        q = math.radians(a * 72 + 18)
        m.beam((x, y, z + 0.04), (x + math.cos(q) * 0.33, y + math.sin(q) * 0.33, z + 0.02), 0.05, 0.04, 'dark')
    m.cyl((x, y, z), (x, y, z + 0.06), 0.09, 'dark', 12)
    m.cyl((x, y, z + 0.06), (x, y, z + 0.5), 0.045, 'chrome', 12)
    m.cyl((x, y, z + 0.5), (x, y, z + 0.56), 0.12, 'dark', 14)
    m.cbox((x, y, z + 0.62), (0.56, 0.54, 0.12), 'fabric')
    m.cbox((x, y + 0.02, z + 0.69), (0.5, 0.46, 0.04), 'fabric')
    back = Matrix.Rotation(math.radians(-10), 3, 'X')
    m.cbox((x, y + 0.3, z + 1.02), (0.52, 0.11, 0.62), 'fabric', back)
    m.cbox((x, y + 0.36, z + 1.44), (0.3, 0.1, 0.18), 'fabric', back)                 # headrest
    m.beam((x, y + 0.32, z + 1.3), (x, y + 0.35, z + 1.37), 0.03, 0.03, 'chrome')
    for s in (1, -1):
        m.beam((x + s * 0.32, y + 0.2, z + 0.66), (x + s * 0.32, y + 0.2, z + 0.86), 0.04, 0.04, 'dark')
        m.cbox((x + s * 0.32, y - 0.02, z + 0.88), (0.1, 0.5, 0.06), 'fabric')
        m.cbox((x + s * 0.32, y - 0.24, z + 0.92), (0.12, 0.14, 0.05), 'panel')           # control pod
        if joystick and s < 0:
            m.cyl((x + s * 0.32, y - 0.24, z + 0.945), (x + s * 0.32, y - 0.26, z + 1.04), 0.012, 'chrome', 8)
            m.cyl((x + s * 0.32, y - 0.26, z + 1.04), (x + s * 0.32, y - 0.265, z + 1.1), 0.022, 'rubber', 10)
        else:
            for k in range(3):
                m.cyl((x + s * 0.32 - 0.03 + k * 0.03, y - 0.24, z + 0.945), (x + s * 0.32 - 0.03 + k * 0.03, y - 0.24, z + 0.955), 0.01,
                      ('nav_green', 'lamp', 'red')[k], 8)


def build_bridge():
    """The wheelhouse inside: a sloped console with four screens and dials, the helm pedestal with the jet levers and a
    small wheel, two chairs, an overhead panel, side consoles, blinds, the chart table and the back door."""
    m = Mesh()
    z = WH_Z0 + 0.04
    X0, X1 = -3.1, 3.1
    # Console: a cabinet with a sloped instrument face and a shelf along the glass.
    m.box(X0, X1, 7.5, 8.18, z, z + 0.72, 'panel')
    m.box(X0, X1, 8.12, 8.19, z, z + 0.1, 'dark')                                       # kick strip
    for x in (-2.4, -1.2, 1.2, 2.4):                                                    # cupboard doors and handles
        m.box(x - 0.5, x + 0.5, 8.18, 8.19, z + 0.14, z + 0.66, 'interior')
        m.box(x + 0.38, x + 0.42, 8.19, 8.21, z + 0.32, z + 0.48, 'chrome')
    B, F = Vector((0, 8.2, z + 0.72)), Vector((0, 7.62, z + 1.05))                      # bottom and top of the slope
    along = (F - B).normalized()
    normal = Vector((0, -along.z, along.y)) * -1
    if normal.z < 0:
        normal = -normal
    m.solid([(X0, B.y, B.z), (X1, B.y, B.z), (X1, F.y, F.z), (X0, F.y, F.z),
             (X0, B.y, z + 0.7), (X1, B.y, z + 0.7), (X1, F.y, z + 0.7), (X0, F.y, z + 0.7)],
            [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], 'panel')
    m.box(X0, X1, 7.48, 7.64, z + 1.03, z + 1.08, 'panel')                              # shelf
    m.box(X0, X1, 7.47, 7.49, z + 1.03, z + 1.11, 'dark')                               # lip at the glass
    m.cyl((X0, 8.22, z + 0.72), (X1, 8.22, z + 0.72), 0.035, 'rubber', 12)             # padded edge
    L_ = (F - B).length

    def on_slope(x, t, lift=0.0):
        p = B + along * (t * L_) + normal * lift
        return Vector((x, p.y, p.z))
    screens = ((-2.35, 'screen_chart'), (-1.25, 'screen_radar'), (1.25, 'screen_conning'), (2.35, 'screen_engines'))
    for i, (x, key) in enumerate(screens):
        hw = 0.46
        a, b = on_slope(x - hw - 0.04, 0.2, 0.0), on_slope(x + hw + 0.04, 0.94, 0.0)
        # The bezel: a dark frame standing a little proud of the slope.
        for (x0, x1, t0, t1) in ((x - hw - 0.04, x + hw + 0.04, 0.2, 0.26), (x - hw - 0.04, x + hw + 0.04, 0.88, 0.94),
                                 (x - hw - 0.04, x - hw, 0.2, 0.94), (x + hw, x + hw + 0.04, 0.2, 0.94)):
            p0, p1 = on_slope(x0, t0), on_slope(x1, t1)
            m.solid([on_slope(x0, t0), on_slope(x1, t0), on_slope(x1, t1), on_slope(x0, t1),
                     on_slope(x0, t0, 0.025), on_slope(x1, t0, 0.025), on_slope(x1, t1, 0.025), on_slope(x0, t1, 0.025)],
                    [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], 'dark')
        m.solid([on_slope(x - hw, 0.26), on_slope(x + hw, 0.26), on_slope(x + hw, 0.88), on_slope(x - hw, 0.88),
                 on_slope(x - hw, 0.26, 0.012), on_slope(x + hw, 0.26, 0.012), on_slope(x + hw, 0.88, 0.012), on_slope(x - hw, 0.88, 0.012)],
                [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], 'darkglass')
        screen(f'efk_screen_{i}', [on_slope(x - hw + 0.01, 0.27, 0.014), on_slope(x + hw - 0.01, 0.27, 0.014),
                                    on_slope(x + hw - 0.01, 0.87, 0.014), on_slope(x - hw + 0.01, 0.87, 0.014)], key)
        for k in range(6):                                                              # soft keys under each screen
            m.cbox(on_slope(x - 0.3 + k * 0.12, 0.12, 0.008), (0.07, 0.035, 0.016), 'dark')
    # The middle of the console: three dials, a row of switches and push buttons.
    for k, x in enumerate((-0.38, 0.0, 0.38)):
        gauge(m, on_slope(x, 0.62, 0.0), normal, 0.11)
    for k in range(9):
        x = -0.48 + k * 0.12
        p = on_slope(x, 0.18, 0.0)
        m.cbox(p, (0.05, 0.05, 0.02), 'dark')
        m.cyl(p, p + normal * 0.045 + along * 0.015, 0.006, 'chrome', 6)                 # toggle
        m.cyl(on_slope(x, 0.32, 0.0), on_slope(x, 0.32, 0.014), 0.018, ('nav_green', 'lamp', 'red', 'nav_green')[k % 4], 10)
    # The compass in its binnacle on the shelf, and a pair of VHF handsets in clips.
    m.lathe((0, 7.56, z + 1.08), (0, 0, 1), [(0.0, 0.0), (0.13, 0.0), (0.13, 0.05), (0.1, 0.09), (0.0, 0.1)], 'dark', 24)
    m.lathe((0, 7.56, z + 1.18), (0, 0, 1), [(0.0, 0.0), (0.095, 0.0), (0.085, 0.05), (0.05, 0.085), (0.0, 0.095)], 'glass', 24)
    for x in (-3.0, 2.85):
        m.cbox((x, 7.57, z + 1.15), (0.08, 0.06, 0.16), 'dark')
        m.cbox((x + 0.02, 7.6, z + 1.15), (0.045, 0.04, 0.2), 'charcoal')
    # The helm pedestal: two T-handled jet levers in a slotted quadrant (port red, starboard green), an emergency stop,
    # a small screen and the wheel on a raked column.
    m.box(-0.5, 0.5, 8.4, 8.95, z, z + 0.78, 'panel')
    m.solid([(-0.5, 8.4, z + 0.78), (0.5, 8.4, z + 0.78), (0.5, 8.95, z + 0.78), (-0.5, 8.95, z + 0.78),
             (-0.5, 8.4, z + 0.98), (0.5, 8.4, z + 0.98), (0.5, 8.95, z + 0.84), (-0.5, 8.95, z + 0.84)],
            [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], 'panel')
    top = lambda x, y: Vector((x, y, z + 0.98 + (y - 8.4) * (0.84 - 0.98) / 0.55))
    for s, knob in ((1, 'red'), (-1, 'nav_green')):
        x = s * 0.25
        m.cbox(top(x, 8.72) + Vector((0, 0, 0.005)), (0.05, 0.36, 0.012), 'dark')         # slot
        base = top(x, 8.66)
        tip = base + Vector((0, -0.12, 0.26))
        m.beam(base, tip, 0.03, 0.03, 'chrome')
        m.cyl(tip + Vector((-0.07, 0, 0)), tip + Vector((0.07, 0, 0)), 0.022, knob, 12)
    m.cyl(top(0.0, 8.86), top(0.0, 8.86) + Vector((0, 0, 0.03)), 0.04, 'yellow', 14)
    m.cyl(top(0.0, 8.86) + Vector((0, 0, 0.03)), top(0.0, 8.86) + Vector((0, 0, 0.06)), 0.035, 'red', 14)
    screen('efk_screen_4', [top(-0.14, 8.6) + Vector((0, 0, 0.004)), top(0.14, 8.6) + Vector((0, 0, 0.004)),
                            top(0.14, 8.45) + Vector((0, 0, 0.004)), top(-0.14, 8.45) + Vector((0, 0, 0.004))], 'screen_alarms')
    col0, col1 = Vector((0, 8.42, z + 0.7)), Vector((0, 8.3, z + 1.18))
    m.cyl(col0, col1, 0.045, 'dark', 12)
    m.torus(col1, (0, -0.35, 1), 0.2, 0.02, 'rubber', 28, 8)                              # the wheel, with spokes
    m.cyl(col1 - Vector((0, -0.35, 1)).normalized() * 0.01, col1 + Vector((0, -0.35, 1)).normalized() * 0.04, 0.045, 'chrome', 14)
    ax = Vector((0, -0.35, 1)).normalized()
    s1 = ax.cross(Vector((1, 0, 0))).normalized()
    s2 = ax.cross(s1).normalized()
    for k in range(3):
        q = math.radians(90 + k * 120)
        m.beam(col1, col1 + (s1 * math.cos(q) + s2 * math.sin(q)) * 0.19, 0.02, 0.012, 'chrome', ax)
    chair(m, 0.0, 9.85, z, True)
    chair(m, 1.75, 9.6, z, False)
    # Side consoles under the side windows, each with a radio stack and a grab rail.
    for s in (1, -1):
        x0, x1 = sorted((s * 3.3, s * 3.78))
        m.box(x0, x1, 8.5, 10.7, z, z + 0.82, 'panel')
        m.box(x0 - 0.01, x1 + 0.01, 8.48, 10.72, z + 0.82, z + 0.86, 'dark')
        for k in range(3):
            y = 8.8 + k * 0.6
            m.cbox((s * 3.55, y, z + 0.93), (0.36, 0.42, 0.14), 'dark')
            m.cbox((s * 3.55 - s * 0.181, y, z + 0.93), (0.004, 0.3, 0.06), 'screen_glow')
            for j in range(3):
                m.cyl((s * 3.55 - s * 0.18, y - 0.14 + j * 0.05, z + 0.9), (s * 3.55 - s * 0.2, y - 0.14 + j * 0.05, z + 0.9), 0.012, 'chrome', 8)
        m.cyl((s * 3.25, 8.6, z + 1.0), (s * 3.25, 10.6, z + 1.0), 0.018, 'chrome', 8)
        for y in (8.6, 10.6):
            m.cyl((s * 3.25, y, z + 0.86), (s * 3.25, y, z + 1.0), 0.015, 'chrome', 8)
    # Overhead: a panel tilted down at the helm with the alarm screen, two radios and the wiper switches, and a grab rail.
    tilt = Matrix.Rotation(math.radians(35), 3, 'X')      # its face down and aft, to the helm
    oc = Vector((0, 7.95, WH_Z1 - 0.3))
    m.cbox(oc, (2.4, 0.42, 0.06), 'panel', tilt)
    face = tilt @ Vector((0, 0, -1))
    ax_y = tilt @ Vector((0, 1, 0))
    for x in (-0.85, 0.85):
        m.cbox(oc + Vector((x, 0, 0)) + face * 0.06, (0.5, 0.26, 0.08), 'dark', tilt)
        m.cbox(oc + Vector((x - 0.08, 0, 0)) + face * 0.101 + ax_y * 0.04, (0.22, 0.07, 0.004), 'screen_glow', tilt)
        for j in range(3):
            p = oc + Vector((x + 0.08 + j * 0.06, 0, 0)) + face * 0.1 - ax_y * 0.05
            m.cyl(p, p + face * 0.02, 0.014, 'chrome', 8)
    # The controls card (kelpie_screens.py's keys), right over the helm (MadMerick, 28 Dec: "i need to see keys/instructions
    # in the cockpit"). Seen from the chair, looking forward and up: its bottom edge is the forward one (-ax_y), and the
    # driver's left is +x. Corners bottom-left, bottom-right, top-right, top-left as the driver sees them, words the right way.
    cs = [oc + Vector((x, 0, 0)) + face * 0.032 + ax_y * y for x, y in ((0.56, -0.175), (-0.56, -0.175), (-0.56, 0.175), (0.56, 0.175))]
    screen('efk_screen_5', cs, 'screen_keys', ((0, 0), (1, 0), (1, 1), (0, 1)))
    for k in range(10):
        p = oc + Vector((-1.1 + k * 0.05 + (0 if k < 5 else 1.7), 0, 0)) + face * 0.035 - ax_y * 0.12
        m.cyl(p, p + face * 0.03 + ax_y * 0.01, 0.005, 'chrome', 6)
    # The grab rail sits aft of the card and high, out of the line from the chair to it.
    m.cyl((-1.5, 8.8, WH_Z1 - 0.22), (1.5, 8.8, WH_Z1 - 0.22), 0.018, 'chrome', 8)
    for x in (-1.5, 1.5):
        m.cyl((x, 8.8, WH_Z1 - 0.22), (x, 8.8, WH_Z1 - 0.12), 0.015, 'chrome', 8)
    # Roller blinds rolled up along the top of the front windows, out of the driver's view.
    m.box(-3.3, 3.3, 6.96, 7.1, 8.86, 8.98, 'panel')
    # Floor: a ribbed rubber mat in front of the console.
    m.box(-2.9, 2.9, 8.25, 10.4, z, z + 0.012, 'rubber')
    for k in range(20):
        y = 8.32 + k * 0.105
        m.box(-2.85, 2.85, y, y + 0.03, z + 0.012, z + 0.02, 'dark')
    # Chart table with a chart and an angle lamp, a fire extinguisher, and the back doorway.
    m.box(-3.5, -2.0, 10.75, 11.55, z, z + 0.92, 'wood')
    m.box(-3.4, -2.1, 10.85, 11.45, z + 0.92, z + 0.925, 'letters')
    m.cyl((-2.2, 11.4, z + 0.92), (-2.25, 11.3, z + 1.3), 0.012, 'chrome', 8)
    m.cyl((-2.25, 11.3, z + 1.3), (-2.45, 11.1, z + 1.35), 0.012, 'chrome', 8)
    m.cyl((-2.45, 11.1, z + 1.35), (-2.48, 11.06, z + 1.26), 0.06, 'dark', 12, 0.03)
    m.cyl((-1.2, 11.62, z + 0.25), (-1.2, 11.62, z + 0.75), 0.075, 'red', 14)
    m.cyl((-1.2, 11.62, z + 0.25 + 0.5), (-1.2, 11.62, z + 0.82), 0.03, 'dark', 8)
    # The back doorway is open (MadMerick, 29 Dec): a charcoal frame round it, out onto the roof where stair two comes up.
    dx0, dx1 = L.BACK_DOOR_X
    for x in (dx0, dx1):
        m.box(x - 0.05, x + 0.05, 11.6, 11.85, z, z + L.DOOR_H, 'charcoal')
    m.to_object('efk_bridge', bevel=0.006)
    li = Mesh()
    for y in (9.0, 10.6):
        li.box(-0.7, 0.7, y - 0.2, y + 0.2, WH_Z1 - 0.14, WH_Z1 - 0.12, 'ceiling_light')
    li.to_object('efk_bridge_light')


# --- A stand-in truck, only for the pictures -------------------------------------------------------------------------
def build_truck(y_front, facing=-1):
    """A generic conventional tractor with a container chassis, cab towards the bow. Not part of the boat."""
    m = Mesh()
    z0 = DECK + 0.015

    def Y(d):
        return y_front - facing * d
    wr = 0.52
    for d, xs in ((1.35, (1.02,)), (5.25, (0.85, 1.17)), (6.6, (0.85, 1.17)), (15.6, (0.85, 1.17)), (16.9, (0.85, 1.17))):
        for s in (1, -1):
            for x in xs:
                c = Vector((s * x, Y(d), z0 + wr))
                m.cyl(c - Vector((0.14, 0, 0)), c + Vector((0.14, 0, 0)), wr, 'rubber', 24)
                m.cyl(c + Vector((s * 0.141 - 0.0, 0, 0)), c + Vector((s * 0.15, 0, 0)), 0.32, 'chrome', 20)
    # Frame, bumper, hood, cab, sleeper.
    for s in (1, -1):
        m.box(s * 0.45 - 0.06, s * 0.45 + 0.06, *sorted((Y(0.3), Y(7.4))), z0 + 0.75, z0 + 1.0, 'dark')
    m.box(-1.25, 1.25, *sorted((Y(0.0), Y(0.3))), z0 + 0.5, z0 + 0.85, 'chrome')
    hood = Mesh()
    m.box(-1.05, 1.05, *sorted((Y(0.25), Y(2.5))), z0 + 0.85, z0 + 2.05, 'truckpaint')
    m.box(-0.75, 0.75, *sorted((Y(0.2), Y(0.26))), z0 + 0.95, z0 + 1.95, 'chrome')     # grille
    for s in (1, -1):
        m.box(s * 0.9 - 0.12, s * 0.9 + 0.12, *sorted((Y(0.18), Y(0.26))), z0 + 1.3, z0 + 1.5, 'lamp_off')
        m.solid([(s * 1.05, Y(0.6), z0 + 1.0), (s * 1.3, Y(0.6), z0 + 0.6), (s * 1.3, Y(2.0), z0 + 0.6), (s * 1.05, Y(2.0), z0 + 1.0),
                 (s * 1.05, Y(0.6), z0 + 1.2), (s * 1.3, Y(0.6), z0 + 0.95), (s * 1.3, Y(2.0), z0 + 0.95), (s * 1.05, Y(2.0), z0 + 1.2)],
                [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], 'truckpaint')   # fenders
        m.cyl((s * 1.15, Y(2.7), z0 + 0.75), (s * 1.15, Y(4.0), z0 + 0.75), 0.3, 'chrome', 18)                     # fuel tanks
        m.cyl((s * 1.2, Y(4.15), z0 + 1.0), (s * 1.2, Y(4.15), z0 + 4.1), 0.09, 'chrome', 12)                      # stacks
        m.box(s * 1.28 - 0.05, s * 1.28 + 0.05, *sorted((Y(2.55), Y(2.75))), z0 + 2.2, z0 + 2.8, 'chrome')         # mirrors
    m.box(-1.2, 1.2, *sorted((Y(2.5), Y(4.0))), z0 + 1.0, z0 + 3.0, 'truckpaint')
    m.box(-1.2, 1.2, *sorted((Y(4.0), Y(5.6))), z0 + 1.0, z0 + 3.35, 'truckpaint')
    m.box(-1.1, 1.1, *sorted((Y(2.48), Y(2.52))), z0 + 2.15, z0 + 2.85, 'cab_glass')                           # windscreen
    for s in (1, -1):
        m.box(s * 1.2 - 0.02, s * 1.2 + 0.02, *sorted((Y(2.7), Y(3.7))), z0 + 2.1, z0 + 2.8, 'cab_glass')
    m.box(-0.5, 0.5, *sorted((Y(5.6), Y(6.9))), z0 + 1.0, z0 + 1.15, 'dark')                                     # fifth wheel
    # Container chassis and a 40 ft box.
    for s in (1, -1):
        m.box(s * 0.5 - 0.08, s * 0.5 + 0.08, *sorted((Y(5.9), Y(17.9))), z0 + 1.15, z0 + 1.45, 'dark')
    for d in (6.0, 17.8):
        m.box(-1.22, 1.22, *sorted((Y(d - 0.1), Y(d + 0.1))), z0 + 1.2, z0 + 1.45, 'dark')
    m.to_object('efk_truck', bevel=0.03)
    c = Mesh()
    c.box(-1.22, 1.22, *sorted((Y(5.8), Y(17.99))), z0 + 1.45, z0 + 4.05, 'container')
    c.to_object('efk_truck_box', bevel=0.02)
    text('EARTH FREIGHT', 0.55, Vector((-1.235, Y(11.9), z0 + 2.9)), FACE_RIGHT, name='efk_truck_txt_r')
    text('EARTH FREIGHT', 0.55, Vector((1.235, Y(11.9), z0 + 2.9)), FACE_LEFT, name='efk_truck_txt_l')


# --- Surroundings ----------------------------------------------------------------------------------------------------
def build_world():
    scene = bpy.context.scene
    world = bpy.data.worlds.new('sky')
    world.use_nodes = True
    nodes, links = world.node_tree.nodes, world.node_tree.links
    sky = nodes.new('ShaderNodeTexSky')
    sky.sun_elevation, sky.sun_rotation, sky.sun_disc = math.radians(30), math.radians(130), False
    links.new(sky.outputs['Color'], nodes['Background'].inputs['Color'])
    nodes['Background'].inputs['Strength'].default_value = 0.2
    scene.world = world
    sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN'))
    sun.data.energy, sun.data.angle = 3.6, 0.025
    sun.rotation_euler = (math.radians(55), 0, math.radians(40))
    scene.collection.objects.link(sun)

    def plane(name, size, z, mat, c=(0, 0)):
        me = bpy.data.meshes.new(name)
        x0, y0 = c
        me.from_pydata([(x0 - size, y0 - size, z), (x0 + size, y0 - size, z), (x0 + size, y0 + size, z), (x0 - size, y0 + size, z)], [], [(0, 1, 2, 3)])
        me.materials.append(MATS[mat])
        ob = bpy.data.objects.new(name, me)
        scene.collection.objects.link(ob)
        return ob
    plane('env_water', 3000, 0.0, 'water')
    # Distant hills behind, low and hazy.
    me = bpy.data.meshes.new('hills')
    verts, faces, nx, ny = [], [], 400, 60
    for j in range(ny + 1):
        for i in range(nx + 1):
            x = -2400 + 4800 * i / nx
            y = 1100 + 900 * j / ny
            h = (math.sin(x * 0.004) * 0.5 + math.sin(x * 0.011 + 1.3) * 0.3 + math.sin(x * 0.023 + 0.4) * 0.2 + 0.6) * 140 * min(1, j / 4)
            h *= 1 + 0.2 * math.sin(y * 0.006 + x * 0.002)
            h += (math.sin(x * 0.07 + y * 0.05) * math.sin(x * 0.031 - y * 0.09)) * 9 * min(1, j / 3)
            verts.append((x, y, h - 5))
    for j in range(ny):
        for i in range(nx):
            a = j * (nx + 1) + i
            faces.append((a, a + 1, a + nx + 2, a + nx + 1))
    me.from_pydata(verts, [], faces)
    for p in me.polygons:
        p.use_smooth = True
    me.materials.append(MATS['land'])
    ob = bpy.data.objects.new('env_hills', me)
    scene.collection.objects.link(ob)
    # Quay for the loading picture.
    q = Mesh()
    q.box(-40, 40, -90, QUAY_Y, -3.0, 1.0, 'concrete')
    q.box(-40, 40, QUAY_Y - 0.1, QUAY_Y + 0.1, 0.1, 1.05, 'rubber')
    for x in (-12, 12, 24, -24):
        q.cyl((x, QUAY_Y - 0.8, 1.0), (x, QUAY_Y - 0.8, 1.6), 0.25, 'charcoal', 16)
        q.cyl((x, QUAY_Y - 0.8, 1.6), (x, QUAY_Y - 0.8, 1.7), 0.35, 'charcoal', 16)
    for i, (x, y, col) in enumerate(((-20, -40, 'green'), (-20, -40, 'container'), (-17.5, -40, 'charcoal'), (20, -45, 'container'), (22.5, -45, 'green'))):
        q.box(x - 1.22, x + 1.22, y - 6.1, y + 6.1, 1.0 + (2.6 if i == 1 else 0), 3.6 + (2.6 if i == 1 else 0), 'white' if col == 'container' else col)
    q.box(-40, 40, -90, QUAY_Y, 1.0, 1.02, 'concrete')
    for x in (-3.4, 3.4):
        q.box(x - 0.07, x + 0.07, -60, QUAY_Y - 0.2, 1.0, 1.025, 'yellow')
    q.to_object('env_quay', bevel=0.02)
    # Dry dock.
    d = Mesh()
    d.box(-30, 30, -60, 60, -4.6, -3.6, 'concrete')
    for y in [-15 + i * 2.5 for i in range(11)]:
        for x in (-3.4, 0, 3.4):
            zb = hull_at(y)[1]
            d.box(x - 0.45, x + 0.45, y - 0.6, y + 0.6, -3.6, zb - 0.06, 'concrete')
            d.box(x - 0.45, x + 0.45, y - 0.6, y + 0.6, zb - 0.06, zb, 'wood')
    for s in (1, -1):
        d.box(s * 26, s * 27, -60, 60, -4.6, 3.0, 'concrete')
    d.to_object('env_dock')
    return sun


# --- Pictures --------------------------------------------------------------------------------------------------------
SHOTS = {
    # name: camera, target, lens, ramp angle, scene, sun heading, exposure
    'kelpie-hero': ((-24, -40, 4.5), (0, -5, 3.2), 36, 'up', 'sea', 40, 0),
    'kelpie-loading': ((21, -47, 12), (0, -10, 2.5), 32, 'down', 'quay', 40, 0),
    'kelpie-stern': ((22, 36, 8.5), (0, 8, 5.0), 36, 'up', 'sea', 150, 0),
    'kelpie-profile': ((-66, -0.8, 4.5), (0, -0.8, 3.2), 50, 'up', 'sea', 40, 0),
    'kelpie-top': ((0.0, -1.5, 82), (0, -1.49, 0), 50, 'up', 'sea', 40, 0.4),
    'kelpie-drydock': ((-17, 34, -2.6), (0, 9, 1.6), 24, 'up', 'dock', 150, 0.3),
    'kelpie-engines': ((-10.5, 18.5, 3.5), (0.6, 10.0, 2.2), 24, 'up', 'cutaway', 150, 0.4),
    'kelpie-bridge': ((1.2, 10.6, 8.95), (-0.2, -14, 1.6), 15, 'up', 'sea', 40, 0.6),
}


def setup_render(draft):
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    try:
        prefs = bpy.context.preferences.addons['cycles'].preferences
        for kind in ('OPTIX', 'CUDA'):
            try:
                prefs.compute_device_type = kind
                break
            except TypeError:
                continue
        prefs.get_devices()
        for d in prefs.devices:
            d.use = True
        scene.cycles.device = 'GPU'
    except Exception as e:
        print('GPU not used:', e)
    scene.cycles.samples = 24 if draft else 160
    # Some packaged headless Blender builds omit OpenImageDenoise. Draft preview
    # renders still work there without denoising; final renders keep it enabled.
    scene.cycles.use_denoising = bool(not draft and bpy.app.build_options.openimagedenoise)
    scene.cycles.max_bounces = 8
    scene.render.resolution_x, scene.render.resolution_y = (960, 540) if draft else (1920, 1080)
    scene.view_settings.view_transform = 'AgX'


def render(out_dir, names, draft, sun):
    scene = bpy.context.scene
    setup_render(draft)
    cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam'))
    cam.data.clip_start, cam.data.clip_end = 0.03, 6000
    scene.collection.objects.link(cam)
    scene.camera = cam
    fill = bpy.data.objects.new('fill', bpy.data.lights.new('fill', 'AREA'))
    fill.data.energy, fill.data.size = 900, 4
    fill.location = (-8.0, 10.4, 3.6)
    fill.rotation_euler = (0, math.radians(-90), 0)
    scene.collection.objects.link(fill)
    for name in names:
        place, target, lens, ramp, where, heading, exposure = SHOTS[name]
        build_ramp(ramp)
        for o in bpy.data.objects:
            if o.name == 'env_water':
                o.hide_render = where == 'dock'
            elif o.name == 'env_quay':
                o.hide_render = where != 'quay'
            elif o.name == 'env_dock':
                o.hide_render = where != 'dock'
            elif o.name == 'env_hills':
                o.hide_render = where in ('dock',)
            elif o.name in ('efk_house1_wall_r', 'efk_bulwark_r_aft'):
                o.hide_render = where == 'cutaway'
            elif o.name.startswith('efk_truck'):
                o.hide_render = where == 'dock'
        fill.hide_render = where != 'cutaway'
        sun.rotation_euler[2] = math.radians(heading)
        cam.location, cam.data.lens = place, lens
        cam.rotation_euler = (Vector(target) - Vector(place)).to_track_quat('-Z', 'Y').to_euler()
        if name == 'kelpie-top':
            cam.rotation_euler = (0, 0, math.radians(90))
        scene.view_settings.exposure = exposure
        scene.view_settings.look = 'AgX - Medium High Contrast'
        scene.render.filepath = os.path.join(out_dir, name + '.png')
        bpy.ops.render.render(write_still=True)


def build(game=False):
    """The whole boat. game = for the game's model: no truck, and no engine room, which nobody can see in there."""
    global FONT, GAME
    GAME = game
    for f in ('C:/Windows/Fonts/ariblk.ttf', 'C:/Windows/Fonts/arialbd.ttf'):
        if os.path.exists(f):
            FONT = bpy.data.fonts.load(f)
            break
    make_materials()
    build_hull()
    build_bow()
    build_deck_fittings()
    build_house()
    build_wheelhouse()
    build_mast()
    build_stacks()
    build_aft_deck()
    # No jets on the transom (MadMerick, 29 Dec: "the boat looks better without them"): it drives as before.
    build_hull_text()
    build_details()
    build_finish_details()
    build_bridge()
    build_engine_room()                # in the game too, now players walk in (MadMerick, 29 Dec), with stair one
    if not game:
        build_truck(-15.6)


# --- The game's model --------------------------------------------------------------------------------------------------
# What the game draws, by mesh (make_kelpie_jbeam.py hangs each on its nodes). The bow doors and the two ramp pieces turn,
# so each is its own mesh with its origin on its hinge; everything else rides on the frame.
MOVING = ('efk_bowdoor_l', 'efk_bowdoor_r', 'efk_ramp_1', 'efk_ramp_2', 'efk_radar')
# The concept paints the hull by height in one material. The game's materials are one colour each, so the hull is cut at
# those heights and each band gets its own: red antifouling below the waterline, a charcoal boot-top, ferry-green topsides and
# a charcoal sheer band on the bulwark tops.
BANDS = (-0.05, 0.72, 2.18)
def _select(obs, active=None):
    bpy.ops.object.select_all(action='DESELECT')
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = active or obs[0]


def _paint_bands(ob):
    """Cuts a hull-painted object at BANDS and gives each band its game material."""
    names = [m.name for m in ob.data.materials]
    if not any(n in ('efk_hull', 'efk_hullbow') for n in names):
        return
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    shift = ob.matrix_world.translation.z
    for z in BANDS:
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(0, 0, z - shift), plane_no=(0, 0, 1))
    for band in ('efk_hull_red', 'efk_hull_boot', 'efk_hull_green', 'efk_hull_sheer'):
        if band not in bpy.data.materials:
            bpy.data.materials.new(band)
        ob.data.materials.append(bpy.data.materials[band])
    index = {m.name: i for i, m in enumerate(ob.data.materials)}
    for f in bm.faces:
        own = names[f.material_index] if f.material_index < len(names) else ''
        if own not in ('efk_hull', 'efk_hullbow'):
            continue
        z = f.calc_center_median().z + shift
        band = ('efk_hull_red' if z < BANDS[0] else 'efk_hull_boot' if z < BANDS[1] else
                'efk_hull_green' if z < BANDS[2] or own == 'efk_hullbow' else 'efk_hull_sheer')
        f.material_index = index[band]
    bm.to_mesh(ob.data)
    bm.free()


def game_model():
    """Turns the built boat into the game's meshes: efk_body, efk_glass and the MOVING parts, shut."""
    build_ramp('up')
    for o in [o for o in bpy.data.objects if o.name == 'efk_ramp_rams']:
        bpy.data.objects.remove(o)       # the rams do not follow the ramp yet: left out of this first version
    # Letters become meshes, kept with what carries them.
    for o in [o for o in bpy.data.objects if o.type == 'FONT']:
        _select([o])
        bpy.ops.object.convert(target='MESH')
    # The second ramp piece by itself, its origin on the hinge between the pieces.
    one, two = bpy.data.objects['efk_ramp_1'], bpy.data.objects['efk_ramp_2']
    world = two.matrix_world.copy()
    two.parent = None
    two.matrix_world = world
    for o in bpy.data.objects:
        if o.type != 'MESH':
            continue
        _select([o])
        bpy.ops.object.modifier_apply(modifier='bevel') if o.modifiers.get('bevel') else None
        _paint_bands(o)
    # Every moving part: rotation baked in, origin left on its hinge. Their letters are joined to them.
    for name in MOVING:
        ob = bpy.data.objects[name]
        kids = [k for k in bpy.data.objects if k.parent == ob]
        for k in kids:
            w = k.matrix_world.copy()
            k.parent = None
            k.matrix_world = w
        if kids:
            _select(kids + [ob], ob)
            bpy.ops.object.join()
        _select([ob])
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    # Glass apart from the rest, so the game can sort it.
    rest = []
    for o in bpy.data.objects:
        if o.type != 'MESH' or o.name in MOVING or o.name.startswith('env_'):
            continue
        rest.append(o)
    for o in rest:
        _select([o])
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    heavy = []
    for o in rest:
        o.data.calc_loop_triangles()
        heavy.append((len(o.data.loop_triangles), o.name))
    print('heaviest:', sorted(heavy)[-12:])
    body = rest[0]
    _select(rest, body)
    bpy.ops.object.join()
    body.name = body.data.name = 'efk_body'
    _select([body])
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='DESELECT')
    bpy.ops.object.mode_set(mode='OBJECT')
    see = {i for i, m in enumerate(body.data.materials) if m and m.name in ('efk_glass',)}
    for p in body.data.polygons:
        p.select = p.material_index in see
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.separate(type='SELECTED')
    bpy.ops.object.mode_set(mode='OBJECT')
    for o in bpy.data.objects:
        if o.type == 'MESH' and o.name.startswith('efk_body.'):
            o.name = o.data.name = 'efk_glass'
    # The panes are thin solids, so each has a face towards the inside as well as the outside.
    for o in list(bpy.data.objects):
        if o.type != 'MESH' or not (o.name in MOVING or o.name in ('efk_body', 'efk_glass')):
            bpy.data.objects.remove(o)
    # Unused material slots go, so every material written has an entry in main.materials.json.
    for o in bpy.data.objects:
        _select([o])
        bpy.ops.object.material_slot_remove_unused()
    total = 0
    for o in bpy.data.objects:
        o.data.calc_loop_triangles()
        total += len(o.data.loop_triangles)
        print(f'{o.name:20} {len(o.data.loop_triangles):8} triangles  {sorted(m.name for m in o.data.materials)}')
    print(f'{"total":20} {total:8} triangles')


def export_dae(path):
    import re
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.wm.collada_export(filepath=path, apply_modifiers=True, triangulate=True, use_object_instantiation=False,
                              export_global_forward_selection='Y', export_global_up_selection='Z')
    # A tenth of a millimetre is plenty: shorter numbers halve the file.
    with open(path, encoding='utf-8') as f:
        text_ = f.read()
    text_ = re.sub(r'(<float_array[^>]*>)([^<]*)', lambda a: a[1] + ' '.join(f'{round(float(n), 4):g}' for n in a[2].split()), text_)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text_)
    # The exporter copies the screens' pictures beside the model; the game reads them from textures/.
    for name in os.listdir(os.path.dirname(path)):
        if name.startswith('efk_screen_') and name.endswith('.png'):
            os.remove(os.path.join(os.path.dirname(path), name))


if __name__ == '__main__':
    args = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    if args and args[0] == 'export':
        build(game=True)
        game_model()
        export_dae(os.path.abspath(args[1]))
        sys.exit(0)
    if args and args[0] == 'blend':
        build()
        build_world()
        build_ramp('up')
        bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args[1]))
        sys.exit(0)
    out = args[0] if args else os.path.join(os.path.dirname(os.path.abspath(__file__)), 'renders')
    os.makedirs(out, exist_ok=True)
    draft = 'draft' in args
    names = [a for a in args[1:] if a in SHOTS] or list(SHOTS)
    build()
    sun = build_world()
    build_ramp('up')
    render(out, names, draft, sun)
