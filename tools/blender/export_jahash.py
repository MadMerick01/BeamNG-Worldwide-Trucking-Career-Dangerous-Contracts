#!/usr/bin/env python3
"""Turns MadMerick's EF-3 Jahash model into the one the game loads, and takes pictures of it.

    blender -b -P tools/blender/export_jahash.py -- ef_jahash.dae [picture_dir [draft] [shot ...]]

It opens 'EF-3 Jahash.blend' (made by build_jahash.py), joins its hundreds of pieces into the meshes that
make_jahash_jbeam.py hangs on the frame, cuts the flaps, ailerons, elevator and rudders free at
their hinges and the wings' outer parts at TIP_X, puts in the dash (jahash_dash.py), and leaves out the demo pallet and
the studio. The .blend is not changed. Pictures get plain boxes in place of the game's own.
"""
import math
import os
import re
import sys
from pathlib import Path

import bpy  # before bmesh, which comes with it
import bmesh
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import jahash_dash as dash  # noqa: E402
import jahash_details as details  # noqa: E402
import jahash_layout as L  # noqa: E402
import jahash_skin as skin  # noqa: E402
from jahash_materials import FROM_BLEND, MATERIALS  # noqa: E402

BLEND = Path(__file__).resolve().parent / 'EF-3 Jahash.blend'
DIALS = Path(__file__).resolve().parents[2] / 'mod/earth_freight/vehicles/ef_jahash/textures/efj_dials.color.png'
SHARP = math.radians(35)     # details keep an edge where their faces meet at more than this
OUTLINE = 0.02            # the thin rods that draw the flaps' edges are no thicker than this; real gaps replace them


# The game does not draw a face from behind, and Blender's own pictures hide that. These flat pieces must face away from
# the aircraft's middle, the lining must face into the cabin, and glass is seen from both sides.
FLAT = ('Marking', 'Saddle', 'Tail stripe', 'Fin badge', 'Jahash')
GLASS = ('Windshield', 'Side glazing')
INNER = {'graphite': 'inner'}            # dark parts away from the outside paint wear plain worn metal


def base(ob):
    return re.sub(r'\.\d+$', '', ob.name)


SHAPES = {}                 # each piece's finished mesh, with its bevels: made once, because asking the scene each time is slow


class Pile:
    """Pieces on their way to becoming one mesh."""
    def __init__(self, name):
        self.name, self.bm, self.mats = name, bmesh.new(), []

    def slot(self, material):
        if material not in self.mats:
            self.mats.append(material)
        return self.mats.index(material)

    def add(self, ob, cut=(), swap=None):
        """Adds a piece in world space. cut = planes (point, normal): only what is on each normal's side is kept."""
        me = SHAPES[ob.name].copy()
        me.transform(ob.matrix_world)
        if ob.matrix_world.determinant() < 0:
            me.flip_normals()
        names = [m.name for m in me.materials] or ['Graphite']
        bm = bmesh.new()
        bm.from_mesh(me)
        bpy.data.meshes.remove(me)
        for point, normal in cut:
            geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
            got = bmesh.ops.bisect_plane(bm, geom=geom, plane_co=point, plane_no=normal, clear_inner=True)
            edges = [e for e in got['geom_cut'] if isinstance(e, bmesh.types.BMEdge)]
            if edges and ob.type == 'MESH' and len(bm.faces) > 1:
                made = bmesh.ops.holes_fill(bm, edges=edges, sides=0)['faces']
                for f in made:
                    f.smooth = False
        if base(ob) == 'Lining':
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
        elif base(ob) in FLAT:
            bm.normal_update()
            bmesh.ops.reverse_faces(bm, faces=[f for f in bm.faces if f.normal.x * f.calc_center_median().x < 0])
        elif base(ob) in GLASS:
            both = bmesh.ops.duplicate(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:])['geom']
            bmesh.ops.reverse_faces(bm, faces=[f for f in both if isinstance(f, bmesh.types.BMFace)])
        if base(ob) in ('Lining', 'Aft monocoque', 'Saddle'):
            details.cut_windows(bm)
        where = [self.slot((swap or {}).get(FROM_BLEND[n], FROM_BLEND[n])) for n in names]
        for f in bm.faces:
            f.material_index = where[min(f.material_index, len(where) - 1)]
        out = bpy.data.meshes.new('part')
        bm.to_mesh(out)
        bm.free()
        self.bm.from_mesh(out)
        bpy.data.meshes.remove(out)

    def take(self, m):
        """Adds a Mesh of details, whose materials are ours or the Waler helpers' names for them."""
        vs = [self.bm.verts.new(v) for v in m.verts]
        for f, key in zip(m.faces, m.mats):
            face = self.bm.faces.new([vs[i] for i in f])
            face.material_index = self.slot(key if key in MATERIALS else dash.SAME[key])
            face.smooth = True
            face.normal_update()
        for e in {e for v in vs for e in v.link_edges}:
            e.smooth = e.calc_face_angle(4) < SHARP

    def to_object(self, origin=(0, 0, 0)):
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for key in self.mats:
            me.materials.append(bpy.data.materials[MATERIALS[key][0]])
        while me.uv_layers:             # lettering brings its own
            me.uv_layers.remove(me.uv_layers[0])
        layer, kind = me.uv_layers.new(name='UVMap').data, skin.kind_of(self.name)
        for p in me.polygons:
            for i in p.loop_indices:
                layer[i].uv = skin.uv(self.mats[p.material_index], kind, me.vertices[me.loops[i].vertex_index].co, p.normal)
        me.transform(Matrix.Translation(-Vector(origin)))
        ob = bpy.data.objects.new(self.name, me)
        ob.location = origin
        bpy.context.scene.collection.objects.link(ob)
        return ob


def make_materials():
    for name, rgb, rough, metal, alpha, glow in MATERIALS.values():
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        p = m.node_tree.nodes['Principled BSDF'].inputs
        p['Base Color'].default_value = (*rgb, 1)
        p['Roughness'].default_value, p['Metallic'].default_value, p['Alpha'].default_value = rough, metal, alpha
        if glow:
            p['Emission Color'].default_value, p['Emission Strength'].default_value = (*rgb, 1), glow


def build():
    bpy.ops.wm.open_mainfile(filepath=str(BLEND), use_scripts=False)
    scene = bpy.context.scene
    scene.frame_set(1)
    bpy.context.view_layer.update()
    groups = {c.name[:2]: [o for o in c.objects if o.type in ('MESH', 'FONT')] for c in scene.collection.children}
    old = list(scene.collection.children)
    graph = bpy.context.evaluated_depsgraph_get()
    SHAPES.update({o.name: bpy.data.meshes.new_from_object(o.evaluated_get(graph), depsgraph=graph) for g in groups.values() for o in g})
    make_materials()
    dash.use_our_materials()
    piles = {}
    lining, rings = None, {}

    def pile(name):
        return piles.setdefault(name, Pile(name))

    for ob in groups['01']:
        middle = sum((ob.matrix_world @ Vector(c) for c in ob.bound_box), Vector()) / 8
        if base(ob) in ('Flush rivet', 'Tube') and details.in_window(middle):
            continue                    # a rivet or a seam where a window goes
        if base(ob) in ('Aft monocoque', 'Lining', 'Turbo cowling'):
            v = [q.co.copy() for q in ob.data.vertices]
            rings[base(ob)] = [v[i:i + 28] for i in range(0, len(v), 28)]
        if base(ob) == 'Turbo cowling':
            lining = dash.open_cowling(ob)
            SHAPES[ob.name] = ob.data
        pile('efj_glass' if base(ob) in GLASS else 'efj_body').add(ob, swap={'alloy': 'strut'} if base(ob) == 'Turbo cowling' else None)
    ahead, behind = Vector((0, -1, 0)), Vector((0, 1, 0))
    wing_line, tail_line = Vector((0, L.WING_HINGE_Y, 0)), Vector((0, L.TAIL_HINGE_Y, 0))
    for ob in groups['02']:
        kind, middle = base(ob), sum((ob.matrix_world @ Vector(c) for c in ob.bound_box), Vector()) / 8
        side, s = ('l', 1) if middle.x > 0 else ('r', -1)
        if kind == 'High wing':
            out = Vector((s, 0, 0))
            pile('efj_wing_' + side).add(ob, [(wing_line, ahead), (out * L.TIP_X, -out)])
            pile('efj_tip_' + side).add(ob, [(wing_line, ahead), (out * L.TIP_X, out)])

            def strip(name, a, b):
                pile(name).add(ob, [(wing_line, behind), (out * a, out), (out * b, -out)])
            strip('efj_wing_' + side, 0.0, L.FLAP_X[0] - 0.01)
            strip('efj_flap_' + side, *L.FLAP_X)
            strip('efj_aileron_' + side, *L.AILERON_X)
            strip('efj_tip_' + side, L.AILERON_X[1] + 0.01, 7.05)
        elif kind == 'Tube' and min(ob.dimensions) < OUTLINE:
            continue
        elif kind == 'Horizontal stabiliser':
            pile('efj_tail').add(ob, [(tail_line, ahead)])
            out = Vector((s, 0, 0))
            pile('efj_elevator').add(ob, [(tail_line + Vector((0, 0.012, 0)), behind), (out * 0.15, out), (out * 1.72, -out)])
            pile('efj_tail').add(ob, [(tail_line, behind), (out * 1.73, out)])
            pile('efj_tail').add(ob, [(tail_line, behind), (out * 0.14, -out)])
        elif kind in ('Ear fin', 'Fin badge', 'EF-3', 'Jahash') or middle.y > 5:
            pile('efj_tail').add(ob, [(tail_line, ahead)])
            pile('efj_rudder_' + side).add(ob, [(tail_line + Vector((0, 0.012, 0)), behind)])
        else:
            swap = {'alloy': 'strut'}
            ends = [s * (ob.matrix_world @ Vector(c)).x for c in ob.bound_box]
            out = Vector((s, 0, 0))
            if min(ends) < L.TIP_X < max(ends) and ob.type == 'MESH':
                pile('efj_wing_' + side).add(ob, [(out * L.TIP_X, -out)], swap)
                pile('efj_tip_' + side).add(ob, [(out * L.TIP_X, out)], swap)
            else:
                pile(('efj_tip_' if s * middle.x > L.TIP_X else 'efj_wing_') + side).add(ob, swap=swap)
    # The blades have materials of their own: they fade out when the blur disc comes in.
    for ob in groups['03']:
        kind = base(ob)
        pile('efj_prop').add(ob, swap={'graphite': 'blade', 'yellow': 'blade_tip'} if kind in ('Blade', 'Yellow tip') else INNER)
    for ob in groups['04']:
        kind, middle = base(ob), sum((ob.matrix_world @ Vector(c) for c in ob.bound_box), Vector()) / 8
        k = 'n' if middle.y < -1 else 'l' if middle.x > 0 else 'r'
        if kind in ('Low pressure tyre', 'Tread'):
            pile('efj_tyre_' + k).add(ob, swap=INNER)
        elif kind in ('Hub', 'Stud'):
            pile('efj_rim_' + k).add(ob, swap=INNER)
        elif k == 'n':                 # the fork and its tube slide and turn with the wheel; the sleeve stays put
            fork = kind == 'Trim' or 0.11 < min(ob.dimensions) < 0.13
            pile('efj_fork_n' if fork else 'efj_body').add(ob, swap=INNER)
        else:
            pile('efj_body' if kind == 'Gear mount' else 'efj_leg_' + k).add(ob, swap=INNER)
    for ob in groups['05']:
        middle = sum((ob.matrix_world @ Vector(c) for c in ob.bound_box), Vector()) / 8
        if base(ob) in ('Trim', 'Tube') and 0.2 < abs(middle.x) < 0.7 and -1.7 < middle.y < -1.45 and 1.8 < middle.z < 2.0:
            continue                    # the .blend's fixed yokes: the moving ones (details.yoke) take their place
        if base(ob) not in dash.OLD:
            pile('efj_cockpit').add(ob, swap={**INNER, 'rubber': 'seat', **({'cabin': 'deck'} if base(ob) == 'Footwell' else {})})
    for ob in groups['06']:
        middle = sum((ob.matrix_world @ Vector(c) for c in ob.bound_box), Vector()) / 8
        if base(ob) == 'Tube' and middle.z > 2 and ob.dimensions.z > 3:
            continue                    # the upper rail ran across the windows
        pile('efj_cabin').add(ob, swap={'graphite': 'deck'} if base(ob) == 'Deck' else INNER)
    for ob in groups['07']:
        pile('efj_hatch').add(ob, swap=INNER)
    pile('efj_glass').take(details.panes())
    pile('efj_body').take(details.body())
    pile('efj_body').take(details.rim(rings['Aft monocoque'], rings['Lining'], rings['Turbo cowling'][-1]))
    for k, s in (('l', 1), ('r', -1)):
        pile('efj_wing_' + k).take(details.wing(s))
        pile('efj_tip_' + k).take(details.tip(s))
        pile('efj_leg_' + k).take(details.leg(s))
    pile('efj_tail').take(details.tail())
    pile('efj_cabin').take(details.cabin())
    pile('efj_cockpit').take(details.cockpit())
    pile('efj_power_lever').take(details.power_lever())
    pile('efj_flap_lever').take(details.flap_lever())
    for k in range(L.YOKE_PLACES):
        for side, s in (('l', 1), ('r', -1)):
            pile(f'efj_yoke_{side}{k}').take(details.yoke(s, k))
    pile('efj_hatch').take(details.hatch())

    # The blur: a disc and its yellow tip ring for each layer (BLURS in make_jahash_jbeam.py), a little apart, seen from both
    # sides. The game shows more layers the harder the propeller works.
    verts, faces, mats = [], [], []
    n, inner, r = 48, 1.18, 1.35

    def ring(a, b, y):
        return [(a * math.cos(i * 2 * math.pi / n), y, L.PROP_HUB[2] + a * math.sin(i * 2 * math.pi / n)) for i in range(n)] + \
               [(b * math.cos(i * 2 * math.pi / n), y, L.PROP_HUB[2] + b * math.sin(i * 2 * math.pi / n)) for i in range(n)]
    for layer, (disc_key, tip_key) in enumerate((('blur', 'blur_tip'), ('blur_mid', 'blur_mid_tip'), ('blur_full', 'blur_full_tip'))):
        y = L.PROP_HUB[1] - 0.006 * layer
        first = len(verts)
        verts += [(0, y, L.PROP_HUB[2])] + ring(inner, r, y)
        c, a, b = first, first + 1, first + 1 + n
        for i in range(n):
            j = (i + 1) % n
            faces += [(c, a + i, a + j), (c, a + j, a + i)]
            mats += [2 * layer] * 2
            faces += [(a + i, b + i, b + j, a + j), (a + j, b + j, b + i, a + i)]
            mats += [2 * layer + 1] * 2
    disc = bpy.data.meshes.new('disc')
    disc.from_pydata(verts, [], faces)
    for key in ('blur', 'blur_tip', 'blur_mid', 'blur_mid_tip', 'blur_full', 'blur_full_tip'):
        disc.materials.append(bpy.data.materials[MATERIALS[key][0]])
    for poly, k in zip(disc.polygons, mats):
        poly.material_index = k
    blur = bpy.data.objects.new('efj_prop_blur', disc)

    origins = {**L.SURFACES, 'efj_prop': L.PROP_HUB, 'efj_hatch': L.HATCH_HINGE, 'efj_power_lever': L.POWER_LEVER, 'efj_flap_lever': L.FLAP_LEVER,
               **{f'efj_yoke_{side}{k}': (s * L.YOKE[0], L.YOKE[1] - L.YOKE_SLIDE + 2 * L.YOKE_SLIDE * k / (L.YOKE_PLACES - 1), L.YOKE[2])
                  for k in range(L.YOKE_PLACES) for side, s in (('l', 1), ('r', -1))}}
    objects = [p.to_object(origins.get(name, (0, 0, 0))) for name, p in piles.items()]
    scene.collection.objects.link(blur)
    objects += [blur, dash.finish(lining, 'efj_lining', (0, 0, 0))] + dash.build()
    for c in old:
        for ob in list(c.objects):
            bpy.data.objects.remove(ob)
        bpy.data.collections.remove(c)
    total = 0
    for ob in objects:
        ob.data.calc_loop_triangles()
        total += len(ob.data.loop_triangles)
        print(f'{ob.name:18} {len(ob.data.loop_triangles):7} triangles')
    print(f'{"total":18} {total:7} triangles')
    return {o.name: o for o in objects}


def export_dae(path):
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.wm.collada_export(filepath=path, apply_modifiers=True, triangulate=True, use_object_instantiation=False,
                              export_global_forward_selection='Y', export_global_up_selection='Z')
    # A tenth of a millimetre is plenty: shorter numbers halve the file.
    text = Path(path).read_text(encoding='utf-8')
    text = re.sub(r'(<float_array[^>]*>)([^<]*)', lambda a: a[1] + ' '.join(f'{round(float(n), 4):g}' for n in a[2].split()), text)
    Path(path).write_text(text, encoding='utf-8')


# name: (camera, target, lens in mm, exposure, flying)
SHOTS = {
    'jahash-front': ((11.5, -14.5, 3.4), (0, -0.2, 1.65), 38, 0, False),
    'jahash-freight': ((6.6, 2.0, 2.0), (0, 0.25, 1.45), 40, 0.8, False),     # through the cabin wall, for the boxes
    'jahash-cargo': ((0.0, 2.95, 2.12), (0, -0.4, 1.25), 18, 1.6, False),
    'jahash-hatch': ((0.75, 8.6, 1.3), (0, 1.5, 1.5), 42, 1.0, False),
    'jahash-pilot': ((*L.EYE,), (0.37, -2.0, 2.03), 15, 1.2, True),
    'jahash-dash': ((0.12, -1.02, 2.33), (0.1, -1.95, 1.97), 24, 1.2, True),
    'jahash-dials': ((0.36, -1.32, 2.09), (0.36, -1.95, 1.98), 32, 1.2, True),
    'jahash-side': ((9.5, 0.6, 2.2), (0, 0.6, 1.9), 40, 0, False),
    'jahash-tail': ((5.2, 10.6, 3.6), (0, 4.4, 1.9), 38, 0, False),
    'jahash-top': ((6.5, -7.5, 7.5), (1.2, 0.2, 2.4), 36, 0, False),
    'jahash-nose': ((3.4, -5.2, 1.9), (0.3, -2.0, 1.55), 32, 0, False),
    'jahash-belly': ((4.2, -3.2, 0.5), (0.4, 0.9, 1.5), 28, 0.6, False),
    'jahash-seats': ((0.0, -1.68, 2.42), (0.0, -1.0, 1.85), 13, 1.4, False),
    'jahash-surfaces': ((8.5, 13.5, 6.0), (0, 2.2, 2.2), 36, 0, True),
}


def wear():
    """Puts the materials' pictures on them for a render, as the game's own materials file does in the game."""
    for key, (name, rgb, *_) in MATERIALS.items():
        names = skin.textures(key)
        if not names:
            continue
        nodes, links = bpy.data.materials[name].node_tree.nodes, bpy.data.materials[name].node_tree.links
        p = nodes['Principled BSDF']

        def picture(path, data):
            n = nodes.new('ShaderNodeTexImage')
            n.image = bpy.data.images.load(str(DIALS.parents[3]) + path, check_existing=True)
            if data:
                n.image.colorspace_settings.name = 'Non-Color'
            return n.outputs['Color']
        mix = nodes.new('ShaderNodeMix')
        mix.data_type, mix.blend_type = 'RGBA', 'MULTIPLY'
        mix.inputs['Factor'].default_value = 1
        mix.inputs[7].default_value = (*rgb, 1)
        links.new(picture(names[0], False), mix.inputs[6])
        links.new(mix.outputs[2], p.inputs['Base Color'])
        n = nodes.new('ShaderNodeNormalMap')
        links.new(picture(names[1], True), n.inputs['Color'])
        links.new(n.outputs['Normal'], p.inputs['Normal'])
        if names[2]:
            links.new(picture(names[2], True), p.inputs['Roughness'])


def render(objects, out_dir, names):
    draft = 'draft' in names
    names = [n for n in names if n != 'draft'] or list(SHOTS)
    w, long, high = L.L_BOX
    wood = bpy.data.materials.new('stand-in')
    wood.use_nodes = True
    wood.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (0.5, 0.33, 0.17, 1)
    for letter, y in L.BOXES:           # plain boxes the size of the game's own, whose mesh stays in the game
        bpy.ops.mesh.primitive_cube_add(size=1, location=(0, y, L.BOX_Z + high / 2), scale=(w, long, high))
        ob = bpy.context.object
        ob.name = 'box_' + letter
        ob.data.materials.append(wood)
        bevel = ob.modifiers.new('edge', 'BEVEL')
        bevel.width = 0.015
    objects['efj_prop_blur'].hide_render = True
    for part in ('metal', 'grip', 'mark'):      # the yokes stand in the middle of their travel, as the game shows them
        bpy.data.materials[MATERIALS[f'yoke{L.YOKE_PLACES // 2}_{part}'][0]].node_tree.nodes['Principled BSDF'].inputs['Alpha'].default_value = 1
    wear()
    # The dials' picture, which the model file leaves to the game's materials file, and the needles in a gentle left turn.
    m = bpy.data.materials[MATERIALS['dial'][0]]
    picture = m.node_tree.nodes.new('ShaderNodeTexImage')
    picture.image = bpy.data.images.load(str(DIALS))
    p = m.node_tree.nodes['Principled BSDF'].inputs
    m.node_tree.links.new(picture.outputs['Color'], p['Base Color'])
    m.node_tree.links.new(picture.outputs['Color'], p['Emission Color'])
    p['Emission Strength'].default_value = 0.6
    dash.pose(objects, {'efj_aspd': 215, 'efj_alt': 640, 'efj_heading': 285, 'efj_vsi': 2, 'efj_roll': -12, 'efj_nose': 4, 'efj_slip': 2,
                        'efj_rpm': 2000, 'efj_power': 0.75, 'efj_ng': 0.9, 'efj_egt': 690, 'efj_oil_t': 82, 'efj_oil_p': 5.8,
                        'efj_fuel': 0.6, 'efj_volts': 28, 'efj_clock': 10.15})
    bpy.ops.mesh.primitive_plane_add(size=300)
    ground = bpy.data.materials.new('ground')
    ground.use_nodes = True
    ground.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (0.2, 0.22, 0.24, 1)
    bpy.context.object.data.materials.append(ground)
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    scene.cycles.samples, scene.cycles.use_denoising = 12 if draft else 40, True
    scene.cycles.max_bounces = 6
    scene.render.resolution_x, scene.render.resolution_y, scene.render.resolution_percentage = (960, 540, 100) if draft else (1600, 900, 100)
    scene.view_settings.view_transform = 'AgX'
    world = bpy.data.worlds.new('sky')
    world.use_nodes = True
    nodes, links = world.node_tree.nodes, world.node_tree.links
    sky = nodes.new('ShaderNodeTexSky')
    sky.sun_elevation, sky.sun_rotation, sky.sun_disc = math.radians(35), math.radians(130), False
    links.new(sky.outputs['Color'], nodes['Background'].inputs['Color'])
    nodes['Background'].inputs['Strength'].default_value = 0.16
    scene.world = world
    lamp = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN'))
    lamp.data.energy, lamp.data.angle = 2.6, 0.03
    lamp.rotation_euler = (math.radians(50), 0, math.radians(35))
    scene.collection.objects.link(lamp)
    bay = bpy.data.objects.new('bay', bpy.data.lights.new('bay', 'AREA'))
    bay.data.energy, bay.data.size, bay.location = 30, 0.8, (0, 1.2, 2.35)
    scene.collection.objects.link(bay)
    cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam'))
    cam.data.clip_start = 0.02
    scene.collection.objects.link(cam)
    scene.camera = cam
    rad = math.radians
    for name in names:
        at, to, lens, exposure, flying = SHOTS[name]
        cam.location, cam.data.lens = at, lens
        cam.rotation_euler = (Vector(to) - Vector(at)).to_track_quat('-Z', 'Y').to_euler()
        scene.view_settings.exposure = exposure
        for k in 'lr':
            objects['efj_flap_' + k].rotation_euler.x = rad(-L.FLAP_DEG if flying else 0)
            objects['efj_aileron_' + k].rotation_euler.x = rad((L.AILERON_DEG if k == 'l' else -L.AILERON_DEG) if flying else 0)
            objects['efj_rudder_' + k].rotation_euler.z = rad(L.RUDDER_DEG if flying else 0)
        objects['efj_elevator'].rotation_euler.x = rad(L.ELEVATOR_DEG if flying else 0)
        objects['efj_hatch'].rotation_euler.x = rad(L.HATCH_OPEN_DEG if name in ('jahash-hatch', 'jahash-cargo') else 0)
        cutaway = name == 'jahash-freight'
        objects['efj_body'].hide_render = objects['efj_wing_l'].hide_render = cutaway
        objects['efj_leg_l'].hide_render = objects['efj_tyre_l'].hide_render = objects['efj_rim_l'].hide_render = cutaway
        scene.render.filepath = os.path.join(os.path.abspath(out_dir), name + '.png')
        bpy.ops.render.render(write_still=True)


if __name__ == '__main__':
    args = sys.argv[sys.argv.index('--') + 1:]
    made = build()
    export_dae(os.path.abspath(args[0]))
    if len(args) > 1:
        render(made, args[1], args[2:])
