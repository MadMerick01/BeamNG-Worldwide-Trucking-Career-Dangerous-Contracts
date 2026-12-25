"""Builds the EF-2 Packhorse Lifter box model (milestone 1) in Blender, by MadMerick's design document.

Run with Blender 4.2 (or the bpy 4.2 module):
    blender --background --python tools/blender/build_lifter.py -- <out.dae> [render_dir]

Everything is modelled in BeamNG's axes, in metres: forward is minus Y, left is plus X, up is plus Z, origin on the
ground under the middle of the helicopter. Sizes and hub positions come from docs/HELICOPTER.md. Each mesh object is
named after the jbeam node group (or prop) that will carry it, so the jbeam can skin it by name.
"""
import math
import os
import sys

import bpy  # first: bmesh and mathutils load with it when run as a module
import bmesh
from mathutils import Matrix, Vector

# --- Sizes from the design document (metres) ---------------------------------------------------------------------
NOSE_Y, TAIL_Y = -7.0, 7.0          # 14 m fuselage
CAB_BACK_Y = -4.6                   # cab-over nose ends here, cargo body starts
HALF_W = 1.7                        # 3.4 m wide
BELLY_Z, ROOF_Z = 0.6, 3.3          # 2.7 m body: 2.0 m cabin inside plus floor and roof structure
FRONT_HUB = Vector((0, -4.3, 4.0))
REAR_HUB = Vector((0, 7.2, 5.6))
ROTOR_R, BLADES, CHORD = 8.0, 3, 0.65
WHEEL_R, WHEEL_W = 0.45, 0.30
WHEELS = {'fl': (1.3, -4.5), 'fr': (-1.3, -4.5), 'rl': (1.6, 4.6), 'rr': (-1.6, 4.6)}
HOOK = Vector((0, 1.45, 0.35))
RAMP_HINGE_Z = 0.95                 # rear edge of the cabin floor
RAMP_OPEN_DEG = 115                 # lowered: the ramp's lip rests on the ground

# --- Materials -----------------------------------------------------------------------------------------------------
def material(name, rgb, rough=0.5, metal=0.0, alpha=1.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    p = m.node_tree.nodes['Principled BSDF']
    p.inputs['Base Color'].default_value = (*rgb, 1)
    p.inputs['Roughness'].default_value = rough
    p.inputs['Metallic'].default_value = metal
    if alpha < 1:
        p.inputs['Alpha'].default_value = alpha
        m.blend_method = 'BLEND'
    return m


MAT = {}


def make_materials():
    MAT['paint'] = material('efp_paint_orange', (0.85, 0.22, 0.02), 0.45)      # paint zone 1
    MAT['stripe'] = material('efp_paint_charcoal', (0.035, 0.037, 0.04), 0.5)  # paint zone 2
    MAT['tower'] = material('efp_paint_tower', (0.85, 0.22, 0.02), 0.45)       # paint zone 3 (tower, sponsons)
    MAT['pod'] = material('efp_paint_pod', (0.05, 0.055, 0.06), 0.55)
    MAT['glass'] = material('efp_glass', (0.02, 0.03, 0.04), 0.05, 0.0)
    MAT['metal'] = material('efp_metal', (0.35, 0.36, 0.37), 0.35, 0.9)
    MAT['dark'] = material('efp_dark_metal', (0.06, 0.06, 0.065), 0.4, 0.6)
    MAT['rubber'] = material('efp_tyre', (0.015, 0.015, 0.015), 0.9)
    MAT['white'] = material('efp_lettering', (0.9, 0.9, 0.9), 0.4)
    MAT['yellow'] = material('efp_hazard_yellow', (0.95, 0.65, 0.02), 0.5)
    MAT['blur'] = material('efp_rotor_blur', (0.05, 0.05, 0.05), 0.6, 0.0, 0.18)


# --- Small mesh helpers --------------------------------------------------------------------------------------------
def obj_from_bmesh(bm, name, mat):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    me.materials.append(mat)
    return ob


def hull(name, verts, mat):
    """A closed solid from 8 corner points: bottom 4 then top 4, each ordered round the same way."""
    bm = bmesh.new()
    v = [bm.verts.new(p) for p in verts]
    for f in ((0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)):
        bm.faces.new([v[i] for i in f])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return obj_from_bmesh(bm, name, mat)


def box(name, x0, x1, y0, y1, z0, z1, mat):
    return hull(name, [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
                       (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], mat)


def cylinder(name, centre, radius, depth, axis, mat, segments=24):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=radius, radius2=radius, depth=depth)
    rot = {'x': Matrix.Rotation(math.pi / 2, 4, 'Y'), 'y': Matrix.Rotation(math.pi / 2, 4, 'X'),
           'z': Matrix.Identity(4)}[axis]
    bmesh.ops.transform(bm, matrix=Matrix.Translation(centre) @ rot, verts=bm.verts)
    return obj_from_bmesh(bm, name, mat)


def bevel(ob, width=0.08, segments=2):
    mod = ob.modifiers.new('bevel', 'BEVEL')
    mod.width, mod.segments, mod.limit_method = width, segments, 'ANGLE'
    return ob


def join(name, parts):
    """Applies modifiers and joins parts into one mesh object called name, keeping every part's material."""
    bpy.ops.object.select_all(action='DESELECT')
    for p in parts:
        p.select_set(True)
        bpy.context.view_layer.objects.active = p
        for m in list(p.modifiers):
            bpy.ops.object.modifier_apply(modifier=m.name)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = ob.data.name = name
    return ob


def text_mesh(name, words, size, location, rotation, mat):
    curve = bpy.data.curves.new(name, 'FONT')
    curve.body, curve.size, curve.extrude = words, size, 0.006
    curve.align_x, curve.align_y = 'CENTER', 'CENTER'
    ob = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(ob)
    ob.location, ob.rotation_euler = location, rotation
    curve.materials.append(mat)
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.convert(target='MESH')
    return bpy.context.view_layer.objects.active


# --- The parts -----------------------------------------------------------------------------------------------------
def build_cab():
    """Tall, flat-faced cab-over nose with a two-piece windscreen and a visor strip."""
    w, wt = HALF_W, HALF_W - 0.15
    shell = hull('cab_shell', [(w, CAB_BACK_Y, BELLY_Z), (-w, CAB_BACK_Y, BELLY_Z), (-w, NOSE_Y + 0.25, BELLY_Z + 0.15),
                               (w, NOSE_Y + 0.25, BELLY_Z + 0.15),
                               (w, CAB_BACK_Y, ROOF_Z), (-w, CAB_BACK_Y, ROOF_Z), (-wt, NOSE_Y + 0.55, ROOF_Z - 0.05),
                               (wt, NOSE_Y + 0.55, ROOF_Z - 0.05)], MAT['paint'])
    bevel(shell, 0.14, 3)
    bumper = box('cab_bumper', -w + 0.05, w - 0.05, NOSE_Y + 0.1, NOSE_Y + 0.45, BELLY_Z + 0.1, BELLY_Z + 0.75,
                 MAT['stripe'])
    bevel(bumper, 0.06)
    parts = [shell, bumper]
    # Two-piece windscreen, raked like the cab front, and a visor strip above it.
    for side in (1, -1):
        x0, x1 = (0.06, wt - 0.12) if side > 0 else (-(wt - 0.12), -0.06)
        parts.append(hull('windscreen', [(x0, NOSE_Y + 0.33, 1.75), (x1, NOSE_Y + 0.33, 1.75), (x1, NOSE_Y + 0.28, 1.75),
                                         (x0, NOSE_Y + 0.28, 1.75), (x0, NOSE_Y + 0.56, 2.95),
                                         (x1, NOSE_Y + 0.56, 2.95), (x1, NOSE_Y + 0.51, 2.95),
                                         (x0, NOSE_Y + 0.51, 2.95)], MAT['glass']))
        # Side window on each cab door.
        sx = side * (w + 0.005)
        parts.append(box('side_window', sx - 0.01, sx + 0.01, NOSE_Y + 0.9, CAB_BACK_Y - 0.4, 1.8, 2.85, MAT['glass']))
    parts.append(box('visor', -wt, wt, NOSE_Y + 0.5, NOSE_Y + 0.75, 3.0, 3.12, MAT['stripe']))
    # Headlights.
    for x in (1.1, -1.1):
        parts.append(box('lamp', x - 0.22, x + 0.22, NOSE_Y + 0.05, NOSE_Y + 0.12, 1.05, 1.2, MAT['white']))
    return join('efp_cab', parts)


def build_body():
    """Square-section cargo body with ribs, roof rails, a charcoal stripe, lettering, sponsons and front pylon."""
    parts = []
    shell = box('body_shell', -HALF_W, HALF_W, CAB_BACK_Y - 0.02, TAIL_Y - 0.6, BELLY_Z, ROOF_Z, MAT['paint'])
    parts.append(bevel(shell, 0.12, 3))
    # Rear section: roof slopes down to the ramp opening.
    parts.append(hull('body_tail', [(HALF_W, TAIL_Y - 0.62, BELLY_Z + 0.1), (-HALF_W, TAIL_Y - 0.62, BELLY_Z + 0.1),
                                    (-HALF_W, TAIL_Y, RAMP_HINGE_Z), (HALF_W, TAIL_Y, RAMP_HINGE_Z),
                                    (HALF_W, TAIL_Y - 0.62, ROOF_Z), (-HALF_W, TAIL_Y - 0.62, ROOF_Z),
                                    (-HALF_W, TAIL_Y, ROOF_Z - 0.2), (HALF_W, TAIL_Y, ROOF_Z - 0.2)], MAT['paint']))
    # Dark cargo bay opening behind the ramp, seen when the ramp is lowered.
    parts.append(box('bay', -HALF_W + 0.12, HALF_W - 0.12, TAIL_Y - 0.02, TAIL_Y + 0.002, RAMP_HINGE_Z, ROOF_Z - 0.28,
                     MAT['dark']))
    # Charcoal stripe along both sides and round the cab.
    for side in (1, -1):
        x = side * (HALF_W + 0.012)
        parts.append(box('stripe', x - 0.012, x + 0.012, NOSE_Y + 0.6, TAIL_Y - 0.1, 1.45, 1.75, MAT['stripe']))
        # Vertical ribs every 0.9 m.
        y = CAB_BACK_Y + 0.4
        while y < TAIL_Y - 0.8:
            xr = side * (HALF_W + 0.02)
            parts.append(box('rib', xr - 0.025, xr + 0.025, y, y + 0.06, BELLY_Z + 0.15, ROOF_Z - 0.12, MAT['paint']))
            y += 0.9
        # Hazard panel at the rear corner, as on the concept art.
        parts.append(box('hazard', x - 0.015, x + 0.015, TAIL_Y - 1.0, TAIL_Y - 0.15, 1.9, ROOF_Z - 0.2,
                         MAT['yellow']))
        # Freight door outline (fixed shut) on the left side only.
        if side > 0:
            parts.append(box('door', x, x + 0.03, CAB_BACK_Y + 0.6, CAB_BACK_Y + 2.1, BELLY_Z + 0.25, ROOF_Z - 0.35,
                             MAT['paint']))
        # Lettering.
        rot = (math.pi / 2, 0, math.pi / 2) if side > 0 else (math.pi / 2, 0, -math.pi / 2)
        parts.append(text_mesh('lettering', 'EARTH FREIGHT', 0.55, (side * (HALF_W + 0.03), 1.0, 2.35), rot,
                               MAT['white']))
        parts.append(text_mesh('lettering', 'EF-2', 0.3, (side * (HALF_W + 0.03), NOSE_Y + 1.3, 1.6), rot,
                               MAT['white']))
        # Sponson: fuel and the rear wheels, one per side.
        sx = side * (HALF_W + 0.32)
        parts.append(bevel(box('sponson', sx - 0.32, sx + 0.32, 2.8, 6.1, BELLY_Z + 0.05, BELLY_Z + 0.85, MAT['pod']),
                           0.25, 4))
        # Roof rail.
        rx = side * (HALF_W - 0.2)
        parts.append(box('rail', rx - 0.03, rx + 0.03, CAB_BACK_Y + 0.4, 3.2, ROOF_Z + 0.25, ROOF_Z + 0.3,
                         MAT['metal']))
        y = CAB_BACK_Y + 0.4
        while y <= 3.25:
            parts.append(box('rail_post', rx - 0.03, rx + 0.03, y, y + 0.05, ROOF_Z, ROOF_Z + 0.27, MAT['metal']))
            y += 0.95
    # Front pylon: a short fairing over the cab-body joint carrying the front gearbox.
    parts.append(bevel(hull('front_pylon', [(0.9, -5.4, ROOF_Z - 0.05), (-0.9, -5.4, ROOF_Z - 0.05),
                                            (-0.9, -3.0, ROOF_Z - 0.05), (0.9, -3.0, ROOF_Z - 0.05),
                                            (0.55, -4.9, 3.62), (-0.55, -4.9, 3.62), (-0.55, -3.7, 3.62),
                                            (0.55, -3.7, 3.62)], MAT['tower']), 0.12, 3))
    # Belly hook hatch and hook base.
    parts.append(box('hatch', -0.5, 0.5, HOOK.y - 0.5, HOOK.y + 0.5, BELLY_Z - 0.03, BELLY_Z, MAT['dark']))
    return join('efp_body', parts)


def build_tower():
    """Tall, swept-back rear rotor tower with both engines inside and their exhaust pair at the base."""
    parts = [bevel(hull('tower', [(1.6, 3.4, ROOF_Z - 0.05), (-1.6, 3.4, ROOF_Z - 0.05),
                                  (-1.6, TAIL_Y - 0.1, ROOF_Z - 0.25), (1.6, TAIL_Y - 0.1, ROOF_Z - 0.25),
                                  (0.7, 6.0, 5.15), (-0.7, 6.0, 5.15), (-0.7, 7.7, 5.15), (0.7, 7.7, 5.15)],
                            MAT['tower']), 0.16, 3)]
    for side in (1, -1):
        parts.append(cylinder('exhaust', Vector((side * 0.95, 4.6, 4.0)), 0.22, 0.9, 'y', MAT['dark']))
        parts.append(box('intake', side * 1.0 - 0.02, side * 1.0 + 0.02, 5.4, 6.3, 4.2, 4.6, MAT['stripe']))
    return join('efp_tower', parts)


def build_rotor(prefix, hub, phase_deg, spin):
    """Mast, hub and three still blades; a separate blur disc for when it is spinning."""
    parts = [cylinder('mast', hub - Vector((0, 0, 0.35)), 0.2, 0.7, 'z', MAT['dark']),
             cylinder('hub', hub, 0.45, 0.28, 'z', MAT['metal'], 16)]
    for i in range(BLADES):
        a = math.radians(phase_deg + i * 360 / BLADES)
        blade = box('blade', 0.4, ROTOR_R, -CHORD / 2, CHORD / 2, -0.04, 0.04, MAT['stripe'])
        tip = box('tip', ROTOR_R - 0.35, ROTOR_R, -CHORD / 2, CHORD / 2, -0.041, 0.041, MAT['yellow'])
        for b in (blade, tip):
            b.data.transform(Matrix.Rotation(-0.03, 4, 'Y'))   # slight droop at rest
            b.data.transform(Matrix.Translation(hub) @ Matrix.Rotation(a, 4, 'Z'))
        parts += [blade, tip]
    blades = join(f'efp_rotor_{prefix}_blades', parts)
    blur = cylinder(f'efp_rotor_{prefix}_blur', hub + Vector((0, 0, 0.02)), ROTOR_R, 0.01, 'z', MAT['blur'], 64)
    blades['spin'] = spin
    return blades, blur


def build_ramp():
    """Rear loading ramp, hinged at the floor's rear edge; modelled closed."""
    parts = [hull('ramp', [(HALF_W - 0.1, TAIL_Y - 0.05, RAMP_HINGE_Z), (-HALF_W + 0.1, TAIL_Y - 0.05, RAMP_HINGE_Z),
                           (-HALF_W + 0.1, TAIL_Y + 0.1, RAMP_HINGE_Z), (HALF_W - 0.1, TAIL_Y + 0.1, RAMP_HINGE_Z),
                           (HALF_W - 0.1, TAIL_Y - 0.05, ROOF_Z - 0.25), (-HALF_W + 0.1, TAIL_Y - 0.05, ROOF_Z - 0.25),
                           (-HALF_W + 0.1, TAIL_Y + 0.1, ROOF_Z - 0.25), (HALF_W - 0.1, TAIL_Y + 0.1, ROOF_Z - 0.25)],
                     MAT['stripe'])]
    for x in (-1.0, 1.0):
        parts.append(box('ramp_band', x - 0.12, x + 0.12, TAIL_Y + 0.1, TAIL_Y + 0.12, RAMP_HINGE_Z + 0.05, ROOF_Z - 0.3,
                         MAT['yellow']))
    return join('efp_ramp', parts)


def build_gear(key, x, y):
    parts = [cylinder('tyre', Vector((x, y, WHEEL_R)), WHEEL_R, WHEEL_W, 'x', MAT['rubber'], 32),
             cylinder('rim', Vector((x + (0.02 if x > 0 else -0.02), y, WHEEL_R)), 0.25, WHEEL_W + 0.02, 'x',
                      MAT['metal'], 16),
             cylinder('strut', Vector((x * 0.85, y, (WHEEL_R + BELLY_Z + 0.6) / 2)), 0.07,
                      BELLY_Z + 0.6 - WHEEL_R, 'z', MAT['metal'], 12)]
    return join(f'efp_gear_{key}', parts)


def build_hook():
    parts = [box('hook', -0.12, 0.12, HOOK.y - 0.05, HOOK.y + 0.05, HOOK.z - 0.15, HOOK.z + 0.15, MAT['yellow']),
             cylinder('line', Vector((0, HOOK.y, (HOOK.z + BELLY_Z) / 2)), 0.02, BELLY_Z - HOOK.z, 'z', MAT['metal'], 8)]
    return join('efp_hook_c', parts)


# --- Scene, export and preview renders ----------------------------------------------------------------------------
def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    make_materials()
    objects = [build_cab(), build_body(), build_tower(), build_ramp(), build_hook()]
    objects += [build_gear(k, x, y) for k, (x, y) in WHEELS.items()]
    for prefix, hub, phase, spin in (('f', FRONT_HUB, 0, 1), ('r', REAR_HUB, 60, -1)):
        objects += build_rotor(prefix, hub, phase, spin)
    for ob in objects:
        bpy.context.view_layer.objects.active = ob
        ob.select_set(True)
        bpy.ops.object.shade_flat()
        uv = ob.data.uv_layers.new(name='UVMap')   # BeamNG wants a UV set; real unwraps come with the final model
    return objects


def export_dae(path):
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.wm.collada_export(filepath=path, apply_modifiers=True, triangulate=True, use_object_instantiation=False,
                              export_global_forward_selection='Y', export_global_up_selection='Z')


def preview(out_dir):
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    scene.cycles.samples, scene.cycles.use_denoising = 48, True
    scene.render.resolution_x, scene.render.resolution_y = 1600, 900
    world = bpy.data.worlds.new('sky')
    world.use_nodes = True
    world.node_tree.nodes['Background'].inputs['Color'].default_value = (0.55, 0.62, 0.72, 1)
    world.node_tree.nodes['Background'].inputs['Strength'].default_value = 0.8
    scene.world = world
    ground = box('ground', -60, 60, -60, 60, -0.05, 0, material('apron', (0.3, 0.31, 0.32), 0.8))
    sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN'))
    sun.data.energy, sun.data.angle = 4.0, 0.2
    sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(-35))
    scene.collection.objects.link(sun)
    cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam'))
    cam.data.lens = 35
    scene.collection.objects.link(cam)
    scene.camera = cam
    blur = [o for o in bpy.data.objects if o.name.endswith('_blur')]
    ramp = bpy.data.objects['efp_ramp']

    def shot(name, location, target, ramp_down=False):
        for o in blur:
            o.hide_render = True
        ramp.matrix_world = (Matrix.Translation((0, TAIL_Y, RAMP_HINGE_Z)) @ Matrix.Rotation(math.radians(-RAMP_OPEN_DEG), 4, 'X')
                             @ Matrix.Translation((0, -TAIL_Y, -RAMP_HINGE_Z))) if ramp_down else Matrix.Identity(4)
        cam.location = location
        cam.rotation_euler = (Vector(target) - Vector(location)).to_track_quat('-Z', 'Y').to_euler()
        scene.render.filepath = os.path.join(out_dir, name)
        bpy.ops.render.render(write_still=True)

    shot('lifter-front-three-quarter.png', (17, -21, 7.5), (0, 0, 2.6))
    shot('lifter-side.png', (30, 0.5, 4.0), (0, 0.5, 3.0))
    shot('lifter-rear-ramp-down.png', (-14, 22, 6.0), (0, 2.5, 2.0), ramp_down=True)
    ground.hide_render = True


if __name__ == '__main__':
    args = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    out = args[0] if args else os.path.abspath('ef_packhorse.dae')
    build()
    export_dae(out)
    if len(args) > 1:
        preview(args[1])
