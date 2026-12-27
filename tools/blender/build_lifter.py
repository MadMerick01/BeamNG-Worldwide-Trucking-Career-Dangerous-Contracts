"""Builds the EF-2 Waler Lifter model in Blender, by MadMerick's design document and concept picture.

Run with Blender 4.2 (or the bpy 4.2 module):
    blender --background --python tools/blender/build_lifter.py -- <out.dae> [render_dir]

Everything is modelled in BeamNG's axes, in metres: forward is minus Y, left is plus X, up is plus Z, origin on the
ground under the middle of the helicopter. Sizes and hub positions come from docs/HELICOPTER.md. Each mesh object is
named after the jbeam node group (or prop) that carries it, so keep the efp_ names. The outside is in this file; the
cockpit and cargo cabin are in lifter_interior.py, the drawing helpers in lifter_mesh.py and the pictures in
lifter_preview.py. The textures come from tools/make_packhorse_textures.py, laid out by lifter_layout.py.
"""
import math
import os
import re
import sys

import bpy  # first: bmesh and mathutils load with it when run as a module
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lifter_interior as interior  # noqa: E402
from lifter_layout import HOLD, HOLD_Z, XL_BOX  # noqa: E402
from lifter_mesh import Mesh, cut, loft_object, make_materials, profile  # noqa: E402

# --- Sizes from the design document (metres) ---------------------------------------------------------------------
NOSE_Y, TAIL_Y = -7.0, 7.0          # 14 m fuselage
CAB_BACK_Y = -4.6                   # cab-over nose ends here, cargo body starts
HALF_W = 1.7                        # 3.4 m wide
BELLY_Z, ROOF_Z = 0.6, 3.3          # 2.7 m body
FRONT_HUB = Vector((0, -4.3, 4.0))
REAR_HUB = Vector((0, 7.2, 5.6))
ROTOR_R, BLADES, CHORD = 8.0, 3, 0.65
WHEEL_R, WHEEL_W = 0.45, 0.22       # each wheel of a pair
WHEELS = {'fl': (1.3, -4.5), 'fr': (-1.3, -4.5), 'rl': (1.6, 4.6), 'rr': (-1.6, 4.6)}
HOOK = Vector((0, 1.45, 0.35))
RAMP_HINGE_Z = 0.95                 # rear edge of the cabin floor
RAMP_OPEN_DEG = 115                 # lowered: the ramp's lip rests on the ground
# The ramp's two curved racks: radius round the hinge, degrees of arc (enough to stay in the gears all the way down; the
# shut ramp keeps the rest under the floor), and the gears' radius and place on the arc.
ARM_R, ARM_SWEEP = 0.5, 131
PINION_R, PINION_AT = 0.045, 102
SKIN = 0.08                         # wall between the outside skin and the cabin lining
WAIST_Z = 1.65                      # bottom of the windscreen, where the nose starts to rake back


def nose_y(z):
    """How far forward the nose is at height z: upright below the windscreen, raked back above it."""
    if z >= WAIST_Z:
        return NOSE_Y + 0.05 + (z - WAIST_Z) * 0.36
    return NOSE_Y + 0.05 + max(0, 1.05 - z) * 0.35


def body_profile(inset=0.0):
    return profile(HALF_W - inset, BELLY_Z + inset, ROOF_Z - inset, 0.22, 0.5 - inset / 2, (WAIST_Z,))


# --- Cab -----------------------------------------------------------------------------------------------------------
def cab_solid(name, inset, mat):
    """The nose as a closed solid; inset makes the smaller one that hollows it out."""
    rings = [[(x, CAB_BACK_Y + (0.01 if inset else 0), z) for x, z in body_profile(inset)],
             [(x * 0.985, nose_y(z) + 0.42 + inset, z) for x, z in body_profile(inset)],
             [(x * 0.95, nose_y(z) + 0.14 + inset, BELLY_Z + (z - BELLY_Z) * 0.985 + 0.02) for x, z in body_profile(inset)],
             [(x * 0.87, nose_y(z) + inset, BELLY_Z + (z - BELLY_Z) * 0.96 + 0.06) for x, z in body_profile(inset)]]
    return loft_object(name, rings, mat, mirror_cap=True)


# Window outlines. Front pair by (x, z). The side windows wrap forward round the corner to a slim pillar, by (y, z).
WINDSCREEN = [(0.05, 1.7), (1.42, 1.7), (1.37, 2.92), (0.05, 2.92)]
SIDE_Z0, SIDE_Z1, SIDE_BACK, DOOR_Y = 1.45, 2.8, -4.98, -5.98
# The cockpit doors take in the back pane of the side window. They swing out about their front edge, DOOR_HINGE.
DOOR_BACK, DOOR_Z0, DOOR_Z1 = -4.86, 1.02, 2.86
DOOR_HINGE, DOOR_OPEN_DEG = Vector((1.69, DOOR_Y, 1.0)), 72


def side_x(y, z):
    """The cab's half width at y: it narrows round the corner towards the nose."""
    d = y - nose_y(z)
    pts = ((0.0, 0.87), (0.14, 0.95), (0.42, 0.985), (CAB_BACK_Y - nose_y(z), 1.0))
    for (a, ka), (b, kb) in zip(pts, pts[1:]):
        if d <= b:
            return HALF_W * (ka + (kb - ka) * max(0, d - a) / (b - a))
    return HALF_W


def side_front(z):
    return nose_y(z) + 0.2


def door_block(s, grow, name):
    y0, y1, z0, z1 = DOOR_Y - grow, DOOR_BACK + grow, DOOR_Z0 - grow, DOOR_Z1 + grow
    return Mesh().box(*sorted((s * 1.3, s * 2.1)), y0, y1, z0, z1, 'seal').to_object(name)


def build_cab():
    """The cab and its two doors, as three objects."""
    shell = cab_solid('cab_shell', 0, 'paint')
    cutters = [cab_solid('cab_inner', SKIN, 'cabin')]
    for s in (1, -1):
        cutters.append(Mesh().prism([(s * x, -7.6, z) for x, z in WINDSCREEN], (0, 1.75, 0), 'seal').to_object('cut_ws'))
        cutters.append(Mesh().prism([(s * 1.3, y, z) for y, z in
                       ((side_front(SIDE_Z0), SIDE_Z0), (SIDE_BACK, SIDE_Z0), (SIDE_BACK, SIDE_Z1), (side_front(SIDE_Z1), SIDE_Z1), (side_front(WAIST_Z), WAIST_Z))], (s * 0.8, 0, 0), 'seal').to_object('cut_side'))
    shell = cut(shell, cutters)
    doors = {}
    for s in (1, -1):
        skin = shell.copy()
        skin.data = shell.data.copy()
        bpy.context.collection.objects.link(skin)
        doors[s] = Mesh().take(cut(skin, [door_block(s, 0, 'door_in')], 'INTERSECT'))
    m = Mesh()
    m.take(cut(shell, [door_block(s, 0.008, 'door_out') for s in (1, -1)]))

    def face(x, z, out=0.0):                 # a point on the front, 'out' metres in front of it
        return Vector((x, nose_y((z - 0.06 - BELLY_Z) / 0.96 + BELLY_Z) - out, z))
    for s in (1, -1):
        d = doors[s]
        # Windscreen halves with rubber seals, wipers; side windows in a fixed front pane and one in the door.
        pane = [face(s * x, z, -0.03) for x, z in WINDSCREEN]
        m.sheet(pane, 'glass')
        m.frame([face(s * x, z, 0.0) for x, z in WINDSCREEN], 0.03, 0.03, 'seal')
        def wall(y, z, out=0.0):
            return Vector((s * (side_x(y, z) + out), y, z))
        rows = [SIDE_Z0, WAIST_Z, SIDE_Z1]
        for za, zb in zip(rows, rows[1:]):               # curved glass, in upright strips
            cols = [[side_front(z) + (DOOR_Y - side_front(z)) * t for t in (0, 0.2, 0.5, 1)] + [SIDE_BACK] for z in (za, zb)]
            for k in range(4):
                (d if k == 3 else m).sheet([wall(cols[0][k], za, -0.03), wall(cols[0][k + 1], za, -0.03), wall(cols[1][k + 1], zb, -0.03), wall(cols[1][k], zb, -0.03)], ('glass_l' if s > 0 else 'glass_r') if k == 3 else 'glass')
        d.tube([wall(y, z) for y, z in ((DOOR_Y + 0.02, SIDE_Z0), (SIDE_BACK, SIDE_Z0), (SIDE_BACK, SIDE_Z1), (DOOR_Y + 0.02, SIDE_Z1),
                                        (DOOR_Y + 0.02, SIDE_Z0))], 0.02, 'seal', 6)
        edge = [(side_front(SIDE_Z0) + 0.14, SIDE_Z0), (DOOR_Y, SIDE_Z0), (DOOR_Y, SIDE_Z1), (side_front(SIDE_Z1) + 0.14, SIDE_Z1),
                (side_front(SIDE_Z1), SIDE_Z1), (side_front(WAIST_Z), WAIST_Z), (side_front(SIDE_Z0), SIDE_Z0), (side_front(SIDE_Z0) + 0.14, SIDE_Z0)]
        m.tube([wall(y, z) for y, z in edge], 0.022, 'seal', 6)
        pivot, tip = face(s * 0.95, 1.7, 0.05), face(s * 0.38, 2.45, 0.05)
        m.tube([pivot, tip], 0.012, 'dark', 6)
        m.tube([face(s * 0.38, 2.05, 0.04), face(s * 0.38, 2.8, 0.04)], 0.016, 'rubber', 6)
        m.cylinder(pivot, 0.035, 0.06, 'y', 'dark', 12)
        # Truck-style headlight pods: two round lamps and an indicator each side.
        m.bevel_box(s * 0.72, s * 1.36, NOSE_Y - 0.03, NOSE_Y + 0.2, 1.12, 1.46, 'stripe', 0.04)
        for x in (0.88, 1.13):
            m.cylinder((s * x, NOSE_Y - 0.035, 1.29), 0.115, 0.05, 'y', 'metal', 24)
            m.cylinder((s * x, NOSE_Y - 0.05, 1.29), 0.095, 0.05, 'y', 'lamp', 24)
        m.bevel_box(s * 1.265, s * 1.33, NOSE_Y - 0.05, NOSE_Y, 1.2, 1.38, 'amber', 0.01)
        # Cab door: rubber round the doorway, latch handle on its plate, lining and inside handle, hinges.
        x = s * 1.675
        m.tube([(wall(y, z, -0.05)) for y, z in ((DOOR_Y, SIDE_Z0), (DOOR_Y, DOOR_Z0), (DOOR_BACK, DOOR_Z0), (DOOR_BACK, DOOR_Z1), (DOOR_Y, DOOR_Z1))], 0.014, 'seal', 5)
        d.bevel_box(*sorted((x, s * 1.712)), -5.16, -4.92, 1.25, 1.41, 'stripe', 0.01)
        d.bevel_box(*sorted((s * 1.71, s * 1.75)), -5.13, -4.95, 1.31, 1.355, 'yellow', 0.01)
        d.bevel_box(*sorted((s * 1.55, s * 1.625)), DOOR_Y + 0.03, DOOR_BACK - 0.03, DOOR_Z0 + 0.03, SIDE_Z0 - 0.03, 'trim', 0.02)
        d.bevel_box(*sorted((s * 1.51, s * 1.56)), -5.3, -5.02, 1.27, 1.31, 'yellow', 0.01)
        d.bevel_box(*sorted((s * 1.5, s * 1.56)), -5.75, -5.4, 1.2, 1.24, 'dark', 0.01)
        for z in (1.12, 1.34):
            d.cylinder((s * 1.69, DOOR_Y, z), 0.022, 0.12, 'z', 'metal', 8)
        m.tube([(s * 1.7, -4.74, 1.25), (s * 1.78, -4.74, 1.3), (s * 1.78, -4.74, 2.35), (s * 1.7, -4.74, 2.4)], 0.018, 'metal', 8)
        m.bevel_box(s * 1.6, s * 1.86, -5.9, -5.35, 0.72, 0.76, 'dark', 0.01)
        for y in (-5.85, -5.4):
            m.tube([(s * 1.62, y, 0.95), (s * 1.82, y, 0.76)], 0.016, 'dark', 6)
        # Mirrors on arms, the cab-over's giveaway.
        m.tube([(s * 1.62, -6.5, 1.36), (s * 1.95, -6.62, 1.42), (s * 1.95, -6.62, 2.0)], 0.016, 'dark', 8)
        m.bevel_box(s * 1.86, s * 2.04, -6.66, -6.59, 1.6, 2.0, 'stripe', 0.02)
        m.box(s * 1.88, s * 2.02, -6.588, -6.584, 1.63, 1.97, 'chrome')
        # Pitot probe.
        m.tube([(s * 1.15, NOSE_Y + 0.1, 0.95), (s * 1.15, NOSE_Y - 0.22, 0.93), (s * 1.15, NOSE_Y - 0.5, 0.93)], 0.016, 'metal', 8)
    # Centre post, visor, bumper with a slotted grille, landing lights under the chin and the badge.
    m.prism([face(-0.045, 1.67, 0.012), face(0.045, 1.67, 0.012), face(0.045, 2.95, 0.012), face(-0.045, 2.95, 0.012)], (0, 0.05, 0), 'paint')
    v = [face(1.36, 2.98, 0.02), face(-1.36, 2.98, 0.02), face(-1.36, 2.97, 0.22), face(1.36, 2.97, 0.22)]
    m.prism(v, (0, 0, 0.035), 'stripe')
    m.bevel_box(-1.42, 1.42, NOSE_Y - 0.07, NOSE_Y + 0.35, 0.68, 1.03, 'stripe', 0.05)
    for i in range(4):
        m.box(-0.55, 0.55, NOSE_Y - 0.078, NOSE_Y - 0.06, 0.745 + i * 0.065, 0.775 + i * 0.065, 'seal')
    for s in (1, -1):
        m.cylinder((s * 0.85, NOSE_Y - 0.075, 0.86), 0.1, 0.04, 'y', 'lamp', 20)
        m.tube([(s * 1.2, NOSE_Y - 0.06, 0.78), (s * 1.2, NOSE_Y - 0.13, 0.8), (s * 1.2, NOSE_Y - 0.13, 0.93), (s * 1.2, NOSE_Y - 0.06, 0.95)], 0.014, 'yellow', 6)
    m.text('EF-2', 0.24, (0, NOSE_Y + 0.045, 1.36), 'front', 'white')
    cockpit = Mesh()
    interior.build_cockpit(cockpit, CAB_BACK_Y, nose_y)
    return [m.split_fine().to_object('efp_cab_fine'), m.to_object('efp_cab'), cockpit.to_object('efp_cockpit')] + [doors[s].to_pivot(f'efp_door_{k}', (s * DOOR_HINGE.x, DOOR_HINGE.y, DOOR_HINGE.z))
                                       for s, k in ((1, 'l'), (-1, 'r'))]


# --- Cargo body ----------------------------------------------------------------------------------------------------
def build_body():
    y0, y1 = CAB_BACK_Y, TAIL_Y
    outer = loft_object('body_shell', [[(x, y, z) for x, z in body_profile()] for y in (y0, y1)], 'paint')
    inner = loft_object('body_inner', [[(x, y, z) for x, z in body_profile(SKIN)] for y in (y0 - 0.1, y1 + 0.1)], 'cabin')
    hatch = Mesh().box(-0.45, 0.45, HOOK.y - 0.45, HOOK.y + 0.45, 0.3, 0.8, 'dark').to_object('cut_hatch')
    m = Mesh()
    m.take(cut(outer, [inner, hatch]))
    door_y = (CAB_BACK_Y + 0.75, CAB_BACK_Y + 2.75)
    frames = [y0 + 0.02 + i * 0.92 for i in range(13)]
    for s in (1, -1):
        x = s * HALF_W
        # Charcoal stripe, frame lines and the pressed ribs between them.
        for a, b in ([(y0, door_y[0]), (door_y[1], y1)] if s > 0 else [(y0, y1)]):
            m.box(x, x + s * 0.012, a, b, 1.42, 1.78, 'stripe')
        for f in frames:
            if s > 0 and door_y[0] - 0.1 < f < door_y[1] + 0.1:
                continue
            m.bevel_box(x, x + s * 0.022, f - 0.035, f + 0.035, 0.85, 2.8, 'paint', 0.008)
            m.rivets([(x + s * 0.022, f + d, 0.92 + i * 0.12) for d in (-0.022, 0.022) for i in range(16)], (s, 0, 0))
        y = y0 + 0.25
        while y < y1 - 0.2:
            in_door = s > 0 and door_y[0] - 0.1 < y < door_y[1] + 0.1
            in_words = -0.95 < y < 4.0
            if not in_door:
                for a, b in ((0.88, 1.36), (1.84, 1.98 if in_words else 2.74)):
                    m.bevel_box(x, x + s * 0.016, y - 0.02, y + 0.02, a, b, 'paint', 0.006)
            y += 0.153
        # Seams along the body.
        for z in (0.84, 2.82):
            m.box(x, x + s * 0.012, y0, y1, z - 0.012, z + 0.012, 'paint')
            m.rivets([(x + s * 0.012, y0 + 0.08 + i * 0.12, z) for i in range(95)], (s, 0, 0))
        m.text('EARTH FREIGHT', 0.62, (x + s * 0.004, 1.55, 2.36), 'left' if s > 0 else 'right', 'white', 0.02)
        m.text('EF-2', 0.27, (s * 1.713, y0 + 0.36, 1.6), 'left' if s > 0 else 'right', 'white', 0.012)
        # Hazard chevrons at the rear corner.
        for i in range(4):
            z = 1.86 + i * 0.24
            m.prism([(x, y1 - 0.62, z), (x, y1 - 0.06, z + 0.24), (x, y1 - 0.06, z + 0.36), (x, y1 - 0.62, z + 0.12)],
                    (s * 0.026, 0, 0), 'yellow')
        # Vents, fuel cap, service panels, tie-down eyes and slip lights.
        m.louvre((x, 5.6, 2.55), 0.5, 0.32, s)
        m.louvre((x, 2.3, 1.12), 0.42, 0.24, s)
        m.louvre((x, -4.25, 1.15), 0.3, 0.26, s)
        for y, z in ((-1.25, 1.12), (0.55, 1.12), (6.45, 1.15)):
            m.panel((x, y, z), 0.42, 0.3, s)
        m.cylinder((x + s * 0.02, 3.55, 1.95), 0.09, 0.05, 'x', 'metal', 20)
        m.cylinder((x + s * 0.02, 3.55, 1.95), 0.045, 0.07, 'x', 'yellow', 12)
        for y in (-4.3, -0.4, 3.0, 6.6):
            m.tube([(s * 1.55, y - 0.06, 0.66), (s * 1.66, y - 0.06, 0.58), (s * 1.66, y + 0.06, 0.58), (s * 1.55, y + 0.06, 0.66)], 0.014, 'yellow', 6)
        # Sponsons: a short one over the front wheels, a big one for fuel and the main wheels.
        for ya, yb, w in ((-4.83, -3.4, 0.4), (2.7, 6.0, 0.62)):       # the front one clear of the door
            pod = []
            for t, k in ((0, 0.55), (0.03, 0.8), (0.1, 0.96), (0.2, 1), (0.8, 1), (0.9, 0.96), (0.97, 0.8), (1, 0.55)):
                ring = profile(w / 2 + 0.12, 0, 0.72, 0.24, 0.28, ())
                pod.append([(s * (HALF_W - 0.12 + (px + w / 2 + 0.12) * k), ya + (yb - ya) * t, 1.02 + (pz - 0.36) * k) for px, pz in ring])
            m.loft(pod, 'pod')
            for t in (0.22, 0.5, 0.78):
                yy = ya + (yb - ya) * t
                m.box(s * (HALF_W + w * 0.5), s * (HALF_W + w + 0.123), yy - 0.006, yy + 0.006, 0.9, 1.15, 'seal')
        m.cylinder((s * 2.4, 2.95, 1.05), 0.045, 0.08, 'x', 'nav_red' if s > 0 else 'nav_green', 14)
        m.cylinder((s * 1.72, 6.75, 1.98), 0.05, 0.05, 'x', 'nav_red', 14)
        # Roof rails.
        rail = [(s * 1.12, y0 + 1.7, 3.27), (s * 1.12, y0 + 1.75, 3.52)] + [(s * 1.12, yy, 3.55) for yy in (-2.75, -1.0, 1.0, 2.85)] + \
               [(s * 1.12, 3.0, 3.52), (s * 1.12, 3.05, 3.27)]
        m.tube(rail, 0.022, 'metal', 8)
        for i in range(6):
            yy = -2.0 + i * 0.95
            m.tube([(s * 1.12, yy, 3.25), (s * 1.12, yy, 3.55)], 0.016, 'metal', 6)
            m.cylinder((s * 1.12, yy, 3.3), 0.045, 0.03, 'z', 'dark', 10)
    # Side freight door, left (fixed shut): frame, rails, ribs, latches.
    a, b = door_y
    x = HALF_W
    m.bevel_box(x, x + 0.045, a, b, 0.86, 2.86, 'paint', 0.012)
    m.box(x + 0.044, x + 0.05, a + 0.1, b - 0.1, 1.42, 1.78, 'stripe')
    m.frame([(x + 0.045, a, 0.86), (x + 0.045, b, 0.86), (x + 0.045, b, 2.86), (x + 0.045, a, 2.86)], 0.035, 0.03, 'dark')
    for i in range(12):
        yy = a + 0.14 + i * (b - a - 0.28) / 11
        for z0, z1 in ((0.95, 1.38), (1.82, 2.76)):
            m.bevel_box(x + 0.04, x + 0.066, yy - 0.03, yy + 0.03, z0, z1, 'paint', 0.01)
    for z in (0.8, 2.92):
        m.bevel_box(x, x + 0.09, a - 0.12, b + 0.12, z - 0.03, z + 0.03, 'dark', 0.01)
    for yy in (a + 0.02, b - 0.02):
        for z in (1.15, 1.6, 2.45):
            m.bevel_box(x + 0.04, x + 0.1, yy - 0.05, yy + 0.05, z - 0.035, z + 0.035, 'metal', 0.01)
    m.tube([(x + 0.05, b - 0.22, 1.5), (x + 0.11, b - 0.22, 1.52), (x + 0.11, b - 0.22, 1.76), (x + 0.05, b - 0.22, 1.78)], 0.015, 'yellow', 8)
    # The ramp's outside control: a handle in a yellow-edged box by the back corner.
    m.bevel_box(HALF_W, HALF_W + 0.05, 6.5, 6.74, 1.48, 1.72, 'panel', 0.01)
    m.frame([(HALF_W + 0.05, 6.5, 1.48), (HALF_W + 0.05, 6.74, 1.48), (HALF_W + 0.05, 6.74, 1.72), (HALF_W + 0.05, 6.5, 1.72)], 0.025, 0.012, 'yellow')
    m.tube([(HALF_W + 0.05, 6.62, 1.55), (HALF_W + 0.1, 6.62, 1.57), (HALF_W + 0.1, 6.62, 1.66)], 0.014, 'red', 8)
    # Rear frame round the ramp opening.
    m.ring(body_profile(0.0), body_profile(0.2), y1 - 0.04, y1 + 0.03, 'stripe')
    # Roof: walkway, hatch, blade and whip antennas, drive shaft cover, beacon.
    m.box(-0.62, 0.62, -2.9, 3.0, ROOF_Z, ROOF_Z + 0.012, 'floor')
    cover = [[(px, yy, ROOF_Z - 0.02 + pz) for px, pz in profile(0.24, 0, 0.2, 0.02, 0.13, ())] for yy in (-3.1, 3.5)]
    m.loft(cover, 'paint')
    for i in range(6):
        yy = -2.6 + i * 1.05
        m.box(-0.25, 0.25, yy - 0.015, yy + 0.015, ROOF_Z, ROOF_Z + 0.19, 'stripe')
    for yy, s in ((-1.2, 1), (1.6, -1)):
        m.prism([(s * 0.85 - 0.012, yy, ROOF_Z), (s * 0.85 - 0.012, yy + 0.3, ROOF_Z), (s * 0.85 - 0.012, yy + 0.34, ROOF_Z + 0.32),
                 (s * 0.85 - 0.012, yy + 0.2, ROOF_Z + 0.32)], (0.024, 0, 0), 'white')
    m.tube([(0.8, 0.4, ROOF_Z), (0.8, 0.55, ROOF_Z + 0.55), (0.8, 0.9, ROOF_Z + 1.0)], 0.008, 'dark', 5)
    # Front pylon: a fairing under the front rotor, with vents.
    pylon = []
    for z, hw, ya, yb in ((ROOF_Z - 0.08, 0.95, -5.65, -2.95), (ROOF_Z + 0.12, 0.85, -5.45, -3.1), (3.55, 0.52, -4.95, -3.65), (3.62, 0.45, -4.88, -3.72)):
        pylon.append([(px, (ya + yb) / 2 + py, z) for px, py in profile(hw, -(yb - ya) / 2, (yb - ya) / 2, hw * 0.5, hw * 0.5, ())])
    m.loft(pylon, 'tower')
    for s in (1, -1):
        for i in range(4):
            m.bevel_box(s * 0.62, s * 0.8, -4.65 + i * 0.13, -4.6 + i * 0.13, 3.38, 3.42, 'seal', 0.008)
    # Belly beacon, search light and hook beam.
    m.cylinder((0, -1.5, 0.57), 0.07, 0.1, 'z', 'nav_red', 16)
    m.cylinder((0.5, 0.2, 0.55), 0.11, 0.12, 'z', 'dark', 20)
    m.cylinder((0.5, 0.2, 0.485), 0.095, 0.02, 'z', 'lamp', 20)
    m.frame([(-0.45, HOOK.y - 0.45, 0.6), (0.45, HOOK.y - 0.45, 0.6), (0.45, HOOK.y + 0.45, 0.6), (-0.45, HOOK.y + 0.45, 0.6)], 0.05, 0.03, 'yellow')
    m.bevel_box(-0.5, 0.5, HOOK.y - 0.06, HOOK.y + 0.06, 0.7, 0.82, 'dark', 0.01)
    cabin = Mesh()
    interior.build_cabin(cabin, y0, y1, body_profile, RAMP_HINGE_Z, HOOK.y)
    build_ramp_drive(cabin)
    return [m.split_fine().to_object('efp_body_fine'), m.to_object('efp_body'), cabin.to_object('efp_cabin')]


# --- Rear tower ----------------------------------------------------------------------------------------------------
TOWER = ((3.02, 1.62, 3.35, 7.02, 0.35), (3.3, 1.58, 3.55, 7.12, 0.42), (3.75, 1.28, 4.45, 7.3, 0.4), (4.4, 0.9, 5.55, 7.52, 0.32),
         (5.0, 0.6, 6.4, 7.74, 0.25), (5.14, 0.5, 6.55, 7.72, 0.22))


def tower_ring(z, hw, ya, yb, r):
    return [(px, (ya + yb) / 2 + py, z) for px, py in profile(hw, -(yb - ya) / 2, (yb - ya) / 2, r, r, ())]


def tower_at(z):
    """Half width, front and back of the tower at height z."""
    for a, b in zip(TOWER, TOWER[1:]):
        if a[0] <= z <= b[0]:
            t = (z - a[0]) / (b[0] - a[0])
            return [a[i] + (b[i] - a[i]) * t for i in (1, 2, 3)]
    return TOWER[-1][1:4]


def build_tower():
    m = Mesh()
    # Trimmed to sit on the rounded roof, clear of the cabin.
    roof = loft_object('cut_roof', [[(x, y, z) for x, z in body_profile(0.03)] for y in (0, 9)], 'tower')
    m.take(cut(loft_object('tower_shell', [tower_ring(*t) for t in TOWER], 'tower'), [roof]))
    for z in (3.75, 4.4, 5.0):              # panel joints
        hw, ya, yb = tower_at(z)
        t = [tower_ring(z + d, hw + 0.008, ya - 0.008, yb + 0.008, 0.33) for d in (-0.012, 0.012)]
        m.loft(t, 'stripe')
    for s in (1, -1):
        # Louvres laid on the sloping side, a big engine intake with a lip, and climbing steps.
        for z, y, w, n in ((3.95, 6.25, 0.6, 5), (4.62, 6.6, 0.42, 5)):
            for i in range(n):
                zz = z + i * 0.075
                hw = tower_at(zz)[0]
                m.prism([(s * (hw - 0.03), y - w / 2, zz), (s * (hw + 0.03), y - w / 2, zz), (s * (hw + 0.01), y - w / 2, zz + 0.045), (s * (hw - 0.03), y - w / 2, zz + 0.045)],
                        (0, w, 0), 'seal')
        c = Vector((s * 1.12, 4.55, 3.78))
        m.pipe(c, 0.33, 0.27, 0.75, 'y', 'stripe', 'dark', 28)
        m.cylinder(c + Vector((0, 0.1, 0)), 0.27, 0.04, 'y', 'dark', 24)
        for i in range(12):
            an = i * math.pi / 6
            m.tube([c + Vector((0, -0.08, 0)), c + Vector((math.cos(an) * 0.26, -0.08, math.sin(an) * 0.26))], 0.012, 'metal', 4)
        m.cylinder(c + Vector((0, -0.12, 0)), 0.07, 0.12, 'y', 'metal', 16)
        for i in range(5):
            z = 3.5 + i * 0.32
            hw = tower_at(z)[0]
            y = 5.0 + i * 0.36
            m.tube([(s * (hw - 0.05), y, z), (s * (hw + 0.07), y, z), (s * (hw + 0.07), y + 0.22, z), (s * (hw - 0.05), y + 0.22, z)], 0.013, 'dark', 6)
        # Exhaust pair at the tower's base, facing back.
        c = Vector((s * 0.4, 7.42, 4.12))
        m.pipe(c, 0.27, 0.235, 0.85, 'y', 'metal', 'soot', 32)
        m.pipe(c + Vector((0, 0.36, 0)), 0.285, 0.235, 0.08, 'y', 'dark', 'soot', 32)
        m.cylinder(c + Vector((0, 0.05, 0)), 0.235, 0.02, 'y', 'soot', 24)
        m.cylinder((s * 1.3, 7.09, 3.36), 0.06, 0.06, 'y', 'nav_red', 16)
    # Chevrons on the sloping back, under the exhausts.
    def back(x, z):
        return Vector((x, tower_at(z)[2] + 0.012, z))
    m.sheet([back(-1.05, 3.32), back(1.05, 3.32), back(0.95, 3.74), back(-0.95, 3.74)], 'yellow')
    for i in range(3):
        z = 3.3 + i * 0.17
        for s in (1, -1):
            pts = [(0, z + 0.17), (0, z + 0.26), (s * 0.98, z - 0.02), (s * 0.98, z - 0.11)]
            pts = [(x, min(max(q, 3.325), 3.735)) for x, q in pts]
            m.sheet([back(x, q) + Vector((0, 0.004, 0)) for x, q in pts], 'stripe')
    m.cylinder((0, 6.45, 5.2), 0.06, 0.12, 'z', 'nav_red', 16)
    m.cylinder((0, 7.8, 4.85), 0.045, 0.08, 'y', 'lamp', 14)
    return [m.split_fine().to_object('efp_tower_fine'), m.to_object('efp_tower')]


# --- Rotors --------------------------------------------------------------------------------------------------------
AIRFOIL = [(0.5, 0.0), (0.4, 0.045), (0.2, 0.062), (-0.1, 0.05), (-0.5, 0.004), (-0.5, -0.004), (-0.1, -0.035), (0.2, -0.045), (0.4, -0.032)]


STUB_R = 1.8                    # metres of blade left on the hub when a rotor breaks


def build_rotor(prefix, hub, phase_deg, spin):
    """Mast, swashplate, hub with grips, dampers and pitch links, and three drooping, twisted blades; plus a blur disc.
    The blades past STUB_R are a mesh of their own, which the game takes away when the rotor hits something."""
    m, outer = Mesh(), Mesh()          # drawn round 0, 0, 0: the game turns them about the object's own origin
    h = Mesh()
    h.cylinder((0, 0, -0.28), 0.13, 0.62, 'z', 'metal', 24)
    h.cylinder((0, 0, -0.4), 0.42, 0.06, 'z', 'dark', 32)
    h.cylinder((0, 0, -0.27), 0.33, 0.05, 'z', 'metal', 32)       # swashplate, still and turning halves
    h.cylinder((0, 0, -0.215), 0.31, 0.045, 'z', 'dark', 32)
    h.cylinder((0, 0, 0), 0.3, 0.2, 'z', 'dark', 24)
    h.cylinder((0, 0, 0.12), 0.24, 0.05, 'z', 'metal', 24)
    h.cylinder((0, 0, 0.19), 0.12, 0.1, 'z', 'dark', 16)
    for i in range(12):
        a = i * math.pi / 6
        h.cylinder((math.cos(a) * 0.19, math.sin(a) * 0.19, 0.155), 0.018, 0.03, 'z', 'metal', 6)
    m.add(h)
    for i in range(BLADES):
        b = Mesh()
        b.bevel_box(0.2, 0.56, -0.13, 0.13, 0.05, 0.085, 'metal', 0.01)
        b.bevel_box(0.2, 0.56, -0.13, 0.13, -0.085, -0.05, 'metal', 0.01)
        b.cylinder((0.46, 0, 0), 0.05, 0.26, 'z', 'dark', 14)
        b.cylinder((0.75, 0, 0), 0.095, 0.55, 'x', 'dark', 18)
        b.cylinder((0.6, 0, 0), 0.12, 0.05, 'x', 'metal', 18)
        b.cylinder((0.95, 0, 0), 0.12, 0.05, 'x', 'metal', 18)
        b.tube([(0.22, spin * -0.25, 0.0), (0.82, spin * -0.14, 0.0)], 0.035, 'metal', 10)     # lag damper
        b.tube([(0.3, spin * 0.24, -0.2), (0.62, spin * 0.24, -0.02)], 0.016, 'metal', 8)       # pitch link
        b.bevel_box(0.58, 0.7, *sorted((spin * 0.02, spin * 0.28)), -0.035, 0.035, 'dark', 0.01)
        for z in (0.07, -0.07):
            b.bevel_box(0.95, 1.42, -0.11, 0.11, z - 0.012, z + 0.012, 'metal', 0.006)
        for x in (1.15, 1.32):
            for y in (-0.055, 0.055):
                b.cylinder((x, y, 0), 0.02, 0.19, 'z', 'dark', 8)
        # Blade: cuff, then constant chord with 10 degrees of twist, thinner and cut back at the tip.
        stub = [(1.05, 0.24, 1.6), (1.35, 0.3, 1.4), (STUB_R, CHORD, 1.15)]
        stations = stub[-1:] + [(r, CHORD, 1.0) for r in (2.6, 3.6, 4.6, 5.6, 6.6, 7.3)]
        tip = [(7.3, CHORD, 1.0), (7.65, CHORD, 1.0), (7.9, CHORD * 0.86, 0.8), (ROTOR_R, CHORD * 0.6, 0.5)]
        away = Mesh()
        for part, mat, mesh in ((stub, 'blade', b), (stations, 'blade', away), (tip, 'yellow', away)):
            rings = []
            for r, c, thick in part:
                tw = math.radians(8 - 10 * r / ROTOR_R)
                ring = []
                for cx, cz in AIRFOIL:
                    y, z = cx * c - (0.1 if c > 0.5 else 0), cz * CHORD * thick
                    ring.append((r, spin * (y * math.cos(tw) - z * math.sin(tw)),
                                 y * math.sin(tw) + z * math.cos(tw) - 0.0055 * max(0, r - 1) ** 2))
                rings.append(ring)
            mesh.loft(rings, mat)
        turn = Matrix.Rotation(math.radians(phase_deg + i * 360 / BLADES), 4, 'Z')
        m.add(b, turn)
        outer.add(away, turn)
    head, blades = m.to_object(f'efp_rotor_{prefix}_head'), outer.to_object(f'efp_rotor_{prefix}_blades')
    head.location = blades.location = hub
    d = Mesh()
    d.cylinder(hub + Vector((0, 0, 0.02)), ROTOR_R, 0.01, 'z', 'blur_' + prefix, 64)
    return head, blades, d.to_object(f'efp_rotor_{prefix}_blur')


# --- Ramp, gear, hook ----------------------------------------------------------------------------------------------



def build_ramp():
    """Rear loading ramp, hinged at the floor's rear edge; modelled closed. Its inside face is the drive-on surface."""
    m = Mesh()
    z0, z1, w = RAMP_HINGE_Z, 3.06, 1.46
    ya, yb = TAIL_Y - 0.03, TAIL_Y + 0.09
    m.prism([(w, ya, z0), (w, ya, 2.75), (1.18, ya, z1), (-1.18, ya, z1), (-w, ya, 2.75), (-w, ya, z0)], (0, yb - ya, 0), 'ramp')
    for x in (-1.0, -0.34, 0.34, 1.0):                       # stiffeners outside, roller tracks inside
        m.bevel_box(x - 0.05, x + 0.05, yb, yb + 0.04, z0 + 0.08, z1 - 0.12, 'stripe', 0.012)
        m.box(x - 0.06, x + 0.06, ya - 0.012, ya, z0 + 0.05, z1 - 0.12, 'metal')
    for i in range(12):                                      # anti-slip strips
        z = z0 + 0.12 + i * 0.165
        for a, b in ((-0.92, -0.42), (-0.26, 0.26), (0.42, 0.92)):
            m.box(a, b, ya - 0.008, ya, z, z + 0.025, 'seal')
    for s in (1, -1):                                        # hazard edges
        for i in range(9):
            z = z0 + 0.08 + i * 0.19
            m.sheet([(s * 1.12, ya - 0.003, z), (s * 1.42, ya - 0.003, z + 0.12), (s * 1.42, ya - 0.003, z + 0.21), (s * 1.12, ya - 0.003, z + 0.09)], 'yellow')
        m.box(s * 0.8, s * 0.9, yb + 0.0, yb + 0.05, 1.7, 1.9, 'metal')
        m.cylinder((s * 1.2, TAIL_Y + 0.02, z0), 0.05, 0.4, 'x', 'metal', 12)
        m.bevel_box(s * 1.36, s * 1.44, ya - 0.04, ya + 0.02, z0 + ARM_R - 0.11, z0 + ARM_R + 0.03, 'dark', 0.01)
    m.prism([(-1.18, ya, z1), (1.18, ya, z1), (1.18, yb, z1 - 0.02), (-1.18, yb, z1 - 0.02)], (0, 0, 0.05), 'metal')
    for s in (1, -1):                                        # curved, toothed racks, driven by the gears of build_ramp_drive
        for i in range(27):
            q = [math.radians(90 + (i + k) * ARM_SWEEP / 27) for k in (0, 1)]
            pts = [(s * 1.4, TAIL_Y + math.cos(a) * r, z0 + math.sin(a) * r) for a, r in
                   ((q[0], ARM_R - 0.045), (q[1], ARM_R - 0.045), (q[1], ARM_R), (q[0], ARM_R))]
            m.prism(pts, (s * 0.035, 0, 0), 'metal')
            a = sum(q) / 2
            m.box(s * 1.417 - 0.014, s * 1.417 + 0.014, TAIL_Y + math.cos(a) * (ARM_R + 0.01) - 0.014, TAIL_Y + math.cos(a) * (ARM_R + 0.01) + 0.014,
                  z0 + math.sin(a) * (ARM_R + 0.01) - 0.014, z0 + math.sin(a) * (ARM_R + 0.01) + 0.014, 'dark')
    # The latch in the middle of the back: a recessed plate and a lift handle.
    m.bevel_box(-0.17, 0.17, yb, yb + 0.05, 1.68, 1.92, 'dark', 0.012)
    m.tube([(-0.11, yb + 0.05, 1.8), (-0.11, yb + 0.1, 1.8), (0.11, yb + 0.1, 1.8), (0.11, yb + 0.05, 1.8)], 0.017, 'yellow', 8)
    m.text('KEEP CLEAR', 0.2, (0, yb + 0.004, 1.35), 'back', 'yellow', 0.0)
    return m.to_pivot('efp_ramp', (0, TAIL_Y, z0))


def pinion_place():
    a, r = math.radians(PINION_AT), ARM_R + 0.012 + PINION_R
    return TAIL_Y + math.cos(a) * r, RAMP_HINGE_Z + math.sin(a) * r


def build_ramp_drive(m):
    """What lowers the ramp, added to the cabin: on each side wall a motor and gearbox, whose gear grips the ramp's curved
    rack, a roller behind the rack that keeps it in the gear, and a slot in the floor for the rack to go down."""
    y, z = pinion_place()
    a = math.radians(PINION_AT)
    for s in (1, -1):
        def box(x0, x1, y0, y1, z0, z1, mat, bevel):
            m.bevel_box(*sorted((s * x0, s * x1)), y0, y1, z0, z1, mat, bevel)
        box(1.45, 1.62, y - 0.2, y + 0.06, z - 0.16, z + 0.62, 'metal', 0.01)                  # plate on the wall
        box(1.345, 1.46, y - 0.13, y + 0.05, z + 0.055, z + 0.2, 'dark', 0.015)                 # gearbox over the gear
        box(1.345, 1.375, y - 0.06, y + 0.05, z - 0.055, z + 0.08, 'dark', 0.008)               # cheek that holds its shaft
        m.cylinder((s * 1.4, y, z), 0.016, 0.13, 'x', 'chrome', 12)
        m.cylinder((s * 1.4, y - 0.04, z + 0.34), 0.055, 0.28, 'z', 'yellow', 20)               # motor
        for q in (0.215, 0.465):
            m.cylinder((s * 1.4, y - 0.04, z + q), 0.062, 0.03, 'z', 'dark', 20)
        m.cylinder((s * 1.4, y - 0.04, z + 0.49), 0.03, 0.03, 'z', 'metal', 12)
        for q in (0.0, 0.03):                                                                   # hoses up the wall
            m.tube([(s * 1.4, y - 0.07 - q, z + 0.44), (s * 1.42, y - 0.14 - q, z + 0.5), (s * 1.46, y - 0.15 - q, z + 0.7), (s * 1.47, y - 0.15 - q, 2.7)], 0.011, 'rubber', 6)
        ry, rz = TAIL_Y + math.cos(a) * (ARM_R - 0.075), RAMP_HINGE_Z + math.sin(a) * (ARM_R - 0.075)
        m.cylinder((s * 1.4175, ry, rz), 0.028, 0.045, 'x', 'chrome', 14)
        m.cylinder((s * 1.43, ry, rz), 0.012, 0.12, 'x', 'dark', 8)
        for x, y2, z2 in ((1.45, y - 0.17, z - 0.13), (1.45, y - 0.17, z + 0.58), (1.45, y + 0.03, z + 0.58), (1.45, y - 0.17, z + 0.25)):
            m.cylinder((s * x, y2, z2), 0.012, 0.02, 'x', 'dark', 6)
        box(1.37, 1.465, TAIL_Y - ARM_R - 0.07, TAIL_Y - ARM_R + 0.09, RAMP_HINGE_Z, RAMP_HINGE_Z + 0.006, 'metal', 0.002)
        box(1.39, 1.445, TAIL_Y - ARM_R - 0.05, TAIL_Y - ARM_R + 0.07, RAMP_HINGE_Z + 0.004, RAMP_HINGE_Z + 0.008, 'seal', 0.001)


def build_ramp_gears():
    """The two gears, one mesh: they share an axis, so the game turns them together as the ramp moves."""
    m = Mesh()
    y, z = pinion_place()
    for s in (1, -1):
        m.cylinder((s * 1.4175, y, z), PINION_R - 0.008, 0.045, 'x', 'chrome', 20)
        for i in range(10):
            a = i * math.pi / 5
            q = [(a - 0.13, PINION_R - 0.012), (a + 0.13, PINION_R - 0.012), (a + 0.07, PINION_R + 0.011), (a - 0.07, PINION_R + 0.011)]
            pts = [(s * 1.4175 - 0.02, y + math.cos(t) * r, z + math.sin(t) * r) for t, r in q]
            m.prism(pts, (0.04, 0, 0), 'chrome')
    return m.to_pivot('efp_ramp_gears', (0, y, z))


def build_gear(key, x, y):
    """The fixed half of a wheel leg: the shock absorber's sleeve with its braces, hose, guide eye and a taxi lamp."""
    m = Mesh()
    s = 1 if x > 0 else -1
    m.lathe((x, y, 0.79), [(0, 0.05), (0, 0.082), (0.035, 0.088), (0.05, 0.078), (0.2, 0.078), (0.21, 0.09), (0.25, 0.09), (0.26, 0.078), (0.42, 0.078)], 'z', 'white', 20)
    m.cylinder((x, y, 0.8), 0.091, 0.018, 'z', 'yellow', 20)
    m.bevel_box(x - 0.055, x + 0.055, y - 0.13, y - 0.05, 0.88, 0.98, 'metal', 0.01)
    for k in (1, -1):                                       # the drag brace, a pair of rods up into the belly
        m.tube([(x + k * 0.05, y - 0.1, 0.93), (x + k * 0.12, y - 0.62, 1.05)], 0.024, 'metal', 8)
        m.cylinder((x + k * 0.05, y - 0.1, 0.93), 0.035, 0.03, 'x', 'dark', 10)
    if key[0] == 'r':                                       # the eye the guide rod slides through; the front wheels steer
        m.bevel_box(x - 0.03, x + 0.03, y + 0.06, y + 0.165, 0.83, 0.88, 'dark', 0.008)
        m.pipe((x, y + 0.15, 0.855), 0.032, 0.018, 0.07, 'z', 'dark', 'seal', 10)
    m.tube([(x + s * 0.07, y - 0.05, 1.05), (x + s * 0.1, y - 0.07, 0.92), (x + s * 0.09, y - 0.06, 0.82), (x + s * 0.075, y - 0.03, 0.81)], 0.01, 'rubber', 6)
    m.lathe((x, y - 0.15, 0.93), [(0, 0.0), (0, 0.03), (-0.05, 0.045), (-0.055, 0.045), (-0.05, 0.0)], 'y', 'dark', 12)
    m.cylinder((x, y - 0.203, 0.93), 0.038, 0.006, 'y', 'lamp', 12)
    return m.to_object(f'efp_gear_{key}')


def build_wheels(key, x, y):
    """The sliding half, in three objects: the fork, brakes and bright piston that runs up into the sleeve, which move with
    the leg, then the rims and the grooved tyres, which roll (make_packhorse_jbeam.py)."""
    m, rim, rubber = Mesh(), Mesh(), Mesh()
    tyre = [(-0.5, 0.62), (-0.52, 0.72), (-0.5, 0.86), (-0.43, 0.95), (-0.34, 0.99), (-0.32, 1.0), (-0.24, 1.0), (-0.23, 0.965), (-0.19, 0.965), (-0.18, 1.0),
            (-0.04, 1.0), (-0.03, 0.965), (0.03, 0.965), (0.04, 1.0), (0.18, 1.0), (0.19, 0.965), (0.23, 0.965), (0.24, 1.0), (0.32, 1.0), (0.34, 0.99),
            (0.43, 0.95), (0.5, 0.86), (0.52, 0.72), (0.5, 0.62)]
    for off in (-0.16, 0.16):
        c = Vector((x + off, y, WHEEL_R))
        out = 1 if off > 0 else -1
        rubber.lathe(c, [(a * WHEEL_W, r * WHEEL_R) for a, r in tyre], 'x', 'rubber', 30)
        for k in (1, -1):                                   # a moulded ring on each wall
            rubber.lathe(c + Vector((k * 0.1135, 0, 0)), [(0, 0.345), (k * 0.004, 0.35), (k * 0.004, 0.358), (0, 0.363)], 'x', 'rubber', 30)
        rim.lathe(c, [(-0.1, 0.285), (-0.1, 0.27), (0.085, 0.27), (0.1, 0.29), (0.108, 0.285), (0.1, 0.262), (0.05, 0.245), (0.035, 0.21), (0.055, 0.12), (0.075, 0.11), (0.078, 0.0)], 'x', 'white', 26, flip=out < 0)
        rim.lathe(c + Vector((out * 0.076, 0, 0)), [(0, 0.075), (0.03, 0.07), (0.045, 0.05), (0.048, 0.0)], 'x', 'metal', 16, flip=out < 0)
        for i in range(10):
            an = i * math.pi / 5
            d = Vector((0, math.cos(an), math.sin(an)))
            rim.cylinder(c + d * 0.17 + Vector((out * 0.044, 0, 0)), 0.024, 0.012, 'x', 'seal', 8)               # cooling holes
            rim.cylinder(c + d * 0.095 + Vector((out * 0.08, 0, 0)), 0.011, 0.02, 'x', 'metal', 6)               # wheel nuts
        rim.cylinder(c - Vector((out * 0.085, 0, 0)), 0.2, 0.014, 'x', 'metal', 24)                              # brake disc
        m.bevel_box(*sorted((c.x - out * 0.115, c.x - out * 0.06)), y + 0.1, y + 0.21, WHEEL_R - 0.07, WHEEL_R + 0.07, 'red', 0.012)
        m.tube([(c.x - out * 0.09, y + 0.16, WHEEL_R + 0.07), (x + out * 0.03, y + 0.12, 0.6), (x + out * 0.03, y + 0.06, 0.62)], 0.008, 'rubber', 6)
    m.cylinder((x, y, WHEEL_R), 0.055, 0.42, 'x', 'dark', 16)
    m.bevel_box(x - 0.045, x + 0.045, y - 0.075, y + 0.075, WHEEL_R - 0.08, WHEEL_R + 0.1, 'white', 0.02, 2)
    m.lathe((x, y, 0.53), [(0, 0.0), (0, 0.072), (0.03, 0.07), (0.05, 0.052), (0.05, 0.0)], 'z', 'dark', 16)
    m.cylinder((x, y, 0.86), 0.048, 0.6, 'z', 'chrome', 20)
    if key[0] == 'r':                                       # guide rod, so the rear wheels cannot twist
        m.bevel_box(x - 0.02, x + 0.02, y + 0.05, y + 0.17, 0.475, 0.51, 'dark', 0.006)
        m.cylinder((x, y + 0.15, 0.79), 0.013, 0.6, 'z', 'metal', 8)
    else:                                                   # the steering arms, to a collar round the piston
        for k in (1, -1):
            m.tube([(x + k * 0.03, y - 0.05, 0.53), (x + k * 0.085, y - 0.14, 0.62), (x + k * 0.05, y - 0.06, 0.74)], 0.014, 'metal', 8)
        m.cylinder((x, y, 0.745), 0.066, 0.05, 'z', 'dark', 16)
    m.frame([(x - 0.035, y - 0.077, WHEEL_R - 0.05), (x + 0.035, y - 0.077, WHEEL_R - 0.05), (x + 0.035, y - 0.077, WHEEL_R), (x - 0.035, y - 0.077, WHEEL_R)], 0.012, 0.012, 'yellow')
    return [m.to_object(f'efp_wheels_{key}'), rim.to_object(f'efp_rim_{key}'), rubber.to_object(f'efp_tyre_{key}')]


def build_straps(place, y):
    """Two ratchet straps over one of the hold's XL cargo boxes, down to rings in the floor. The box is the game's own mesh."""
    m = Mesh()
    w, _long, high = XL_BOX
    half, top = w / 2, HOLD_Z + high
    for yy in (y - 0.3, y + 0.3):
        m.prism([(-half - 0.16, yy - 0.025, HOLD_Z), (-half - 0.004, yy - 0.025, top + 0.004), (half + 0.004, yy - 0.025, top + 0.004), (half + 0.16, yy - 0.025, HOLD_Z),
                 (half + 0.152, yy - 0.025, HOLD_Z), (half, yy - 0.025, top), (-half, yy - 0.025, top), (-half - 0.152, yy - 0.025, HOLD_Z)], (0, 0.05, 0), 'yellow')
        m.bevel_box(half + 0.05, half + 0.11, yy - 0.04, yy + 0.04, HOLD_Z + 0.4, HOLD_Z + 0.55, 'metal', 0.01)
        for x in (-half - 0.156, half + 0.156):
            m.bevel_box(x - 0.035, x + 0.035, yy - 0.045, yy + 0.045, HOLD_Z - 0.02, HOLD_Z + 0.02, 'metal', 0.006)
    return m.to_object('efp_straps_' + place)


def build_hook():
    m = Mesh()
    y, z = HOOK.y, HOOK.z
    m.tube([(0, y, 0.76), (0, y, z + 0.16)], 0.018, 'metal', 8)
    m.bevel_box(-0.07, 0.07, y - 0.05, y + 0.05, z + 0.05, z + 0.2, 'yellow', 0.015)
    pts = [(0, y, z + 0.06), (0.0, y + 0.02, z), (0, y + 0.1, z - 0.05), (0, y + 0.1, z - 0.15), (0, y, z - 0.2), (0, y - 0.09, z - 0.15), (0, y - 0.1, z - 0.07)]
    m.tube(pts, 0.032, 'yellow', 10)
    m.tube([(0, y - 0.1, z - 0.06), (0, y + 0.0, z + 0.04)], 0.012, 'metal', 6)
    return m.to_object('efp_hook_c')


# --- Scene and export ----------------------------------------------------------------------------------------------
def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    make_materials()
    objects = build_cab() + interior.build_needles() + interior.build_controls() + build_body() + build_tower() + [build_ramp(), build_ramp_gears(), build_hook()]
    objects += [build_straps(place, y) for place, y in HOLD]
    objects += [build_gear(k, x, y) for k, (x, y) in WHEELS.items()] + [ob for k, (x, y) in WHEELS.items() for ob in build_wheels(k, x, y)]
    for prefix, hub, phase, spin in (('f', FRONT_HUB, 0, 1), ('r', REAR_HUB, 60, -1)):
        objects += build_rotor(prefix, hub, phase, spin)
    total = 0
    for ob in objects:
        ob.data.calc_loop_triangles()
        n = len(ob.data.loop_triangles)
        total += n
        print(f'{ob.name:24} {n:7} triangles')
    print(f'{"total":24} {total:7} triangles')
    return objects


def export_dae(path):
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.wm.collada_export(filepath=path, apply_modifiers=True, triangulate=True, use_object_instantiation=False,
                              export_global_forward_selection='Y', export_global_up_selection='Z')
    # A tenth of a millimetre is plenty: shorter numbers halve the file.
    with open(path, encoding='utf-8') as f:
        text = f.read()
    text = re.sub(r'(<float_array[^>]*>)([^<]*)', lambda a: a[1] + ' '.join(f'{round(float(n), 4):g}' for n in a[2].split()), text)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)


if __name__ == '__main__':
    args = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    out = args[0] if args else os.path.abspath('ef_packhorse.dae')
    build()
    export_dae(out)
    if len(args) > 1:
        import lifter_preview
        lifter_preview.render(args[1], RAMP_OPEN_DEG, DOOR_OPEN_DEG, args[2:])
