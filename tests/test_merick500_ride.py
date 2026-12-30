#!/usr/bin/env python3
"""The Merick 500 dirt bike's riding (MadMerick's bike, tools/merick500): checks merick500Ride.lua in a pretend game: it loads, steers the right way, moves the rider's weight the right way, and
pushes the right way in the air at each level of riding help.

    python -m unittest tests/test_merick500_ride.py
"""
import json
import math
import unittest
from pathlib import Path

try:
    from lupa.luajit21 import LuaRuntime
except ImportError:
    from lupa import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / 'mod' / 'earth_freight'
LUA = ROOT / 'vehicles/merick500/lua/controller/merick500Ride.lua'
JBEAM = ROOT / 'vehicles/merick500/merick500.jbeam'

WORLD = r'''
vec3 = {}
vec3.__index = vec3
setmetatable(vec3, {__call = function(_, x, y, z) return setmetatable({x = x, y = y, z = z}, vec3) end})
function vec3.__add(a, b) return vec3(a.x + b.x, a.y + b.y, a.z + b.z) end
function vec3.__sub(a, b) return vec3(a.x - b.x, a.y - b.y, a.z - b.z) end
function vec3.__unm(a) return vec3(-a.x, -a.y, -a.z) end
function vec3.__mul(a, k) if type(a) == 'number' then a, k = k, a end return vec3(a.x * k, a.y * k, a.z * k) end
function vec3:dot(b) return self.x * b.x + self.y * b.y + self.z * b.z end
function vec3:cross(b) return vec3(self.y * b.z - self.z * b.y, self.z * b.x - self.x * b.z, self.x * b.y - self.y * b.x) end
function vec3:length() return math.sqrt(self:dot(self)) end
function vec3:normalized() local l = self:length() return vec3(self.x / l, self.y / l, self.z / l) end

world = { lean = 0, pitch = 0, speed = 10, height = 0, pushes = {} }
local NODES = { ht = {0, -0.31, 1.17}, sbl = {0.09, 0.66, 0.88}, sbr = {-0.09, 0.66, 0.88}, cal = {0.07, -0.2, 0.36},
  car = {-0.07, -0.2, 0.36}, axl = {0.1, -0.75, 0.35}, axr = {-0.1, -0.75, 0.35}, arl = {0.07, 0.75, 0.34}, arr = {-0.07, 0.75, 0.34} }
v = { data = { nodes = {} } }
local names = {}
local i = 0
for name, _ in pairs(NODES) do v.data.nodes[i] = { name = name, cid = i, nodeWeight = 20 }; names[i] = name; i = i + 1 end
local function fwd() return vec3(0, math.cos(world.pitch), math.sin(world.pitch)) end   -- heading north, +y
obj = {
  getDirectionVector = function() return fwd() end,
  getDirectionVectorUp = function()
    local f = fwd(); local right = vec3(1, 0, 0)
    local up = right:cross(f)
    return up * math.cos(world.lean) + right * math.sin(world.lean)
  end,
  getVelocity = function() return fwd() * world.speed end,
  getPosition = function() return vec3(0, 0, world.height) end,
  getNodePosition = function(_, id) local p = NODES[names[id]] return vec3(p[1], p[2], p[3]) end,
  castRayStatic = function(_, pos, dir, d) return pos.z end,
  applyForceVector = function(_, id, f) local n = names[id]; local w = world.pushes[n] or vec3(0, 0, 0); world.pushes[n] = w + f end,
}
electrics = { values = {} }
input = { state = {} }
function newTemporalSmoothing() return {} end
gui = { message = function() end }
beamstate = { breakBreakGroup = function(g) world.broke = g end }
controller = { mainController = { setEngineIgnition = function(on) world.ignition = on end } }
'''


def run(lua, ride, frames=30, **state):
    lua.execute('world.pushes = {}')
    w = lua.globals().world
    for k, val in state.items():
        if k in ('steering_input', 'throttle_input', 'brake_input', 'mx_fore_input', 'mx_side_input'):
            lua.globals().electrics['values'][k] = val
        else:
            w[k] = val
    for _ in range(frames):
        lua.execute('world.pushes = {}')
        ride.updateGFX(1 / 60)
    e = lua.globals().electrics['values']
    push = {k: (v.x, v.y, v.z) for k, v in w.pushes.items()}
    return e, push


def to_lua(lua, x):
    if isinstance(x, dict):
        return lua.table_from({k: to_lua(lua, v) for k, v in x.items()})
    if isinstance(x, list):
        return lua.table_from([to_lua(lua, v) for v in x])
    return x


def main():
    lua = LuaRuntime()
    lua.execute(WORLD)
    ride = lua.execute(LUA.read_text())
    params = json.loads(JBEAM.read_text())['merick500']['merick500Ride']
    params['help'] = 1
    ride.init(to_lua(lua, params))
    calm = dict(steering_input=0, throttle_input=0, brake_input=0, mx_fore_input=0, mx_side_input=0)

    e, p = run(lua, ride, lean=0.0, speed=10, height=0, **calm)
    assert abs(e['mx_steer']) < 0.01, e['mx_steer']
    assert e['mx_rstand'] > 0.9, e['mx_rstand']             # on a straight at speed the rider stands
    standing_p9 = e['mx_p9']
    # leaning right with the bars straight and no steering asked for: steer right (into the lean) to stand it up
    e, p = run(lua, ride, lean=math.radians(15), speed=10, height=0)
    assert e['mx_steer'] > 0.02, e['mx_steer']
    assert p['ht'][0] < 0, p['ht']                       # the helper pushes the top to the left (world -x is the left here)
    assert e['mx_rside'] < -0.05, e['mx_rside']          # body over the outside (left) peg
    # asking for a right turn while upright: steer left first (countersteer), and sit into the corner
    e, p = run(lua, ride, lean=0.0, speed=12, height=0, steering_input=1)
    assert e['mx_steer'] < 0, e['mx_steer']
    assert e['mx_rstand'] < 0.1, e['mx_rstand']
    # full gas on the ground: weight forwards, and the chest's ram to the head tube gets shorter than standing still
    e, p = run(lua, ride, lean=0.0, speed=12, height=0, steering_input=0, throttle_input=1)
    assert e['mx_rfore'] > 0.2 and e['mx_p9'] < standing_p9, (e['mx_rfore'], e['mx_p9'], standing_p9)
    # every ram stays inside its travel
    assert all(-1 <= e[f'mx_p{i}'] <= 1 for i in range(1, 14))
    # Assisted, in the air, stick pushed forward: rider forward, head tube pushed down, fender up
    e, p = run(lua, ride, lean=0.0, speed=12, height=2.0, throttle_input=0, mx_fore_input=1)
    assert p['ht'][2] < 0 and p['sbl'][2] > 0, p
    assert e['mx_rfore'] > 0.9 and e['mx_air'] == 1 and e['mx_rstand'] > 0.9, (e['mx_rfore'], e['mx_air'])
    # Assisted ignores the gas for pitch in the air (the wheel does that for real); Arcade lets it lift the nose
    e, p = run(lua, ride, height=2.0, mx_fore_input=0, throttle_input=1)
    assert abs(p['ht'][2]) < 1, p['ht']
    ride.setHelp(2)
    e, p = run(lua, ride, height=2.0, throttle_input=1)
    assert p['ht'][2] > 0 and p['sbl'][2] < 0, p
    # Realistic: no pushes in the air, whatever the rider does
    ride.setHelp(0)
    e, p = run(lua, ride, height=2.0, throttle_input=1, mx_fore_input=-1, mx_side_input=1)
    assert 'ht' not in p, p
    assert e['mx_rfore'] < -0.9 and e['mx_rside'] > 0.9, (e['mx_rfore'], e['mx_rside'])
    ride.setHelp(1)
    # on its side on the ground: a crash
    run(lua, ride, lean=math.radians(85), speed=3, height=0, throttle_input=0, mx_fore_input=0, mx_side_input=0)
    assert lua.globals().world.broke == 'mx_rider' and lua.globals().world.ignition is False


class Ride(unittest.TestCase):
    def test_engine_controls_load(self):
        # Without vehicleController the game adds a dummy: no ignition, throttle or gears, so the bike can't go.
        part = next(iter(json.loads(JBEAM.read_text()).values()))
        names = [row[0] for row in part['controller'][1:]]
        self.assertIn('vehicleController', names)

    def test_nothing_jumps_at_spawn(self):
        # The jbeam builds the rider standing: before the first frame every ram must ask for the length it was built at,
        # or the body lurches as the bike appears (MadMerick, 30 Dec: it came apart as it spawned).
        lua = LuaRuntime()
        lua.execute(WORLD)
        ride = lua.execute(LUA.read_text())
        params = json.loads(JBEAM.read_text())['merick500']['merick500Ride']
        ride.init(to_lua(lua, params))
        e = lua.globals().electrics['values']
        for link in params['links']:
            self.assertAlmostEqual(e[link['e']], 0, places=3, msg=link['e'])

    def test_leaning_rides_the_bike(self):
        # MadMerick, 30 Dec: on the ground, lean forward is also the gas, back the brake, and a side steers that way.
        # The player's own gas and brake still work, and whichever asks for more wins.
        lua = LuaRuntime()
        lua.execute(WORLD)
        lua.execute('pedals = {}; input.event = function(kind, val) pedals[kind] = val end')
        ride = lua.execute(LUA.read_text())
        params = json.loads(JBEAM.read_text())['merick500']['merick500Ride']
        ride.init(to_lua(lua, params))
        pedals = lua.globals().pedals
        calm = dict(steering_input=0, throttle_input=0, brake_input=0, mx_side_input=0)
        run(lua, ride, lean=0.0, speed=12, height=0, mx_fore_input=0.8, **calm)
        self.assertAlmostEqual(pedals['throttle'], 0.8)
        self.assertAlmostEqual(pedals['brake'] or 0, 0)
        run(lua, ride, lean=0.0, speed=12, height=0, mx_fore_input=-0.6, **calm)
        self.assertAlmostEqual(pedals['throttle'], 0)
        self.assertAlmostEqual(pedals['brake'], 0.6)
        lua.globals().input.event('throttle', 1.0, 0)          # the player's own full gas beats a slight lean back
        self.assertAlmostEqual(pedals['throttle'], 1.0)
        lua.globals().input.event('throttle', 0.0, 0)
        # leaning right at speed steers like the bars do: countersteer left first, then lean into it
        e, _ = run(lua, ride, lean=0.0, speed=12, height=0, mx_fore_input=0, steering_input=0, throttle_input=0,
                   brake_input=0, mx_side_input=1)
        self.assertLess(e['mx_steer'], 0)
        # in the air the lean only moves the rider: leaning back lifts the front without braking
        run(lua, ride, lean=0.0, speed=12, height=2.0, mx_fore_input=-1, **calm)
        self.assertAlmostEqual(pedals['brake'], 0)
        self.assertAlmostEqual(pedals['throttle'], 0)

    def test_every_node_is_steady(self):
        # make_jbeam.py's own check: no node too stiff or too damped for its mass at the game's physics step.
        import importlib.util
        import sys
        tools = Path(__file__).resolve().parents[1] / 'tools' / 'merick500'
        sys.path.insert(0, str(tools))
        spec = importlib.util.spec_from_file_location('merick500_jbeam', tools / 'make_jbeam.py')
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        self.assertEqual(module.steadiness(), [])

    def test_steers_moves_the_rider_and_crashes(self):
        main()

    def test_visible_rider_meshes_follow_the_existing_physics_groups(self):
        part = json.loads(JBEAM.read_text())['merick500']
        flex = {entry[0]: entry[1] for entry in part['flexbodies'][1:]}
        self.assertEqual(flex['merick500_rider_body'], ['mx_rider', 'mx_rider_upper'])
        self.assertEqual(flex['merick500_rider_head'], ['mx_rider_helmet'])
        for side in 'lr':
            for limb, contact, base in [('arm', 'glove', 'mx_rider_upper'), ('leg', 'boot', 'mx_rider')]:
                end = 'mx_rider_' + contact + side
                self.assertEqual(flex['merick500_rider_' + contact + side], [end])
                self.assertEqual(flex['merick500_rider_' + limb + side], [base, 'mx_rider_' + limb + side, end])

    def test_the_lean_stick_has_keys_and_sticks(self):
        folder = ROOT / 'vehicles/merick500'
        text = (folder / 'input_actions_merick500.json').read_text()
        for action in ('mx_fore', 'mx_side', 'mx_fore_fwd', 'mx_fore_back', 'mx_side_left', 'mx_side_right', 'mx_help'):
            self.assertIn('"' + action + '"', text)
        keys = json.loads((folder / 'inputmaps/keyboard.json').read_text())['bindings']
        self.assertEqual({b['control'] for b in keys}, {'numpad8', 'numpad2', 'numpad4', 'numpad6', 'shift n'})


if __name__ == '__main__':
    unittest.main()
