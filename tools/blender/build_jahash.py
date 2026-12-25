"""EF-3 Jahash long-body study. blender -b -P tools/blender/build_jahash.py -- OUTPUT_DIR [profile rear quarter hero cabin wipers]
Uses a new scene. Metres, nose toward -Y. Frame 1 closed, 60 loading.
"""

import sys, os, math
from math import sin, cos, pi, radians
from pathlib import Path
import bpy, bmesh
from mathutils import Vector as V, Matrix

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.unit_settings.system = "METRIC"
sc.frame_end = 60
args = sys.argv[sys.argv.index("--") + 1 :]
out = Path(args[0]).absolute()
out.mkdir(parents=True, exist_ok=True)


def group(name):
    global col
    col = bpy.data.collections.new(name)
    sc.collection.children.link(col)


def obj(name, data=None, pos=(0, 0, 0)):
    o = bpy.data.objects.new(name, data)
    col.objects.link(o)
    o.location = pos
    if not data:
        o.empty_display_size = 0.13
    return o


def mat(name, c, m=0, r=0.38, light=0):
    a = bpy.data.materials.new(name)
    a.diffuse_color = (*c, 1)
    a.use_nodes = True
    p = a.node_tree.nodes["Principled BSDF"].inputs
    p["Base Color"].default_value = a.diffuse_color
    p["Metallic"].default_value = m
    p["Roughness"].default_value = r
    if light:
        p["Emission Color"].default_value = a.diffuse_color
        p["Emission Strength"].default_value = light
    return a


O = mat("Safety orange", (0.94, 0.148, 0.015), 0.23, 0.3)
K = mat("Graphite", (0.029, 0.041, 0.059), 0.33)
B = mat("Gaskets", (0.007, 0.011, 0.015), 0, 0.7)
R = mat("Bush rubber", (0.022, 0.024, 0.026), 0, 0.8)
W = mat("Ivory", (0.95, 0.91, 0.78))
S = mat("Satin alloy", (0.48, 0.54, 0.59), 0.72, 0.29)
A = mat("Cabin", (0.24, 0.275, 0.29), 0.35)
Y = mat("Safety yellow", (1, 0.54, 0.02))
G = mat("Smoked glazing", (0.08, 0.128, 0.15), 0.28, 0.12)
G.node_tree.nodes["Principled BSDF"].inputs["Transmission Weight"].default_value = 0.54
L = mat("Warm lamps", (1, 0.83, 0.55), light=5)
T = mat("Flight display", (0.01, 0.53, 0.74), light=1)


def mesh(name, v, f, c, smooth=False, bevel=0):
    d = bpy.data.meshes.new(name)
    d.from_pydata(v, [], f)
    d.materials.append(c)
    bm = bmesh.new()
    bm.from_mesh(d)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(d)
    bm.free()
    o = obj(name, d)
    if smooth:
        for p in d.polygons:
            p.use_smooth = True
        d.set_sharp_from_angle(angle=0.75)
    if bevel:
        mod = o.modifiers.new("Edge radius", "BEVEL")
        mod.width = bevel
        mod.segments = 3
        mod.harden_normals = True
    return o


def loft(name, rows, c, cap=True, smooth=True):
    n = len(rows[0])
    f = []
    for j in range(len(rows) - 1):
        for i in range(n):
            a = j * n + i
            b = j * n + (i + 1) % n
            f.append((a, b, b + n, a + n))
    if cap:
        f.extend([list(range(n)), list(range(n * (len(rows) - 1), n * len(rows)))])
    return mesh(name, sum(rows, []), f, c, smooth)


def block(name, p, d, c, b=0.008):
    x, y, z = [a / 2 for a in d]
    o = mesh(
        name,
        [(i * x, j * y, k * z) for i in (-1, 1) for j in (-1, 1) for k in (-1, 1)],
        [
            (0, 1, 3, 2),
            (4, 5, 7, 6),
            (0, 1, 5, 4),
            (2, 3, 7, 6),
            (0, 2, 6, 4),
            (1, 3, 7, 5),
        ],
        c,
        False,
        b,
    )
    o.location = p
    return o


def rod(a, b, r, c, name="Tube", n=12):
    a, b = V(a), V(b)
    d = b - a
    o = loft(
        name,
        [
            [(r * cos(i * 2 * pi / n), r * sin(i * 2 * pi / n), z) for i in range(n)]
            for z in (0, d.length)
        ],
        c,
    )
    o.location = a
    o.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    return o


def line(pts, r, c):
    for a, b in zip(pts, pts[1:]):
        rod(a, b, r, c, "Trim", 8)


def panel(name, pts, c):
    return mesh(name, pts, [list(range(len(pts)))], c)


def section(y, w, bot, top, r):
    return [
        (sx * (w - r) + r * cos(t), y, z + r * sin(t))
        for j, (sx, z) in enumerate(
            ((1, top - r), (-1, top - r), (-1, bot + r), (1, bot + r))
        )
        for t in [(j + i / 6) * pi / 2 for i in range(7)]
    ]


def shell(name, stations, c, cap=True):
    return loft(name, [section(*a) for a in stations], c, cap)


def pivot(name, parts, origin):
    a = obj(name, None, origin)
    for o in parts:
        o.location -= V(origin)
        o.parent = a
    return a


fontpath = "/usr/share/fonts/truetype/dejavu/DejaVuSans-BoldOblique.ttf"
font = (
    bpy.data.fonts.load(fontpath)
    if os.path.isfile(fontpath)
    else bpy.data.fonts[0] if len(bpy.data.fonts) else None
)


def label(text, s, x, y, z, width):
    d = bpy.data.curves.new(text, "FONT")
    d.body = text
    d.align_x = d.align_y = "CENTER"
    d.extrude = 0.001
    d.resolution_u = 4
    if font:
        d.font = font
    d.materials.append(W)
    o = obj(text, d, (s * x, y, z))
    o.rotation_euler = (pi / 2, 0, s * pi / 2)
    bpy.context.view_layer.update()
    o.scale *= width / o.dimensions.x


group("01   Fuselage")


# Y, half beam, belly, crown, corner radius. A single skin blends into the tail.
stations = [
    (-1.07, 1, 0.82, 2.892, 0.132),
    (-0.52, 1, 0.81, 2.893, 0.215),
    (0.7, 1, 0.81, 2.842, 0.307),
    (1.98, 1, 0.81, 2.749, 0.338),
    (2.68, 1, 0.818, 2.676, 0.338),
    (3.16, 0.981, 0.831, 2.617, 0.35),
    (3.42, 0.952, 0.858, 2.581, 0.353),
    (3.61, 0.923, 0.924, 2.551, 0.359),
    (3.76, 0.899, 1.016, 2.53, 0.389),
    (4.04, 0.865, 1.198, 2.489, 0.355),
    (4.46, 0.795, 1.471, 2.418, 0.285),
    (4.80, 0.716, 1.692, 2.376, 0.206),
    (4.96, 0.665, 1.796, 2.364, 0.155),
    (5.16, 0.565, 1.902, 2.351, 0.191),
    (5.46, 0.424, 1.99, 2.349, 0.171),
    (5.92, 0.283, 2.015, 2.382, 0.142),
    (6.38, 0.212, 2.063, 2.435, 0.127),
    (6.77, 0.164, 2.15, 2.498, 0.121),
    (6.99, 0.138, 2.325, 2.54, 0.10),
    (7.16, 0.077, 2.464, 2.569, 0.05),
]


# Omit the central belly panel between hinge and sill on both skins.
def skin(inset, material):
    rings = []
    for y, w, b, h, r in stations:
        ring = section(y, w - inset, b + inset, h - inset, r - inset)
        rings.append([(x, y, z) for x, _, z in ring])
    faces = []
    for j, (y, *_) in enumerate(stations[:-1]):
        for i in range(28):
            if i == 20 and 3.76 <= y < 4.96:
                continue
            m = j * 28 + i
            n = j * 28 + (i + 1) % 28
            faces.append((m, n, n + 28, m + 28))
    faces.append(tuple(range(len(rings) * 28 - 28, len(rings) * 28)))
    mesh(
        "Aft monocoque" if not inset else "Lining",
        sum(rings, []),
        faces,
        material,
        True,
    )


skin(0, O)
skin(0.036, A)
# The header runs into the crown of the first cabin hoop.
header = (-1.535, 0.928, 2.785, 2.858, 0.036)
shell(
    "Brow",
    [
        header,
        (-1.43, 0.962, 2.774, 2.884, 0.054),
        (-1.25, 0.988, 2.764, 2.891, 0.062),
        (-1.07, 1, 2.755, stations[0][3], 0.067),
    ],
    K,
)


# Carry one uninterrupted paint break from the spinner to the saddle.
def forward_ring(y, w, low, high, r, seam):
    result = []
    for i, (x, _, z) in enumerate(section(y, w, low, high, r)):
        if i >= 14 and r < 0.20:
            x, _, z = section(y, w, low, high, 0.205)[i]
            z = low + (z - low) * r / 0.205
        if z <= low + r + 0.00001:
            z = low + (z - low) * (seam - low) / r
        result.append((x, y, z))
    return result


nose = [
    (-4.64, 0.29, 1.226, 1.89, 0.264, 1.41),
    (-4.54, 0.39, 1.052, 1.93, 0.34, 1.418),
    (-4.39, 0.45, 0.962, 1.984, 0.374, 1.424),
    (-4.22, 0.485, 0.924, 2.028, 0.39, 1.44),
    (-3.84, 0.525, 0.88, 2.087, 0.405, 1.469),
    (-3.52, 0.552, 0.861, 2.119, 0.416, 1.49),
    (-3.12, 0.584, 0.841, 2.145, 0.427, 1.516),
    (-2.82, 0.60, 0.831, 2.158, 0.413, 1.52),
    (-2.48, 0.674, 0.825, 2.174, 0.298, 1.52),
    (-2.29, 0.753, 0.82, 2.195, 0.157, 1.52),
    (-2.083, 0.818, 0.818, 2.157, 0.103, 1.52),
    (-1.88, 0.879, 0.816, 2.140, 0.082, 1.52),
    (-1.42, 0.974, 0.816, 2.130, 0.073, 1.52),
    (-1.07, 1, 0.82, 2.130, 0.073, 1.52),
]
cow = loft("Turbo cowling", [forward_ring(*st) for st in nose], K).data
cow.materials.append(S)
cow.materials.append(O)
for face in cow.polygons:
    if 14 <= face.index % 28 <= 26:
        face.material_index = 1 if face.center.y < -2.48 else 2
shell(
    "Chin intake",
    [(-4.62, 0.203, 1.125, 1.355, 0.1), (-4.44, 0.25, 1.075, 1.335, 0.1)],
    B,
)
for i in range(-3, 4):
    rod((i * 0.045, -4.623, 1.16), (i * 0.045, -4.623, 1.315), 0.005, A)
for s in [-1, 1]:

    # Fasteners follow the removable upper cowling.
    for y, w, base, top, radius, seam in (nose[3], nose[7], nose[8]):
        curve = forward_ring(y, w + 0.003, base, top + 0.004, radius, seam)
        if s == 1:
            line(curve[:14], 0.005, B)
        for h in (1.554, 1.69):
            rod(
                (s * w, y + 0.014, h),
                (s * (w + 0.009), y + 0.014, h),
                0.012,
                S,
                "Cowl fastener",
                8,
            )

    def side(yz, x, c, name="Marking"):
        return panel(name, [(s * x, y, z) for y, z in yz], c)

    side(
        [
            (-1.06, 1.52),
            (2.68, 1.52),
            (2.68, 1.92),
            (-0.47, 1.92),
            (-0.91, 1.68),
            (-1.06, 1.68),
        ],
        1.003,
        K,
    )
    block("Pinstripe", (s * 1.004, 0.81, 1.5), (0.006, 3.74, 0.035), W, 0)
    # Fit the belt to the curved section even as it runs out at the tail.
    for z0, z1, c in [(1.52, 1.92, K), (1.485, 1.52, W)]:
        rows = []
        for (y, w, bot, top, r), k in zip(
            stations[4:], (1, 1, 0.99, 0.96, 0.92, 0.82, 0.47, 0.13, 0.01)
        ):
            row = []
            for z in (z0, z1):
                h = 1.928 + (z - 1.928) * k
                dz = max(bot + r - h, h - top + r, 0)
                x = w - r + math.sqrt(max(0, r * r - dz * dz))
                row.append((s * (x + 0.005), y, h))
            rows.append(row)
        for u, v in zip(rows, rows[1:]):
            panel("Tail stripe", u + v[::-1], c)
    side(
        [
            (-1.065, 1.565),
            (-1.065, 1.76),
            (-0.5, 2.51),
            (-0.15, 2.62),
            (0.44, 2.56),
            (0.73, 1.87),
            (-0.54, 1.82),
        ],
        1.005,
        K,
        "Saddle",
    )
    label("EARTH FREIGHT", s, 1.013, 1.845, 1.723, 2.14)
    for y in (0.02, 2.65):
        for lo, hi in [(1.08, 1.475), (1.94, 2.39)]:
            rod((s * 1.002, y, lo), (s * 1.002, y, hi), 0.004, A)
    for i in range(30):
        for z in [1.11, 2.28]:
            rod(
                (s * 0.999, -0.97 + 0.122 * i, z),
                (s * 1.007, -0.97 + 0.122 * i, z),
                0.0065,
                S,
                "Flush rivet",
                6,
            )
    # Use the actual curved lip of the cowl as the lower glazing rail.
    lip = forward_ring(*nose[9])
    lower = [(0, lip[6][1], lip[6][2])] + [
        (s * x, y, z) for x, y, z in reversed(lip[:7])
    ]
    upper = [(0, header[0], header[2])] + [
        (s * (0.784 + 0.14 * i / 6), header[0], header[2] + 0.02 * (i / 6) ** 2)
        for i in range(7)
    ]
    for i in range(7):
        panel("Windshield", [lower[i], lower[i + 1], upper[i + 1], upper[i]], G)
    if s == 1:
        line([lower[0], upper[0]], 0.021, K)
    line(lower, 0.018, K)
    b = lower[-1]
    c = upper[-1]
    f = (s, -1.07, 2.057)
    sill = [(s * w, y, top - r) for y, w, _, top, r, _ in nose[9:]]
    lintel = [c, (s * 0.957, -1.43, 2.79), (s * 0.987, -1.25, 2.78), (s, -1.07, 2.762)]
    for i in range(3):
        panel("Side glazing", [sill[i], sill[i + 1], lintel[i + 1], lintel[i]], G)
    line([b, c] + lintel[1:] + list(reversed(sill)), 0.028, K)

    # Park the blades either side of the centre post with a slight outward lean.
    def on_glass(x, t, clearance):
        return (
            s * x,
            lower[0][1] + t * (header[0] - lower[0][1]) - clearance,
            lower[0][2] + t * (header[2] - lower[0][2]),
        )

    wiper_base = on_glass(0.094, 0.035, 0.048)
    joint = on_glass(0.205, 0.44, 0.048)
    rod(on_glass(0.094, 0.035, 0), wiper_base, 0.027, K, "Wiper pivot")
    rod(wiper_base, on_glass(0.128, 0.29, 0.048), 0.011, B, "Wiper arm")
    rod(on_glass(0.128, 0.29, 0.048), joint, 0.011, B, "Wiper arm")
    rod(joint, on_glass(0.205, 0.44, 0.018), 0.021, K, "Wiper clip")
    rod(
        on_glass(0.14, 0.15, 0.018),
        on_glass(0.27, 0.73, 0.018),
        0.014,
        K,
        "Wiper blade",
    )
    line(
        [
            b,
            (s * 0.884, -1.86, 1.57),
            (s * 0.904, -1.8, 1.14),
            (s * 0.927, -1.716, 1.09),
            (s * 0.989, -1.354, 1.09),
            (s * 1.009, -1.087, 1.15),
            f,
        ],
        0.009,
        K,
    )
    line([(s * (w + 0.001), y, seam) for y, w, _, _, _, seam in nose[7:]], 0.014, W)
    block("Latch", (s * 0.998, -1.18, 1.65), (0.04, 0.13, 0.033), S)
    rod((s * 0.51, -2.68, 1.45), (s * 0.77, -2.45, 1.34), 0.105, S, "Exhaust", 24)
    rod((s * 0.77, -2.45, 1.34), (s * 0.778, -2.443, 1.337), 0.088, B)
group("02   Flying surfaces")


def foil(name, s, stations, c):
    def rib(x, y, z, ch, h):
        return [
            (s * x, y + ch * (1 - cos(t)) / 2, z + h * sin(t) * (1 + 0.42 * cos(t)))
            for t in (i * pi / 20 for i in range(40))
        ]

    return loft(name, [rib(*st) for st in stations], c)


for s in (-1, 1):
    wing_start = len(col.objects)
    foil(
        "High wing",
        s,
        [(x, -0.535, 2.65 + x * 0.018, 1.9, 0.124) for x in [0, 1, 3, 5, 7.04]],
        O,
    )
    foil(
        "Wingtip",
        s,
        [
            (7.04, -0.535, 2.777, 1.9, 0.124),
            (7.19, -0.51, 2.78, 1.85, 0.11),
            (7.29, -0.42, 2.78, 1.64, 0.057),
            (7.30, -0.35, 2.78, 1.5, 0.025),
        ],
        K,
    )
    nav = mat("Navigation", (1, 0.01, 0.003) if s == 1 else (0.01, 1, 0.1), light=3)
    rod((s * 7.18, -0.49, 2.78), (s * 7.18, -0.55, 2.78), 0.046, nav, "Nav light")
    for x in (1.3, 2.75, 4.2, 5.25, 6.75):
        block(
            "Hinge fairing",
            (s * x, 1.09, 2.58 + x * 0.018),
            (0.046, 0.36, 0.07),
            K,
            0.02,
        )
    for h in (-1, 1):
        rod(
            (s * 1, 0.92, 2.668 + h * 0.08),
            (s * 7.04, 0.92, 2.777 + h * 0.08),
            0.006,
            K,
        )
        for x in (4.75, 6.98):
            rod(
                (s * x, 0.92, 2.65 + x * 0.018 + h * 0.08),
                (s * x, 1.363, 2.65 + x * 0.018),
                0.006,
                K,
            )
    # Raise the complete wing, lights and hinges with the root fairing.
    wing_raise = 0.206
    for part in list(col.objects)[wing_start:]:
        part.location.z += wing_raise
    a = (s * 0.94, -0.107, 1.01)
    b = (s * 3.75, 0.26, 2.655 + wing_raise)
    o = rod(a, b, 0.105, S, "Lift strut", 16)
    o.scale.y = 1.35
    for p in (a, b):
        block("Strut shoe", p, (0.25, 0.25, 0.15), K, 0.057)
    tail_start = len(col.objects)
    foil(
        "Horizontal stabiliser",
        s,
        [(0, 5.55, 2.676, 1.2, 0.076), (1.92, 5.79, 2.676, 0.96, 0.055)],
        O,
    )

    # Rounded donkey-ear fins and stencil
    def finrow(z, y, w):
        return [
            (s * 1.925 + 0.053 * sin(t), y + w * (1 - cos(t)) / 2, z)
            for t in [i * pi / 15 for i in range(30)]
        ]

    loft(
        "Ear fin",
        [
            finrow(*p)
            for p in [
                (2.46, 5.68, 1.01),
                (2.52, 5.57, 1.18),
                (2.69, 5.56, 1.19),
                (3.45, 5.92, 0.8),
                (3.56, 6.01, 0.66),
                (3.60, 6.11, 0.47),
            ]
        ],
        O,
    )
    side(
        [
            (5.82, 2.55),
            (6.65, 2.55),
            (6.64, 3.41),
            (6.56, 3.51),
            (6.04, 3.51),
            (5.82, 2.98),
        ],
        1.981,
        K,
        "Fin badge",
    )
    label("EF-3", s, 1.988, 6.24, 2.679, 0.5)
    side(
        [
            (6.27, 3.15),
            (6.15, 3.41),
            (6.23, 3.37),
            (6.318, 3.2),
            (6.38, 3.415),
            (6.425, 3.37),
            (6.38, 3.136),
            (6.48, 2.89),
            (6.36, 2.84),
            (6.27, 2.99),
            (6.105, 2.886),
            (6.02, 2.95),
            (6.145, 3.10),
        ],
        1.989,
        W,
        "Jahash",
    )
    rod((s * 1.99, 6.205, 3.073), (s * 1.994, 6.205, 3.073), 0.019, K)
    for part in list(col.objects)[tail_start:]:
        part.location.y += 0.6
        # Lower the stabiliser and retain the fin tips at their original height.
        if part.type == "MESH":
            for vertex in part.data.vertices:
                vertex.co.z += 0.20 * (vertex.co.z + part.location.z - 3.6)
        else:
            part.location.z += 0.20 * (part.location.z - 3.6)
            part.scale.y *= 1.20
group("03   Propeller")
hub = V((0, -3.4, 1.85))
shell(
    "Spinner",
    [
        (y, r, 1.85 - r, 1.85 + r, r * 0.99)
        for y, r in [
            (-3.85, 0.014),
            (-3.8, 0.094),
            (-3.68, 0.17),
            (-3.56, 0.20),
            (-3.32, 0.204),
        ]
    ],
    K,
)
rod((0, -3.51, 1.85), (0, -3.49, 1.85), 0.208, S, "Spinner band", 36)
for i in range(3):
    rot = Matrix.Rotation(2 * pi * i / 3 + 0.29, 3, "Y")

    def blade(r, w, offset):
        return [
            hub
            + rot
            @ V(
                (
                    offset + w * cos(t),
                    0.026 * sin(t) + w * cos(t) * (0.63 - 0.37 * r),
                    r,
                )
            )
            for t in [j * pi / 10 for j in range(20)]
        ]

    loft(
        "Blade",
        [
            blade(*p)
            for p in [
                (0.14, 0.057, 0),
                (0.33, 0.066, 0),
                (0.58, 0.102, 0.02),
                (0.99, 0.095, 0.046),
                (1.23, 0.07, 0.069),
            ]
        ],
        K,
    )
    loft(
        "Yellow tip",
        [blade(1.23, 0.07, 0.069), blade(1.31, 0.062, 0.078), blade(1.346, 0.04, 0.08)],
        Y,
    )
pivot("Prop shaft", list(col.objects), hub).location += V((0, -1.3, -0.245))
group("04   Undercarriage")
for s in (-1, 0, 1):
    x, y, r, w = (1.5 * s, 1.25, 0.472, 0.183) if s else (0, -3.61, 0.275, 0.096)

    def axle(l, h, rad, c):
        return rod((x + l, y, r), (x + h, y, r), rad, c, "Hub", 32)

    rings = []
    for t, k in [
        (-1, 0.5),
        (-1, 0.72),
        (-0.92, 0.87),
        (-0.74, 0.97),
        (-0.42, 1),
        (0.42, 1),
        (0.74, 0.97),
        (0.92, 0.87),
        (1, 0.72),
        (1, 0.5),
        (-1, 0.5),
    ]:
        rings.append(
            [
                (x + t * w, y + r * k * cos(a), r + r * k * sin(a))
                for a in [j * pi / 24 for j in range(48)]
            ]
        )
    loft("Low pressure tyre", rings, R, False)
    axle(-w, w, r * 0.52, S)
    axle(-w - 0.005, w + 0.005, r * 0.41, K)
    axle(-w - 0.022, w + 0.022, r * 0.21, S)
    for k in (-1, 1):
        for i in range(8):
            t = i * pi / 4
            rod(
                (x + k * w, y + r * 0.32 * cos(t), r + r * 0.32 * sin(t)),
                (x + k * (w + 0.016), y + r * 0.32 * cos(t), r + r * 0.32 * sin(t)),
                0.012,
                S,
                "Stud",
                8,
            )
    for i in range(40):
        a = i * pi / 20
        for k in (-1, 1):
            o = block(
                "Tread",
                (x + w * 0.32 * k, y + r * 0.989 * cos(a), r + r * 0.989 * sin(a)),
                (0.84 * w, r * 0.081, 0.013),
                R,
                0,
            )
            o.rotation_euler = (a - pi / 2, 0, 0.32 * k)
    if s:
        a = V((x - s * 0.19, y, r))
        b = V((s * 0.87, 0.92, 1.09))
        rod(a, b, 0.072, K)
        rod(a, a.lerp(b, 0.45), 0.053, S)
        rod(a, (s * 0.81, 1.84, 0.94), 0.046, A)
        for i in range(7):
            rod(
                a.lerp(b, 0.36 + i * 0.058),
                a.lerp(b, 0.394 + i * 0.058),
                0.09,
                O,
                "Shock collar",
            )
        block("Gear mount", (s * 0.93, 0.96, 1.08), (0.23, 0.39, 0.24), K, 0.06)
    else:
        for k in [-1, 1]:
            line(
                [(k * 0.126, y, r), (k * 0.126, y - 0.092, 0.6), (0, y - 0.092, 0.69)],
                0.028,
                S,
            )
        rod((0, y - 0.092, 0.67), (0, y, 1.34), 0.061, S)
        rod((0, y - 0.057, 0.91), (0, y, 1.34), 0.086, K)
        rod((0, y - 0.062, 0.88), (0, -2, 0.99), 0.03, A)
group("05   Flight deck")
block("Bulkhead", (0, -0.82, 1.72), (1.77, 0.055, 1.58), K)
block("Footwell", (0, -1.49, 1.14), (1.26, 1.15, 0.092), A)
block("Instrument hood", (0, -1.88, 1.733), (1.54, 0.31, 0.29), K, 0.062)
for s in (-1, 1):
    block("Seat", (s * 0.41, -1.266, 1.438), (0.51, 0.49, 0.17), R, 0.06)
    block("Backrest", (s * 0.41, -1.045, 1.77), (0.51, 0.15, 0.72), R, 0.065)
    block("Headrest", (s * 0.41, -1.035, 2.195), (0.32, 0.165, 0.186), K, 0.054)
    block("MFD", (s * 0.38, -1.72, 1.73), (0.31, 0.023, 0.2), T)
    rod((s * 0.415, -1.725, 1.63), (s * 0.415, -1.51, 1.66), 0.027, S)
    line(
        [
            (s * 0.415 + j, -1.51, z)
            for j, z in [(-0.14, 1.78), (-0.12, 1.66), (0.12, 1.66), (0.14, 1.78)]
        ],
        0.021,
        K,
    )
for fitting in col.objects:
    fitting.location.z += 0.242
group("06   Freight bay")
block("Deck", (0, 0.925, 0.948), (1.7, 3.5, 0.055), K)
for s in [-1, 1]:
    for x in (0.4, 0.735):
        block("Load track", (s * x, 0.925, 0.983), (0.048, 3.5, 0.012), Y, 0.002)
        for i in range(23):
            block("Slot", (s * x, -0.74 + i * 0.15, 0.991), (0.022, 0.05, 0.004), K, 0)
    for i in range(7):
        y = -0.64 + i * 0.514
        line(
            [
                (s * 0.819, y, 0.99),
                (s * 0.819, y, 2.313),
                (s * 0.7, y, 2.438),
                (0, y, 2.438),
            ],
            0.025,
            S,
        )
    for y in (0.1, 1.44, 2.63):
        block("Dome light", (s * 0.54, y, 2.423), (0.076, 0.452, 0.027), L)
    for z in (1.26, 2.15):
        rod((s * 0.803, -0.72, z), (s * 0.803, 2.68, z), 0.017, K)
group("07   Lift-up hatch • frame 60 open")
# Hatch is flush at rest and rises to horizontal below the boom.
pivot_point = V((0, 4.96, 1.796))
pitch = math.atan(0.65)
length = 1.2 / math.cos(pitch)


def hatch_part(name, x, run, z, d, c):
    pos = pivot_point + Matrix.Rotation(pitch, 3, "X") @ V((x, -run, z))
    ob = block(name, pos, d, c)
    ob.rotation_euler.x = pitch


hatch_part("Hatch skin", 0, length / 2, 0.018, (1.005, length - 0.014, 0.05), O)
hatch_part("Seal", 0, length / 2, 0.044, (0.989, length - 0.035, 0.012), B)
for i in range(4):
    hatch_part("Stiffener", 0, 0.16 + i * 0.36, 0.069, (0.946, 0.043, 0.04), S)
for s in (-1, 1):
    rod((s * 0.29, 4.96, 1.796), (s * 0.48, 4.96, 1.796), 0.019, S, "Hinge")
    hatch_part("Release", s * 0.368, length - 0.112, -0.018, (0.107, 0.064, 0.022), K)
hinge = pivot("Cargo hatch", list(col.objects), pivot_point)
hinge.keyframe_insert(data_path="rotation_euler", frame=1)
hinge.rotation_euler.x = pi - pitch - radians(6)  # Clear the rising belly at the hinge.
hinge.keyframe_insert(data_path="rotation_euler", frame=60)
group("08   Payload • optional")
block("Pallet", (0, 0.216, 1.058), (1.23, 1.23, 0.122), A)
block(
    "Crate",
    (0, 0.216, 1.562),
    (1.16, 1.15, 0.879),
    mat("Canvas", (0.38, 0.244, 0.1)),
    0.064,
)
for s in [-1, 1]:
    for z in (1.18, 1.93):
        block("Rail", (0, 0.216 + s * 0.577, z), (1.155, 0.024, 0.047), K)
    for i in range(5):
        a = -0.56 + i * 0.225
        line(
            [(a, s * 0.581 + 0.216, 1.21), (a + 0.22, s * 0.581 + 0.216, 1.9)], 0.008, B
        )
        line(
            [(a + 0.22, s * 0.581 + 0.216, 1.21), (a, s * 0.581 + 0.216, 1.9)], 0.008, B
        )
    block("Ratchet", (s * 0.39, 0.216, 2.01), (0.058, 1.22, 0.023), Y)
    block("Ratchet", (s * 0.39, 0.822, 1.55), (0.058, 0.019, 0.945), Y)
pivot("Forward pallet", list(col.objects), (0, 0.216, 0.98)).scale = (0.76, 0.76, 0.79)
group("09   Studio")
block(
    "Apron", (0, 0, -0.05), (200, 200, 0.1), mat("Concrete", (0.238, 0.273, 0.317)), 0
)


def light(pos, target, energy, size):
    d = bpy.data.lights.new("Softbox", "AREA")
    d.energy = energy
    d.shape = "DISK"
    d.size = size
    o = obj("Light", d, pos)
    o.rotation_euler = (V(target) - V(pos)).to_track_quat("-Z", "Y").to_euler()


light((4, -5, 9), (0, 0, 1), 1750, 6)
light((-5, 3, 7), (0, 0, 1), 2150, 4)
light((2, 8, 6), (0, 1, 1), 1000, 5)
light((0, 1.86, 2.33), (0, 0.5, 1), 43, 0.65)
sc.world = bpy.data.worlds.new("Sky")
sc.world.color = (0.45, 0.56, 0.68)
sc.render.engine = "CYCLES"
sc.cycles.samples = 5
sc.cycles.use_denoising = True
sc.render.resolution_x = 1440
sc.render.resolution_y = 860
sc.view_settings.look = "AgX - Medium High Contrast"
cams = {}
for name, loc, target, lens in [
    ("profile", (22, -4.6, 1.12), (0, 1.28, 1.89), 55),
    ("rear", (1.04, 11.7, 0.75), (0, 3.6, 1.48), 43),
    ("quarter", (10.4, 13.3, 3.64), (0, 1.92, 1.76), 38),
    ("wipers", (0, -9, 3.58), (0, -2, 2.38), 88),
    ("cabin", (6.4, -4.6, 2.65), (0, -1.93, 2.05), 55),
    ("hero", (12, -16, 6), (0, 0.1, 1.55), 38),
]:
    cam = obj(name, bpy.data.cameras.new(name), loc)
    cam.data.lens = lens
    cam.rotation_euler = (V(target) - V(loc)).to_track_quat("-Z", "Y").to_euler()
    cams[name] = cam
sc.camera = cams["profile"]
sc.render.resolution_y = 540
sc.frame_set(1)
for area in bpy.context.screen.areas:
    if area.type == "VIEW_3D":
        space = area.spaces.active
        space.overlay.show_overlays = False
        space.shading.color_type = "MATERIAL"
        space.shading.light = "STUDIO"
        space.region_3d.view_perspective = "CAMERA"
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=str(out / "EF-3 Jahash.blend"), compress=True)
for name in args[1:]:
    sc.frame_set(60 if name == "rear" else 1)
    sc.render.resolution_y = 540 if name == "profile" else 860
    sc.camera = cams[name]
    sc.render.filepath = str(out / (name + ".png"))
    bpy.ops.render.render(write_still=True)
