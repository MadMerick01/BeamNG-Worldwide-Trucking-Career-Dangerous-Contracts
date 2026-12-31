#!/usr/bin/env python3
"""The Merick 500's ride logger (MadMerick's dirt bike): runs merick500Logger.lua in a pretend game for a short ride with
a wobble and a jump, checks the game side writes the CSV, and checks tools/merick500/analyse_log.py finds the wobble.

    python -m unittest tests/test_merick500_logger.py
"""
import importlib.util
import json
import zipfile
import math
import tempfile
import unittest
from pathlib import Path

try:
    from lupa.luajit21 import LuaRuntime
except ImportError:
    from lupa import LuaRuntime

REPO = Path(__file__).resolve().parents[1]
ROOT = REPO / 'mod' / 'earth_freight'
LOGGER = REPO / 'tools/merick500/logger/merick500Logger.lua'
WRITER = REPO / 'tools/merick500/logger/merick500Log.lua'
JBEAM = ROOT / 'vehicles/merick500/merick500.jbeam'

WORLD = r'''
vec3 = {}
vec3.__index = vec3
setmetatable(vec3, {__call = function(_, x, y, z) return setmetatable({x = x, y = y, z = z}, vec3) end})
function vec3.__add(a, b) return vec3(a.x + b.x, a.y + b.y, a.z + b.z) end
function vec3.__sub(a, b) return vec3(a.x - b.x, a.y - b.y, a.z - b.z) end
function vec3.__mul(a, k) if type(a) == 'number' then a, k = k, a end return vec3(a.x * k, a.y * k, a.z * k) end
function vec3:dot(b) return self.x * b.x + self.y * b.y + self.z * b.z end
function vec3:cross(b) return vec3(self.y * b.z - self.z * b.y, self.z * b.x - self.x * b.z, self.x * b.y - self.y * b.x) end
function vec3:length() return math.sqrt(self:dot(self)) end
function vec3:normalized() local l = self:length() return vec3(self.x / l, self.y / l, self.z / l) end

world = { t = 0, speed = 15, lean = 0, height = 0, sent = {}, messages = {} }
local NODES = { ht = {0, 0.31, 1.17}, pwl = {0.15, -0.1, 0.6}, pwr = {-0.15, -0.1, 0.6}, arl = {0.07, -0.75, 0.34},
  arr = {-0.07, -0.75, 0.34}, axl = {0.1, 0.75, 0.35}, axr = {-0.1, 0.75, 0.35}, ctl = {0.1, 0.45, 1.0},
  ctr = {-0.1, 0.45, 1.0}, cbml = {0.1, 0.55, 0.75}, cbmr = {-0.1, 0.55, 0.75}, st = {0, 0.0, 0.9}, lk = {0, -0.2, 0.45},
  rt = {0, 0.0, 1.4} }
v = { data = { nodes = {} } }
local names, i = {}, 0
for name, _ in pairs(NODES) do v.data.nodes[i] = { name = name, cid = i }; names[i] = name; i = i + 1 end
local function wobble() return 0.004 * math.sin(2 * math.pi * 6 * world.t) end   -- a 6 Hz shake, 4 mm
obj = {
  getDirectionVector = function() return vec3(0, 1, 0) end,
  getDirectionVectorUp = function() return vec3(math.sin(world.lean), 0, math.cos(world.lean)) end,
  getVelocity = function() return vec3(0, world.speed, world.vz or 0) end,
  getPosition = function() return vec3(0, world.speed * world.t, world.height) end,
  getNodePosition = function(_, id)
    local n = names[id]; local p = NODES[n]
    local x = p[1]
    if n == 'arl' or n == 'arr' then x = x + wobble() end
    local y, z = p[2], p[3]
    if (n == 'axl' or n == 'axr') and world.squash then   -- slide up the fork legs, towards the top clamp
      local len = math.sqrt(0.3 * 0.3 + 0.65 * 0.65)
      y, z = y - 0.3 / len * world.squash, z + 0.65 / len * world.squash
    end
    return vec3(x, y, z)
  end,
  queueGameEngineLua = function(_, code) table.insert(world.sent, code) end,
}
electrics = { values = { steering_input = 0, throttle_input = 0.5, brake_input = 0, mx_air = 0, mx_crashed = 0 } }
wheels = { wheelRotators = { [0] = { name = 'F', wheelSpeed = 15, contactMaterialID1 = 12 },
  [1] = { name = 'R', wheelSpeed = 16, contactMaterialID1 = 12 } } }
gui = { message = function(text) table.insert(world.messages, text) end }
'''


class Logger(unittest.TestCase):
    def ride(self):
        lua = LuaRuntime()
        lua.execute(WORLD)
        logger = lua.execute(LOGGER.read_text())
        logger.init(lua.table())
        w = lua.globals().world
        self.assertFalse(logger.isLogging())
        logger.updateGFX(1 / 60)
        self.assertEqual(len(w.sent), 0)                 # nothing is written until the key is pressed
        logger.toggle()
        self.assertTrue(logger.isLogging())
        dt = 1 / 200
        for step in range(int(6 / dt)):                  # 6 s: 3 s riding, a 0.6 s jump, then a landing
            t = step * dt
            w.t = t
            airborne = 3.0 <= t < 3.6
            lua.globals().electrics['values']['mx_air'] = 1 if airborne else 0
            w.vz = -3.0 if airborne else 0.0
            w.squash = 0.12 if 3.6 <= t < 3.7 else 0.0   # the fork squashes 120 mm on landing
            logger.updateGFX(dt)
        logger.toggle()
        self.assertFalse(logger.isLogging())
        return lua, w

    def test_ride_is_logged_and_written(self):
        lua, w = self.ride()
        self.assertGreaterEqual(len(w.sent), 6)          # about once a second, plus the last one
        written = {}
        lua.globals().writeFile = lambda path, data: written.__setitem__(path, data) or True
        writer = lua.execute(WRITER.read_text())
        lua.globals().merick500Log = writer
        lua.globals().extensions = lua.table_from({'load': lambda *a: None})
        for code in list(w.sent.values()):
            lua.execute(code)
        self.assertEqual(len(written), 1)
        path, text = next(iter(written.items()))
        self.assertRegex(path, r'^/merick500_logs/ride_[\d_]+\.csv$')
        rows = text.strip().split('\n')
        logger = lua.execute(LOGGER.read_text())
        self.assertEqual(rows[0].split(','), list(logger.COLUMNS.values()))
        self.assertTrue(280 <= len(rows) - 1 <= 310, len(rows))   # 50 samples a second for 6 s
        self.assertFalse(writer.append('/../../evil.lua', 'x', True))   # only its own folder
        self.assertTrue(any("recording" in m for m in w.messages.values()))

        spec = importlib.util.spec_from_file_location('analyse_log', REPO / 'tools/merick500/analyse_log.py')
        analyse = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(analyse)
        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder) / 'ride.csv'
            log.write_text(text)
            data = analyse.read(log)
        run = [r for r in data if r['t'] < 2.9]
        freq, size = analyse.strongest_shake([r['axleFlex'] for r in run])
        self.assertAlmostEqual(freq, 6.0, delta=0.3)     # finds the 6 Hz back axle shake
        self.assertAlmostEqual(size, 4.0, delta=1.2)     # about 4 mm
        self.assertAlmostEqual(max(r['travelF'] for r in data), 120, delta=5)
        self.assertEqual(len(analyse.landings(data)), 1)
        report = analyse.report(data)
        self.assertIn('axleFlex: strongest shake', report)
        self.assertIn('Landings: 1', report)

    def test_only_test_zips_carry_the_logger(self):
        self.assertNotIn('merick500Logger', JBEAM.read_text())          # not in the released bike
        self.assertFalse((ROOT / 'lua/ge/extensions/merick500Log.lua').exists())
        spec = importlib.util.spec_from_file_location('make_test_zip', REPO / 'tools/merick500/make_test_zip.py')
        maker = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(maker)
        with tempfile.TemporaryDirectory() as folder:
            out = maker.build(Path(folder) / 'test.zip')
            with zipfile.ZipFile(out) as z:
                names = set(z.namelist())
                jbeam = json.loads(z.read('vehicles/merick500/merick500.jbeam'))
                keys = json.loads(z.read('vehicles/merick500/inputmaps/keyboard.json'))
                actions = z.read('vehicles/merick500/input_actions_merick500.json').decode()
        self.assertIn('vehicles/merick500/lua/controller/merick500Logger.lua', names)
        self.assertIn('vehicles/merick500/lua/controller/merick500Ride.lua', names)
        self.assertIn('lua/ge/extensions/merick500Log.lua', names)
        self.assertIn(['merick500Logger', {}], jbeam['merick500']['controller'])
        self.assertIn({'action': 'mx_log', 'control': 'numpad5'}, keys['bindings'])
        body = '\n'.join(l for l in actions.splitlines() if not l.startswith('//'))
        self.assertIn('mx_log', json.loads(body))


if __name__ == '__main__':
    unittest.main()
