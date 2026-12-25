"""Generate the fixed-load Jahash test frame and bindings with plain Python."""

from itertools import combinations
import json
import math
from make_packhorse_jbeam import ROOT, WHEEL, NONE

MODEL = "ef_jahash"
OUT = ROOT / "mod/earth_freight/vehicles" / MODEL
OUT.mkdir(exist_ok=True)
(OUT / "inputmaps").mkdir(exist_ok=True)


def save(path, data):
    (OUT / path).write_text(json.dumps(data, indent=1) + "\n")


points = {}
edges = set()


def point(name, x, y, z, weight):
    points[name] = (x, y, z, weight)
    return name


def link(a, b):
    edges.add(tuple(sorted([a, b])))


def box(names):
    for a, b in combinations(names, 2):
        link(a, b)


# A triangulated chain of bulkheads. Nominal weights set the distribution.
rings = []
for i, (y, width, floor, roof, mass) in enumerate(
    [
        (-4.65, 0.41, 1.14, 1.98, 145),
        (-3.1, 0.65, 0.92, 2.14, 160),
        (-1.4, 0.94, 0.91, 2.72, 240),
        (0, 1, 0.9, 2.85, 310),
        (1.9, 1, 0.9, 2.74, 190),
        (3.7, 0.77, 1.15, 2.54, 85),
        (6.5, 0.23, 2.03, 2.51, 58),
    ]
):
    ring = [
        point(f"b{i}{side}{layer}", x, y, z, mass / 4)
        for side, x in [("r", -width), ("l", width)]
        for layer, z in [("b", floor), ("t", roof)]
    ]
    box(ring + (rings[-1] if rings else []))
    rings.append(ring)

for sign in (-1, 1):
    prev = rings[2] + rings[3]
    for i, x in enumerate([1.25, 3.7, 5.6, 7.23]):
        rib = [
            point(f"w{sign+1}{i}{n}", sign * x, y, z + 0.018 * x, [32, 22, 10, 6][i])
            for n, (y, z) in enumerate([(-0.48, 2.84), (1.31, 2.84), (0.27, 2.99)])
        ]
        box(rib + prev)
        # Spread the strut load along the outer spar in this rigid test frame.
        if i >= 1:
            link(rib[0], "b3lb" if sign > 0 else "b3rb")
            link(rib[1], "b4lb" if sign > 0 else "b4rb")
        prev = rib
    fin = [
        point(f"t{sign+1}{n}", sign * 1.92, y, z, 6)
        for n, (y, z) in enumerate([(6.4, 2.48), (7.28, 2.48), (6.91, 3.58)])
    ]
    box(fin + rings[-1])

# Level links guide each sprung carrier. Front knuckle pivots on p/t.
wheels = [
    ["name", "hubGroup", "group", "node1:", "node2:", "nodeS", "nodeArm:", "wheelDir"]
]
flex = [["mesh", "[group]:", "nonFlexMaterials"], ["efj_frame", ["efj_frame"]]]
struts = []
gear_mass = gear_moment = 0
frame = set(points)
for key, x, y, r, width in [
    ("N", 0, -3.61, 0.275, 0.192),
    ("L", 1.5, 1.25, 0.472, 0.366),
    ("R", -1.5, 1.25, 0.472, 0.366),
]:
    nose = key == "N"
    side = 1 if x >= 0 else -1

    def node(s, dx, dy, z):
        return point(key + s, x + side * dx, y + dy, z, 4)

    p = node("p", 0, 0, r)
    top = node("t", 0, 0, 1.45)
    fork = node("f", 0, 0.34, r)
    low = [node("a", -0.15, 0, 0.76), node("b", 0.15, 0, 0.76)]
    ax = [node("o", 0.16, 0, r), node("i", -0.16, 0, r)]
    if nose:
        arm = node("h", 0, -0.26, r)
        box([p, top, arm] + ax)
        box([p, top, fork] + low)
    else:
        arm = fork
        box([p, top, fork] + low + ax)
    # Two upper and three lower constraints leave vertical travel.
    for j, z in enumerate([0.76, 1.45]):
        anchors = []
        for k in range(2):
            anchor = node(
                f"m{j}{k}",
                (k - 0.5) * 0.94 if nose else -0.82,
                0.76 if nose else k * 1.24 - 0.62,
                z,
            )
            anchors.append(anchor)
            frame.add(anchor)
            for n in rings[1 if nose else 3] + rings[2 if nose else 4]:
                link(anchor, n)
        if j:
            for a in anchors:
                link(top, a)
        else:
            link(low[0], anchors[0])
            link(low[1], anchors[1])
            link(low[0], anchors[1])
    roof = node("roof", 0 if nose else -0.54, 0, 2.05 if nose else 2.78)
    frame.add(roof)
    for n in rings[1 if nose else 3] + rings[2 if nose else 4]:
        link(roof, n)
    length = math.dist(points[top][:3], points[roof][:3])
    vertical = (points[roof][2] - 1.45) / length
    spring = (56000 if nose else 67000) / vertical**2
    preload = (4200 if nose else 6100) / vertical
    struts.extend(
        [
            dict(
                beamType="|BOUNDED",
                beamLongBound=1,
                beamShortBound=1,
                beamSpring=round(spring),
                beamDamp=4800,
                beamDampRebound=6300,
                beamPrecompression=1 + preload / (length * spring),
            ),
            [top, roof],
            dict(
                beamType="|SUPPORT",
                beamSpring=370000,
                beamDamp=2900,
                beamPrecompression=1 - (0.105 if nose else 0.16) * vertical / length,
            ),
            [top, roof],
        ]
    )
    tire = dict(
        WHEEL,
        radius=r,
        tireWidth=width,
        hubRadius=r * 0.52,
        hubWidth=width * 0.9,
        numRays=12,
        hubNodeWeight=0.94,
        nodeWeight=0.56,
        pressurePSI=36,
        brakeTorque=0 if nose else 1070,
        parkingTorque=0 if nose else 1600,
    )
    for field in tire:
        if field.endswith("Spring") or field.endswith("SpringExpansion"):
            tire[field] = round(tire[field] * 0.48)
    wheels.extend([tire, [key, "rim_" + key, "tire_" + key, *ax, 9999, arm, -side]])
    gear_mass += 36
    gear_moment += 36 * y
    flex.append(["efj_" + key, ["rim_" + key, "tire_" + key]])

# Solve a linear mass correction to match 1880 kg including native wheels
# and the dry-cargo balance.load(390,0) first moment.
for n, (_, y, _, kg) in points.items():
    if n not in frame:
        gear_mass += kg
        gear_moment += kg * y
s0, s1, s2 = [
    sum(points[n][3] * points[n][1] ** i for n in sorted(frame)) for i in range(3)
]
b = (-30.14 - gear_moment - (1880 - gear_mass) * s1 / s0) / (s2 - s1 * s1 / s0)
a = (1880 - gear_mass - b * s1) / s0
nodes = [
    ["id", "posX", "posY", "posZ"],
    dict(selfCollision=False, nodeMaterial="|NM_METAL"),
]
for n, (x, y, z, kg) in points.items():
    mass = kg * (a + b * y) if n in frame else kg
    assert mass >= 2, (n, mass)
    nodes.append(
        [
            n,
            x,
            y,
            z,
            dict(
                nodeWeight=round(mass, 4),
                collision=n in frame and not n[0].isupper(),
                group="efj_frame" if n in frame else "efj_leg",
            ),
        ]
    )

normal = dict(
    beamType="|NORMAL",
    beamSpring=1600000,
    beamDamp=180,
    beamDeform="FLT_MAX",
    beamStrength="FLT_MAX",
    beamPrecompression=1,
)
part = dict(
    information=dict(authors="MadMerick", name="Jahash test airframe", value=0),
    slotType="main",
    slots=[["type", "default", "description"]],
    refNodes=[["ref:", "back:", "left:", "up:"], ["b3rb", "b4rb", "b3lb", "b3rt"]],
    cameraExternal=dict(distance=18, distanceMin=8, offset=dict(x=0, y=0, z=1), fov=65),
    camerasInternal=[
        ["type", "x", "y", "z", "fov", "id1:", "id2:", "id3:", "id4:", "id5:", "id6:"],
        dict(
            nodeWeight=1.5,
            beamSpring=500,
            beamDamp=60,
            selfCollision=False,
            collision=False,
        ),
        [
            "driver",
            0.41,
            -1.32,
            2.39,
            74,
            "b2lb",
            "b2rb",
            "b2lt",
            "b2rt",
            "b3lb",
            "b3lt",
            dict(isInside=True),
        ],
    ],
    controller=[["fileName"], ["efPlaneFlight", {}]],
    nodes=nodes,
    beams=[["id1:", "id2:"], normal, *sorted(edges), *struts, normal],
    hydros=[
        ["id1:", "id2:"],
        dict(
            normal,
            inputSource="efj_steer",
            inRate=3,
            outRate=3,
            inLimit=0.82,
            outLimit=1.16,
        ),
        ["No", "Nf", dict(inputFactor=1)],
    ],
    pressureWheels=wheels,
    flexbodies=flex,
    props=[
        [
            "func",
            "mesh",
            "idRef:",
            "idX:",
            "idY:",
            "baseRotation",
            "rotation",
            "translation",
            "min",
            "max",
            "offset",
            "multiplier",
        ],
        [
            "efj_prop",
            "efj_prop",
            "b3rb",
            "b3lb",
            "b4rb",
            NONE,
            dict(NONE, y=-1),
            NONE,
            0,
            360,
            0,
            1,
        ],
    ],
)
# Positive X is port. A right bank raises the starboard trailing edge.
for side in ("L", "R"):
    for mesh, signal, axis, multiplier in (
        ("flap", "flap", "x", -1),
        ("ail", "ail", "x", 1 if side == "R" else -1),
        ("elev", "elev", "x", 1),
        ("rud", "rud", "z", 1),
    ):
        part["props"].append(
            [
                "efj_" + signal,
                "efj_" + mesh + side,
                "b3rb",
                "b3lb",
                "b4rb",
                NONE,
                {**NONE, axis: multiplier},
                NONE,
                -45,
                45,
                0,
                1,
            ]
        )
save(MODEL + ".jbeam", {MODEL: part})
save(
    "info.json",
    dict(
        Brand="Earth Freight",
        Name="EF-3 Jahash",
        Type="Aircraft",
        default_pc="prototype",
    ),
)
save("prototype.pc", dict(format=2, model=MODEL, mainPartName=MODEL, parts={}, vars={}))
save(
    "info_prototype.json",
    {
        "Configuration": "Flight test",
        "Config Type": "Custom",
        "Population": 0,
        "Description": "Experimental fixed-load Jahash. I starts, W/S change power, arrows fly, A/D steer, P releases park.",
    },
)

actions = {}
keyboard = []
pad = dict(
    roll="thumbrx",
    pitch="thumbry",
    yaw="thumblx",
    engine="btn_x",
    brake="btn_a",
    park="btn_b",
    flaps="btn_y",
    more="rt",
    less="lt",
)
for action, key, title in [
    ("engine", "i", "Start or stop turbine"),
    ("park", "p", "Parking brake"),
    ("flaps", "f", "Cycle flaps"),
    ("more", "w", "Increase power"),
    ("less", "s", "Decrease power"),
    ("brake", "space", "Wheel brakes"),
    ("left", "left", "Bank left"),
    ("right", "right", "Bank right"),
    ("up", "down", "Pull nose up"),
    ("down", "up", "Push nose down"),
    ("rudderL", "a", "Left pedal"),
    ("rudderR", "d", "Right pedal"),
    ("trimUp", "pageup", "Trim nose up"),
    ("trimDown", "pagedown", "Trim nose down"),
    ("pitch", None, "Elevator axis"),
    ("roll", None, "Aileron axis"),
    ("yaw", None, "Rudder axis"),
]:
    button = action in ("engine", "park", "flaps")
    code = (
        "local c = controller.getController('efPlaneFlight') if c then c.command('%s', %s) end"
        % (action, "1" if button else ("-VALUE" if action == "pitch" else "VALUE"))
    )
    name = "efj_" + action
    actions[name] = {
        "title": "Jahash: " + title,
        "desc": title,
        "onDown" if button else "onChange": code,
    }
    if key:
        keyboard.append(dict(action=name, control=key))
    else:
        actions[name]["isCentered"] = True
save("input_actions_ef_jahash.json", actions)
save("inputmaps/keyboard.json", dict(bindings=keyboard))
save(
    "inputmaps/xidevice.json",
    dict(
        bindings=[dict(action="efj_" + a, control=k) for a, k in pad.items()],
        devicetype="xinput",
        guid="xinput0",
        name="XBox Controller 1",
        version=1,
        vidpid="XIDevice",
    ),
)
