"""Pictures of MadMerick's EF-2 Waler model, for looking at while it is being built."""
import math
import os

import bpy
from mathutils import Vector

import lifter_gauges as G
import lifter_layout as L
from lifter_layout import HOLD, HOLD_Z, XL_BOX
from lifter_mesh import MAT, Mesh, wear

SHOTS = {
    # name: (camera, target, lens in mm, ramp lowered, exposure)
    'lifter-front': ((12.5, -17.5, 4.2), (0.3, -0.6, 2.75), 38, False, 0),
    'lifter-rear': ((11.5, 17.5, 3.6), (0, 1.6, 2.75), 38, True, 0),
    'lifter-cockpit': ((0.0, -4.42, 2.33), (0, -6.5, 1.78), 17, False, 1.25),
    'lifter-pilot': ((-0.75, -5.2, 2.24), (-0.6, -7.5, 1.98), 15, False, 1.0),
    'lifter-cabin': ((0.1, -4.2, 2.1), (0, 5, 1.72), 18, True, 1.5),
    'lifter-nose': ((4.2, -10.4, 2.3), (0.2, -5.6, 2.0), 40, False, 0),
    'lifter-gear': ((4.4, 1.2, 0.75), (1.55, 4.6, 0.62), 50, False, 0.6),
    'lifter-wheel': ((3.0, -6.6, 0.5), (1.3, -4.5, 0.55), 50, False, 0.6),
    'lifter-gauges': ((-0.75, -5.45, 1.95), (-0.72, -6.3, 1.6), 30, False, 1.0),
    'lifter-lights': ((-0.3, -5.5, 1.98), (-0.15, -6.35, 1.66), 26, False, 1.0),
    'lifter-doors': ((9.2, -13.0, 3.0), (0.6, -4.4, 2.0), 45, False, 0),
    'lifter-freight': ((2.3, 12.4, 3.0), (0.0, 3.4, 1.75), 34, True, 0.6),
    'lifter-far': ((12.5, -17.5, 4.2), (0.3, -0.6, 2.75), 38, False, 0),       # as the game draws it from far away
    'lifter-ramp': ((0.35, 5.2, 2.35), (1.35, 7.1, 1.35), 32, True, 1.0),
    'lifter-rotor': ((3.4, 11.6, 6.9), (0, 7.0, 5.1), 45, False, 0),
}


def stand_in(place, y):
    """A plain box the size of the game's XL cargo box, whose mesh stays in the game: only for these pictures."""
    m = Mesh()
    w, long, high = XL_BOX
    m.bevel_box(-w / 2 + 0.01, w / 2 - 0.01, y - long / 2, y + long / 2, HOLD_Z, HOLD_Z + high - 0.004, 'cabin', 0.03)
    return m.to_object('efp_straps_box_' + place)


def pose_controls(lever, forward, right, pedal):
    """Moves the pilots' controls as the game does (make_packhorse_jbeam.py's props and efHeliFlight.lua): the cyclic place
    nearest the stick's lean is shown and rolled, the collectives rise and the pedals slide."""
    from lifter_materials import CYCLIC_REAL
    k = round((forward + 1) / 2 * (L.CYCLIC_PLACES - 1))
    for o in bpy.data.objects:
        if o.name.startswith('efp_cyclic_') and o.name.endswith(str(k)) and len(o.name) == len(f'efp_cyclic_l{k}'):
            for slot in o.material_slots:
                part = slot.material.name.rsplit('_', 1)[1]
                slot.material = MAT[CYCLIC_REAL[part]]
            o.rotation_euler.y = math.radians(-L.CYCLIC_DEG * right)
        elif o.name.startswith('efp_collective_'):
            o.rotation_euler.x = math.radians(-L.COLLECTIVE_DEG * lever)
        elif o.name.startswith('efp_pedal_'):
            o.location.y += (1 if o.name.endswith('l') else -1) * L.PEDAL_TRAVEL * pedal


def render(out_dir, ramp_degrees, door_degrees, names=()):
    """Renders the named shots, or all of them. 'draft' among the names makes small, quick ones."""
    draft = 'draft' in names
    names = [n for n in names if n != 'draft']
    for place, y in HOLD:
        stand_in(place, y)
    for key in MAT:
        wear(key)
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    scene.cycles.samples, scene.cycles.use_denoising = 12 if draft else 40, True
    scene.cycles.max_bounces = 6
    scene.render.resolution_x, scene.render.resolution_y = (960, 540) if draft else (1600, 900)
    scene.view_settings.view_transform = 'AgX'
    world = bpy.data.worlds.new('sky')
    world.use_nodes = True
    nodes, links = world.node_tree.nodes, world.node_tree.links
    sky = nodes.new('ShaderNodeTexSky')
    sky.sun_elevation, sky.sun_rotation, sky.sun_disc = math.radians(32), math.radians(130), False
    links.new(sky.outputs['Color'], nodes['Background'].inputs['Color'])
    nodes['Background'].inputs['Strength'].default_value = 0.16
    scene.world = world
    me = bpy.data.meshes.new('ground')
    me.from_pydata([(-400, -400, 0), (400, -400, 0), (400, 400, 0), (-400, 400, 0)], [], [(0, 1, 2, 3)])
    tarmac = bpy.data.materials.new('apron')
    tarmac.use_nodes = True
    p = tarmac.node_tree.nodes['Principled BSDF']
    p.inputs['Base Color'].default_value, p.inputs['Roughness'].default_value = (0.16, 0.165, 0.17, 1), 0.55
    me.materials.append(tarmac)
    scene.collection.objects.link(bpy.data.objects.new('ground', me))
    sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN'))
    sun.data.energy, sun.data.angle = 3.2, 0.03
    sun.rotation_euler = (math.radians(52), 0, math.radians(58))
    scene.collection.objects.link(sun)
    cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam'))
    cam.data.clip_start = 0.03
    scene.collection.objects.link(cam)
    scene.camera = cam
    for o in bpy.data.objects:
        if o.name.endswith('_blur'):
            o.hide_render = True
    # Soft fill light for the cockpit picture only.
    fill = bpy.data.objects.new('fill', bpy.data.lights.new('fill', 'AREA'))
    fill.data.energy, fill.data.size, fill.location = 16, 1.2, (0, -4.75, 2.95)
    fill.rotation_euler = (math.radians(-38), 0, 0)
    scene.collection.objects.link(fill)
    # The needles as they stand in a gentle cruise, and the lights lit with the right engine failed and the tank low.
    shown = {'efh_aspd': 160, 'efh_rpm': 240, 'efh_alt': 420, 'efh_heading': 40, 'efh_vsi': 1.5, 'efh_power_kw': 1900, 'efh_lever': 0.45,
             'efh_fuel': 0.1, 'efh_roll': 6, 'efh_nose': -4, 'efh_clock': 10.15, 'efh_hyd': 205, 'efh_volts': 28,
             'efh_ng1': 0.93, 'efh_oil_p1': 5.9, 'efh_oil_t1': 82, 'efh_egt1': 690, 'efh_ng2': 0.1, 'efh_oil_p2': 0.5, 'efh_oil_t2': 76, 'efh_egt2': 310}
    lit = {'efh_w_fire2', 'efh_w_oil', 'efh_w_fuel', 'efh_w_gen1', 'efh_w_batt'}
    for i, value in enumerate(G.LAMPS):
        for o in bpy.data.objects:
            for slot in o.material_slots if value in lit else ():
                if slot.material == MAT[f'lamp{i}']:
                    slot.material = MAT['dial']
    for name, value, per, *_ in G.NEEDLES + G.HORIZONS:
        o = bpy.data.objects['efp_needle_' + name]
        o.rotation_euler = (math.radians(G.TILT_DEG), -math.radians(shown[value] * per), 0)
    for name, value, per, *_ in G.WINGS:
        bpy.data.objects['efp_needle_' + name].rotation_euler = (math.radians(G.TILT_DEG + shown[value] * per), 0, 0)
    pose_controls(shown['efh_lever'], forward=0.35, right=0.3, pedal=0.4)
    ramp, left, right = (bpy.data.objects[n] for n in ('efp_ramp', 'efp_door_l', 'efp_door_r'))
    for name in names or SHOTS:
        place, target, lens, down, exposure = SHOTS[name]
        for o in bpy.data.objects:
            if o.name.startswith('efp_straps_'):
                o.hide_render = name != 'lifter-freight'
            elif o.name.startswith('efp_') and not o.name.endswith('_blur'):       # what packhorseDetail.lua hides
                fine = o.name.endswith('_fine') or o.name.startswith(('efp_cockpit', 'efp_cabin', 'efp_needle_', 'efp_hook_c', 'efp_gear_', 'efp_wheels_'))
                o.hide_render = name == 'lifter-far' and fine
        ramp.rotation_euler[0] = math.radians(-ramp_degrees if down else 0)
        swing = math.radians(door_degrees if name == 'lifter-doors' else 0)
        left.rotation_euler[2], right.rotation_euler[2] = -swing, swing
        sun.rotation_euler[2] = math.radians(150 if name in ('lifter-rear', 'lifter-rotor', 'lifter-freight') else 58)
        fill.hide_render = name not in ('lifter-cockpit', 'lifter-pilot', 'lifter-gauges', 'lifter-lights')
        cam.location, cam.data.lens = place, lens
        cam.rotation_euler = (Vector(target) - Vector(place)).to_track_quat('-Z', 'Y').to_euler()
        scene.view_settings.exposure = exposure
        scene.view_settings.look = 'AgX - Medium High Contrast' if exposure else 'AgX - Punchy'
        scene.render.filepath = os.path.join(out_dir, name + '.png')
        bpy.ops.render.render(write_still=True)
