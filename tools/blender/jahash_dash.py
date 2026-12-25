"""The cockpit front of MadMerick's EF-3 Jahash for export_jahash.py: it opens the cowling's lid over the pilots, lines the
sides, and builds the dash with its dials, needles and warning lights from jahash_gauges.py. The instruments' cases and
needles are drawn by the Waler's helpers (lifter_interior.py), in this aircraft's materials."""
import math
import sys
from pathlib import Path

import bpy
import bmesh
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import jahash_gauges as G  # noqa: E402
import jahash_skin as skin  # noqa: E402
import lifter_mesh  # noqa: E402
from jahash_materials import MATERIALS  # noqa: E402
from lifter_interior import case, gauge, pointer  # noqa: E402
from lifter_mesh import Mesh  # noqa: E402

FIREWALL_Y, SEAT_Y = -2.0, -1.07        # the cowling is open above from behind the dash back to the cabin
OLD = ('Instrument hood', 'MFD')        # pieces in the .blend that this dash takes the place of
# The Waler helpers' names for materials: ours.
SAME = {'trim': 'inner', 'metal': 'alloy', 'seal': 'gasket', 'dark': 'rubber', 'orange': 'needle', 'mark': 'mark',
        'dial': 'dial', 'graphite': 'inner', 'ivory': 'ivory', 'cabin': 'cabin', 'alloy': 'alloy', 'needle': 'needle', 'ball': 'dial'}
SAME.update({f'lamp{i}': f'lamp{i}' for i in range(len(G.LAMPS))})
UPRIGHT = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0))).to_4x4()           # a, b, c to x, z, y


def use_our_materials():
    for theirs, ours in SAME.items():
        lifter_mesh.MAT[theirs] = bpy.data.materials[MATERIALS[ours][0]]
    lifter_mesh.on_dials = G.on_dials


def open_cowling(ob):
    """Takes off the cowling's flat lid behind the firewall and its closed back end, both of which hid the cockpit, and
    returns a lining for its sides, floor and firewall, facing in."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.transform(ob.matrix_world)
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(0, FIREWALL_Y, 0), plane_no=(0, 1, 0))
    bm.normal_update()
    middle = {f: f.calc_center_median() for f in bm.faces}
    gone = [f for f, c in middle.items() if c.y > SEAT_Y - 1e-4 or c.y > FIREWALL_Y and f.normal.z > 0.99 and c.z > 2.1]
    bmesh.ops.delete(bm, geom=gone, context='FACES')
    inside = bm.copy()
    bmesh.ops.delete(inside, geom=[f for f in inside.faces if f.calc_center_median().y < FIREWALL_Y], context='FACES')
    for v in inside.verts:
        v.co.x *= 0.985
        v.co.z += 0.012 if v.co.z < 1.2 else 0
    bmesh.ops.reverse_faces(inside, faces=inside.faces)
    # The firewall closes the front, from side to side.
    ring = sorted((v for v in inside.verts if abs(v.co.y - FIREWALL_Y) < 1e-4), key=lambda v: math.atan2(v.co.z - 1.5, -v.co.x))
    wall = inside.faces.new(ring)
    wall.normal_update()
    if wall.normal.y < 0:
        wall.normal_flip()
    out = ob.data.copy()
    bm.transform(ob.matrix_world.inverted())
    bm.to_mesh(out)
    ob.data = out
    lining = Mesh()
    lining.from_bm(inside, 'cabin')
    return lining


def finish(m, name, origin):
    """A Mesh drawn round its own middle, as an object standing at origin with its pictures laid on."""
    ob = m.to_object(name)
    ob.location = origin
    for p in ob.data.polygons:
        p.use_smooth = True
    ob.data.set_sharp_from_angle(angle=math.radians(35))
    layer = ob.data.uv_layers.new(name='UVMap').data
    for p in ob.data.polygons:
        key = SAME[m.mats[p.index]]
        plain = [skin.uv(key, 'body', ob.data.vertices[v].co, p.normal) for v in p.vertices]
        for i, c in zip(p.loop_indices, m.uvs.get(p.index, plain)):
            layer[i].uv = c
    return ob


def dash():
    """The panel, flat: a = right, b = up, c = out towards the pilot."""
    m, h, top = Mesh(), G.HALF, G.HIGH
    m.prism([(-h, 0.03, 0), (-h + 0.04, 0, 0), (h - 0.04, 0, 0), (h, 0.03, 0), (h, top - 0.06, 0), (h - 0.08, top, 0), (-h + 0.08, top, 0),
             (-h, top - 0.06, 0)], (0, 0, -0.03), 'graphite')
    for name, (a, b, r) in G.FACES.items():
        if name == 'horizon':
            case(m, a, b, r, True)
            m.raw([(a - r * 0.07, b + r * 0.6, 0.012), (a + r * 0.07, b + r * 0.6, 0.012), (a, b + r * 0.73, 0.012)], [(0, 1, 2)], 'needle')
        elif name == 'slip':
            case(m, a, b, r)
            m.disc('slip', a, b, r * 0.9, 0.0065)
        else:
            gauge(m, a, b, r, name.removesuffix('_2'), knob=name.startswith('alt'))
    w, tall = G.LAMP_SIZE
    for i, (a, b) in enumerate(G.LAMP_AT):
        m.bevel_box(a - w / 2 - 0.004, a + w / 2 + 0.004, b - tall / 2 - 0.004, b + tall / 2 + 0.004, 0, 0.006, 'dark')
        m.picture(f'warn{i}', a, b, w, tall, 0.0065)
        m.picture(f'lit{i}', a, b, w, tall, 0.0085, f'lamp{i}')
    m.bevel_box(0.27, 0.55, 0.115, 0.193, 0, 0.004, 'dark')
    m.picture('placard', 0.41, 0.154, 0.27, 0.071, 0.0045)
    # The passenger's locker, and a grab rail under the panel.
    m.bevel_box(0.25, 0.57, 0.015, 0.1, 0, 0.012, 'cabin')
    m.box(0.385, 0.435, 0.078, 0.088, 0.012, 0.024, 'metal')
    for a in (-0.53, -0.41, -0.29):
        m.cylinder((a, 0.045, 0.004), 0.017, 0.014, 'z', 'dark', 16)
        m.box(a - 0.0012, a + 0.0012, 0.045, 0.06, 0.011, 0.0125, 'mark')
    return m


def build():
    """Everything fixed as one object, and each thing that moves as another with its origin where it turns."""
    lean = Matrix.Rotation(math.radians(G.TILT_DEG), 4, 'X')
    flat = dash()
    fixed = Mesh().add(flat, Matrix.Translation(G.DASH) @ lean @ UPRIGHT)
    x, y, z = G.on_dash(0, G.HIGH, 0)
    # The visor over the dials, reaching over the firewall.
    fixed.bevel_box(-0.79, 0.79, FIREWALL_Y - 0.12, y + 0.075, z - 0.002, z + 0.026, 'dark', 0.012, 3)
    for s in (-1, 1):                   # each yoke's column, on to the panel
        fixed.cylinder((s * 0.415, -1.81, 1.863), 0.027, 0.24, 'y', 'metal', 16)
    out = [finish(fixed, 'efj_dash', (0, 0, 0))]
    for name, _value, _per, a, b, r, zero, length, mat in G.NEEDLES:
        n = Mesh()
        pointer(n, 0, 0, zero, r, length, mat)
        out.append(finish(Mesh().add(n, UPRIGHT), 'efj_needle_' + name, G.on_dash(a, b, 0.0115 + 0.0008 * ('short' in name))))
    name, _value, _per, a, b, r = G.HORIZON
    out.append(finish(Mesh().add(Mesh().disc('ball', 0, 0, r * 0.9, 0.0065), UPRIGHT), 'efj_needle_' + name, G.on_dash(a, b, 0)))
    name, _value, _per, a, b, r = G.WINGS
    n, c = Mesh(), G.WINGS_BACK
    for s in (1, -1):
        n.box(*sorted((s * r * 0.2, s * r * 0.55)), -r * 0.03, r * 0.03, c, c + 0.003, 'needle')
        n.box(*sorted((s * r * 0.2, s * r * 0.26)), -r * 0.12, r * 0.03, c, c + 0.003, 'needle')
    n.box(-r * 0.03, r * 0.03, -r * 0.03, r * 0.03, c, c + 0.003, 'needle')
    out.append(finish(Mesh().add(n, UPRIGHT), 'efj_needle_' + name, G.on_dash(a, b, 0.0125 - c)))
    name, _value, _per, a, b = G.SLIP
    n = Mesh()
    n.cylinder((0, -G.SLIP_R, 0.009), 0.0055, 0.004, 'z', 'dark', 16)
    out.append(finish(Mesh().add(n, UPRIGHT), 'efj_needle_' + name, G.on_dash(a, b, 0)))
    return out


def pose(objects, shown):
    """Turns the needles as the game does, for a picture. shown = electrics value to its number."""
    tilt = math.radians(G.TILT_DEG)
    for name, value, per, *_ in G.NEEDLES + [G.HORIZON, G.SLIP]:
        ob = objects['efj_needle_' + name]
        ob.rotation_mode = 'QUATERNION'
        ob.rotation_quaternion = (Matrix.Rotation(tilt, 3, 'X') @ Matrix.Rotation(math.radians(shown.get(value, 0) * per), 3, Vector((0, -1, 0)))).to_quaternion()
    name, value, per, *_ = G.WINGS
    objects['efj_needle_' + name].rotation_euler.x = tilt + math.radians(shown.get(value, 0) * per)
