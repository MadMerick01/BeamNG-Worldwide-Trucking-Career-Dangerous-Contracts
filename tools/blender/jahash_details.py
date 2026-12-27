"""The fittings of MadMerick's EF-3 Jahash for export_jahash.py: the cabin windows, and everything small that a working bush
plane carries outside, in the freight bay and at the pilots' seats. Drawn with the Waler's helpers (lifter_mesh.py) in this
aircraft's materials. Each function returns the pieces for one mesh, so that they break away and turn with their part."""
import math
import sys
from pathlib import Path

import bmesh
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import jahash_layout as L  # noqa: E402
from lifter_mesh import Mesh  # noqa: E402

SKIN, LINING = 1.0, 0.964               # half the cabin's width outside and inside
HOOPS = [-0.64 + i * 0.514 for i in range(7)]
BAYS = [(a + b) / 2 for a, b in zip(HOOPS, HOOPS[1:])]
WINDOWS = [BAYS[1], BAYS[3], BAYS[4], BAYS[5]]                          # one between each pair of hoops but two
WINDOW_W, WINDOW_Z, CORNER = 0.38, (2.02, 2.36), 0.09
ROOF = ((-1.07, 2.892), (-0.52, 2.893), (0.7, 2.842), (1.98, 2.749), (2.68, 2.676), (3.16, 2.617))
NOSE = ((-3.84, 0.525), (-3.52, 0.552), (-3.12, 0.584), (-2.82, 0.60), (-2.48, 0.674), (-2.29, 0.753), (-2.083, 0.818), (-1.88, 0.879),
        (-1.42, 0.974), (-1.07, 1.0))


def between(rows, y):
    for (a, p), (b, q) in zip(rows, rows[1:]):
        if y <= b:
            return p + (q - p) * max(0, y - a) / (b - a)
    return rows[-1][1]


def wing_skin(x, y, top=True):
    """The height of the wing's skin at a place on it."""
    c = 1 - 2 * (y + 0.535) / 1.9
    return L.wing_z(x) + (1 if top else -1) * 0.124 * math.sqrt(max(0, 1 - c * c)) * (1 + 0.42 * c)


def window(y, grow=0.0):
    """A window's outline as (y, z): a rectangle with its corners cut."""
    w, (z0, z1), c = WINDOW_W / 2 + grow, WINDOW_Z, CORNER
    z0, z1 = z0 - grow, z1 + grow
    return [(y - w + c, z0), (y + w - c, z0), (y + w, z0 + c), (y + w, z1 - c), (y + w - c, z1), (y - w + c, z1), (y - w, z1 - c), (y - w, z0 + c)]


def cut_windows(bm):
    """Cuts the cabin windows out of the flat sides of a piece."""
    bm.normal_update()
    for y in WINDOWS:
        outline = window(y)
        inside = [f for f in bm.faces if abs(f.normal.x) > 0.99 and min(abs(v.co.x) for v in f.verts) > 0.9
                  and min(v.co.y for v in f.verts) < y + WINDOW_W / 2 and max(v.co.y for v in f.verts) > y - WINDOW_W / 2]
        for (a, b), (c, d) in zip(outline, outline[1:] + outline[:1]):
            out = Vector((0, d - b, a - c))
            if not inside:
                break
            geom = {e for f in inside for e in (f, *f.edges, *f.verts)}
            got = bmesh.ops.bisect_plane(bm, geom=list(geom), plane_co=(0, a, b), plane_no=out)['geom']
            new = {f for f in got if isinstance(f, bmesh.types.BMFace)} | {f for f in inside if f.is_valid}
            inside = [f for f in new if (f.calc_center_median() - Vector((0, a, b))).dot(out) < 0]
        bmesh.ops.delete(bm, geom=inside, context='FACES')


def in_window(p):
    return any(abs(p.y - y) < WINDOW_W / 2 + 0.035 for y in WINDOWS) and WINDOW_Z[0] - 0.035 < p.z < WINDOW_Z[1] + 0.035


def panes():
    m = Mesh()
    for s in (-1, 1):
        for y in WINDOWS:
            m.sheet([(s * 0.982, a, b) for a, b in window(y, 0.004)], 'glass')
    return m


def border(m, y, x0, x1, wide, mat):
    """A window frame from x0 to x1, reaching a little into the hole."""
    outer, inner = window(y, wide), window(y, -0.012)
    n = len(outer)
    for i in range(n):
        j = (i + 1) % n
        ring = [outer[i], outer[j], inner[j], inner[i]]
        m.solid([(x0, a, b) for a, b in ring] + [(x1, a, b) for a, b in ring],
                [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], mat)


# --- Outside -------------------------------------------------------------------------------------------------------
def blade_aerial(m, y, z, way, mat='ivory', size=1.0):
    outline = [(-0.07, 0), (0.09, 0), (0.12, 0.15), (0.06, 0.15)]
    m.prism([(-0.006, y + a * size, z + way * b * size) for a, b in outline], (0.012, 0, 0), mat)
    m.box(-0.03, 0.03, y - 0.09 * size, y + 0.11 * size, *sorted((z - way * 0.01, z + way * 0.006)), 'gasket')


def body():
    m = Mesh()
    for s in (-1, 1):
        def x(at):
            return (s * between(NOSE, at))
        for y in WINDOWS:
            border(m, y, s * (SKIN - 0.03), s * (SKIN + 0.012), 0.032, 'gasket')
            m.rivets([(s * (SKIN + 0.012), a, b) for a, b in window(y, 0.018)], (s, 0, 0), 0.006, 'alloy')
        # The pilot's door: hinges, a handle in its dish, a step and a grab rail.
        for z in (1.25, 1.78):
            m.bevel_box(*sorted((x(-1.86), x(-1.86) + s * 0.028)), -1.9, -1.79, z - 0.035, z + 0.035, 'alloy', 0.006)
            m.cylinder((x(-1.87) + s * 0.022, -1.87, z), 0.013, 0.1, 'z', 'alloy', 8)
        m.box(*sorted((s * 0.985, s * 1.004)), -1.28, -1.13, 1.32, 1.42, 'gasket')
        m.tube([(s * 1.0, -1.26, 1.385), (s * 1.026, -1.25, 1.385), (s * 1.026, -1.16, 1.37)], 0.009, 'alloy', 6)
        m.tube([(s * 0.9, -1.62, 0.86), (s * 1.02, -1.62, 0.66), (s * 1.02, -1.3, 0.66), (s * 0.96, -1.3, 0.84)], 0.014, 'alloy', 8)
        m.bevel_box(*sorted((s * 0.95, s * 1.09)), -1.58, -1.34, 0.655, 0.675, 'deck', 0.006)
        m.tube([(s * 0.99, -0.98, 1.98), (s * 1.045, -0.98, 2.0), (s * 1.045, -0.98, 2.34), (s * 0.99, -0.98, 2.36)], 0.012, 'alloy', 8)
        # The engine: cooling slats, a filler door, clips along the cowl's join, and a shield under the exhaust.
        m.louvre((x(-3.3) - s * 0.006, -3.3, 1.62), 0.42, 0.16, s, 'graphite')
        m.louvre((x(-3.92) - s * 0.012, -3.92, 1.62), 0.22, 0.14, s, 'graphite')
        m.panel((x(-2.78) - s * 0.008, -2.76, 1.66), 0.2, 0.15, s, 'alloy')
        for y in (-3.95, -3.45, -2.95, -2.6):
            m.bevel_box(*sorted((x(y) - s * 0.006, x(y) + s * 0.016)), y - 0.035, y + 0.035, 1.47, 1.53, 'alloy', 0.004)
        m.prism([(x(-2.4), -2.4, 1.18), (x(-2.05), -2.05, 1.16), (x(-2.05), -2.05, 1.46), (x(-2.4), -2.4, 1.46)], (s * 0.012, 0, 0), 'inner')
        # Along the cabin: outside power, tie-down rings, drains and a step by the hatch.
        m.panel((s * 0.995, 2.3, 1.27), 0.26, 0.2, s, 'orange')
        m.panel((s * 0.995, 0.36, 1.28), 0.16, 0.12, s, 'alloy')
        for y in (-0.45, 2.1):
            m.box(*sorted((s * 0.72, s * 0.78)), y - 0.03, y + 0.03, 0.795, 0.835, 'alloy')
            m.tube([(s * 0.75, y - 0.03, 0.8), (s * 0.75, y - 0.03, 0.755), (s * 0.75, y + 0.03, 0.755), (s * 0.75, y + 0.03, 0.8)], 0.007, 'alloy', 6)
        m.tube([(s * 0.88, 3.72, 1.62), (s * 0.95, 3.74, 1.62), (s * 0.93, 3.98, 1.72), (s * 0.85, 4.0, 1.72)], 0.012, 'alloy', 8)
        # Where the wing meets the cabin.
        m.bevel_box(*sorted((s * 0.955, s * 1.05)), -0.42, 1.3, 2.69, 2.735, 'graphite', 0.015)
        for i in range(12):
            m.rivets([(s * 1.05, -0.36 + i * 0.145, 2.712)], (s, 0, 0), 0.008, 'alloy')
    # Down the back and the belly: aerials, a red beacon, and a skid that saves the tail.
    for y, size in ((1.68, 1.0), (2.45, 0.8)):
        blade_aerial(m, y, between(ROOF, y), 1, size=size)
    m.bevel_box(-0.045, 0.045, 2.03, 2.13, 2.735, 2.765, 'ivory', 0.012, 2)
    m.cylinder((0, 3.3, 2.605), 0.05, 0.04, 'z', 'alloy', 16)
    m.lathe((0, 3.3, 2.625), [(0, 0.042), (0.045, 0.04), (0.07, 0.025), (0.078, 0.0)], 'z', 'nav_red', 14)
    m.tube([(0, 5.0, 2.36), (0, 5.02, 2.62), (0, 5.1, 2.9)], 0.005, 'gasket', 5)
    blade_aerial(m, 1.5, 0.81, -1, 'graphite')
    m.tube([(0, 5.75, 2.02), (0, 6.12, 1.86), (0, 6.38, 1.9), (0, 6.5, 2.09)], 0.016, 'alloy', 8)
    m.bevel_box(-0.03, 0.03, 6.05, 6.3, 1.83, 1.865, 'rubber', 0.01)
    m.tube([(0.2, -2.2, 0.83), (0.2, -2.18, 0.77), (0.2, -2.1, 0.75)], 0.012, 'alloy', 6)
    m.tube([(0.26, -2.2, 0.83), (0.26, -2.18, 0.785), (0.26, -2.1, 0.765)], 0.008, 'gasket', 6)
    return m


def face(m, points, way, mat):
    """One flat face that is seen from the side way points to."""
    a, b, c = (Vector(p) for p in points[:3])
    turn = (b - a).cross(c - a).dot(Vector(way)) < 0
    m.raw(points, [tuple(reversed(range(len(points)))) if turn else tuple(range(len(points)))], mat)


def rim(outer, inner, cowl):
    """Closes the slot between the outer skin and the lining round the hatch and at the cabin's front, and the step from the
    cowling's rounder corners to the cabin's. Each skin is a row of rings of 28 points, and cowl is the cowling's last ring."""
    m = Mesh()
    first, last = 8, 12                 # the stations at the hatch's two ends
    pairs = [((j, i), (j + 1, i)) for j in range(first, last) for i in (20, 21)] + [((first, 20), (first, 21)), ((last, 20), (last, 21))]
    for a, b in pairs:
        p = [outer[a[0]][a[1]], outer[b[0]][b[1]], inner[b[0]][b[1]], inner[a[0]][a[1]]]
        face(m, p, Vector((0, 4.36, 1.5)) - (p[0] + p[1]) / 2, 'gasket')
    for i in range(28):
        k = (i + 1) % 28
        face(m, [outer[0][i], outer[0][k], inner[0][k], inner[0][i]], (0, -1, 0), 'inner')
        if 14 <= i < 27:
            step = [outer[0][i], outer[0][k], cowl[k], cowl[i]]
            face(m, [Vector((p.x, p.y - 0.001, p.z)) for p in step], (0, -1, 0), 'orange')
    return m


def wing(s):
    """What is on the inner wing, with the struts."""
    m = Mesh()
    for x in (1.75, 3.1):               # fuel fillers
        z = wing_skin(x, 0.18)
        m.cylinder((s * x, 0.18, z), 0.075, 0.014, 'z', 'alloy', 20)
        m.cylinder((s * x, 0.18, z + 0.01), 0.052, 0.014, 'z', 'yellow', 16)
        m.box(s * x - 0.04, s * x + 0.04, 0.172, 0.188, z + 0.016, z + 0.026, 'gasket')
    for i in range(14):                 # the little fins that keep the air on the wing at low speed
        vortex(m, s, 1.25 + i * 0.255)
    # A short strut from the middle of the big one steadies the wing, with cuffs at its ends.
    a, b = Vector((s * 0.94, -0.107, 1.01)), Vector((s * 3.75, 0.26, 2.861))
    middle = a.lerp(b, 0.58)
    top = Vector((s * 2.35, 0.2, wing_skin(2.35, 0.2, False)))
    m.tube([middle, top], 0.028, 'alloy', 10)
    m.bevel_box(top.x - 0.05, top.x + 0.05, 0.12, 0.28, top.z - 0.05, top.z + 0.02, 'graphite', 0.012)
    d = (b - a).normalized()
    m.tube([middle - d * 0.05, middle + d * 0.05], 0.155, 'graphite', 10)
    m.tube([a.lerp(b, 0.1) + Vector((0, 0.13, 0.05)), a.lerp(b, 0.9) + Vector((0, 0.13, 0.05))], 0.008, 'gasket', 6)      # a hose
    # Landing and taxi lights in the front edge.
    for x in (3.55, 3.8):
        z = L.wing_z(x)
        m.cylinder((s * x, -0.51, z), 0.066, 0.07, 'y', 'gasket', 16)
        m.cylinder((s * x, -0.548, z), 0.054, 0.01, 'y', 'ivory', 16)
    # The flap's rods.
    for x in (1.3, 2.75, 4.2):
        m.tube([(s * x, 0.72, wing_skin(x, 0.72, False) + 0.01), (s * x, 0.78, wing_skin(x, 0.78, False) - 0.06)], 0.012, 'alloy', 6)
    return m


def vortex(m, s, x):
    z = wing_skin(x, -0.33)
    m.prism([(s * x, -0.35, z - 0.012), (s * (x + 0.012), -0.29, z + 0.004), (s * (x + 0.012), -0.29, z + 0.03)], (0.003, 0, 0), 'graphite')


def tip(s):
    m = Mesh()
    for i in range(9):
        vortex(m, s, 4.83 + i * 0.255)
    x = 5.9
    z = wing_skin(x, -0.1, False)
    m.cylinder((s * x, 0.1, wing_skin(x, 0.1, False)), 0.035, 0.03, 'z', 'alloy', 10)       # a ring to tie her down by
    m.tube([(s * x, 0.07, z), (s * x, 0.07, z - 0.05), (s * x, 0.13, z - 0.05), (s * x, 0.13, z)], 0.006, 'alloy', 6)
    if s > 0:                           # the tube that feels the airspeed, under the left wing
        m.tube([(6.3, -0.2, wing_skin(6.3, -0.2, False) + 0.02), (6.3, -0.24, L.wing_z(6.3) - 0.24), (6.3, -0.3, L.wing_z(6.3) - 0.26),
                (6.3, -0.72, L.wing_z(6.3) - 0.26)], 0.014, 'alloy', 8)
        m.cylinder((6.3, -0.73, L.wing_z(6.3) - 0.26), 0.01, 0.05, 'y', 'gasket', 8)
    for y in (0.3, 0.55, 0.8):
        m.tube([(s * 7.2, y, 2.985), (s * 7.42, y + 0.1, 2.985)], 0.003, 'gasket', 4)
    return m


def tail():
    m = Mesh()
    for s in (-1, 1):
        for z in (2.62, 3.2):           # rudder hinges
            m.bevel_box(s * 1.925 - 0.05, s * 1.925 + 0.05, 6.86, 6.98, z - 0.025, z + 0.025, 'graphite', 0.01)
        m.tube([(s * 0.2, 6.35, 2.3), (s * 1.2, 6.5, 2.47)], 0.022, 'alloy', 8)      # a brace under the tailplane
        for x in (0.5, 1.15, 1.6):
            m.bevel_box(s * x - 0.02, s * x + 0.02, 6.84, 6.985, 2.415, 2.45, 'graphite', 0.008)
        m.cylinder((s * 1.925, 6.75, 3.59), 0.014, 0.06, 'z', 'ivory', 8)
    return m


def leg(s):
    """The brake and its hose, on the main wheel's leg."""
    m, (x, y) = Mesh(), L.MAIN_WHEEL
    a, b = Vector((s * (x - 0.19), y, L.MAIN_R)), Vector((s * 0.87, 0.92, 1.09))
    m.bevel_box(*sorted((s * (x - 0.25), s * (x - 0.17))), y - 0.27, y - 0.12, L.MAIN_R - 0.1, L.MAIN_R + 0.1, 'red', 0.015)
    m.cylinder((s * (x - 0.2), y, L.MAIN_R), 0.1, 0.05, 'x', 'alloy', 16)
    path = [Vector((s * (x - 0.22), y - 0.2, L.MAIN_R + 0.1))] + [a.lerp(b, t) + Vector((0, -0.1, 0.03)) for t in (0.3, 0.55, 0.8, 1.0)]
    m.tube(path, 0.009, 'gasket', 6)
    for t in (0.3, 0.8):
        d = (b - a).normalized()
        m.tube([a.lerp(b, t) - d * 0.012, a.lerp(b, t) + d * 0.012], 0.09, 'alloy', 10)
    return m


# --- The freight bay -----------------------------------------------------------------------------------------------
def pad(m, s, y, z0, z1, rows, mat='quilt'):
    """A padded panel on the wall, stitched into cushions."""
    x, wide, tall = LINING - 0.002, 0.44, (z1 - z0) / rows
    for i in range(2):
        for j in range(rows):
            a, b = y - wide / 2 + i * wide / 2, z0 + j * tall
            face, k = [(a, b), (a + wide / 2, b), (a + wide / 2, b + tall), (a, b + tall)], 0.03
            flat = [(a + k, b + k), (a + wide / 2 - k, b + k), (a + wide / 2 - k, b + tall - k), (a + k, b + tall - k)]
            v = [(s * x, p, q) for p, q in face] + [(s * (x - 0.012), p, q) for p, q in face] + [(s * (x - 0.034), p, q) for p, q in flat]
            f = [(k0, (k0 + 1) % 4, 4 + (k0 + 1) % 4, 4 + k0) for k0 in range(4)] + [(4 + k0, 4 + (k0 + 1) % 4, 8 + (k0 + 1) % 4, 8 + k0) for k0 in range(4)]
            m.solid(v, [(0, 1, 2, 3), (8, 9, 10, 11)] + f, mat)
    m.rivets([(s * (x - 0.013), y + a, z0 + b * tall) for a in (-0.2, 0.0, 0.2) for b in range(rows + 1)], (-s, 0, 0), 0.01, 'alloy')


def cabin():
    m = Mesh()
    for s in (-1, 1):
        for y in BAYS:
            pad(m, s, y, 1.02, 1.9, 4)
            if y in WINDOWS:
                border(m, y, s * (LINING - 0.02), s * (SKIN - 0.03), 0.03, 'inner')
            else:
                pad(m, s, y, 1.98, 2.42, 2)
        # Overhead: a warm-air duct with its bands, cable runs in clips, and the beams that carry the wing.
        m.tube([(s * 0.46, -0.72, 2.58), (s * 0.46, 1.4, 2.56), (s * 0.44, 2.6, 2.48)], 0.075, 'alloy', 12)
        for i in range(12):
            y = -0.6 + i * 0.27
            z = 2.58 - max(0, y + 0.72) * 0.0095 - max(0, y - 1.4) * 0.057
            m.tube([(s * 0.46, y - 0.008, z), (s * 0.46, y + 0.008, z)], 0.081, 'gasket', 12)
        for k, x in enumerate((0.62, 0.65, 0.68)):
            m.tube([(s * x, -0.75, 2.475), (s * x, 1.5, 2.475), (s * x, 2.62, 2.455)], 0.009, ('gasket', 'red', 'yellow')[k], 5)
        for y in HOOPS:
            m.box(*sorted((s * 0.605, s * 0.695)), y - 0.012, y + 0.012, 2.46, 2.492, 'alloy')
        m.tube([(s * 0.9, -0.72, 1.955), (s * 0.9, 2.66, 1.955)], 0.016, 'alloy', 6)            # hydraulic pipes behind the hoops
        m.tube([(s * 0.9, -0.72, 0.995), (s * 0.9, 2.66, 0.995)], 0.012, 'red', 6)
        # Each hoop's foot, with bolts, and rings to tie the freight to.
        for y in HOOPS:
            m.bevel_box(*sorted((s * 0.77, s * 0.86)), y - 0.055, y + 0.055, 0.974, 0.99, 'alloy', 0.004)
            for a in (-0.04, 0.04):
                m.cylinder((s * 0.785, y + a, 0.994), 0.008, 0.012, 'z', 'gasket', 6)
        for y in BAYS:
            m.box(*sorted((s * 0.71, s * 0.76)), y - 0.03, y + 0.03, 0.988, 0.996, 'alloy')
            m.tube([(s * 0.735, y - 0.025, 0.99), (s * 0.7, y - 0.025, 1.022), (s * 0.7, y + 0.025, 1.022), (s * 0.735, y + 0.025, 0.99)], 0.006, 'alloy', 5)
        # Tie-down straps, rolled up on their hooks.
        for y in (HOOPS[3], HOOPS[5]):
            m.box(*sorted((s * 0.78, s * 0.805)), y - 0.012, y + 0.012, 1.7, 1.74, 'alloy')
            for k in (0, 1):
                m.tube([(s * 0.785, y - 0.02 - k * 0.03, 1.72), (s * 0.78, y - 0.05 - k * 0.03, 1.5), (s * 0.78, y - 0.03, 1.36 + k * 0.03),
                        (s * 0.78, y + 0.03, 1.36 + k * 0.03), (s * 0.78, y + 0.05 + k * 0.03, 1.5), (s * 0.785, y + 0.02 + k * 0.03, 1.72)], 0.012, 'strap', 5)
            m.bevel_box(*sorted((s * 0.75, s * 0.79)), y - 0.03, y + 0.03, 1.4, 1.5, 'alloy', 0.006)
    m.box(-0.93, 0.93, -0.6, 1.42, 2.712, 2.722, 'cabin')             # a ceiling under the wing
    for y in (-0.05, 0.72):             # the wing's beams, with holes to save weight
        m.bevel_box(-0.93, 0.93, y - 0.035, y + 0.035, 2.66, 2.74, 'alloy', 0.008)
        for i in range(9):
            m.cylinder((-0.72 + i * 0.18, y, 2.7), 0.026, 0.073, 'y', 'gasket', 10)
    # The crew's wall: a frame, a net of straps that stops the freight, and the papers.
    for x in (-0.8, -0.27, 0.27, 0.8):
        m.bevel_box(x - 0.02, x + 0.02, -0.79, -0.76, 0.98, 2.44, 'alloy', 0.005)
    for i in range(8):
        m.box(-0.79, 0.79, -0.745, -0.74, 1.08 + i * 0.18, 1.115 + i * 0.18, 'strap')
    for i in range(9):
        a = -0.72 + i * 0.18
        m.box(a - 0.016, a + 0.016, -0.74, -0.735, 1.02, 2.4, 'strap')
        for z in (1.02, 2.4):
            m.bevel_box(a - 0.022, a + 0.022, -0.75, -0.728, z - 0.025, z + 0.025, 'alloy', 0.005)
    # Behind the last hoop: a fire bottle on the left, a first-aid box on the right, and a jump seat's worth of wall pads.
    bottle(m, (0.82, 2.72, 1.12))
    m.bevel_box(-0.945, -0.83, 2.56, 2.86, 1.5, 1.74, 'ivory', 0.015, 2)
    m.box(-0.83, -0.826, 2.685, 2.735, 1.545, 1.695, 'red')
    m.box(-0.83, -0.826, 2.635, 2.785, 1.595, 1.645, 'red')
    # The floor between the deck and the hatch, and the wall that shuts off the tail.
    m.bevel_box(-0.62, 0.62, 2.68, 3.5, 0.955, 0.975, 'deck', 0.005)
    for x in (-0.45, 0.0, 0.45):
        m.bevel_box(x - 0.02, x + 0.02, 2.68, 3.2, 0.885, 0.955, 'alloy', 0.005)
    for i in range(16):
        a = -0.6 + i * 1.2 / 16
        m.box(a, a + 1.2 / 16, 3.42, 3.5, 0.975, 0.98, 'yellow' if i % 2 else 'gasket')
    for z, w in ((1.98, 0.58), (2.14, 0.58), (2.3, 0.5)):
        m.box(-w, w, 4.9, 4.925, z - 0.012, z + 0.012, 'alloy')
    m.prism([(-0.6, 4.93, 1.85), (0.6, 4.93, 1.85), (0.6, 4.93, 2.28), (0.52, 4.93, 2.325), (-0.52, 4.93, 2.325), (-0.6, 4.93, 2.28)], (0, 0.02, 0), 'cabin')
    for x in (-0.36, 0.0, 0.36):
        m.cylinder((x, 4.928, 2.06), 0.05, 0.01, 'y', 'gasket', 16)
    # Ribs on the walls behind the last hoop.
    for y, w, low, high in ((3.16, 0.945, 1.15, 2.26), (3.68, 0.87, 1.3, 2.2)):
        for s in (-1, 1):
            m.bevel_box(*sorted((s * (w - 0.04), s * w)), y - 0.02, y + 0.02, low, high, 'alloy', 0.005)
    m.text('TIE DOWN ALL FREIGHT', 0.075, (0.0, -0.733, 2.2), 'back', 'ivory', 0.002, 1)
    return m


def bottle(m, p):
    x, y, z = p
    m.lathe((x, y, z), [(0, 0), (0, 0.055), (0.02, 0.065), (0.32, 0.065), (0.38, 0.04), (0.4, 0.022), (0.43, 0.022), (0.43, 0)], 'z', 'red', 16)
    m.bevel_box(x - 0.015, x + 0.015, y - 0.045, y + 0.045, z + 0.43, z + 0.475, 'gasket', 0.006)
    m.tube([(x, y - 0.04, z + 0.44), (x - 0.06, y - 0.05, z + 0.38), (x - 0.075, y - 0.03, z + 0.18)], 0.009, 'gasket', 6)
    m.cylinder((x, y, z + 0.18), 0.067, 0.1, 'z', 'ivory', 16)
    for q in (0.07, 0.3):
        m.cylinder((x, y, z + q), 0.07, 0.02, 'z', 'alloy', 16)


# --- The pilots' seats -----------------------------------------------------------------------------------------------
FLOOR = 1.428


def cockpit():
    m = Mesh()
    for s in (-1, 1):
        x = s * 0.41
        for k in (-1, 1):
            m.box(x + k * 0.18 - 0.018, x + k * 0.18 + 0.018, -1.6, -0.95, FLOOR, FLOOR + 0.03, 'alloy')               # seat rails
            for y in (-1.46, -1.08):
                m.tube([(x + k * 0.18, y, FLOOR + 0.02), (x + k * 0.18, y, 1.61)], 0.014, 'alloy', 6)
            # Side cushions, headrest posts, armrests and the harness: over the shoulders and across the lap.
            m.bevel_box(*sorted((x + k * 0.2, x + k * 0.27)), -1.17, -1.03, 1.77, 2.25, 'seat', 0.025, 2)
            m.bevel_box(*sorted((x + k * 0.2, x + k * 0.265)), -1.5, -1.12, 1.7, 1.8, 'seat', 0.025, 2)
            m.tube([(x + k * 0.07, -1.04, 2.3), (x + k * 0.07, -1.04, 2.42)], 0.009, 'alloy', 6)
            m.prism([(x + k * 0.06, -1.125, 2.36), (x + k * 0.11, -1.125, 2.36), (x + k * 0.14, -1.135, 1.84), (x + k * 0.09, -1.135, 1.84)], (0, -0.006, 0), 'strap')
            m.prism([(x + k * 0.06, -0.97, 2.374), (x + k * 0.11, -0.97, 2.374), (x + k * 0.11, -1.13, 2.374), (x + k * 0.06, -1.13, 2.374)], (0, 0, 0.006), 'strap')
            m.bevel_box(x + k * 0.112 - 0.03, x + k * 0.112 + 0.03, -1.15, -1.13, 2.0, 2.06, 'alloy', 0.005)
            m.prism([(x + k * 0.21, -1.17, 1.775), (x + k * 0.21, -1.22, 1.775), (x + k * 0.03, -1.33, 1.775), (x + k * 0.03, -1.28, 1.775)], (0, 0, 0.007), 'strap')
        m.bevel_box(x - 0.035, x + 0.035, -1.34, -1.27, 1.772, 1.79, 'alloy', 0.008)
        for z in (1.86, 2.02, 2.18):    # stitching across the back
            m.box(x - 0.2, x + 0.2, -1.127, -1.12, z - 0.004, z + 0.004, 'gasket')
        # Rudder pedals.
        for k in (-1, 1):
            px = x + k * 0.1
            m.tube([(px, -1.95, 1.72), (px, -1.9, 1.5)], 0.012, 'alloy', 6)
            p = Mesh().bevel_box(-0.05, 0.05, -0.01, 0.01, -0.085, 0.085, 'alloy', 0.008)
            for i in range(4):
                p.box(-0.042, 0.042, 0.009, 0.016, -0.066 + i * 0.038, -0.052 + i * 0.038, 'rubber')
            m.add(p, Matrix.Translation((px, -1.88, 1.53)) @ Matrix.Rotation(math.radians(20), 4, 'X'))
        # The door from inside: a padded panel, a pull, a handle and a pocket with a chart in it.
        at = Matrix.Translation((s * 0.905, -1.47, 0)) @ Matrix.Rotation(-s * math.radians(11), 4, 'Z')
        d = Mesh()
        d.bevel_box(-0.012, 0.012, -0.3, 0.3, 1.5, 2.02, 'inner', 0.01)
        d.bevel_box(*sorted((-s * 0.01, -s * 0.035)), -0.26, 0.26, 1.8, 1.99, 'quilt', 0.012)
        d.bevel_box(*sorted((-s * 0.01, -s * 0.06)), -0.24, 0.12, 1.53, 1.72, 'seat', 0.012)
        d.box(*sorted((-s * 0.03, -s * 0.045)), -0.2, 0.05, 1.6, 1.79, 'ivory')
        d.tube([(-s * 0.02, 0.0, 1.765), (-s * 0.07, 0.02, 1.765), (-s * 0.07, 0.2, 1.765), (-s * 0.02, 0.22, 1.765)], 0.011, 'alloy', 6)
        d.cylinder((-s * 0.02, 0.2, 1.66), 0.028, 0.02, 'x', 'gasket', 12)
        d.bevel_box(*sorted((-s * 0.025, -s * 0.04)), 0.09, 0.21, 1.65, 1.67, 'red', 0.004)
        m.add(d, at)
        # Sun visors under the brow, and a headset on its hook.
        m.bevel_box(x - 0.17, x + 0.17, -1.5, -1.36, 2.735, 2.747, 'inner', 0.004)
        for k in (-1, 1):
            m.cylinder((x + k * 0.15, -1.36, 2.745), 0.008, 0.03, 'z', 'alloy', 6)
        h = Vector((s * 0.12, -0.87, 2.2))
        m.tube([h + Vector((-0.07, 0, -0.1)), h + Vector((-0.065, 0, 0)), h + Vector((0, 0, 0.045)), h + Vector((0.065, 0, 0)), h + Vector((0.07, 0, -0.1))], 0.008, 'gasket', 6)
        for k in (-1, 1):
            m.cylinder((h.x + k * 0.065, h.y, h.z - 0.12), 0.036, 0.035, 'x', 'gasket', 14)
        m.box(h.x - 0.008, h.x + 0.008, -0.88, -0.845, h.z + 0.03, h.z + 0.042, 'alloy')
    # Between the seats: the pedestal, with the engine's three levers, the trim wheel and the flap lever.
    m.bevel_box(-0.12, 0.12, -1.92, -1.42, FLOOR, 1.72, 'inner', 0.02, 2)
    m.bevel_box(-0.1, 0.1, -1.84, -1.5, 1.715, 1.735, 'graphite', 0.006)
    for x, lean, mat in ((0.065, None, 'gasket'), (0.02, -4, 'ivory'), (-0.025, 8, 'red')):
        m.box(x - 0.004, x + 0.004, -1.8, -1.6, 1.734, 1.7365, 'gasket')
        if lean is None:                # the power lever moves, so it is a mesh of its own: power_lever()
            continue
        p = Mesh()
        p.box(-0.004, 0.004, -0.008, 0.008, 0, 0.13, 'alloy')
        p.bevel_box(-0.017, 0.017, -0.02, 0.02, 0.12, 0.165, mat, 0.01, 2)
        m.add(p, Matrix.Translation((x, -1.7, 1.73)) @ Matrix.Rotation(math.radians(lean), 4, 'X'))
    # Beside the power lever's slot, a scale the pilot can read at a glance: white marks every quarter, from IDLE at the back
    # to a red FULL at the front, and a yellow stretch behind idle for reverse.
    x0, (_, y0, z0) = 0.075, L.POWER_LEVER
    reach = 0.165                       # from the pivot to the top of the knob
    for i in range(5):
        a = math.radians(L.LEVER_IDLE_DEG + L.LEVER_TRAVEL_DEG * i / 4)
        y = y0 - reach * math.sin(a) * 0.62
        m.box(x0, x0 + (0.022 if i in (0, 4) else 0.014), y - 0.003, y + 0.003, 1.734, 1.739, 'red' if i == 4 else 'ivory')
    back = y0 - reach * 0.62 * math.sin(math.radians(L.LEVER_IDLE_DEG))
    m.box(x0, x0 + 0.01, back + 0.006, back + 0.028, 1.734, 1.738, 'yellow')
    m.box(-0.079, -0.071, -1.8, -1.6, 1.734, 1.7365, 'gasket')
    # The flap lever moves, so it is a mesh of its own (flap_lever()). Beside it, a mark for each notch: UP, HALF, FULL.
    fx, (_, fy, _) = -0.095, L.FLAP_LEVER
    for i in range(3):
        a = math.radians(L.FLAP_LEVER_UP_DEG - L.FLAP_LEVER_TRAVEL_DEG * i / 2)
        y = fy - 0.07 * math.sin(a)
        m.box(fx - (0.006 if i == 1 else 0.0), fx + 0.008, y - 0.003, y + 0.003, 1.734, 1.739, 'ivory')
    m.cylinder((0.125, -1.55, 1.66), 0.085, 0.022, 'x', 'gasket', 24)
    for i in range(8):
        a = i * math.pi / 4
        m.cylinder((0.137, -1.55 + 0.066 * math.cos(a), 1.66 + 0.066 * math.sin(a)), 0.007, 0.006, 'x', 'alloy', 6)
    # Overhead: a panel of switches along the brow, and the compass on the middle post.
    m.bevel_box(-0.17, 0.17, -1.44, -1.2, 2.715, 2.75, 'graphite', 0.01)
    for i in range(6):
        for j in range(2):
            x, y = -0.125 + i * 0.05, -1.38 + j * 0.1
            m.box(x - 0.011, x + 0.011, y - 0.011, y + 0.011, 2.709, 2.716, 'alloy')
            m.tube([(x, y, 2.712), (x, y + (0.01 if (i + j) % 3 else -0.01), 2.688)], 0.004, 'red' if (i, j) == (0, 0) else 'alloy', 5)
            m.box(x - 0.012, x + 0.012, y + 0.02, y + 0.026, 2.713, 2.716, 'ivory')
    m.cylinder((0, -1.6, 2.6), 0.038, 0.06, 'y', 'gasket', 18)
    m.cylinder((0, -1.569, 2.6), 0.03, 0.004, 'y', 'ivory', 16)
    m.box(-0.001, 0.001, -1.568, -1.566, 2.575, 2.625, 'red')
    m.tube([(0, -1.6, 2.63), (0, -1.56, 2.72)], 0.008, 'gasket', 6)
    return m


def power_lever():
    """The power lever, standing at idle, about its pivot (L.POWER_LEVER): the game leans it forward with the throttle. Bigger
    than the others, with a fat black knob and a white band, so it can be seen from the seat and from the corner of an eye."""
    p = Mesh()
    p.box(-0.005, 0.005, -0.009, 0.009, 0, 0.13, 'alloy')
    p.bevel_box(-0.03, 0.03, -0.022, 0.022, 0.12, 0.168, 'gasket', 0.012, 2)
    p.bevel_box(-0.031, 0.031, -0.023, 0.023, 0.138, 0.148, 'ivory', 0.004)
    m = Mesh()
    return m.add(p, Matrix.Translation(L.POWER_LEVER) @ Matrix.Rotation(math.radians(L.LEVER_IDLE_DEG), 4, 'X'))


def flap_lever():
    """The flap lever, standing at flaps up, about its pivot (L.FLAP_LEVER): the game pulls it back a notch at a time. Its
    knob is a white wing, as on most aircraft, so it is told from the power lever by touch and at a glance."""
    p = Mesh()
    p.box(-0.004, 0.004, -0.006, 0.006, 0, 0.11, 'alloy')
    p.bevel_box(-0.026, 0.026, -0.016, 0.016, 0.1, 0.118, 'ivory', 0.006, 2)
    p.bevel_box(-0.026, 0.026, 0.004, 0.022, 0.104, 0.114, 'ivory', 0.004)      # its trailing edge
    return Mesh().add(p, Matrix.Translation(L.FLAP_LEVER) @ Matrix.Rotation(math.radians(L.FLAP_LEVER_UP_DEG), 4, 'X'))


def round_tube(m, path, radius, mat, segments=16):
    """Like Mesh.tube, but as round as asked: Mesh.tube keeps thin bars to six sides, which shows on a grip in the hand."""
    p = [Vector(q) for q in path]
    rings, up = [], None
    for i, q in enumerate(p):
        d = ((p[i + 1] - q).normalized() if i + 1 < len(p) else Vector()) + ((q - p[i - 1]).normalized() if i else Vector())
        d.normalize()
        if up is None:
            up = d.orthogonal().normalized()
        up = (up - d * up.dot(d)).normalized()
        side = d.cross(up)
        rings.append([q + (up * math.cos(a) + side * math.sin(a)) * radius for a in (j * 2 * math.pi / segments for j in range(segments))])
    return m.loft(rings, mat)


def yoke(s, k):
    """One yoke at its k-th place along its travel (0 pushed fully forward), for the seat on side s (1 the pilot's, on the
    left): the shaft out of the column, the boss, the bar and two horns with black grips, and a white mark on top so its
    turn shows. Drawn upright, in place."""
    x, y0, z = s * L.YOKE[0], L.YOKE[1], L.YOKE[2]
    y = y0 - L.YOKE_SLIDE + 2 * L.YOKE_SLIDE * k / (L.YOKE_PLACES - 1)
    metal, grip, mark = (f'yoke{k}_{part}' for part in ('metal', 'grip', 'mark'))
    m = Mesh()
    m.cylinder((x, (y - 0.03 + -1.72) / 2, z), 0.017, abs(y - 0.03 + 1.72), 'y', metal, 16)
    m.cylinder((x, y - 0.012, z), 0.035, 0.03, 'y', metal, 24)
    m.cylinder((x, y - 0.03, z + 0.031), 0.008, 0.004, 'y', mark, 8)
    # A ram's horn: the bar sweeps down from the boss and up into the grips, all one smooth bend.
    bar = [(x - 0.135, y, z - 0.004), (x - 0.11, y, z - 0.026), (x - 0.05, y, z - 0.038), (x + 0.05, y, z - 0.038), (x + 0.11, y, z - 0.026), (x + 0.135, y, z - 0.004)]
    round_tube(m, bar, 0.0125, metal, 14)
    m.bevel_box(x - 0.045, x + 0.045, y + 0.001, y + 0.016, z - 0.044, z + 0.03, metal, 0.012, 2)     # the cover over the boss
    for k2 in (-1, 1):
        round_tube(m, [(x + k2 * 0.135, y, z - 0.006), (x + k2 * 0.148, y, z + 0.02), (x + k2 * 0.152, y, z + 0.06), (x + k2 * 0.148, y, z + 0.1)], 0.018, grip, 16)
        for i in range(4):              # finger grooves on the inside of each grip
            m.cylinder((x + k2 * 0.138, y, z + 0.022 + i * 0.019), 0.006, 0.012, 'y', grip, 10)
        m.cylinder((x + k2 * 0.148, y, z + 0.104), 0.0185, 0.012, 'z', grip, 16)
    m.cylinder((x + s * 0.148, y, z + 0.111), 0.007, 0.006, 'z', mark, 10)        # the radio button on the outer grip's top
    m.bevel_box(x + s * 0.148 - 0.004, x + s * 0.148 + 0.004, y + 0.012, y + 0.022, z + 0.07, z + 0.088, mark, 0.002)    # and the trim rocker
    m.bevel_box(x - 0.012, x + 0.012, y + 0.016, y + 0.02, z + 0.005, z + 0.022, mark, 0.003)
    return m


def hatch():
    """The hatch's inner side, in place on the shut hatch: a padded panel between its ribs, a pull bar and its lamp."""
    m = Mesh()
    pitch, long = math.atan(0.65), 1.2 / math.cos(math.atan(0.65))
    at = Matrix.Translation(L.HATCH_HINGE) @ Matrix.Rotation(pitch, 4, 'X')
    p = Mesh()
    for i in range(3):
        y = -(0.16 + i * 0.36) - 0.18
        p.bevel_box(-0.44, 0.44, y - 0.13, y + 0.13, 0.046, 0.066, 'quilt', 0.012)
        p.rivets([(a, y + b, 0.066) for a in (-0.4, 0.0, 0.4) for b in (-0.11, 0.11)], (0, 0, 1), 0.011, 'alloy')
    p.tube([(-0.18, -long + 0.1, 0.05), (-0.18, -long + 0.1, 0.1), (0.18, -long + 0.1, 0.1), (0.18, -long + 0.1, 0.05)], 0.012, 'yellow', 8)
    for s in (-1, 1):
        p.bevel_box(*sorted((s * 0.42, s * 0.5)), -long + 0.06, -long + 0.16, 0.046, 0.085, 'alloy', 0.008)
        p.tube([(s * 0.46, -long + 0.11, 0.075), (s * 0.2, -long + 0.11, 0.075)], 0.008, 'alloy', 6)
        for k in (0.22, 0.36):
            p.bevel_box(s * k - 0.03, s * k + 0.03, -0.1, 0.0, 0.045, 0.058, 'alloy', 0.004)
        # Outside: warning bars along the lower edge.
    for i in range(12):
        a = -0.48 + i * 0.08
        p.box(a, a + 0.08, -long + 0.012, -long + 0.05, -0.0095, -0.0072, 'yellow' if i % 2 else 'gasket')
    return m.add(p, at)
