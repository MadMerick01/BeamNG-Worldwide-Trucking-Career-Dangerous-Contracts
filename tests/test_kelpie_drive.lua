-- The EF-5 Kelpie's driving maths (earthFreightKelpie/drive.lua) on flat water: a 527 t boat that turns about its middle,
-- floating level. It reaches about 200 km/h, stops, goes astern, turns, leans into its turns, and does nothing out of water.
local dir = (arg[0]:match('^(.*)[/\\]') or '.')
local T = dofile(dir .. '/testlib.lua')
package.path = dir .. '/../mod/earth_freight/lua/vehicle/?.lua;' .. package.path
local drive = require('earthFreightKelpie/drive')
local V = drive.vec
local v, add, mul, dot, len = V.v, V.add, V.mul, V.dot, V.len

local MASS, IZ, IX, IY = 527000, 6.5e7, 6e6, 6.4e7
local DT = 1 / 60

local function boat() return { s = drive.new(), vel = v(0, 0, 0), heading = 0, r = 0, x = 0, y = 0, t = 0 } end

-- Forward is minus y at heading 0; a heading turns it to the left (about +z).
local function axes(b) return v(-math.sin(b.heading), -math.cos(b.heading), 0), v(0, 0, 1) end

local function run(b, stick, seconds, extra)
  extra = extra or {}
  local last
  for _ = 1, math.floor(seconds / DT) do
    local f, u = axes(b)
    local I = { IX, 0, 0, 0, IY, 0, 0, 0, IZ }
    local F, M, now = drive.update(b.s, stick, { vel = b.vel, w = v(0, 0, b.r), f = f, u = u, total = MASS, I = I, wet = extra.wet or 1, open = extra.open or 0 }, DT)
    b.vel = add(b.vel, mul(v(F.x, F.y, 0), DT / MASS))
    b.r = b.r + M.z / IZ * DT
    b.heading = b.heading + b.r * DT
    b.x, b.y, b.t = b.x + b.vel.x * DT, b.y + b.vel.y * DT, b.t + DT
    last = { F = F, M = M, now = now }
    if extra.until_ and extra.until_(b, now) then break end
  end
  return last
end

local function speed(b) local f = axes(b); return dot(b.vel, f) end
local KMH = 3.6

-- Full throttle: 100 km/h in under half a minute, and about 200 km/h at the top.
local b = boat()
local hundred
run(b, { throttle = 1 }, 120, { until_ = function(x) if not hundred and speed(x) * KMH >= 100 then hundred = x.t end end })
T.check(hundred and hundred < 25, '100 km/h in under 25 s (' .. tostring(hundred) .. ')')
T.near(speed(b) * KMH, 200, 6, 'about 200 km/h at full throttle')
T.check(drive.TOP * KMH > 199 and drive.TOP * KMH < 201, 'the top speed is set to 200 km/h')

-- Let go: the water slows it down by itself.
local was = speed(b)
run(b, {}, 20)
T.check(speed(b) < was * 0.75 and speed(b) > 0, 'it coasts down when let go')

-- The brake: it stops, then goes astern no faster than REVERSE_TOP.
run(b, { brake = 1 }, 200, { until_ = function(x) return speed(x) < 0 end })
T.check(speed(b) <= 0 and b.t < 300, 'the brake stops it')
run(b, { brake = 1 }, 120)
T.near(speed(b) * KMH, -22, 1.5, 'astern at about 22 km/h')

-- Steering right at speed turns it right (clockwise from above), in a wide circle at full speed.
b = boat()
run(b, { throttle = 1 }, 120)
local start = b.heading
local last = run(b, { throttle = 1, steer = 1 }, 10)
T.check(b.heading < start - 0.3, 'right turns it right')
T.check(b.r < 0, 'still turning right')
local across = 2 * math.abs(speed(b) / b.r)
T.check(across > 700 and across < 1100, 'a turn about 900 m across at full speed (' .. math.floor(across) .. ' m)')
T.check(dot(last.M, axes(b)) > 0, 'it leans into a right turn')
-- Slowly it turns tighter.
b = boat()
run(b, { throttle = 0.15 }, 60)
run(b, { throttle = 0.15, steer = -1 }, 10)
T.check(b.r > 0.15, 'slowly it turns sharply to the left')
across = 2 * math.abs(speed(b) / b.r)
T.check(across < 150, 'slowly the turn is tight (' .. math.floor(across) .. ' m)')
-- Standing still the jets still swing it a little.
b = boat()
run(b, { steer = 1 }, 5)
T.check(b.r < -0.03, 'it turns on the spot')

-- Sliding sideways stops within a few seconds: the hull grips like a keel.
b = boat()
b.vel = v(8, 0, 0)
run(b, {}, 3)
T.check(math.abs(b.vel.x) < 0.2, 'the slide dies away')

-- With the bow open it is slow.
b = boat()
run(b, { throttle = 1 }, 60, { open = 1 })
T.near(speed(b) * KMH, drive.OPEN_TOP * KMH, 1, 'no faster than OPEN_TOP with the bow open')

-- Out of the water nothing pushes it; half out it pushes less.
b = boat()
last = run(b, { throttle = 1, steer = 1 }, 2, { wet = 0 })
T.eq(len(last.F) + len(last.M), 0, 'out of the water the jets do nothing')
local half = boat()
run(half, { throttle = 1 }, 5, { wet = drive.WET / 2 })
local full = boat()
run(full, { throttle = 1 }, 5)
T.check(speed(half) < speed(full) * 0.6, 'half out of the water it pushes less')

-- Bobbing is held down by the water.
local s = drive.new()
local F = drive.update(s, {}, { vel = v(0, 0, 2), w = v(0, 0, 0), f = v(0, -1, 0), u = v(0, 0, 1), total = MASS, I = { IX, 0, 0, 0, IY, 0, 0, 0, IZ }, wet = 1 }, DT)
T.check(F.z < 0, 'rising, the water pulls it back')
-- Fast, the water lifts the hull a little; standing still it doesn't.
local still = drive.update(drive.new(), {}, { vel = v(0, 0, 0), w = v(0, 0, 0), f = v(0, -1, 0), u = v(0, 0, 1), total = MASS, I = { IX, 0, 0, 0, IY, 0, 0, 0, IZ }, wet = 1 }, DT)
local fast = drive.update(drive.new(), {}, { vel = v(0, -drive.TOP, 0), w = v(0, 0, 0), f = v(0, -1, 0), u = v(0, 0, 1), total = MASS, I = { IX, 0, 0, 0, IY, 0, 0, 0, IZ }, wet = 1 }, DT)
T.eq(still.z, 0, 'no lift standing still')
T.near(fast.z / MASS / 9.81, drive.RISE, 1e-9, 'flat out the water carries this share of it')

-- The autopilot steers back onto its course, settles instead of weaving, and lets the driver take the helm back.
local north = { throttle = 0.6, brake = 0, course = 0 }
local stick = drive.holdStick(north, v(-math.sin(0.1), math.cos(0.1), 0), v(0, 0, 0))
T.check(stick.steer > 0 and stick.throttle == 0.6, 'pointing left of its course it steers right, at the throttle it took')
T.check(drive.holdStick(north, v(math.sin(0.1), math.cos(0.1), 0), v(0, 0, 0)).steer < 0, 'and right of it, left')
T.eq(drive.holdStick(north, v(0, -1, 0), v(0, 0, 0)).steer ~= 0, true, 'facing the other way it turns')
T.check(math.abs(drive.holdStick(north, v(0, 1, 0), v(0, 0, 0.3)).steer) > 0.3 and drive.holdStick(north, v(0, 1, 0), v(0, 0, 0.3)).steer > 0,
  'on course but turning left it steers right to stop the turn')
T.check(drive.letsGo({ throttle = 0, brake = 0, steer = 0.5 }) and not drive.letsGo({ throttle = 0.1, brake = 0, steer = 0 }),
  'a firm touch of the stick takes the helm back, a nudge does not')

-- The swell's surface, the same sum the game's water shader makes.
local wave = { { x = 2 * math.pi / 40, y = 0, mag = 1.5 } }
T.near(drive.swellHeight(wave, 10, 99), 1.5, 1e-9, 'a quarter wave on, a crest')
T.near(drive.swellHeight(wave, 30, 0), -1.5, 1e-9, 'three quarters on, a trough')
T.eq(drive.swellHeight(nil, 1, 2), 0, 'no swell, still water')
local roll = { { x = 2 * math.pi / 40, y = 0, mag = 1.5, speed = math.pi } }
T.near(drive.swellHeight(roll, 10, 0, 1), -1.5, 1e-9, 'rolling, the crest has moved on a second later')
T.near(drive.swellHeight(roll, 10, 0, 2), 1.5, 1e-9, 'and comes round again')

-- The sea under the boat: heading north (+y in these sums), on a wave running along y.
local north = { x = 0, y = 1, z = 0 }
local yWave = { { x = 0, y = 2 * math.pi / 40, mag = 1, speed = 0 } }
local face = drive.sea(yWave, 0, 0, 0, north, { x = 0, y = 0, z = 0 })   -- phase 0: surface rising ahead
T.check(face.pitch > 0.1, 'on the face of a wave the bow is meant to be up (' .. face.pitch .. ')')
T.near(face.roll, 0, 1e-9, 'and level across')
T.near(drive.sea(yWave, 0, 20, 0, north, nil).pitch, -face.pitch, 1e-9, 'on the back of it, bow down')
local xWave = { { x = 2 * math.pi / 40, y = 0, mag = 1, speed = 0 } }
T.check(drive.sea(xWave, 0, 0, 0, north, nil).roll < -0.1, 'surface higher to the right (east), it leans left')
local moving = drive.sea(yWave, 0, 0, 0, north, { x = 0, y = 5, z = 0 })
T.check(moving.rise > 0 and moving.pitchRate == 0, 'sailing up the face the surface rises under it')
T.check(drive.sea(yWave, 0, 10, 0, north, { x = 0, y = 5, z = 0 }).pitchRate < 0, 'and over the crest the bow comes down')
T.eq(drive.sea(nil, 0, 0, 0, north).pitch, 0, 'no swell, the horizon')
-- update() aims for the wave's tilt: on a wave face, with the boat level, it is pushed bow up; on flat water, not.
local function pitchPush(sea)
  local s = drive.new()
  local body = { vel = { x = 0, y = 0, z = 0 }, w = { x = 0, y = 0, z = 0 }, f = { x = 0, y = -1, z = 0 }, u = { x = 0, y = 0, z = 1 },
    total = 600000, I = { 1e8, 0, 0, 0, 1e8, 0, 0, 0, 1e8 }, wet = 1, open = false, sea = sea }
  local _, T = drive.update(s, { throttle = 0, brake = 0, steer = 0 }, body, 1 / 60)
  return -T.x   -- about right (-x here), + bow up
end
T.near(pitchPush(nil), 0, 1e-3, 'level on flat water, left alone')
T.check(pitchPush({ pitch = 0.2 }) > 1e6, 'on a wave face, tipped bow up')
T.check(pitchPush({ pitch = 0, pitchRate = 0.1 }) > 1e6, 'and helped to follow the wave as it tips, not held back')

T.done('kelpie drive')
