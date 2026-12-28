-- earthFreightKelpie/drive: how MadMerick's EF-5 Kelpie goes through the water (docs/KELPIE.md). Two water jets push it
-- up to about 200 km/h, the hull grips the water sideways like a keel, the jets turn it, and it leans into its turns.
-- Pure maths: no game calls. SI units; the world's z is up. The game floats the hull by itself (its pressure group); this
-- adds what the water does to a moving boat and what the jets do.
local heli = require('earthFreightHeli/flight')      -- the vector and rigid body maths are the Waler's
local V = heli.vec
local v, add, sub, mul, dot, cross, len, unit = V.v, V.add, V.sub, V.mul, V.dot, V.cross, V.len, V.unit
local M = { vec = V, massProperties = heli.massProperties, rigidPush = heli.rigidPush }

-- One-line settings. Starting values; tune them after driving.
M.TOP = 200 / 3.6                -- m/s at full throttle on flat water: the water's drag grows until it matches the jets
M.ACCEL = 2.3                    -- m/s2 the jets give from a standstill, loaded or not: 0 to 200 km/h in about 45 s
M.REVERSE_SHARE = 0.6            -- the jets' buckets down: this share of the push, astern
M.REVERSE_TOP = 22 / 3.6         -- the fastest it goes astern
M.OPEN_TOP = 12 / 3.6            -- with the bow open it scoops water: no faster than this
M.SPOOL = 1.2                    -- seconds the jets take to follow the throttle
M.SIDE_GRIP = 1.4                -- per second: how quickly the hull stops sliding sideways
M.TURN_SLOW = 0.22               -- rad/s it turns at most, slowly
M.TURN_G = 7.0                   -- m/s2 sideways at most when fast: at 200 km/h a turn about 900 m across
M.TURN_GAIN = 2.5                -- how firmly the jets hold the turn asked for
M.LEAN, M.LEAN_MOST = 0.5, math.rad(10)     -- leans into a turn by this share of a banked turn's angle, up to LEAN_MOST
M.LEAN_GAIN, M.ROLL_DAMP = 1.2, 1.6         -- per second squared, and per second
M.BOW_UP, M.PITCH_GAIN, M.PITCH_DAMP = math.rad(1.5), 0.6, 1.6   -- the bow lifts this much at full speed
-- The water under the hull lifts it as it speeds up, this share of its weight at full speed (with the square of the
-- speed): it rides about 0.6 m higher flat out, so the stern doesn't squat and drown the jets (MadMerick, 28 Dec).
M.RISE = 0.4
-- The swell (the hire's swell.lua rolls the sea): the game's water lifts the hull as if its surface were flat, so each
-- node gets this much more lift, in g, per metre the swell's surface is above the still water where it is: about what
-- the game's water gives per metre deeper (the boat sat 0.4 m high at 527 t, and settles 1 m deeper for 0.6 of its
-- weight more). So it rides up each crest and drops into each trough.
M.SWELL_STIFF = 0.6
M.HEAVE_DAMP = 0.7               -- per second: the water's hold on bobbing up and down
M.HOLD_GAIN = 1.5                -- the autopilot's helm per radian off its course
M.HOLD_DAMP = 1.2                -- and per rad/s it is already turning, so it settles without weaving
M.HOLD_LET_GO = 0.15             -- the driver's stick past this takes the helm back
M.WET = 0.3                      -- with this share of the hull's bottom in water or more, the jets and the water work fully

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

function M.new() return { power = 0, jet = 0 } end

-- How far the swell's surface is above the still water at x, y (m) at time t (s): waves = { { x, y (wave numbers), mag,
-- speed } }, the same sum the game's water shader makes (swell.lua). Standing waves have speed 0.
-- The swell under the boat (MadMerick, 29 Dec: let it ride the waves better): at x, y, time t, for a boat heading along
-- f (its forward direction) moving at vel, the surface's tilt along and across the boat (pitch: + surface higher ahead,
-- so bow up; roll: + leaning right, so surface higher to the left) and how fast those change, and how fast the surface
-- rises (m/s), all as the boat feels them as it moves. update() trims and damps against these, not the horizon, so the
-- boat tips up the face of a wave and down its back, and on flat water it is as steady as before.
function M.sea(waves, x, y, t, f, vel)
  local s = { pitch = 0, roll = 0, pitchRate = 0, rollRate = 0, rise = 0 }
  if not waves then return s end
  local fl = math.sqrt(f.x * f.x + f.y * f.y)
  if fl < 1e-6 then return s end
  local ax, ay = f.x / fl, f.y / fl                        -- ahead, flat
  local rx, ry = ay, -ax                                   -- to the right: ahead turned clockwise
  local along, across, dAlong, dAcross = 0, 0, 0, 0
  for _, w in ipairs(waves) do
    local phase = x * w.x + y * w.y + (w.speed or 0) * (t or 0)
    local seen = (w.speed or 0) + w.x * (vel and vel.x or 0) + w.y * (vel and vel.y or 0)   -- how fast the phase passes
    local c, sn = math.cos(phase), math.sin(phase)
    local ka, kr = w.x * ax + w.y * ay, w.x * rx + w.y * ry
    along, across = along + w.mag * c * ka, across + w.mag * c * kr
    dAlong, dAcross = dAlong - w.mag * sn * ka * seen, dAcross - w.mag * sn * kr * seen
    s.rise = s.rise + w.mag * c * seen
  end
  s.pitch, s.roll = math.atan(along), -math.atan(across)
  s.pitchRate, s.rollRate = dAlong / (1 + along * along), -dAcross / (1 + across * across)
  return s
end

function M.swellHeight(waves, x, y, t)
  local h = 0
  for _, w in ipairs(waves or {}) do h = h + w.mag * math.sin(x * w.x + y * w.y + (w.speed or 0) * (t or 0)) end
  return h
end

-- The course it points on, in radians clockwise from north (+y), from its forward vector f.
function M.course(f) return math.atan2(f.x, f.y) end

-- The autopilot (MadMerick, 28 Dec: walk the deck under way): held = { throttle, brake, course } as they were when it took
-- over. It keeps the throttle and steers back onto the course; w is the turn rate in the world's axes (w.z + = left).
function M.holdStick(held, f, w)
  local off = (held.course - M.course(f) + math.pi) % (2 * math.pi) - math.pi     -- + = the course is to the right
  return { throttle = held.throttle, brake = held.brake, steer = clamp(M.HOLD_GAIN * off + M.HOLD_DAMP * w.z, -1, 1) }
end

-- Whether the driver's stick takes the helm back from the autopilot.
function M.letsGo(stick)
  return math.abs(stick.throttle) > M.HOLD_LET_GO or math.abs(stick.brake) > M.HOLD_LET_GO or math.abs(stick.steer) > M.HOLD_LET_GO
end

-- The highest speed the jets reach at full throttle now.
function M.top(open) return M.TOP + (M.OPEN_TOP - M.TOP) * clamp(open or 0, 0, 1) end

-- The yaw rate (rad/s, + = to the left) the helm asks for: steer from -1 (left) to 1 (right), at speed forward (m/s).
function M.turnRate(steer, speed, power)
  local fast = math.abs(speed)
  local most = math.min(M.TURN_SLOW, M.TURN_G / math.max(1, fast))
  -- The jets steer by their stream: some even standing still, more with water going by or the throttle open.
  local authority = clamp(0.35 + fast / 6 + math.abs(power) * 0.5, 0, 1)
  local astern = speed < -0.5 and -1 or 1                 -- going astern it turns like a car does in reverse
  return -steer * most * authority * astern
end

-- One frame. stick = { throttle 0..1, brake 0..1, steer -1..1 }; body = { vel, w, f (forward), u (up), total (kg),
-- I (inertia, world axes), wet (share of the bottom in water, 0..1), open (the bow, 0..1) }. Returns the force and the
-- moment about the centre of mass it adds, in the world's axes, and what it is doing.
function M.update(s, stick, body, dt)
  local f, u = body.f, body.u
  local flatF = unit(v(f.x, f.y, 0))
  local side = cross(flatF, v(0, 0, 1))                    -- to the right
  local speed, slide = dot(body.vel, flatF), dot(body.vel, side)
  local throttle, brake = clamp(stick.throttle or 0, 0, 1), clamp(stick.brake or 0, 0, 1)
  local steer = clamp(stick.steer or 0, -1, 1)

  -- The lever: ahead with the throttle; the brake reverses the jets, to stop and then to go astern.
  local want = throttle > 0.02 and throttle or -brake * M.REVERSE_SHARE
  s.power = s.power + (want - s.power) * math.min(1, dt / M.SPOOL)
  local wet = clamp((body.wet or 0) / M.WET, 0, 1)
  local now = { power = s.power, speed = speed, wet = wet, slide = slide, top = M.top(body.open) }
  if wet <= 0 then return v(0, 0, 0), v(0, 0, 0), now end

  -- Ahead: the jets' push against the water's drag, which grows with the square of the speed and matches full push at
  -- the top speed. Astern the drag matches the buckets' push at REVERSE_TOP.
  local top = M.top(body.open)
  local drag = speed >= 0 and M.ACCEL * (speed / top) ^ 2 or -M.ACCEL * M.REVERSE_SHARE * (speed / M.REVERSE_TOP) ^ 2
  local ahead = (M.ACCEL * s.power - drag) * wet
  local across = -slide * M.SIDE_GRIP * wet
  local sea = body.sea or {}
  local bob = (-(body.vel.z - (sea.rise or 0)) * M.HEAVE_DAMP + M.RISE * 9.81 * clamp(speed / M.TOP, 0, 1) ^ 2) * wet
  local F = mul(add(add(mul(flatF, ahead), mul(side, across)), v(0, 0, bob)), body.total)

  -- Turning: the jets swing the stern to hold the rate asked for.
  local function about(axis)                               -- inertia about an axis through the centre of mass
    local I = body.I
    local x = v(I[1] * axis.x + I[2] * axis.y + I[3] * axis.z, I[4] * axis.x + I[5] * axis.y + I[6] * axis.z, I[7] * axis.x + I[8] * axis.y + I[9] * axis.z)
    return dot(axis, x)
  end
  local rate = M.turnRate(steer, speed, s.power)
  local yaw = mul(u, about(u) * M.TURN_GAIN * (rate - dot(body.w, u)) * wet)
  -- Leaning into the turn, and the bow lifting a little at speed, against the water's damping of rolling and pitching.
  local right = cross(f, u)
  local roll = -math.asin(clamp(right.z, -1, 1))           -- + = leaning right
  local lean = clamp(-rate * speed / 9.81 * M.LEAN, -M.LEAN_MOST, M.LEAN_MOST)
  local rolling = mul(f, about(f) * (M.LEAN_GAIN * (lean + (sea.roll or 0) - roll)
    - M.ROLL_DAMP * (dot(body.w, f) - (sea.rollRate or 0))) * wet)
  local pitch = math.asin(clamp(f.z, -1, 1))               -- + = bow up
  local lift = M.BOW_UP * clamp(speed / M.TOP, 0, 1)
  local pitching = mul(right, about(right) * (M.PITCH_GAIN * (lift + (sea.pitch or 0) - pitch)
    - M.PITCH_DAMP * (dot(body.w, right) - (sea.pitchRate or 0))) * wet)
  now.rate, now.lean, now.jet = rate, lean, -steer
  return F, add(add(yaw, rolling), pitching), now
end

return M
