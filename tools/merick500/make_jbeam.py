#!/usr/bin/env python3
"""Writes the Merick 500's frame, suspension, engine and rider (merick500.jbeam) and its configuration files, from geometry.py.

    python src/make_jbeam.py

Built from scratch for MadMerick's classic dirt bike, modelled on the 1987 CR500R spec sheet (tools/merick500/specs-1987.md).
The frame is one stiff body. The forks are two legs sliding on rails, 305 mm of travel. The swingarm pivots on the
frame and pushes a single shock through a rising-rate spring, 320 mm at the wheel. The rider is a weighted body that
lua/controller/merick500Ride.lua moves (standing, sitting, leaning any way), and throws off the bike in a real crash.
"""
import json
import sys
from math import asin, cos, radians, sin
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import geometry as G  # noqa: E402
from geometry import add, dist, mul, on_axis  # noqa: E402

OUT = Path(__file__).resolve().parents[2] / 'mod/earth_freight/vehicles/merick500'
STEER_DEG = 32            # full lock each way

nodes = {}                # name: (x, y, z, kilos, group, extra)
beams = []                # (props, a, b, extra)


def node(name, p, kilos, group, **extra):
    nodes[name] = (round(p[0], 4) + 0.0, round(p[1], 4) + 0.0, round(p[2], 4) + 0.0, kilos, group, extra)


def P(name):
    return nodes[name][:3]


def beam(props, a, b, **extra):
    beams.append((props, a, b, extra))


def joined(a, b):
    return any({a, b} == {x, y} for _, x, y, _ in beams)


def pairs(props, names, reach):
    """Every pair closer than reach: a stiff, fully braced body."""
    for i, a in enumerate(names):
        for b in names[i + 1:]:
            if dist(P(a), P(b)) < reach and not joined(a, b):   # a second beam only doubles the first
                beam(props, a, b)


def mirror(name, p, kilos, group, **extra):
    node(name + 'l', (abs(p[0]), p[1], p[2]), kilos, group, **extra)
    node(name + 'r', (-abs(p[0]), p[1], p[2]), kilos, group, **extra)


RIGID = {'beamType': '|NORMAL', 'beamSpring': 5.8e5, 'beamDamp': 50, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}
JOINT = {'beamType': '|NORMAL', 'beamSpring': 1.0e6, 'beamDamp': 80, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}


# ---------------------------------------------------------------- frame and engine (one stiff body, 70 kg)
F = 'mx_frame'
node('hb', on_axis(G.BOTTOM_S), 4.0, F)
node('ht', on_axis(G.TOP_S), 4.0, F)
mirror('tt', (0.08, -0.08, 0.93), 3.5, F)       # top tubes under the tank
mirror('sa', (0.10, 0.28, 0.90), 3.0, F)        # seat rails
mirror('sb', (0.09, 0.66, 0.88), 2.0, F)        # end of the rear fender
node('dt', (0, -0.36, 0.62), 3.5, F)            # down tube
mirror('ca', (0.07, -0.20, 0.36), 2.5, F)       # cradle, front bottom
mirror('cb', (0.07, 0.10, 0.35), 2.5, F)        # cradle, rear bottom (330 mm ground clearance)
mirror('pv', (0.085, G.SWINGARM_PIVOT[1], G.SWINGARM_PIVOT[2]), 2.5, F)   # swingarm pivots
# the outer ends of the pivot bolt: the same axis as pv, twice as wide, so the swingarm can't swing sideways or twist
# about the frame (MadMerick, 30 Dec: the back wheel was too floppy and set off a wobble at speed)
mirror('pw', (0.15, G.SWINGARM_PIVOT[1], G.SWINGARM_PIVOT[2]), 3.0, F, collision=False)
mirror('up', (0.08, 0.10, 0.80), 3.0, F)        # uprights behind the engine
node('st', (0, 0.04, 0.80), 6.0, F)             # top of the shock
mirror('ea', (0.09, -0.08, 0.50), 3.5, F)       # the engine: 30 kg, low in the cradle
mirror('eb', (0.09, 0.04, 0.62), 3.5, F)
mirror('fp', (0.19, 0.10, 0.40), 3.0, F)        # foot pegs, with the rider's boots
FRAME = [n for n in nodes]
pairs(RIGID, FRAME, 0.55)
# Long crossed tubes from the wide pivot ends up to the top tubes and forward to the cradle: the frame's back half
# could bend sideways about the engine, and the back wheel swung side to side with it (MadMerick, 30 Dec).
for side, other in (('l', 'r'), ('r', 'l')):
    for n in ('tt' + other, 'ca' + other, 'ht', 'dt'):
        if not joined('pw' + side, n):
            beam(RIGID, 'pw' + side, n)
# The rear subframe: the fender's end (sb) only reached the seat rails, all four at one height, so the tail could
# fold up and down like a flap and swing about (MadMerick, 30 Dec). Struts down to the uprights, the shock top and
# the swingarm pivots make it a stiff box, the way the real subframe's lower tubes do.
for side in 'lr':
    for n in ('upl', 'upr', 'st', 'pv' + side):
        beam(RIGID, 'sb' + side, n)

# ---------------------------------------------------------------- forks: the turning part (triple clamps and bars)
U_ = 'mx_forkupper'
for s, tag, kg in ((G.TOP_S, 'ct', 1.5), (G.BOTTOM_S, 'cb_', 1.5)):
    mirror(tag.rstrip('_') + ('' if tag == 'ct' else 'm'), on_axis(s, G.OFFSET, G.FORK_HALF), kg, U_)
# rail ends, just below the axle when the forks are fully out
mirror('re', on_axis(G.AXLE_S - 0.06, G.OFFSET, G.FORK_HALF), 2.0, U_)
bar_mid = add(on_axis(G.TOP_S, G.OFFSET), (0, 0.06, 0.10))
node('bm', bar_mid, 3.0, U_)
mirror('br', add(bar_mid, (0.40, 0.03, 0.02)), 1.5, U_)
# The rail ends hang 0.6 m below the clamps, and every other fork node sits almost on the fork's own line, so the
# forks could swing back like a door: 75 mm under a 15 kg push on each leg, which looked like the legs had come off the clamps
# (MadMerick, 30 Dec). A node out in front at the number plate and one ahead of the bottom clamp give the forks a
# wide base front to back, the way the clamps and stiff tubes do on the real bike.
node('np', add(on_axis(G.TOP_S, G.OFFSET), mul(G.N, 0.30)), 3.0, U_, collision=False)
node('nf', add(on_axis(G.BOTTOM_S, G.OFFSET), mul(G.N, 0.40)), 3.0, U_, collision=False)
UPPER = ['ctl', 'ctr', 'cbml', 'cbmr', 'rel', 'rer', 'bm', 'brl', 'brr', 'np', 'nf']
FORK = dict(JOINT, beamSpring=4.0e5, beamDamp=40)   # light nodes: firmer than this and they shake apart
# The clamps meet the head tube side on, so on their own they barely stop the forks swinging back about it: under
# braking and landings the lower legs came out of line with the tubes (MadMerick, 30 Dec, 9 mm under 15 kg a leg).
# Firm bearings from the nodes ahead of and behind the head tube, and braces from them down to the rail ends, carry
# that load instead: 3 mm under the same push.
BEARING = dict(FORK, beamSpring=2.0e6, beamDamp=150)
BRACE = dict(FORK, beamSpring=1.0e6, beamDamp=100)
for n in ('np', 'nf', 'bm'):
    beam(BEARING, n, 'hb')
    beam(BEARING, n, 'ht')
    for side in 'lr':
        beam(BRACE, 're' + side, n)
pairs(FORK, UPPER, 2.0)
for n in UPPER:          # held to the head tube at two points: it can only turn about the steering axis
    for head in ('hb', 'ht'):
        if not joined(n, head):
            beam(FORK, n, head)

# steering rams: from the frame, square to the forks, to the top clamp
STEER_ARM = 0.16
for side, sx in (('l', 1), ('r', -1)):
    clamp = P('ct' + side)
    anchor = add(clamp, mul(G.N, -STEER_ARM))            # behind the clamp, along the forks' square
    node('hs' + side, anchor, 3.0, F)
for side in 'lr':
    for n in FRAME:
        if dist(P(n), P('hs' + side)) < 0.6 and not joined(n, 'hs' + side):
            beam(RIGID, 'hs' + side, n)


def turned(p, deg):
    """Where point p goes when the bars turn deg degrees (+ = right)."""
    a = radians(-deg)            # turning right swings the left side of the clamp forwards
    o = on_axis(G.TOP_S)
    rel = add(p, mul(o, -1))
    along = sum(r * u for r, u in zip(rel, G.U))
    radial = add(rel, mul(G.U, -along))
    side = (G.U[1] * radial[2] - G.U[2] * radial[1], G.U[2] * radial[0] - G.U[0] * radial[2],
            G.U[0] * radial[1] - G.U[1] * radial[0])
    return add(o, mul(G.U, along), mul(radial, cos(a)), mul(side, sin(a)))


def ram_limits(side):
    rest = dist(P('hs' + side), P('ct' + side))
    right = dist(P('hs' + side), turned(P('ct' + side), STEER_DEG)) / rest
    left = dist(P('hs' + side), turned(P('ct' + side), -STEER_DEG)) / rest
    return left, right      # mx_steer -1 (left) and +1 (right)


STEER = {'beamSpring': 8.0e5, 'beamDamp': 200, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX', 'inRate': 6, 'outRate': 6}
hydros = []
for side in 'lr':
    at_left, at_right = ram_limits(side)
    lo, hi = sorted((at_left, at_right))
    factor = 1 if at_right > at_left else -1
    hydros.append([f'hs{side}', f'ct{side}', {**STEER, 'inputSource': 'mx_steer', 'inputFactor': factor,
                                               'inLimit': round(lo, 4), 'outLimit': round(hi, 4)}])

# ---------------------------------------------------------------- forks: the sliding lower legs
L_ = 'mx_forklower'
for side, sx in (('l', 1), ('r', -1)):
    node('ax' + side, on_axis(G.AXLE_S, G.OFFSET, sx * G.FORK_HALF), 1.6, L_, collision=False)
    node('lw' + side, on_axis(G.AXLE_S + G.LOWER_LEG, G.OFFSET, sx * G.FORK_HALF), 1.2, L_)
rails = {f'fork{s}': {'links:': [f'ct{s}', f're{s}'], 'looped': False, 'capped': True} for s in 'lr'}
slidenodes = [['id:', 'railName', 'attached', 'fixToRail', 'tolerance', 'spring', 'strength', 'capStrength']]
for s in 'lr':
    for n in (f'ax{s}', f'lw{s}'):
        slidenodes.append([n, f'fork{s}', True, True, 0, 2.0e6, 'FLT_MAX', 'FLT_MAX'])
for s in 'lr':
    beam(JOINT, f'ax{s}', f'lw{s}')
beam(JOINT, 'axl', 'axr')
beam(JOINT, 'lwl', 'lwr')
beam(JOINT, 'axl', 'lwr')
beam(JOINT, 'axr', 'lwl')


def suspension(a, b, travel, rate, preload, damp, rebound, progressive, name):
    """A spring with a soft top-out and a progressive end, plus its damper, between a and b (b moves towards a)."""
    length = dist(P(a), P(b))
    short = travel / length
    sp = {'beamType': '|BOUNDED', 'beamSpring': rate, 'beamDamp': 0, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX',
          'beamPrecompression': round(1 + preload / (rate * length), 4), 'beamLongBound': 0.012, 'beamShortBound': round(short, 4),
          'beamLimitSpring': 2.0e5, 'beamLimitDamp': 1200, 'boundZone': 0.03}
    beam(sp, a, b, name=f'spring_{name}')
    # rising rate: a second spring takes over in the last 35% of the stroke (the Pro-Link's job at the rear)
    beam({'beamType': '|SUPPORT', 'beamSpring': progressive, 'beamDamp': 0, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX',
          'beamPrecompression': round(1 - 0.65 * short, 4), 'beamLongBound': 10}, a, b)
    beam({'beamType': '|BOUNDED', 'beamSpring': 0, 'beamDamp': damp, 'beamDampRebound': rebound,
          'beamDampFast': damp * 0.6, 'beamDampReboundFast': rebound * 0.8, 'beamDampVelocitySplit': 0.6,
          'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX', 'beamLongBound': 1, 'beamShortBound': 1,
          'beamLimitSpring': 0, 'beamLimitDamp': 0}, a, b, name=f'damper_{name}')


# per leg, along the fork: about 80 mm of sag with a rider, firm near the bottom
for s in 'lr':
    suspension(f'ct{s}', f'ax{s}', G.FRONT_TRAVEL, 4400, 150, 420, 900, 14000, f'F{s.upper()}')

# ---------------------------------------------------------------- swingarm and Pro-Link shock
S_ = 'mx_swingarm'
for side, sx in (('l', 1), ('r', -1)):
    node('ar' + side, (sx * G.HUB_HALF_R, G.REAR_AXLE[1], G.REAR_AXLE[2]), 2.2, S_, collision=False)
pivot = G.SWINGARM_PIVOT
arm_dir = [(r - p) / dist(G.REAR_AXLE, pivot) for r, p in zip(G.REAR_AXLE, pivot)]
link_at = add(pivot, mul(arm_dir, 0.36), (0, 0, 0.05))
node('lk', link_at, 6.0, S_)
node('am', add(pivot, mul(arm_dir, 0.45), (0, 0, 0.02)), 2.0, S_)
# The arm's pivots, axle and link nearly share one plane, so on their own it could fold and lay the wheel flat
# (MadMerick, 30 Dec). Two braces under the arm, wide and well below it, make it a box that can't twist.
for side, sx in (('l', 1), ('r', -1)):
    node('ab' + side, add(pivot, mul(arm_dir, 0.55), (sx * 0.075, 0, -0.13)), 1.5, S_, collision=False)
ARM = ['arl', 'arr', 'lk', 'am', 'abl', 'abr']
for n in ARM:
    for p in ('pwl', 'pwr'):
        beam(RIGID, n, p)
pairs(JOINT, ARM, 2.0)


def rear_leverage():
    """Wheel travel per unit of shock travel, from turning the swingarm a little about its pivot."""
    shock0 = dist(P('st'), P('lk'))
    da = 0.01
    def rot(p):
        y, z = p[1] - pivot[1], p[2] - pivot[2]
        return (p[0], pivot[1] + y * cos(da) - z * sin(da), pivot[2] + y * sin(da) + z * cos(da))
    wheel = G.REAR_AXLE[2] - rot(G.REAR_AXLE)[2]
    shock = shock0 - dist(P('st'), rot(P('lk')))
    return abs(wheel / shock)


LEV = rear_leverage()
REAR_WHEEL_RATE = 10000           # N/m at the wheel: about 100 mm of sag with a rider
suspension('st', 'lk', G.REAR_TRAVEL / LEV, REAR_WHEEL_RATE * LEV ** 2, 120 * LEV, 700 * LEV ** 2, 1300 * LEV ** 2,
           3.2 * REAR_WHEEL_RATE * LEV ** 2, 'R')

# ---------------------------------------------------------------- the rider (70 kg), thrown off in a crash
# The mesh is authored standing. The controller still measures stand from sitting.
R_ = 'mx_rider'
POSE = {'rhl': (.12, .20, 1.04), 'rhr': (-.12, .20, 1.04), 'rt': (0, 0, 1.46)}
STAND_UP, STAND_FWD = 0.22, 0.06     # metres the hips rise, and move forwards over the pegs, standing up
HIP_FWD, CHEST_FWD = 0.10, 0.24      # metres at full forward or back lean
HIP_SIDE, CHEST_SIDE = 0.05, 0.17    # metres at full lean left or right



def pose(name, stand, fore, side):
    """Where a rider node goes. stand 0 sits, 1 stands; fore +1 is right forwards; side +1 is right over (-x)."""
    x, y, z = POSE[name]
    hip = name != 'rt'
    fwd = (HIP_FWD if hip else CHEST_FWD) * fore + STAND_FWD * stand
    over = (HIP_SIDE if hip else CHEST_SIDE) * side
    drop = 0 if hip else 0.06 * max(fore, 0)       # leaning right forwards brings the shoulders down a little
    return (x - over, y - fwd, z + STAND_UP * stand - drop)


# Keep the rider connected after mx_rider releases the bike. Only the pose
# rams and the external grip/peg constraints belong to that break group.
BONE = dict(RIGID, beamSpring=200000, beamDamp=105)   # firm, so the rider holds themselves up
GUIDE = dict(BONE, beamSpring=1200, beamDamp=35)
CUFF = dict(BONE, beamSpring=180000, beamDamp=75)
CONTACT = dict(CUFF, breakGroup=R_)
UPPER_BODY = 'mx_rider_upper'
SPINE = 200000
RIDER_MESHES = {'body': [R_, UPPER_BODY]}

for name in POSE:
    node(name, pose(name, 1, 0, 0), 24.5 if name == 'rt' else 12,
         UPPER_BODY if name == 'rt' else R_)
beam(BONE, 'rhl', 'rhr')
node('rsp', (0, .04, 1.53), 2, UPPER_BODY, collision=False)
for tag, sign in [('l', 1), ('r', -1)]:
    node('rs'+tag, (.19*sign, -.10, 1.615), 2, UPPER_BODY, collision=False)
    # The spine: shoulders, chest and the back of the neck held firmly over both hips, crossed, so the upper body
    # can't sway on its own and set the bike wobbling at speed (MadMerick, 30 Dec: too floppy).
    beam(dict(BONE, beamSpring=SPINE), 'rs'+tag, 'rh'+tag)
    beam(dict(BONE, beamSpring=SPINE * 0.6), 'rs'+tag, 'rh'+('r' if tag == 'l' else 'l'))
    beam(dict(BONE, beamSpring=SPINE * 0.6), 'rt', 'rh'+tag)
    beam(dict(BONE, beamSpring=SPINE * 0.4), 'rsp', 'rh'+tag)
pairs(dict(BONE, beamSpring=230000), ['rt','rsp','rsl','rsr'], 1)


def contact(tag, sign, part, centre, anchors):
    """Three non-collinear points keep a glove or boot together on release."""
    group = 'mx_rider_' + part + tag
    RIDER_MESHES[part+tag] = [group]
    names = []
    for i, offset in enumerate(((0,0,0), (-sign*.075,.035,0), (0,.055,.085))):
        name = part + tag + str(i)
        node(name, add(centre, offset), .5, group, collision=False)
        for anchor in anchors:
            beam(CONTACT, name, anchor)
        names.append(name)
    pairs(CUFF, names, 1)
    return names[0], group


for tag, sign in [('l', 1), ('r', -1)]:
    hand, glove = contact(tag, sign, 'glove', add(P('br'+tag), (-sign*.061,0,.01)),
                          ('br'+tag, 'bm', 'ct'+tag, 'cbm'+tag))
    foot, boot = contact(tag, sign, 'boot', add(P('fp'+tag), (0,0,.11)),
                         ('fp'+tag, 'ca'+tag, 'pv'+tag, 'sa'+tag))
    arm, leg = 'mx_rider_arm'+tag, 'mx_rider_leg'+tag
    node('reln'+tag, (.313*sign,.012,1.462), 1.5, arm, collision=False)
    node('rk'+tag, (.17*sign,-.10,.96), 3, leg)
    # Two links set reach. Softer diagonals bias the bend without forcing
    # impossible reach at full steering lock or opposite lean.
    for joint, root, end, pole, upper in [('reln'+tag,'rs'+tag,hand,'rh'+tag,150000),
                                           ('rk'+tag,'rh'+tag,foot,'rs'+tag,150000)]:
        beam(dict(BONE, beamSpring=upper), joint, root)
        beam(BONE, joint, end)
        beam(GUIDE, joint, pole)
    # The knee hangs between hip and boot, so on its own it swings round that line. It was held to the chest, which
    # dragged it across the tank when the rider leaned, and a leg vanished into the bike (MadMerick, 31 Dec). Now it
    # is held to the bike: the top tubes and seat rails on both sides, crossed, keep each knee on its own side of the
    # tank whichever way the rider leans. These let go with the rest of the rider in a crash; a light link to the
    # chest then keeps the legs from flopping.
    other = 'r' if tag == 'l' else 'l'
    for anchor, k in (('tt'+tag, 120000), ('tt'+other, 120000), ('sa'+tag, 80000), ('sa'+other, 80000)):
        beam(dict(GUIDE, beamSpring=k, beamDamp=60, breakGroup=R_), 'rk'+tag, anchor)
    beam(dict(GUIDE, beamSpring=2000, beamDamp=30), 'rk'+tag, 'rt')
    # The elbow hung between shoulder and glove the same way, so the arms could roll round and end up in front of the
    # body (MadMerick, 30 Dec). A firm upper arm, a guide back to the chest and one out to the other shoulder hold the
    # elbows out and up, where a rider's are.
    beam(dict(GUIDE, beamSpring=12000, beamDamp=60), 'reln'+tag, 'rt')
    beam(dict(GUIDE, beamSpring=10000, beamDamp=60), 'reln'+tag, 'rs'+other)
    RIDER_MESHES['arm'+tag] = [UPPER_BODY, arm, glove]
    RIDER_MESHES['leg'+tag] = [R_, leg, boot]


# A lateral guide stops the elbows collapsing inward.
beam(dict(GUIDE, beamSpring=8000, beamDamp=50), 'relnl', 'relnr')

LINKS = []                           # for the controller: electric, rider node, frame node, rest length, k
POSE_RAM = {'beamSpring': 3.2e5, 'beamDamp': 700, 'beamDeform': 'FLT_MAX', 'beamStrength': 16000,
            'breakGroup': 'mx_rider', 'inRate': 6, 'outRate': 6}
for r, frames in (('rhl', ('fpl', 'fpr', 'ttl', 'sbl')), ('rhr', ('fpr', 'fpl', 'ttr', 'sbr')),
                  ('rt', ('ht', 'sbl', 'sbr', 'ttl', 'ttr'))):
    for f in frames:
        rest = dist(P(r), P(f))
        worst = max(abs(dist(pose(r, s, a, b), P(f)) / rest - 1)
                    for s in (0, 1) for a in (-1, 0, 1) for b in (-1, 0, 1))
        k = round(worst * 1.15 + 0.02, 3)
        assert k < 0.9, (r, f, k)
        name = f'mx_p{len(LINKS) + 1}'
        LINKS.append({'e': name, 'node': r, 'frame': f, 'rest': round(rest, 4), 'k': k})
        hydros.append([r, f, {**POSE_RAM, 'inputSource': name, 'inputFactor': 1,
                              'inLimit': round(1 - k, 4), 'outLimit': round(1 + k, 4)}])


# Separate helmet triangle, with its mass taken from the upper torso.
# The driver camera stays on the torso so turning the shell cannot turn the view.
HELMET = 'mx_rider_helmet'
RIDER_MESHES['head'] = [HELMET]
PIVOT = (0, -.20, 1.80)
HEAD_LINKS = []
for tip, pos in [('hml', (.075,-.20,1.81)), ('hmr', (-.075,-.20,1.81)), ('hmf', (0,-.275,1.85))]:
    node(tip, pos, .5, HELMET, collision=False)
    for anchor in ('rt', 'rsl', 'rsr', 'rsp'):
        key = f'mx_head{len(HEAD_LINKS)+1}'
        HEAD_LINKS.append({'e': key, 'offset': add(pos, mul(PIVOT,-1)),
                           'anchor': add(P(anchor), mul(PIVOT,-1)), 'rest': dist(pos,P(anchor))})
        hydros.append([tip, anchor, {'beamSpring': 48000, 'beamDamp': 55,
                      'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX', 'breakGroup': '',
                      'inputSource': key, 'inputFactor': 1, 'inLimit': .35, 'outLimit': 1.65,
                      'inRate': 12, 'outRate': 12}])
pairs(CUFF, ['hml','hmr','hmf'], 1)


# ---------------------------------------------------------------- wheels
WHEEL = {
    'hasTire': True, 'numRays': 20, 'enableTireReinfBeams': False, 'enableTireLbeams': True, 'enableTireSideReinfBeams': True,
    'enableTreadReinfBeams': True, 'enableTirePeripheryReinfBeams': True, 'disableMeshBreaking': True,
    'disableHubMeshBreaking': True, 'enableHubcaps': False, 'axleBeams': [], 'selfCollision': False, 'collision': True,
    'hubNodeWeight': 0.12, 'hubNodeMaterial': '|NM_METAL', 'hubFrictionCoef': 0.5,
    'hubTreadBeamSpring': 2.0e5, 'hubTreadBeamDamp': 1.0, 'hubPeripheryBeamSpring': 2.0e5, 'hubPeripheryBeamDamp': 1.0,
    'hubSideBeamSpring': 2.0e5, 'hubSideBeamDamp': 1.0, 'hubBeamDeform': 'FLT_MAX', 'hubBeamStrength': 'FLT_MAX',
    'wheelSideBeamSpring': 32000, 'wheelSideBeamDamp': 20, 'wheelSideBeamSpringExpansion': 1.1e5, 'wheelSideBeamDampExpansion': 20,
    'wheelSideTransitionZone': 0.06, 'wheelSideBeamPrecompression': 0.99,
    'wheelSideReinfBeamSpring': 9000, 'wheelSideReinfBeamDamp': 15,
    'wheelTreadBeamSpring': 50000, 'wheelTreadBeamDamp': 35, 'wheelTreadBeamPrecompression': 0.99,
    'wheelTreadReinfBeamSpring': 70000, 'wheelTreadReinfBeamDamp': 25, 'wheelTreadReinfBeamPrecompression': 0.99,
    'wheelPeripheryBeamSpring': 32000, 'wheelPeripheryBeamDamp': 20, 'wheelPeripheryBeamPrecompression': 0.99,
    'wheelPeripheryReinfBeamSpring': 45000, 'wheelPeripheryReinfBeamDamp': 18, 'wheelPeripheryReinfBeamPrecompression': 0.99,
    'wheelSideBeamDeform': 'FLT_MAX', 'wheelSideBeamStrength': 'FLT_MAX', 'wheelTreadBeamDeform': 'FLT_MAX',
    'wheelTreadBeamStrength': 'FLT_MAX', 'wheelPeripheryBeamDeform': 'FLT_MAX', 'wheelPeripheryBeamStrength': 'FLT_MAX',
    'nodeWeight': 0.15, 'nodeMaterial': '|NM_RUBBER', 'triangleCollision': False, 'dragCoef': 3,
    # knobbly tyres: strong grip on dirt, a little less on tarmac
    # knobby motocross tyres: lots of bite on dirt and grass, a little less on tarmac (MadMerick, 30 Dec)
    'frictionCoef': 1.35, 'slidingFrictionCoef': 1.1, 'treadCoef': 0.85, 'noLoadCoef': 1.5, 'loadSensitivitySlope': 0.00018,
    'fullLoadCoef': 0.55, 'softnessCoef': 0.6, 'enableBrakeThermals': False,
}
# Both brakes together, newton-metres, shared out by the Front brake share setting. It was two-thirds front, which
# MadMerick found too much (30 Dec): half and half now, and the player can move it.
BRAKES = 1350
pressure = [['name', 'hubGroup', 'group', 'node1:', 'node2:', 'nodeS', 'nodeArm:', 'wheelDir'],
            {**WHEEL, 'radius': round(G.FRONT_TYRE_R, 4), 'tireWidth': G.FRONT_TYRE_W, 'hubRadius': round(G.FRONT_RIM_R, 4),
             'hubWidth': 0.07, 'pressurePSI': 14, 'brakeTorque': f'$={BRAKES}*$mx_frontbrake', 'parkingTorque': 0},
            ['F', 'mx_wheel_F', 'mx_tire_F', 'axl', 'axr', 9999, 'lwl', -1],
            {'radius': round(G.REAR_TYRE_R, 4), 'tireWidth': G.REAR_TYRE_W, 'hubRadius': round(G.REAR_RIM_R, 4),
             'hubWidth': 0.09, 'pressurePSI': 12,
             # a firmer sidewall at the back, where the wheel felt loose side to side (MadMerick, 30 Dec)
             'wheelSideBeamSpring': 60000, 'wheelSideReinfBeamSpring': 16000, 'brakeTorque': f'$={BRAKES}*(1-$mx_frontbrake)', 'parkingTorque': 450},
            ['R', 'mx_wheel_R', 'mx_tire_R', 'arl', 'arr', 9999, 'lk', -1]]

# ---------------------------------------------------------------- engine: 491 cc two-stroke single, 64 PS, 72 Nm
ENGINE = {
    'torque': [['rpm', 'torque'], [0, 0], [1000, 22], [2000, 33], [3000, 44], [4000, 57], [5000, 68], [5900, 72], [6500, 69],
               [7000, 60], [7500, 46], [8000, 28], [8500, 12]],
    'idleRPM': 1500, 'maxRPM': 8000, 'revLimiterRPM': 7600, 'revLimiterType': 'rpmDrop', 'inertia': 0.06,
    'friction': 6, 'dynamicFriction': 0.012, 'engineBrakeTorque': 6, 'burnEfficiency': [[0, 0.12], [0.5, 0.22], [1, 0.25]],
    'energyStorage': 'mainTank', 'requiredEnergyType': 'gasoline', 'thermalsEnabled': False,
    'torqueReactionNodes:': ['eal', 'ear', 'ebl'], 'uiName': 'Engine', 'particulates': 0.15,
    'maxTorqueRating': 120, 'maxOverTorqueDamage': 200,
    # our own two-stroke sound (make_sounds.py): the pipe at the exhaust, clatter and intake at the engine
    'soundConfig': 'soundConfig', 'soundConfigExhaust': 'soundConfigExhaust',
    'starterSample': 'art/sound/merick500/kickstart.wav', 'starterSampleExhaust': 'art/sound/merick500/kickstart.wav',
    'shutOffSampleEngine': 'art/sound/merick500/shutoff.wav', 'shutOffSampleExhaust': 'art/sound/merick500/shutoff.wav',
    'starterVolume': 0.8, 'starterVolumeExhaust': 0.4, 'shutOffVolumeEngine': 0.7, 'shutOffVolumeExhaust': 0.7,
    'idleRPMStartRate': 0.6, 'idleRPMStartCoef': 1.4,
}
SOUND_ENGINE = {'sampleName': 'merick500_engine', 'mainGain': -4, 'onLoadGain': 1, 'offLoadGain': 0.6, 'minLoadMix': 0,
                'maxLoadMix': 1, 'intakeMuffling': 0.2, 'lowShelfGain': 0, 'lowShelfFreq': 200, 'eqLowGain': 0,
                'eqLowFreq': 700, 'eqLowWidth': 0.1, 'eqHighGain': 0, 'eqHighFreq': 3000, 'eqHighWidth': 0.1,
                'highShelfGain': 0, 'highShelfFreq': 6000, 'fundamentalFrequencyCylinderCount': 2, 'eqFundamentalGain': 0}
SOUND_EXHAUST = {**SOUND_ENGINE, 'sampleName': 'merick500_exhaust', 'mainGain': 4, 'offLoadGain': 0.85, 'lowShelfGain': 2,
                 'eqFundamentalGain': 2}
GEARS = [-1, 0, 16.16, 12.76, 10.55, 8.74, 7.25]       # engine turns per rear-wheel turn (specs-1987.md)
FINAL = 14 / 48 * 48 / 14                              # kept in the gears above, so the chain is 1:1


def section():
    jnodes = [['id', 'posX', 'posY', 'posZ'], {'nodeMaterial': '|NM_METAL'}, {'frictionCoef': 0.6}, {'collision': True},
              {'selfCollision': False}]
    group, kilos = None, None
    for name, (x, y, z, kg, grp, extra) in nodes.items():
        if grp != group:
            jnodes.append({'group': grp}); group = grp
        if kg != kilos:
            jnodes.append({'nodeWeight': kg}); kilos = kg
        jnodes.append([name, x, y, z, extra] if extra else [name, x, y, z])
    jbeams = [['id1:', 'id2:']]
    last = None
    for props, a, b, extra in beams:
        if props is not last:
            reset = {'beamPrecompression': 1, 'beamLongBound': 1, 'beamShortBound': 1, 'breakGroup': '',
                     'beamDampRebound': 0, 'beamDampFast': 0, 'beamDampReboundFast': 0, 'beamLimitSpring': 0, 'beamLimitDamp': 0}
            jbeams.append({**reset, **props}); last = props
        jbeams.append([a, b, extra] if extra else [a, b])
    jbeams.append({'beamPrecompression': 1, 'beamType': '|NORMAL', 'breakGroup': ''})
    jhydros = [['id1:', 'id2:']] + hydros

    part = {
        'information': {'authors': 'MadMerick', 'name': 'Merick 500 (1987 two-stroke motocross)', 'value': 4200},
        'slotType': 'main',
        'refNodes': [['ref:', 'back:', 'left:', 'up:'], ['car', 'cbr', 'cal', 'ttr']],
        'cameraExternal': {'distance': 3.6, 'distanceMin': 1.8, 'offset': {'x': 0, 'y': 0.1, 'z': 0.8}, 'fov': 65},
        'variables': [['name', 'type', 'unit', 'category', 'default', 'min', 'max', 'title', 'description'],
                      ['$mx_frontbrake', 'range', '', 'Brakes', 0.5, 0.3, 0.8, 'Front brake share',
                       'How much of the braking the front wheel does. More front stops harder but can tuck the front.',
                       {'stepDis': 0.05}]],
        # Eye level near the front of the aperture, just behind the chin vent.
        # All four anchors move with the helmet, including after rider release.
        'camerasInternal': [
            ['type', 'x', 'y', 'z', 'fov', 'id1:', 'id2:', 'id3:', 'id4:'],
            {'nodeWeight': 0.25, 'beamSpring': 12000, 'beamDamp': 42,
             'collision': False, 'selfCollision': False},
            ['driver', 0, -.375, 1.81, 85, 'rt', 'rsl', 'rsr', 'rsp',
             {'isInside': False, 'beamDeform': 'FLT_MAX', 'beamStrength': 'FLT_MAX'}],
        ],
        # vehicleController is what turns the throttle, clutch, gears and ignition into the engine: without it the
        # game adds a dummy and the bike can't start or drive (MadMerick, 30 Dec)
        'controller': [['fileName'], ['vehicleController', {}], ['merick500Ride', {}]],
        'merick500Ride': {'maxLeanDeg': 46, 'steerSign': 1,
                      'pose': {k: list(v) for k, v in POSE.items()},
                      'frame': {f: list(P(f)) for f in sorted({l['frame'] for l in LINKS})},
                      'move': {'standUp': STAND_UP, 'standFwd': STAND_FWD, 'hipFwd': HIP_FWD, 'chestFwd': CHEST_FWD,
                               'hipSide': HIP_SIDE, 'chestSide': CHEST_SIDE},
                      'links': LINKS, 'helmetLinks': HEAD_LINKS},
        'vehicleController': {'calculateOptimalLoadShiftPoints': True, 'lowShiftDownRPM': [0, 0, 2800, 3000, 3000, 3000, 3000],
                              'lowShiftUpRPM': [0, 0, 5600, 5800, 5800, 5800], 'clutchLaunchStartRPM': 3800,
                              'clutchLaunchTargetRPM': 4800, 'transmissionGearChangeDelay': 0.25},
        'powertrain': [['type', 'name', 'inputName', 'inputIndex'],
                       ['combustionEngine', 'mainEngine', 'dummy', 0],
                       ['frictionClutch', 'clutch', 'mainEngine', 1],
                       ['manualGearbox', 'gearbox', 'clutch', 1],
                       ['shaft', 'chain', 'gearbox', 1, {'connectedWheel': 'R', 'gearRatio': round(FINAL, 3), 'friction': 0.6,
                                                          'dynamicFriction': 0.0015, 'uiName': 'Chain'}]],
        'mainEngine': ENGINE,
        'soundConfig': SOUND_ENGINE,
        'soundConfigExhaust': SOUND_EXHAUST,
        'clutch': {'clutchFreePlay': 0.6, 'lockTorque': 220, 'lockSpringCoef': 0.4},
        'gearbox': {'uiName': 'Gearbox', 'gearRatios': GEARS, 'friction': 0.6, 'dynamicFriction': 0.0006,
                    'torqueLossCoef': 0.015, 'gearboxNode:': ['ebl']},
        'energyStorage': [['type', 'name'], ['fuelTank', 'mainTank']],
        'mainTank': {'energyType': 'gasoline', 'fuelCapacity': 9, 'startingFuelCapacity': 9},
        'flexbodies': [['mesh', '[group]:', 'nonFlexMaterials'],
                       ['merick500_frame', ['mx_frame'], []],
                       *[['merick500_rider_'+part, groups, []] for part, groups in RIDER_MESHES.items()],
                       ['merick500_forkupper', ['mx_forkupper'], []],
                       ['merick500_forklower', ['mx_forklower'], []],
                       ['merick500_swingarm', ['mx_swingarm'], []],
                       ['merick500_gaiters', ['mx_forkupper', 'mx_forklower'], []],
                       ['merick500_shock', ['mx_frame', 'mx_swingarm'], []],
                       ['merick500_wheel_F', ['mx_wheel_F'], []],
                       ['merick500_tire_F', ['mx_tire_F'], []],
                       ['merick500_wheel_R', ['mx_wheel_R'], []],
                       ['merick500_tire_R', ['mx_tire_R'], []]],
        # rider flexbodies above follow the moving hip/chest nodes, handlebar assembly and frame footpegs.
        'rails': rails,
        'slidenodes': slidenodes,
        'nodes': jnodes,
        'beams': jbeams,
        'hydros': jhydros,
        'pressureWheels': pressure,
    }
    return {'merick500': part}


# BeamNG moves every node in steps of 1/2000 s. A node shakes itself apart, and the game removes the vehicle as
# unstable, when its springs are too stiff for its mass (the square root of k/m times the step past about 2) or its
# dampers too strong (c times the step over m past about 1). These limits add up every beam, ram and end stop on a node,
# as if all pulled the same way, and keep well inside both, so a bike that passes stays together (MadMerick, 30 Dec:
# it came apart as it spawned).
STEP_S = 1 / 2000
MOST_STIFF = 1.2e7           # the stiffest node on the Jahash, which flies fine, is 1.05e7
MOST_DAMP = 1.2              # c * step / m; the Jahash's landing gear reaches 1.7
HUB_BEAMS, TYRE_BEAMS = 6, 12    # beams on one wheel node, counted from how the game builds a pressure wheel
# The node sums above miss two light nodes beamed hard to each other, which shake against each other faster than
# either does alone: test 3 passed them and still blew up (MadMerick, 30 Dec). So also find the body's fastest shake
# and keep it times the step under 1. The bike that spawned fine measured 1.05, test 3 measured 1.65.
MOST_WOBBLE = 1.0


def fastest_wobble():
    """omega * step of the body's fastest shake, by power iteration on its mass-scaled stiffness."""
    names = list(nodes)
    at = {n: i for i, n in enumerate(names)}
    root = [nodes[n][3] ** -0.5 for n in names]
    springs = []
    for props, a, b, extra in beams:
        spring = {**props, **extra}.get('beamSpring', 0)
        if isinstance(spring, (int, float)) and spring > 0:
            springs.append((at[a], at[b], spring))
    springs += [(at[a], at[b], q['beamSpring']) for a, b, q in hydros if q.get('beamSpring')]
    axes = []
    for i, j, spring in springs:
        d = [q - p for p, q in zip(P(names[i]), P(names[j]))]
        length = sum(v * v for v in d) ** 0.5
        if length > 1e-6:
            axes.append((i, j, spring, [v / length for v in d]))
    x = [[1.0 + 0.1 * ((i * 7 + k * 3) % 5), 0.5 - 0.2 * k, 0.3 * (i % 3)] for i in range(len(names)) for k in [0]]
    value = 0
    for _ in range(600):
        y = [[0.0, 0.0, 0.0] for _ in names]
        for i, j, spring, u in axes:
            pull = spring * sum(u[k] * (x[j][k] * root[j] - x[i][k] * root[i]) for k in range(3))
            for k in range(3):
                y[i][k] -= pull * u[k] * root[i]
                y[j][k] += pull * u[k] * root[j]
        size = sum(v * v for p in y for v in p) ** 0.5
        value = size / sum(v * v for p in x for v in p) ** 0.5
        x = [[v / size for v in p] for p in y]
    return value ** 0.5 * STEP_S


def steadiness():
    k, c = {}, {}

    def add_to(n, spring, damp):
        k[n] = k.get(n, 0) + spring
        c[n] = c.get(n, 0) + damp

    def number(v):
        return v if isinstance(v, (int, float)) else 0

    for props, a, b, extra in beams:
        q = {**props, **extra}
        spring = number(q.get('beamSpring', 0)) + number(q.get('beamLimitSpring', 0))
        damp = max(number(q.get('beamDamp', 0)), number(q.get('beamDampRebound', 0))) + number(q.get('beamLimitDamp', 0))
        add_to(a, spring, damp); add_to(b, spring, damp)
    for a, b, q in hydros:
        add_to(a, number(q.get('beamSpring', 0)), number(q.get('beamDamp', 0)))
        add_to(b, number(q.get('beamSpring', 0)), number(q.get('beamDamp', 0)))
    out = []
    for n in k:
        m = nodes[n][3]
        if k[n] / m > MOST_STIFF:
            out.append(f'node {n}: {k[n]:.3g} N/m on {m} kg is too stiff')
        if c[n] * STEP_S / m > MOST_DAMP:
            out.append(f'node {n}: damping {c[n]:.0f} on {m} kg is too strong')
    hub, tyre = WHEEL['hubNodeWeight'], WHEEL['nodeWeight']
    hub_k = max(WHEEL['hubTreadBeamSpring'], WHEEL['hubPeripheryBeamSpring'], WHEEL['hubSideBeamSpring'])
    tyre_k = max(WHEEL['wheelTreadBeamSpring'], WHEEL['wheelTreadReinfBeamSpring'], WHEEL['wheelPeripheryBeamSpring'],
                 WHEEL['wheelPeripheryReinfBeamSpring'], WHEEL['wheelSideBeamSpringExpansion'])
    if HUB_BEAMS * hub_k / hub > MOST_STIFF:
        out.append(f'wheel hubs: {hub_k:.3g} N/m beams on {hub} kg nodes are too stiff')
    if TYRE_BEAMS * tyre_k / tyre > MOST_STIFF:
        out.append(f'tyres: {tyre_k:.3g} N/m beams on {tyre} kg nodes are too stiff')
    wobble = fastest_wobble()
    if wobble > MOST_WOBBLE:
        out.append(f'fastest shake {wobble:.2f} rad per step: too stiff for its lightest nodes')
    return out


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / 'merick500.jbeam').write_text(json.dumps(section(), indent=1))
    (OUT / 'info.json').write_text(json.dumps({
        'Name': '500', 'Brand': 'Merick', 'Type': 'Car', 'Body Style': 'Motorcycle', 'Derby Class': 'N/A',
        'Country': 'Australia', 'Description': 'A 1987-style 500 cc two-stroke motocross bike, built for big jumps.',
        'Author': 'MadMerick', 'Years': {'min': 1987, 'max': 1987}, 'default_pc': 'merick500',
        'paints': {'Race Red': {'baseColor': [0.78, 0.06, 0.04, 1.2], 'metallic': 0, 'roughness': 0.5, 'clearcoat': 1,
                                'clearcoatRoughness': 0.05}}}, indent=1))
    (OUT / 'merick500.pc').write_text(json.dumps({'format': 2, 'model': 'merick500', 'mainPartName': 'merick500', 'parts': {}, 'vars': {}}, indent=1))
    (OUT / 'info_merick500.json').write_text(json.dumps({'Configuration': 'Stock 1987', 'Config Type': 'Factory', 'Value': 4200,
                                                     'Years': {'min': 1987, 'max': 1987}}, indent=1))
    problems = steadiness()
    for line in problems:
        print('UNSTEADY:', line)
    if problems:
        raise SystemExit('The bike would shake itself apart in the game (see UNSTEADY above).')
    mass = sum(n[3] for n in nodes.values())
    rider = sum(n[3] for k, n in nodes.items() if n[4].startswith('mx_rider'))
    print(f'{len(nodes)} nodes, {len(beams)} beams, {len(hydros)} hydros; {mass - rider:.1f} kg of bike nodes + wheels, '
          f'{rider:.0f} kg rider; rear leverage {LEV:.2f}')


if __name__ == '__main__':
    main()
