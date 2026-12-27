"""The inside of MadMerick's EF-2 Waler: the cockpit (part of efp_cab) and the cargo cabin (part of efp_body).

Instrument panels are drawn flat, in the pilot's view (a = right, b = up, c = towards the pilot), then stood in place.
The needles that move are objects of their own (build_needles), placed by lifter_gauges.py; the rest are fixed.
"""
import itertools
import math

from mathutils import Matrix, Vector

import lifter_gauges as G
import lifter_layout as L
from lifter_layout import WORDS
from lifter_mesh import Mesh

FLOOR_Z = 0.95


def stand(origin, normal):
    """The matrix that puts a flat panel at origin, facing normal, with its right towards the pilot's right."""
    c = Vector(normal).normalized()
    a = Vector((-1, 0, 0))
    b = c.cross(a)
    return Matrix.Translation(origin) @ Matrix((a, b, c)).transposed().to_4x4()


# --- Instruments ---------------------------------------------------------------------------------------------------
def pointer(m, a, b, angle, r, length, mat):
    """A gauge's needle: a slim blade with a pointed tip and a short tail."""
    d = Vector((math.sin(math.radians(angle)), math.cos(math.radians(angle)), 0))
    s, o = Vector((d.y, -d.x, 0)) * r, Vector((a, b, 0))
    # Counter-clockwise as the pilot sees it: the game does not draw a face from behind.
    m.raw([o - d * r * 0.22 + s * 0.05, o + s * 0.055, o + d * r * (length - 0.14) + s * 0.03, o + d * r * length,
           o + d * r * (length - 0.14) - s * 0.03, o - s * 0.055, o - d * r * 0.22 - s * 0.05], [tuple(range(7))], mat)


def case(m, a, b, r, knob=False):
    """An instrument's case: a square flange with four screws, a round bezel, and a setting knob if it has one."""
    w = r * 1.04
    m.bevel_box(a - w, a + w, b - w, b + w, 0, 0.0055, 'trim', 0.004)
    for x in (-1, 1):
        for y in (-1, 1):
            m.cylinder((a + x * w * 0.86, b + y * w * 0.86, 0.007), r * 0.09, 0.004, 'z', 'metal', 6)
    m.lathe((a, b, 0.0055), [(0, r), (0.012, r * 0.99), (0.017, r * 0.94), (0.015, r * 0.89), (0.001, r * 0.87)], 'z', 'seal', 28 if r > 0.05 else 20)
    if knob:
        m.cylinder((a - w * 0.8, b - w * 0.8, 0.016), 0.011, 0.02, 'z', 'dark', 10)
        m.box(a - w * 0.8 - 0.001, a - w * 0.8 + 0.001, b - w * 0.8, b - w * 0.8 + 0.009, 0.026, 0.027, 'mark')


def gauge(m, a, b, r, face, needle=None, knob=False):
    """A round gauge with its painted face; needle = where a fixed one points. The moving ones come from build_needles."""
    case(m, a, b, r, knob)
    m.disc(face, a, b, r * 0.9, 0.0065)
    if needle is not None:
        n = Mesh()
        pointer(n, 0, 0, needle, r, 0.72, 'mark')
        m.add(n, Matrix.Translation((a, b, 0.012)))
    m.cylinder((a, b, 0.0145), r * 0.1, 0.005, 'z', 'dark', 10)


def horizon(m, a, b, r):
    """An attitude indicator's case and the roll pointer; the ball that rolls and the wings that rise are needles."""
    case(m, a, b, r, True)
    m.raw([(a - r * 0.07, b + r * 0.6, 0.012), (a + r * 0.07, b + r * 0.6, 0.012), (a, b + r * 0.73, 0.012)], [(0, 1, 2)], 'orange')


def build_needles():
    """Every moving needle and horizon, each an object with its origin on its dial's centre. Drawn upright, facing back:
    the game leans it to the dash, and so does lifter_preview.py."""
    upright = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0))).to_4x4()          # a, b, c to x, z, y
    out = []
    for name, _value, _per, a, b, r, zero, length, mat in G.NEEDLES:
        flat = Mesh()
        pointer(flat, 0, 0, zero, r, length, mat)
        out.append(Mesh().add(flat, upright).to_pivot('efp_needle_' + name, G.on_dash(a, b, 0.0115 + 0.0008 * ('short' in name)), False))
    for name, _value, _per, a, b, r in G.HORIZONS:
        flat = Mesh().disc('ball', 0, 0, r * 0.9, 0.0065)
        out.append(Mesh().add(flat, upright).to_pivot('efp_needle_' + name, G.on_dash(a, b, 0), False))
    for name, _value, _per, a, b, r in G.WINGS:
        flat, c = Mesh(), G.WINGS_BACK
        for s in (1, -1):
            flat.box(*sorted((s * r * 0.2, s * r * 0.55)), -r * 0.03, r * 0.03, c, c + 0.003, 'orange')
            flat.box(*sorted((s * r * 0.2, s * r * 0.26)), -r * 0.12, r * 0.03, c, c + 0.003, 'orange')
        flat.box(-r * 0.03, r * 0.03, -r * 0.03, r * 0.03, c, c + 0.003, 'orange')
        out.append(Mesh().add(flat, upright).to_pivot('efp_needle_' + name, G.on_dash(a, b, 0.0125 - c), False))
    return out


def screen(m, a, b, w, h, kind):
    """A square display with buttons round it: a moving map or the systems page."""
    m.bevel_box(a - w / 2, a + w / 2, b - h / 2, b + h / 2, -0.005, 0.03, 'dark', 0.008)
    iw, ih = w * 0.8, h * 0.8
    m.frame([(a - iw / 2 - 0.006, b - ih / 2 - 0.006, 0.031), (a + iw / 2 + 0.006, b - ih / 2 - 0.006, 0.031),
             (a + iw / 2 + 0.006, b + ih / 2 + 0.006, 0.031), (a - iw / 2 - 0.006, b + ih / 2 + 0.006, 0.031)], 0.006, 0.006, 'seal')
    m.picture(kind, a, b, iw, ih, 0.0325)
    for x in (-1, 1):
        for y in (-1, 1):
            m.cylinder((a + x * w * 0.465, b + y * h * 0.468, 0.031), 0.005, 0.003, 'z', 'metal', 6)
    for i in range(5):
        t = -0.4 + i * 0.2
        for s in (1, -1):
            m.bevel_box(a + s * w * 0.45 - 0.008, a + s * w * 0.45 + 0.008, b + t * ih - 0.008, b + t * ih + 0.008, 0.03, 0.037, 'panel')
            m.box(a + s * w * 0.45 - 0.005, a + s * w * 0.45 + 0.005, b + t * ih - 0.001, b + t * ih + 0.001, 0.037, 0.0375, 'mark')
            m.bevel_box(a + t * iw - 0.009, a + t * iw + 0.009, b + s * h * 0.45 - 0.007, b + s * h * 0.45 + 0.007, 0.03, 0.037, 'panel')


WORD = itertools.count()


def switches(m, a0, a1, b0, b1, cols, rows, reds=()):
    """A block of toggle switches on its own plate, with a word over each; some red-guarded."""
    m.bevel_box(a0, a1, b0, b1, 0, 0.008, 'panel', 0.004)
    for p in ((a0, b0), (a1, b0), (a0, b1), (a1, b1)):
        m.cylinder((p[0] + (0.01 if p[0] == a0 else -0.01), p[1] + (0.01 if p[1] == b0 else -0.01), 0.009), 0.005, 0.004, 'z', 'metal', 6)
    for i in range(cols):
        for j in range(rows):
            a = a0 + (a1 - a0) * (i + 0.5) / cols
            b = b0 + (b1 - b0) * (j + 0.5) / rows
            wide = min(0.036, (a1 - a0) / cols * 0.94)
            m.picture(f'word{next(WORD) % len(WORDS)}', a, b + 0.0205, wide, wide * 0.244, 0.0085)
            if (i, j) in reds:
                m.bevel_box(a - 0.01, a + 0.01, b - 0.016, b + 0.014, 0.008, 0.028, 'red', 0.003)
            elif (i * 7 + j * 3) % 5 == 0:
                m.cylinder((a, b, 0.016), 0.011, 0.018, 'z', 'dark', 8)
                m.box(a - 0.0015, a + 0.0015, b, b + 0.01, 0.025, 0.027, 'mark')
            else:
                m.box(a - 0.007, a + 0.007, b - 0.007, b + 0.007, 0.008, 0.012, 'metal')
                m.tube([(a, b, 0.01), (a, b + (0.008 if (i + j) % 3 else -0.008), 0.032)], 0.003, 'chrome', 4)


# --- Cockpit -------------------------------------------------------------------------------------------------------
def seat(m, x):
    """A pilot's seat on rails: cushions, wings, headrest, armrests and a four-point harness."""
    y = -5.2
    for s in (1, -1):
        m.box(x + s * 0.17 - 0.02, x + s * 0.17 + 0.02, y - 0.35, y + 0.33, FLOOR_Z, FLOOR_Z + 0.04, 'metal')
        m.tube([(x + s * 0.17, y - 0.2, FLOOR_Z + 0.04), (x + s * 0.17, y + 0.12, FLOOR_Z + 0.3)], 0.018, 'dark', 8)
        m.tube([(x + s * 0.17, y + 0.2, FLOOR_Z + 0.04), (x + s * 0.17, y - 0.12, FLOOR_Z + 0.3)], 0.018, 'dark', 8)
    m.bevel_box(x - 0.26, x + 0.26, y - 0.28, y + 0.26, 1.23, 1.29, 'trim', 0.02)
    m.bevel_box(x - 0.24, x + 0.24, y - 0.29, y + 0.2, 1.28, 1.41, 'fabric', 0.045, 2)
    b = Mesh()                                             # the back, reclined a little
    b.bevel_box(-0.25, 0.25, 0.05, 0.11, 0, 0.78, 'trim', 0.03, 2)
    b.bevel_box(-0.22, 0.22, -0.05, 0.07, 0.02, 0.7, 'fabric', 0.045, 2)
    for s in (1, -1):
        b.bevel_box(*sorted((s * 0.18, s * 0.27)), -0.1, 0.07, 0.06, 0.62, 'fabric', 0.035, 2)
        b.tube([(s * 0.07, 0.03, 0.66), (s * 0.07, 0.03, 0.84)], 0.01, 'metal', 8)
        b.prism([(s * 0.05, -0.058, 0.7), (s * 0.1, -0.058, 0.7), (s * 0.13, -0.066, 0.2), (s * 0.08, -0.066, 0.2)], (0, 0.008, 0), 'belt')
        b.bevel_box(s * 0.115 - 0.028, s * 0.115 + 0.028, -0.074, -0.05, 0.3, 0.36, 'metal', 0.005)
    b.bevel_box(-0.14, 0.14, -0.05, 0.06, 0.78, 1.0, 'fabric', 0.045, 2)
    m.add(b, Matrix.Translation((x, y + 0.2, 1.34)) @ Matrix.Rotation(math.radians(-9), 4, 'X'))
    for s in (1, -1):
        m.bevel_box(*sorted((x + s * 0.25, x + s * 0.31)), y - 0.16, y + 0.2, 1.56, 1.61, 'fabric', 0.02, 2)
        m.tube([(x + s * 0.28, y + 0.2, 1.58), (x + s * 0.27, y + 0.24, 1.42)], 0.014, 'dark', 8)
        m.prism([(x + s * 0.2, y + 0.12, 1.414), (x + s * 0.2, y + 0.07, 1.414), (x + s * 0.03, y - 0.06, 1.422), (x + s * 0.03, y - 0.01, 1.422)], (0, 0, 0.006), 'belt')
    m.cylinder((x, y - 0.03, 1.43), 0.032, 0.02, 'z', 'metal', 14)


def controls(m, x):
    """The fixed parts of one pilot's controls: the cyclic's boot and the collective's box. The stick, the lever and the
    pedals move, so each is a mesh of its own: cyclic(), collective() and pedal()."""
    y = L.CYCLIC_PIVOT_Y
    m.lathe((x, y, FLOOR_Z), [(0, 0.11), (0.02, 0.105), (0.05, 0.08), (0.08, 0.065), (0.11, 0.045), (0.14, 0.03), (0.15, 0.0)], 'z', 'rubber', 20)
    m.cylinder((x, y, FLOOR_Z + 0.004), 0.12, 0.008, 'z', 'metal', 20)          # the ring that screws the boot down
    for i in range(6):
        a = i * math.pi / 3
        m.cylinder((x + 0.105 * math.cos(a), y + 0.105 * math.sin(a), FLOOR_Z + 0.01), 0.006, 0.004, 'z', 'chrome', 6)
    cx, cy, cz = x + L.COLLECTIVE_PIVOT[0], L.COLLECTIVE_PIVOT[1], L.COLLECTIVE_PIVOT[2]
    m.bevel_box(cx - 0.05, cx + 0.05, cy - 0.08, cy + 0.08, FLOOR_Z, FLOOR_Z + 0.16, 'panel', 0.015)
    m.bevel_box(cx - 0.035, cx + 0.035, cy - 0.06, cy + 0.06, FLOOR_Z + 0.16, cz + 0.01, 'trim', 0.01)       # its pedestal
    m.cylinder((cx, cy, cz), 0.03, 0.09, 'x', 'dark', 16)                      # and the hinge
    # A gaiter in the floor where the lever goes down, and a scale beside it: DOWN, and UP at the top of its travel.
    for i in range(5):
        a = math.radians(L.COLLECTIVE_LOW_DEG + L.COLLECTIVE_DEG * i / 4)
        p = (cx - 0.045, cy - 0.2 * math.cos(a), cz + 0.2 * math.sin(a))
        m.box(p[0] - 0.003, p[0] + 0.003, p[1] - 0.008, p[1] + 0.008, p[2] - 0.003, p[2] + 0.003, 'yellow' if i == 4 else 'white')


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


def cyclic_lean(k):
    """How far forward (degrees) the cyclic leans at its k-th place: 0 is pulled fully back."""
    return -L.CYCLIC_DEG + 2 * L.CYCLIC_DEG * k / (L.CYCLIC_PLACES - 1)


def cyclic(x, k):
    """One pilot's cyclic at its k-th place, about its pivot, leaning forward by cyclic_lean(k): a slim shaft that bends back
    to the hand, and a real helicopter grip, leaning forward a little, with a trim hat and buttons on top, a radio switch on
    the side and a trigger in front. Each place has materials of its own, unseen until the game shows that place."""
    dark, grip, red, mark = (f'cyc{k}_{part}' for part in ('dark', 'grip', 'red', 'mark'))
    p = Mesh()
    round_tube(p, [(0, 0, -0.02), (0, -0.01, 0.3), (0, 0.005, 0.45), (0, 0.03, 0.53), (0, 0.03, 0.56)], 0.016, dark, 12)
    p.cylinder((0, 0.03, 0.565), 0.022, 0.02, 'z', dark, 16)                    # the collar under the grip
    round_tube(p, [(0, 0.03, 0.57), (0, 0.022, 0.62), (0, 0.012, 0.67), (0, 0.004, 0.7)], 0.025, grip, 16)
    for i in range(3):                                                         # finger grooves on the front
        p.cylinder((0, 0.006 + i * 0.004, 0.6 + i * 0.024), 0.006, 0.036, 'x', grip, 10)
    head = Mesh()
    head.bevel_box(-0.03, 0.03, -0.045, 0.03, 0, 0.05, grip, 0.016, 2)
    head.cylinder((0, -0.008, 0.052), 0.011, 0.01, 'z', mark, 12)            # the trim hat
    head.box(-0.0016, 0.0016, -0.017, 0.001, 0.057, 0.059, dark)
    head.box(-0.009, 0.009, -0.0096, -0.0064, 0.057, 0.059, dark)
    head.cylinder((0.019, 0.012, 0.05), 0.006, 0.008, 'z', red, 10)          # cargo release, red, under a ring
    head.cylinder((0.019, 0.012, 0.049), 0.0085, 0.004, 'z', dark, 12)
    head.cylinder((-0.019, 0.012, 0.05), 0.006, 0.008, 'z', mark, 10)
    head.bevel_box(-0.033, -0.029, -0.015, 0.012, 0.012, 0.036, mark, 0.002)   # the radio switch, under the thumb
    head.bevel_box(-0.009, 0.009, -0.058, -0.04, -0.02, 0.012, red, 0.004)     # the trigger
    p.add(head, Matrix.Translation((0, 0.002, 0.695)) @ Matrix.Rotation(math.radians(-8), 4, 'X'))
    m = Mesh()
    return m.add(p, Matrix.Translation((x, L.CYCLIC_PIVOT_Y, FLOOR_Z + L.CYCLIC_PIVOT_UP)) @ Matrix.Rotation(math.radians(cyclic_lean(k)), 4, 'X'))


def collective(x):
    """One pilot's collective, fully down, about its hinge: a long lever forward from the hinge with a twist-grip throttle at
    the front and the switch box on its end. The game raises it by the rotors' lever."""
    p = Mesh()
    long = L.COLLECTIVE_LONG
    round_tube(p, [(0, 0, 0), (0, -long * 0.72, 0)], 0.017, 'metal', 14)
    round_tube(p, [(0, -long * 0.7, 0), (0, -long * 0.94, 0)], 0.028, 'rubber', 18)       # the twist grip
    for i in range(6):
        p.cylinder((0, -long * (0.72 + i * 0.04), 0), 0.03, 0.006, 'y', 'rubber', 18)
    p.cylinder((0, -long * 0.7, 0), 0.033, 0.012, 'y', 'metal', 18)
    for i in range(9):                                                         # its scale, round the collar
        a = math.radians(-60 + i * 15)
        p.box(-0.001 + 0.031 * math.sin(a), 0.001 + 0.031 * math.sin(a), -long * 0.7 - 0.0075, -long * 0.7 - 0.0045, 0.031 * math.cos(a) - 0.001, 0.031 * math.cos(a) + 0.001, 'white')
    head = Mesh()
    head.bevel_box(-0.034, 0.034, -0.075, 0, -0.03, 0.034, 'trim', 0.012, 2)
    for i, (a, mat) in enumerate(((-0.018, 'white'), (0, 'orange'), (0.018, 'white'))):
        head.cylinder((a, -0.035, 0.036), 0.006, 0.008, 'z', mat, 10)
    head.cylinder((0, -0.078, 0.008), 0.009, 0.008, 'y', 'red', 10)          # the starter, on its nose
    head.box(-0.003, 0.003, -0.06, -0.012, 0.034, 0.04, 'metal')            # the landing light switch
    p.add(head, Matrix.Translation((0, -long * 0.94, 0)))
    p.cylinder((0.045, -0.03, 0), 0.018, 0.02, 'x', 'dark', 14)               # the friction knob, by the hinge
    m = Mesh()
    cx, cy, cz = L.COLLECTIVE_PIVOT
    return m.add(p, Matrix.Translation((x + cx, cy, cz)) @ Matrix.Rotation(math.radians(-L.COLLECTIVE_LOW_DEG), 4, 'X'))


def pedal(x, s):
    """One pedal of a pilot's pair (s = 1 the left one), with its arm, in place at the middle of its travel."""
    m = Mesh()
    px = x + s * 0.13
    m.tube([(px, -6.45, 1.25), (px, -6.3, 1.13)], 0.014, 'metal', 8)
    p = Mesh().bevel_box(-0.055, 0.055, -0.012, 0.012, -0.11, 0.11, 'metal', 0.008)
    for i in range(5):
        p.box(-0.045, 0.045, 0.01, 0.018, -0.085 + i * 0.04, -0.07 + i * 0.04, 'rubber')
    p.bevel_box(-0.05, 0.05, -0.02, 0.012, 0.1, 0.13, 'metal', 0.006)        # the heel stop at the top, as on a real pedal
    m.add(p, Matrix.Translation((px, -6.29, 1.12)) @ Matrix.Rotation(math.radians(22), 4, 'X'))
    return m


def build_controls():
    """Every pilot's moving controls, each an object with its origin where it turns: efp_cyclic_l0 and on (the pilot on the
    left), efp_collective_l and _r, and efp_pedal_ll, _lr, _rl and _rr (seat, then which pedal)."""
    out = []
    for side, s in (('l', 1), ('r', -1)):
        x = s * L.SEAT_X
        pivot = (x, L.CYCLIC_PIVOT_Y, FLOOR_Z + L.CYCLIC_PIVOT_UP)
        out += [cyclic(x, k).to_pivot(f'efp_cyclic_{side}{k}', pivot) for k in range(L.CYCLIC_PLACES)]
        out.append(collective(x).to_pivot(f'efp_collective_{side}', (x + L.COLLECTIVE_PIVOT[0], *L.COLLECTIVE_PIVOT[1:])))
        for which, k in (('l', 1), ('r', -1)):
            out.append(pedal(x, k).to_pivot(f'efp_pedal_{side}{which}', (x + k * 0.13, -6.29, 1.12)))
    return out


def build_cockpit(m, back_y, nose_y):
    # Floor, side consoles, lining under the windows and the bulkhead with its doorway.
    m.box(-1.52, 1.52, -6.72, back_y, 0.7, FLOOR_Z, 'floor')
    for i in range(9):
        m.box(-0.38, 0.38, -5.0 - i * 0.05, -4.985 - i * 0.05, FLOOR_Z, FLOOR_Z + 0.006, 'metal')
    for s in (1, -1):
        m.bevel_box(*sorted((s * 1.3, s * 1.6)), -6.35, -6.0, FLOOR_Z, 1.42, 'trim', 0.03, 2)       # short: the door is behind it
        c = Mesh()
        switches(c, -0.12, 0.12, -0.13, 0.13, 3, 3, ((1, 1),))
        m.add(c, stand((s * 1.44, -6.18, 1.425), (0, 0, 1)))
        m.box(*sorted((s * 0.45, s * 1.6)), back_y - 0.05, back_y, FLOOR_Z, 2.72, 'cabin')
        m.box(*sorted((s * 0.42, s * 0.47)), back_y - 0.08, back_y + 0.02, FLOOR_Z, 2.75, 'cabin2')
        # A breaker panel on the bulkhead behind each seat, and a loudspeaker-sized air vent up by the visor.
        br = Mesh()
        switches(br, -0.2, 0.2, -0.3, 0.3, 5, 6)
        m.add(br, Matrix.Translation((s * 1.1, back_y - 0.052, 2.2)) @ Matrix.Rotation(math.pi / 2, 4, 'X'))
        m.lathe((s * 1.32, -6.2, 2.82), [(0, 0.09), (-0.04, 0.085), (-0.05, 0.05), (-0.03, 0.02), (-0.03, 0.0)], 'z', 'dark', 20)
        for i in range(3):
            m.lathe((s * 1.32, -6.2, 2.775 + i * 0.008), [(0, 0.03 + i * 0.022), (0.004, 0.035 + i * 0.022)], 'z', 'metal', 20)
        # Paint shows on the window posts from the inside too, as on the concept picture.
        a, b = Vector((s * 1.475, nose_y(1.66) + 0.17, 1.66)), Vector((s * 1.45, nose_y(2.9) + 0.17, 2.9))
        m.tube([a, b], 0.028, 'paint', 8)
        m.tube([(s * 0.55, -5.95, 2.98), (s * 0.55, -5.95, 2.9)], 0.01, 'metal', 6)
    m.box(-0.47, 0.47, back_y - 0.05, back_y, 2.7, 3.1, 'cabin')
    m.box(-1.3, 1.3, back_y - 0.045, back_y, 2.7, 3.12, 'cabin')
    m.box(-0.045, 0.045, nose_y(1.7) + 0.09, nose_y(1.7) + 0.14, 1.6, 1.8, 'paint')
    m.tube([(0, nose_y(1.7) + 0.1, 1.7), (0, nose_y(2.9) + 0.1, 2.9)], 0.026, 'paint', 8)

    # Dash: a wide curved cowl over the instrument panel.
    outline = [(1.5, 1.3), (1.5, 1.52), (1.36, 1.7), (1.1, 1.8), (0.6, 1.85), (-0.6, 1.85), (-1.1, 1.8), (-1.36, 1.7), (-1.5, 1.52), (-1.5, 1.3)]
    m.prism([(x, -6.24 - (z - 1.3) * 0.16, z) for x, z in outline], (0, -0.45, 0), 'trim')
    # The glareshield's edge is padded and rolled under towards the pilots, with a seam along it, as in a real cockpit.
    edge = [(x, -6.235 - (z - 1.3) * 0.16, z - 0.012) for x, z in outline[2:-2]]
    round_tube(m, edge, 0.024, 'fabric', 16)
    round_tube(m, [(x, y - 0.012, z + 0.02) for x, y, z in edge], 0.0035, 'seal', 6)
    for x, y, z in (edge[0], edge[-1]):
        m.cylinder((x, y, z), 0.026, 0.012, 'x', 'trim', 16)
    hood_o = [(x * 1.015, 1.3 + (z - 1.3) * 1.06) for x, z in outline]
    for (x0, z0), (x1, z1) in zip(hood_o[1:-1], hood_o[2:-1]):
        m.prism([(x0, -6.8, z0), (x1, -6.8, z1), (x1, -6.8, z1 + 0.03), (x0, -6.8, z0 + 0.03)], (0, 0.66, 0), 'seal')
    m.prism([(1.5, -6.2, 1.3), (-1.5, -6.2, 1.3), (-1.42, -6.2, 1.18), (1.42, -6.2, 1.18)], (0, -0.4, 0), 'panel')
    d = Mesh()
    for s in (1, -1):                                      # the same flying instruments for each pilot
        d.prism([(s * 0.355, 0.05, -0.012), (s * 1.285, 0.05, -0.012), (s * 1.285, 0.32, -0.012), (s * 1.17, 0.42, -0.012),
                 (s * 0.99, 0.465, -0.012), (s * 0.355, 0.465, -0.012)], (0, 0, 0.0125), 'instr')
        for a, b in ((0.37, 0.065), (1.27, 0.065), (1.27, 0.31), (0.37, 0.45), (0.98, 0.45), (0.68, 0.065)):
            d.cylinder((s * a, b, 0.002), 0.006, 0.004, 'z', 'metal', 6)
        horizon(d, s * 0.78, 0.36, 0.085)
        gauge(d, s * 0.78, 0.165, 0.082, 'alt', knob=True)
        for a, b, face, knob in ((-0.185, 0.355, 'speed', False), (-0.185, 0.19, 'rpm', False), (0.185, 0.355, 'heading', True),
                                 (0.185, 0.19, 'climb', False)):
            gauge(d, s * 0.78 + a, b, 0.07, face, knob=knob)
        for a, faces in ((1.1, ('oil_p', 'oil_t', 'egt')), (1.215, ('hyd', 'volts'))):
            for j, face in enumerate(faces):
                gauge(d, s * a, 0.13 + j * 0.115, 0.045, face)
        for j, face in enumerate(('power', 'lift', 'turbine', 'fuel' if s < 0 else 'clock')):       # engine gauges by the screens
            gauge(d, s * 0.415, 0.1 + j * 0.098, 0.043, face)
        screen(d, s * 0.165, 0.25, 0.3, 0.33, 'map' if s < 0 else 'systems')
    d.bevel_box(-0.36, 0.36, 0.445, 0.515, 0, 0.02, 'panel', 0.006)       # caution lights
    for i in range(12):
        d.bevel_box(-0.339 + i * 0.0565, -0.2855 + i * 0.0565, 0.4655, 0.4945, 0.018, 0.0235, 'dark', 0.003)
        d.picture(f'warn{i}', -0.31225 + i * 0.0565, 0.48, 0.05, 0.0225, 0.024)
        if G.LAMPS[i]:
            d.picture(f'lit{i}', -0.31225 + i * 0.0565, 0.48, 0.05, 0.0225, 0.0245, f'lamp{i}')
    d.picture('placard', 0, 0.045, 0.2, 0.056, 0.001)
    switches(d, -0.56, -0.42, 0.012, 0.045, 5, 1)
    switches(d, 0.42, 0.56, 0.012, 0.045, 5, 1)
    m.add(d, stand(G.DASH, (0, 1, G.LEAN)))

    # Centre pedestal: radios, switches, engine levers and the winch panel.
    m.prism([(0.21, -6.25, 1.32), (0.21, -5.62, 1.24), (0.21, -5.12, 1.2), (0.21, -5.12, FLOOR_Z), (0.21, -6.25, FLOOR_Z)], (-0.42, 0, 0), 'trim')
    p = Mesh()
    switches(p, -0.19, -0.005, 0.4, 0.55, 4, 3)
    switches(p, 0.005, 0.19, 0.4, 0.55, 4, 3, ((0, 2), (1, 2)))
    p.bevel_box(-0.19, 0.19, 0.24, 0.39, 0, 0.012, 'panel', 0.004)
    p.bevel_box(-0.108, 0.078, 0.258, 0.372, 0.01, 0.016, 'seal')
    p.picture('radio', -0.015, 0.315, 0.17, 0.1, 0.0165)
    for i in range(6):
        p.cylinder((0.105 + (i % 2) * 0.05, 0.275 + (i // 2) * 0.04, 0.02), 0.013, 0.02, 'z', 'dark', 12)
        p.cylinder((-0.15, 0.275 + (i // 2) * 0.04, 0.02), 0.013, 0.02, 'z', 'dark', 12)
    switches(p, -0.19, -0.005, 0.09, 0.23, 4, 3, ((3, 0),))
    switches(p, 0.005, 0.19, 0.09, 0.23, 4, 3)
    p.bevel_box(-0.19, 0.19, -0.2, 0.08, 0, 0.012, 'panel', 0.004)
    for i in range(4):
        a = -0.03 + i * 0.05
        p.box(a - 0.005, a + 0.005, -0.15, 0.05, 0.012, 0.014, 'seal')
        t = 0.02 if i < 2 else -0.04
        p.tube([(a, t - 0.02, 0.0), (a, t, 0.1)], 0.007, 'metal', 8)
        p.bevel_box(a - 0.018, a + 0.018, t - 0.018, t + 0.022, 0.09, 0.135, 'chrome' if i < 2 else 'red', 0.008, 2)
    switches(p, -0.18, -0.08, -0.17, 0.05, 2, 4, ((0, 3), (1, 3)))
    # The ramp switch, at the back of the pedestal: yellow plate, red lever.
    p.bevel_box(-0.09, 0.09, -0.36, -0.22, 0, 0.012, 'yellow', 0.004)
    p.bevel_box(-0.07, 0.07, -0.34, -0.24, 0.01, 0.016, 'panel', 0.003)
    p.tube([(0, -0.29, 0.01), (0, -0.27, 0.06)], 0.008, 'metal', 8)
    p.bevel_box(-0.03, 0.03, -0.285, -0.25, 0.055, 0.08, 'red', 0.006)
    m.add(p, stand((0, -5.52, 1.236), (0, 0.13, 1)))

    # Overhead panel, over and between the pilots' heads.
    m.prism([(0.62, -6.2, 3.08), (0.62, -5.4, 3.14), (0.62, -5.4, 2.97), (0.62, -6.1, 2.77)], (-1.24, 0, 0), 'trim')
    o = Mesh()
    for i in range(4):
        a = -0.58 + i * 0.295
        switches(o, a, a + 0.28, -0.33, -0.12, 5, 3, ((1, 2), (2, 2), (3, 2)) if i in (1, 2) else ())
        switches(o, a, a + 0.28, -0.11, 0.11, 5, 3, ((0, 0), (1, 0), (2, 0), (3, 0)) if i == 1 else ())
        switches(o, a, a + 0.28, 0.12, 0.32, 4, 2)
    for i in range(4):
        o.prism([(0.02 + i * 0.06, 0.325, 0.002), (0.05 + i * 0.06, 0.325, 0.002), (0.08 + i * 0.06, 0.35, 0.002), (0.05 + i * 0.06, 0.35, 0.002)], (0, 0, 0.004), 'yellow')
    m.add(o, stand((0, -5.75, 2.864), (0, 0.27, -1)))
    m.lathe((0, -5.0, 3.08), [(0, 0.09), (-0.03, 0.085), (-0.04, 0.0)], 'z', 'light', 20)
    for x in (0.75, -0.75):
        seat(m, x)
        controls(m, x)
    cockpit_extras(m, back_y)
    # Fire extinguisher by the door, and a compass on the centre post.
    extinguisher(m, (-0.6, back_y - 0.15, 1.0))
    m.bevel_box(-0.045, 0.045, -6.42, -6.34, 2.6, 2.68, 'dark', 0.015, 2)
    card = Mesh().disc('heading', 0, 0, 0.032, 0)
    m.add(card, stand((0, -6.337, 2.64), (0, 1, 0)))


def cockpit_extras(m, back_y):
    """What a working crew leaves about: sun visors, headsets, papers, padding, handles, wiring and a coffee."""
    for s in (1, -1):
        # Tinted sun visor on two arms under the roof, over the windscreen.
        m.bevel_box(*sorted((s * 0.5, s * 1.08)), -6.42, -6.405, 2.66, 2.83, 'visor', 0.004)
        m.frame([(s * 0.5, -6.412, 2.66), (s * 1.08, -6.412, 2.66), (s * 1.08, -6.412, 2.83), (s * 0.5, -6.412, 2.83)], 0.012, 0.02, 'dark')
        for x in (0.6, 0.98):
            m.tube([(s * x, -6.41, 2.83), (s * x, -6.3, 2.92), (s * x, -6.25, 2.97)], 0.007, 'metal', 6)
        # Grab handle by the windscreen post, and the wiring that runs up it.
        m.tube([(s * 1.36, -6.36, 1.86), (s * 1.31, -6.3, 1.9), (s * 1.3, -6.3, 2.12), (s * 1.35, -6.36, 2.16)], 0.013, 'yellow', 8)
        m.tube([(s * 1.44, -6.3, 1.45), (s * 1.42, -6.33, 1.9), (s * 1.41, -6.31, 2.4), (s * 1.36, -6.2, 2.86)], 0.009, 'rubber', 6)
        # Quilted padding on the bulkhead below the breaker panels.
        for i in range(4):
            for j in range(3):
                m.bevel_box(*sorted((s * (0.52 + i * 0.255), s * (0.765 + i * 0.255))), back_y - 0.075, back_y - 0.045, 1.02 + j * 0.27, 1.28 + j * 0.27, 'fabric', 0.02, 2)
        # A headset on its hook beside the doorway.
        x, y, z = s * 0.7, back_y - 0.1, 2.44
        m.tube([(x, back_y - 0.04, z + 0.1), (x, y - 0.03, z + 0.1), (x, y - 0.03, z + 0.13)], 0.007, 'metal', 6)
        arc = [(x + math.cos(t) * 0.085, y, z + math.sin(t) * 0.1) for t in (k * math.pi / 8 for k in range(9))]
        m.tube(arc, 0.01, 'trim', 6)
        for k in (1, -1):
            m.cylinder((x + k * 0.08, y, z - 0.025), 0.042, 0.04, 'x', 'trim', 16)
            m.cylinder((x + k * 0.058, y, z - 0.025), 0.036, 0.016, 'x', 'seal', 16)
        m.tube([(x + 0.09, y, z - 0.05), (x + 0.08, y - 0.07, z - 0.1), (x + 0.03, y - 0.09, z - 0.11)], 0.004, 'metal', 4)
        m.tube([(x - 0.08, y, z - 0.06), (x - 0.09, y, z - 0.25), (x - 0.03, y + 0.01, z - 0.36), (x + 0.04, y + 0.02, z - 0.28)], 0.005, 'rubber', 4)
        m.bevel_box(*sorted((s * 0.62, s * 0.9)), -5.98, -5.62, FLOOR_Z, FLOOR_Z + 0.008, 'rubber', 0.004)        # heel mat
    # Papers: the checklist on the left of the co-pilot's dash, a folded chart on the flat of the cowl.
    paper = Mesh()
    paper.bevel_box(-0.05, 0.05, -0.068, 0.068, 0, 0.006, 'dark', 0.003)
    paper.picture('checklist', 0, 0, 0.09, 0.124, 0.007)
    paper.bevel_box(-0.018, 0.018, 0.056, 0.074, 0.006, 0.012, 'metal', 0.002)
    m.add(paper, stand((-1.33, -6.13, 1.48), (0.45, 1, 0.5)))
    chart = Mesh().picture('chart', 0, 0, 0.3, 0.238, 0.004)
    m.add(chart, stand((0.32, -6.42, 1.915), (0, 0, 1)))
    # Coffee, in a ring on the pedestal's side.
    x, y, z = 0.275, -5.3, 1.1
    m.pipe((x, y, z), 0.045, 0.04, 0.012, 'z', 'metal', 'metal', 16)
    m.lathe((x, y, z - 0.05), [(0, 0.0), (0, 0.028), (0.105, 0.038), (0.108, 0.04), (0.112, 0.038), (0.112, 0.012), (0.114, 0.0)], 'z', 'white', 16)
    m.cylinder((x, y, z + 0.005), 0.0375, 0.04, 'z', 'orange', 16)


def extinguisher(m, p):
    x, y, z = p
    m.lathe((x, y, z), [(0, 0), (0, 0.065), (0.02, 0.075), (0.36, 0.075), (0.42, 0.045), (0.44, 0.025), (0.47, 0.025), (0.47, 0)], 'z', 'red', 18)
    m.bevel_box(x - 0.015, x + 0.015, y - 0.05, y + 0.05, z + 0.47, z + 0.52, 'dark', 0.006)
    m.tube([(x, y - 0.04, z + 0.48), (x - 0.07, y - 0.06, z + 0.42), (x - 0.085, y - 0.03, z + 0.2)], 0.01, 'rubber', 6)
    m.cylinder((x, y, z + 0.2), 0.078, 0.1, 'z', 'mark', 18)
    for q in (0.08, 0.34):
        m.cylinder((x, y, z + q), 0.08, 0.02, 'z', 'dark', 18)


# --- Cargo cabin ---------------------------------------------------------------------------------------------------
def build_cabin(m, y0, y1, body_profile, floor_z, hook_y):
    lining, inner = body_profile(0.08), body_profile(0.2)
    # Floor with four roller tracks, seams, tie-down rings and yellow edge lines.
    m.box(-1.5, 1.5, y0, y1, 0.72, floor_z, 'floor')
    m.box(-1.61, 1.61, y0, y1, floor_z - 0.06, floor_z - 0.002, 'floor')
    for i in range(12):
        y = y0 + 0.5 + i * 0.92
        m.box(-1.48, 1.48, y - 0.004, y + 0.004, floor_z, floor_z + 0.002, 'seal')
    for x in (-1.0, -0.34, 0.34, 1.0):
        for s in (1, -1):
            m.box(x + s * 0.07 - 0.012, x + s * 0.07 + 0.012, y0 + 0.15, y1 - 0.02, floor_z, floor_z + 0.022, 'metal')
        m.box(x - 0.058, x + 0.058, y0 + 0.15, y1 - 0.02, floor_z, floor_z + 0.004, 'cabin2')
        y = y0 + 0.3
        while y < y1 - 0.1:
            m.cylinder((x, y, floor_z + 0.008), 0.018, 0.1, 'x', 'chrome', 5)
            y += 0.28
    for i in range(12):
        y = y0 + 0.5 + i * 0.92
        for x in (-1.3, -0.67, 0.67, 1.3):
            m.cylinder((x, y, floor_z + 0.002), 0.055, 0.006, 'z', 'dark', 14)
            m.tube([(x - 0.03, y, floor_z + 0.004), (x - 0.025, y + 0.035, floor_z + 0.014), (x + 0.025, y + 0.035, floor_z + 0.014), (x + 0.03, y, floor_z + 0.004)], 0.007, 'metal', 6)
    for s in (1, -1):
        y = y0 + 0.2
        while y < y1 - 0.3:
            m.box(s * 1.17 - 0.025, s * 1.17 + 0.025, y, y + 0.28, floor_z, floor_z + 0.003, 'yellow')
            y += 0.42
    # Cargo hook hatch in the floor.
    m.frame([(-0.4, hook_y - 0.4, floor_z + 0.004), (0.4, hook_y - 0.4, floor_z + 0.004), (0.4, hook_y + 0.4, floor_z + 0.004), (-0.4, hook_y + 0.4, floor_z + 0.004)], 0.04, 0.012, 'yellow')

    # Hoop frames, each a web with an inner flange, and stringers between them.
    keep = lambda x, z: z > floor_z - 0.1  # noqa: E731
    for i in range(13):
        y = y0 + 0.06 + i * 0.94
        m.ring(lining, inner, y, y + 0.02, 'cabin2', keep)
        m.ring(body_profile(0.185), body_profile(0.2), y - 0.03, y + 0.05, 'cabin2', keep)
        if i < 12:                                         # lightening holes, as dark discs on the web
            for s in (1, -1):
                for z in (1.3, 1.55, 1.8, 2.05, 2.3):
                    for d in (-0.012, 0.012):
                        m.sheet([(s * 1.56 + math.cos(k * math.pi / 4) * 0.032, y + 0.01 + d, z + math.sin(k * math.pi / 4) * 0.032) for k in range(8)], 'seal')
    n = len(lining)
    for k in range(n):
        x, z = lining[k]
        if z < 1.2 or k % 2:
            continue
        nx, nz = body_profile(0.115)[k]
        m.tube([(nx, y0 + 0.05, nz), (nx, y1 - 0.05, nz)], 0.014, 'cabin2', 4)
    for x in (-0.9, -0.55, -0.2, 0.2, 0.55, 0.9):
        m.box(x - 0.015, x + 0.015, y0 + 0.05, y1 - 0.05, 3.17, 3.21, 'cabin2')

    # Light strips along the ceiling, and smaller ones low on the walls.
    for i in range(6):
        y = y0 + 0.62 + i * 1.88
        for s in (1, -1):
            m.bevel_box(s * 0.62 - 0.07, s * 0.62 + 0.07, y - 0.3, y + 0.3, 3.05, 3.1, 'dark', 0.01)
            m.bevel_box(s * 0.62 - 0.045, s * 0.62 + 0.045, y - 0.27, y + 0.27, 3.035, 3.055, 'light', 0.008)
    # Pipes and cable looms along the ceiling corners, clipped at each frame.
    for s in (1, -1):
        for j, (r, mat) in enumerate(((0.022, 'cabin'), (0.016, 'yellow'), (0.02, 'seal'), (0.013, 'metal'))):
            x, z = s * (1.41 - j * 0.045), 2.78 + j * 0.045
            pts = [(x + s * 0.008 * math.sin(i * 1.7 + j), y0 + 0.1 + i * 0.75, z - (0.012 if i % 2 and mat != 'cabin' else 0)) for i in range(16)]
            m.tube([p for p in pts if p[1] < y1 - 0.1], r, mat, 6)

    # Left wall (plus x): the freight door's inside, equipment boxes, first aid kit, extinguisher.
    def wall_box(s, y, z, w, h, depth, mat):
        m.bevel_box(*sorted((s * (1.52 - depth), s * 1.56)), y - w / 2, y + w / 2, z - h / 2, z + h / 2, mat, 0.012)

    m.bevel_box(1.53, 1.6, y0 + 0.78, y0 + 2.72, floor_z, 2.72, 'cabin', 0.02)
    for i in range(7):
        m.bevel_box(1.505, 1.54, y0 + 0.9 + i * 0.27, y0 + 0.96 + i * 0.27, floor_z + 0.08, 2.62, 'cabin2', 0.01)
    m.tube([(1.5, y0 + 2.5, 1.7), (1.44, y0 + 2.5, 1.72), (1.44, y0 + 2.5, 2.0), (1.5, y0 + 2.5, 2.02)], 0.014, 'yellow', 8)
    wall_box(1, y0 + 3.4, 2.05, 0.42, 0.55, 0.16, 'cabin2')
    wall_box(1, y0 + 3.4, 1.45, 0.3, 0.36, 0.12, 'panel')
    wall_box(1, y0 + 4.35, 2.1, 0.32, 0.3, 0.12, 'red')
    m.box(1.394, 1.398, y0 + 4.28, y0 + 4.42, 2.085, 2.115, 'mark')
    m.box(1.394, 1.398, y0 + 4.335, y0 + 4.365, 2.03, 2.17, 'mark')
    extinguisher(m, (1.38, y0 + 5.2, floor_z + 0.05))
    wall_box(1, y0 + 6.3, 1.9, 0.6, 0.8, 0.14, 'cabin2')
    for i in range(3):
        m.tube([(1.38, y0 + 6.1 + i * 0.2, 1.5), (1.4, y0 + 6.1 + i * 0.2, 1.2), (1.5, y0 + 6.1 + i * 0.2, floor_z + 0.02)], 0.014, 'yellow' if i == 1 else 'seal', 6)
    # Loadmaster's panel by the ramp: ramp and winch buttons.
    wall_box(1, y1 - 1.35, 1.95, 0.34, 0.46, 0.1, 'panel')
    for i in range(6):
        m.cylinder((1.415, y1 - 1.43 + (i % 2) * 0.15, 1.82 + (i // 2) * 0.12), 0.022, 0.02, 'x', ('glow', 'red', 'orange')[i // 2], 12)
    # Right wall (minus x): a row of folding troop seats, straps, a hung canvas bag and a hose reel.
    for i in range(6):
        y = y0 + 1.0 + i * 0.62
        m.bevel_box(-1.47, -1.08, y - 0.25, y + 0.25, 1.36, 1.39, 'red', 0.012)
        m.bevel_box(-1.5, -1.46, y - 0.25, y + 0.25, 1.45, 2.05, 'red', 0.012)
        for t in (-0.24, 0.24):
            m.tube([(-1.1, y + t, 1.36), (-1.46, y + t, 1.0)], 0.011, 'metal', 6)
            m.tube([(-1.1, y + t, 1.39), (-1.47, y + t, 1.75)], 0.005, 'belt', 4)
        for t in (-0.09, 0.09):
            m.box(-1.458, -1.452, y + t - 0.02, y + t + 0.02, 1.4, 2.0, 'belt')
    m.tube([(-1.09, y0 + 0.7, 1.375), (-1.09, y0 + 4.4, 1.375)], 0.014, 'metal', 8)
    m.tube([(-1.48, y0 + 0.7, 2.06), (-1.48, y0 + 4.4, 2.06)], 0.014, 'metal', 8)
    m.bevel_box(-1.5, -1.24, y0 + 5.3, y0 + 6.1, 1.75, 2.3, 'pod', 0.06, 2)
    for t in (5.5, 5.9):
        m.box(-1.235, -1.23, y0 + t - 0.025, y0 + t + 0.025, 1.76, 2.3, 'yellow')
    m.bevel_box(-1.5, -1.1, y0 + 5.2, y0 + 6.2, floor_z, 1.55, 'cabin2', 0.02)
    for y in (y0 + 5.45, y0 + 5.95):
        m.bevel_box(-1.105, -1.085, y - 0.06, y + 0.06, 1.35, 1.4, 'metal', 0.006)
    m.pipe((-1.4, y0 + 7.3, 1.75), 0.2, 0.08, 0.1, 'x', 'yellow', 'dark', 24)
    m.pipe((-1.34, y0 + 7.3, 1.75), 0.23, 0.05, 0.015, 'x', 'cabin2', 'dark', 24)
    m.tube([(-1.36, y0 + 7.3, 1.56), (-1.38, y0 + 7.45, 1.3), (-1.4, y0 + 7.4, 1.05), (-1.36, y0 + 7.7, 0.97)], 0.016, 'yellow', 8)
    extinguisher(m, (-1.38, y0 + 8.3, floor_z + 0.05))
    # Emergency exit signs over both ends.
    m.box(-0.2, 0.2, y0 + 0.02, y0 + 0.04, 2.8, 2.9, 'glow')
