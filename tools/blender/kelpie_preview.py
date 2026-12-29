"""Pictures of the EF-5 Kelpie's game model as the game shows it (docs/KELPIE.md): the exported ef_kelpie.dae in its game
colours, with the bow doors and ramp turned the way efKelpieDrive.lua turns them. It makes the vehicle selector's pictures
and checks the moving parts swing about the right hinges.

    blender --background --factory-startup --python tools/blender/kelpie_preview.py -- <model.dae> <picture.jpg> [open 0..1] [view]

view: front (the default), stern or bow.
"""
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kelpie_layout as L  # noqa: E402
from kelpie_materials import COLOURS, SCREENS  # noqa: E402

VIEWS = {   # camera, target, lens
    'front': ((-26, -44, 7), (0, -4, 2.6), 36),
    'stern': ((24, 38, 9), (0, 6, 3.5), 36),
    'bow': ((14, -42, 5), (0, -18, 1.8), 34),
    'bridge': ((0, 9.3, 8.55), (0, 0, 6.6), 16),           # the driver camera's place
    'controls': ((0, 9.3, 8.55), (0, 7.95, 8.8), 20),      # looking up from there at the controls card
    'mast': ((9, 0, 14), (0, 9, 11), 40),                  # the wheelhouse roof: the radar clear of the mast
    # Walking inside (MadMerick, 29 Dec): in at the front doorway, the stairs, and out at the back of the wheelhouse.
    'doorway': ((0, 1.5, 2.9), (0, 9, 2.6), 24),           # the casing's front doorway and stair one going up
    'stair1': ((0, 6.4, 2.9), (0, 12, 4.6), 16),           # inside: stair one between the engines
    'crew': ((2.6, 7.6, 5.9), (-1, 12.8, 5.0), 16),        # the crew house: stair one's well and stair two
    'landing': ((0, 8.0, 4.0), (0, 13.0, 5.6), 16),        # going up stair one: the landing at its top, clear of stair two
    'aftroof': ((3.0, 13.35, 8.3), (2.6, 10.0, 7.2), 16),  # behind the wheelhouse: the back doorway, stair two's top to the left
}


def main():
    args = sys.argv[sys.argv.index('--') + 1:]
    dae, out = os.path.abspath(args[0]), os.path.abspath(args[1])
    open_ = float(args[2]) if len(args) > 2 else 0.0
    view = args[3] if len(args) > 3 else 'front'
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.collada_import(filepath=dae)
    for m in bpy.data.materials:
        key = m.name.split('-')[0].split('.')[0]
        if key in COLOURS:
            rgb, rough, metal, alpha, glow = COLOURS[key]
            m.use_nodes = True
            p = m.node_tree.nodes.get('Principled BSDF')
            if p:
                p.inputs['Base Color'].default_value = (*rgb, 1)
                p.inputs['Roughness'].default_value = rough
                p.inputs['Metallic'].default_value = metal
                p.inputs['Alpha'].default_value = alpha
                if glow:
                    p.inputs['Emission Color'].default_value = (*rgb, 1)
                    p.inputs['Emission Strength'].default_value = 2.0
        elif key.startswith('efk_screen_') and key[len('efk_screen_'):] in SCREENS:     # pictures, as in the game
            m.use_nodes = True
            nt = m.node_tree
            p = nt.nodes.get('Principled BSDF')
            tex = nt.nodes.new('ShaderNodeTexImage')
            tex.image = bpy.data.images.load(os.path.join(os.path.dirname(dae), 'textures', key + '.png'))
            nt.links.new(tex.outputs['Color'], p.inputs['Base Color'])
            nt.links.new(tex.outputs['Color'], p.inputs['Emission Color'])
            p.inputs['Emission Strength'].default_value = 1.4
    # The moving parts, as the game turns them: each about its own origin, piece two on piece one.
    doors, a1, a2 = L.ramp_pose(open_)
    d1, d2 = a1 - L.RAMP1_SHUT, a2 - L.RAMP2_SHUT
    obs = {o.name: o for o in bpy.data.objects}
    for name, sign in (('efk_bowdoor_l', 1), ('efk_bowdoor_r', -1)):
        o = obs[name]
        o.matrix_world = Matrix.Translation(o.matrix_world.translation) @ Matrix.Rotation(math.radians(sign * doors), 4, 'Z')
    one, two = obs['efk_ramp_1'], obs['efk_ramp_2']
    hinge1, hinge2 = one.matrix_world.translation.copy(), two.matrix_world.translation.copy()
    turn1 = Matrix.Translation(hinge1) @ Matrix.Rotation(math.radians(d1), 4, 'X') @ Matrix.Translation(-hinge1)
    one.matrix_world = turn1 @ Matrix.Translation(hinge1)
    two.matrix_world = turn1 @ Matrix.Translation(hinge2) @ Matrix.Rotation(math.radians(d2), 4, 'X')

    scene = bpy.context.scene
    world = scene.world = bpy.data.worlds.new('sky')
    world.use_nodes = True
    sky = world.node_tree.nodes.new('ShaderNodeTexSky')
    sky.sun_elevation, sky.sun_rotation = math.radians(30), math.radians(40)
    world.node_tree.links.new(sky.outputs[0], world.node_tree.nodes['Background'].inputs[0])
    world.node_tree.nodes['Background'].inputs[1].default_value = 0.35
    sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN'))
    sun.data.energy, sun.data.angle = 3.5, math.radians(2)
    sun.rotation_euler = (math.radians(55), 0, math.radians(220))
    scene.collection.objects.link(sun)
    me = bpy.data.meshes.new('water')
    me.from_pydata([(-600, -600, 0), (600, -600, 0), (600, 600, 0), (-600, 600, 0)], [], [(0, 1, 2, 3)])
    water = bpy.data.materials.new('water')
    water.use_nodes = True
    p = water.node_tree.nodes['Principled BSDF']
    p.inputs['Base Color'].default_value = (0.004, 0.03, 0.035, 1)
    p.inputs['Roughness'].default_value = 0.08
    me.materials.append(water)
    scene.collection.objects.link(bpy.data.objects.new('water', me))

    place, target, lens = VIEWS.get(view, VIEWS['front'])
    cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam'))
    cam.data.lens, cam.data.clip_end = lens, 3000
    cam.location = place
    cam.rotation_euler = (Vector(target) - Vector(place)).to_track_quat('-Z', 'Y').to_euler()
    scene.collection.objects.link(cam)
    scene.camera = cam
    if view in ('stair1', 'crew', 'landing'):            # inside, the game's ceiling lights stand in for a lamp
        lamp = bpy.data.objects.new('lamp', bpy.data.lights.new('lamp', 'POINT'))
        lamp.data.energy = 2500
        lamp.location = (Vector(place) + Vector(target)) / 2 + Vector((0, 0, 0.6))
        scene.collection.objects.link(lamp)
    scene.render.engine = 'CYCLES'
    scene.cycles.samples, scene.cycles.use_denoising = 48, True
    scene.render.resolution_x, scene.render.resolution_y = (1000, 562) if view in ('bridge', 'doorway', 'stair1', 'crew', 'aftroof', 'landing') else (500, 281)
    scene.view_settings.view_transform = 'AgX'
    scene.render.image_settings.file_format = 'JPEG'
    scene.render.filepath = out
    bpy.ops.render.render(write_still=True)


main()
