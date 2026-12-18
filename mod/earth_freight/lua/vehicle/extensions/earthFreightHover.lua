-- earthFreightHover: the flying truck (MadMerick, 18 Dec). Online, the Heli tab hires MadMerick's Dad Rhino, his cream
-- and black T-Series semi with no wheels (copied from CarKov's dad rhinoflier), instead of the Bell 407. This runs in
-- the truck and flies it like a hovercraft that has to lean to turn:
--
-- - It floats on a soft cushion HOVER_METRES above the ground. Thrust up climbs and Thrust down drops; let go and
--   it holds the height it is at (MadMerick, 18 Dec), never lower than the cushion, so it rises over hills. Gravity is
--   real: the game's own pulls on it, and the lift only ever adds to it, so a knock still drops it for a moment.
-- - The accelerator pushes it along its nose, the brake slows it. Each of the gearbox's 10 gears has its own top
--   speed (GEAR_KPH, up to 500 km/h in 10th (MadMerick, 18 Dec)), and low gears push harder. Reverse backs it up gently, neutral coasts.
--   The T-Series' 10-speed is 5 gears and a Low/High range box: Low 1 to 5 are gears 1 to 5, High 1 to 5 are 6 to 10.
--   With the gearbox on Arcade (automatic), the truck picks its own gear from its speed.
-- - Steering doesn't turn it on the spot: it rolls it up to MAX_BANK (60 degrees at full lock since MadMerick's first flight), and the tipped lift pushes it sideways, which
--   bends its path. The nose swings round to follow the way it's moving. Nearly stopped, steering turns it gently.
-- - The real engine makes the noise. With no wheels nothing holds it back, so a governor in its rev limiter keeps it
--   at the rpm its speed and gear call for.
--
-- Every frame each node gets the same push, so the whole truck moves as one (as CarKov's flyers do). The maths
-- (M.gearFor, M.forward, M.vertical, M.targetRpm and friends) uses no game calls, so it is tested outside the game.
local M = {}

-- One-line settings. Tune these after flying it.
M.G = 9.81
-- Each gear's top speed in km/h, 1st to 10th, and reverse's.
M.GEAR_KPH = { 40, 53, 70, 93, 123, 163, 215, 285, 378, 500 }
M.REVERSE_KPH = 25
-- How hard it can push in 1st and in 10th, m/s² (the gears between fall evenly), and in reverse.
M.FIRST_ACCEL, M.TOP_ACCEL, M.REVERSE_ACCEL = 6, 3.5, 3
-- The push fades out over the last FADE share of a gear's top speed.
M.FADE = 0.08
-- Slowing: the brake (m/s² at full brake), engine braking in gear with the accelerator up, and the air
-- (QUAD_DRAG × speed², LINEAR_DRAG × speed). Sideways, the air slows a slide by SIDE_DRAG of it a second.
M.BRAKE_ACCEL, M.ENGINE_BRAKE = 5, 0.6
M.QUAD_DRAG, M.LINEAR_DRAG, M.SIDE_DRAG = 0.00003, 0.002, 0.6
-- Height: the cushion's height above the ground, how hard it springs and damps (per metre, per m/s), and how far up
-- it reaches. Thrust up and Thrust down push UP_ACCEL and DOWN_ACCEL m/s², slowed by VERTICAL_DRAG (so it climbs at
-- about 7 m/s and drops at about 6). Let go, and it holds its height: HOLD_SPRING per metre off and HOLD_DAMP per m/s,
-- at most HOLD_MAX m/s².
M.HOVER_METRES, M.CUSHION_SPRING, M.CUSHION_DAMP, M.CUSHION_REACH = 1, 30, 5, 3
M.UP_ACCEL, M.DOWN_ACCEL, M.VERTICAL_DRAG = 9, 7, 1.2
M.HOLD_SPRING, M.HOLD_DAMP, M.HOLD_MAX = 2, 2.5, 6
-- Leaning: the most it rolls to turn, and how far its nose dips speeding up or lifts braking, in degrees.
M.MAX_BANK, M.MAX_PITCH = 60, 6
-- Turning on the spot: rad/s at full lock when stopped, fading out by PIVOT_FADE_MPS. Above FOLLOW_MPS the nose
-- follows the way it moves, at FOLLOW_GAIN per radian off.
M.PIVOT_YAW, M.PIVOT_FADE_MPS, M.FOLLOW_MPS, M.FOLLOW_GAIN = 0.8, 12, 4, 1.5
-- How it holds its lean and heading: gain, most turn rate (rad/s), damping, most turning acceleration (rad/s²).
M.TURN_GAIN, M.TURN_SPEED, M.TURN_DAMP, M.TURN_ACCEL = 3, 1.5, 6, 8
-- Lift and push stop when it's tipped further than this (its up pointing less than UPRIGHT up): it falls and crashes.
M.UPRIGHT = 0.3
-- The engine: at a standstill, the accelerator lifts the rpm by up to LOAD share of the range; neutral free revs to
-- NEUTRAL share of the redline. The governor fades the throttle over GOVERNOR_RPM below the rpm wanted.
M.LOAD, M.NEUTRAL, M.REDLINE_SHARE, M.GOVERNOR_RPM = 0.3, 0.6, 0.97, 250
-- Arcade gear changes: up at UPSHIFT of a gear's top speed, down below DOWNSHIFT of the gear below's.
M.UPSHIFT, M.DOWNSHIFT = 0.92, 0.7

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- Gear g's top speed in m/s (g < 0 is reverse); nil for neutral or a gear the list lacks.
function M.topSpeed(g)
  if not g or g == 0 then return nil end
  if g < 0 then return M.REVERSE_KPH / 3.6 end
  local kph = M.GEAR_KPH[g]
  return kph and kph / 3.6 or nil
end

-- How hard gear g can push, m/s².
function M.gearAccel(g)
  if not g or g == 0 then return 0 end
  if g < 0 then return M.REVERSE_ACCEL end
  local n = #M.GEAR_KPH
  local share = n > 1 and (clamp(g, 1, n) - 1) / (n - 1) or 0
  return M.FIRST_ACCEL * (M.TOP_ACCEL / M.FIRST_ACCEL) ^ share
end

-- The gear Arcade picks at speed (m/s, forward) from the gear it is in: up near the top of this gear, down when
-- slow enough for the one below.
function M.gearFor(speed, current)
  local n = #M.GEAR_KPH
  local g = clamp(math.floor(tonumber(current) or 1), 1, n)
  speed = math.max(0, speed or 0)
  while g < n and speed >= M.topSpeed(g) * M.UPSHIFT do g = g + 1 end
  while g > 1 and speed < M.topSpeed(g - 1) * M.DOWNSHIFT do g = g - 1 end
  return g
end

-- The gear the flying counts: the gearbox's, and with a range box in High, that plus the gearbox's gears (5th High
-- on a 5-speed with a range box is 10th).
function M.effectiveGear(gearbox, rangeHigh, gearboxGears)
  gearbox = math.floor(tonumber(gearbox) or 0)
  if gearbox > 0 and rangeHigh and (gearboxGears or 0) > 0 then gearbox = gearbox + gearboxGears end
  return math.min(gearbox, #M.GEAR_KPH)
end

-- The push along the nose, m/s² (negative backs it up), for gear g, the speed along the nose (m/s, negative when
-- going backwards) and the accelerator (0 to 1). In reverse, accelerator is how hard it backs up.
function M.forward(g, speed, throttle)
  local top = M.topSpeed(g)
  throttle = clamp(throttle or 0, 0, 1)
  if not top or throttle <= 0 then return 0 end
  local along = g < 0 and -speed or speed
  local fade = clamp((top - along) / (M.FADE * top), 0, 1)
  local push = M.gearAccel(g) * throttle * fade
  return g < 0 and -push or push
end

-- Slowing along its path, m/s², from the brake, engine braking and the air, at speed (m/s, any direction).
function M.drag(speed, brake, inGear, throttle)
  speed = math.abs(speed or 0)
  local d = M.QUAD_DRAG * speed * speed + M.LINEAR_DRAG * speed + M.BRAKE_ACCEL * clamp(brake or 0, 0, 1)
  if inGear and (throttle or 0) <= 0 then d = d + M.ENGINE_BRAKE * math.min(1, speed / 5) end
  return d
end

-- The lift, m/s² up (on top of the game's gravity), at height metres above the ground (nil when it's out of reach),
-- climbing at vz m/s, with Thrust up and Thrust down held by up and down (0 to 1). With neither held, off is how
-- many metres it is below the height it holds (negative when above).
function M.vertical(height, vz, up, down, off)
  vz = vz or 0
  up, down = clamp(up or 0, 0, 1), clamp(down or 0, 0, 1)
  local a
  if up > 0 or down > 0 then
    a = M.G + M.UP_ACCEL * up - M.DOWN_ACCEL * down - M.VERTICAL_DRAG * vz
  else
    a = M.G + clamp(M.HOLD_SPRING * (off or 0) - M.HOLD_DAMP * vz, -M.HOLD_MAX, M.HOLD_MAX)
  end
  if height and height < M.CUSHION_REACH then
    a = a + M.CUSHION_SPRING * math.max(0, M.HOVER_METRES - height)
    if height < M.HOVER_METRES + 0.5 then a = a - M.CUSHION_DAMP * vz end
  end
  return a
end

-- The sideways push from a lean: roll is how far its up points to its right (the sine of the roll, from -1 to 1),
-- and upZ how far it points up. Positive pushes right.
function M.lateral(roll, upZ)
  return M.G * (roll or 0) / math.max(upZ or 1, 0.5)
end

-- The lean wanted, in radians: roll (positive leans right) from the steering, pitch (positive dips the nose) from
-- the push and the brake.
function M.lean(steer, push, brake)
  local roll = math.rad(M.MAX_BANK) * clamp(steer or 0, -1, 1)
  local pitch = math.rad(M.MAX_PITCH) * clamp((push or 0) / M.FIRST_ACCEL - clamp(brake or 0, 0, 1), -1, 1)
  return roll, pitch
end

-- The turn rate wanted about up, rad/s (positive turns left), from the steering (positive is right), the speed
-- across the ground and slip, the angle from the nose to the way it moves (positive when moving left of it).
function M.yawRate(steer, groundSpeed, slip)
  local pivot = -M.PIVOT_YAW * clamp(steer or 0, -1, 1) * math.max(0, 1 - (groundSpeed or 0) / M.PIVOT_FADE_MPS)
  local follow = (groundSpeed or 0) > M.FOLLOW_MPS and M.FOLLOW_GAIN * (slip or 0) or 0
  return pivot + follow
end

-- The rpm the engine is held to: idle and redline in rpm, gear g, speed along the nose (m/s), accelerator.
function M.targetRpm(idle, redline, g, speed, throttle)
  local top = redline * M.REDLINE_SHARE
  if not g or g == 0 then return math.max(idle, redline * M.NEUTRAL) end
  local gearTop = M.topSpeed(g)
  local along = g < 0 and -(speed or 0) or (speed or 0)
  local share = math.max(clamp(along / gearTop, 0, 1), M.LOAD * clamp(throttle or 0, 0, 1))
  return idle * 1.15 + (top - idle * 1.15) * share
end

-- The governor's throttle: full below the wanted rpm less GOVERNOR_RPM, fading to none at it.
function M.governor(rpm, wantRpm, throttle)
  return (throttle or 0) * clamp((wantRpm - rpm) / M.GOVERNOR_RPM, 0, 1)
end

-- Everything below runs only in the game.
local RPM_TO_AV = math.pi / 30
local STEP = 1 / 2000
local on, up, down, gear = false, 0, 0, 1
-- The height it holds (world z), or nil while Thrust up or down is held.
local holdZ
local nodes, lastF, lastU, lastS
local engine, wantAV

-- The Thrust up and Thrust down keys (lua/ge/extensions/core/input/actions/earthFreight.json). Each press and let-go
-- is told to the game, which has the HUD play MadMerick's thrust sounds (flights.lua, rhinoThrust).
local function tellGame(which, held)
  if not (obj and obj.queueGameEngineLua) then return end
  pcall(function()
    obj:queueGameEngineLua(string.format('if earthFreight_core and earthFreight_core.rhinoThrust then '
      .. 'earthFreight_core.rhinoThrust(%q, %s) end', which, held and 'true' or 'false'))
  end)
end
function M.thrustUp(v)
  local was = up > 0
  up = clamp(tonumber(v) or 0, 0, 1)
  if (up > 0) ~= was then tellGame('up', up > 0) end
end
function M.thrustDown(v)
  local was = down > 0
  down = clamp(tonumber(v) or 0, 0, 1)
  if (down > 0) ~= was then tellGame('down', down > 0) end
end

local function nodeList()
  if nodes then return nodes end
  nodes = {}
  if v and v.data and v.data.nodes then
    for _, n in pairs(v.data.nodes) do
      local m = obj.getNodeMass and obj:getNodeMass(n.cid) or 1
      nodes[#nodes + 1] = { cid = n.cid, mass = m }
    end
  end
  return nodes
end

local function mainEngine()
  if engine then return engine end
  local ok, e = pcall(function() return powertrain.getDevice('mainEngine') end)
  if ok and type(e) == 'table' and e.idleAV and e.maxAV then engine = e end
  return engine
end

-- The governor in the engine's rev limiter: the engine's own limiter first, kept on the engine itself
-- (device.earthFreightLimiter), so a reset or a reload of this file never wraps the governor in itself. (Wrapping a
-- wrapper made the governor call itself after the teleport back to the car: a stack overflow that broke the truck.)
local function governed(device, engineAV, throttle, dt)
  local original = device.earthFreightLimiter
  if type(original) == 'function' and original ~= governed then throttle = original(device, engineAV, throttle, dt) end
  if not wantAV then return throttle end
  return M.governor(engineAV / RPM_TO_AV, wantAV / RPM_TO_AV, throttle)
end
M.governed = governed

-- Puts the governor in the engine's rev limiter (again if a reset put the engine's own back).
local function governEngine()
  local e = mainEngine()
  if not e or type(e.applyRevLimiter) ~= 'function' then return end
  if e.applyRevLimiter == governed then return end
  -- The engine's own limiter, never a governor (one left by an earlier copy of this file has the original kept).
  if not e.earthFreightLimiter then e.earthFreightLimiter = e.applyRevLimiter end
  e.applyRevLimiter = governed
end
M.governEngine = governEngine

local function releaseEngine()
  if engine and engine.earthFreightLimiter then
    engine.applyRevLimiter, engine.earthFreightLimiter = engine.earthFreightLimiter, nil
  end
  wantAV = nil
end

function M.start() on = true; governEngine() end
function M.stop() on = false; up, down = 0, 0; releaseEngine() end
function M.onReset() nodes, lastF, lastU, lastS, engine, holdZ = nil, nil, nil, nil, nil, nil end
function M.onExtensionUnloaded() releaseEngine() end

local function input(name) return electrics and electrics.values and tonumber(electrics.values[name]) or 0 end

-- Whether the range box is in High, and how many forward gears the gearbox has; false and nil with no range box.
local function rangeState()
  local ok, high, gears = pcall(function()
    local boxes = powertrain.getDevicesByType('rangeBox')
    local box = boxes and boxes[1]
    if not box then return false, nil end
    local gearbox = powertrain.getDevice('gearbox')
    return box.mode == 'high', gearbox and gearbox.maxGearIndex or nil
  end)
  if not ok then return false, nil end
  return high, gears
end

-- How high its lowest node is above the ground, or nil with nothing below within 50 m.
local function heightAboveGround(pos, lowest)
  local ok, d = pcall(function() return obj:castRayStatic(pos, vec3(0, 0, -1), 50) end)
  if not ok or type(d) ~= 'number' or d >= 50 then return nil end
  return d + lowest
end

function M.updateGFX(dt)
  if not on or not dt or dt <= 0 or dt > 0.2 then return end
  local pos, vel = obj:getPosition(), obj:getVelocity()
  local f, u = obj:getDirectionVector(), obj:getDirectionVectorUp()
  if not pos or not vel or not f or not u then return end
  f, u = f:normalized(), u:normalized()
  local s = f:cross(u)
  local zUp = vec3(0, 0, 1)
  -- Its heading across the ground, and right of it.
  local h = vec3(f.x, f.y, 0)
  if h:length() < 0.1 then h = vec3(-u.x, -u.y, 0) end
  h = h:normalized()
  local r = h:cross(zUp)

  -- The player's controls.
  local throttle, brake, steer = input('throttle_input'), input('brake_input'), input('steering_input')
  local arcade = controller and controller.mainController and controller.mainController.gearboxBehavior == 'arcade'
  local realGear = M.effectiveGear(input('gearIndex'), rangeState())
  if input('gearIndex') < 0 then realGear = -1 end
  local along = vel:dot(h)
  local g = realGear
  if realGear > 0 and arcade then
    gear = M.gearFor(along, gear); g = gear
  elseif realGear > 0 then
    g = realGear
  end
  -- Arcade swaps the pedals in reverse: the brake backs it up.
  local pedal = throttle
  if g < 0 and arcade then pedal, brake = brake, throttle end

  -- Where its nodes are about its middle, and its lowest point.
  local list = nodeList()
  local mid, total, at, lowest = vec3(0, 0, 0), 0, {}, math.huge
  for i, n in ipairs(list) do
    local ok, np = pcall(obj.getNodePosition, obj, n.cid)
    if ok and np then
      at[i] = vec3(np.x, np.y, np.z); mid = mid + at[i] * n.mass; total = total + n.mass
      if np.z < lowest then lowest = np.z end
    end
  end
  if total <= 0 then return end
  mid = mid / total
  -- Node positions come about the truck's own position; were they ever the world's, take that off.
  if math.abs(mid.z) > 20 then lowest = lowest - pos.z end
  lowest = math.min(lowest, 0)

  local upright = u.z >= M.UPRIGHT
  if not upright then holdZ = nil end
  local accel = vec3(0, 0, 0)
  local push = 0
  if upright then
    push = M.forward(g, along, pedal)
    accel = accel + h * push
    -- Sideways from the lean, and the air against a slide.
    accel = accel + r * (M.lateral(u:dot(r), u.z) - M.SIDE_DRAG * vel:dot(r))
    local height = heightAboveGround(pos, lowest)
    if up > 0 or down > 0 then
      holdZ = nil
    else
      holdZ = holdZ or pos.z
      -- Never held below the cushion: over rising ground the held height rises with it.
      if height and height < M.HOVER_METRES then holdZ = math.max(holdZ, pos.z + M.HOVER_METRES - height) end
    end
    accel = accel + zUp * M.vertical(height, vel.z, up, down, holdZ and holdZ - pos.z)
  end
  -- Slowing along its path, never past a stop.
  local flat = vec3(vel.x, vel.y, 0)
  local speed = flat:length()
  if speed > 0.05 then
    local slow = math.min(M.drag(speed, upright and brake or 0, g ~= 0, pedal), speed / dt)
    accel = accel - flat * (slow / speed)
  end

  -- The engine follows the flying: the rpm its gear and speed call for.
  local e = mainEngine()
  if e then
    governEngine()
    local idle, red = e.idleAV / RPM_TO_AV, e.maxAV / RPM_TO_AV
    wantAV = M.targetRpm(idle, red, g, along, pedal) * RPM_TO_AV
  end

  local change = accel * dt
  for i, n in ipairs(list) do
    if at[i] then obj:applyForceVector(n.cid, change * (n.mass / STEP)) end
  end

  -- Leaning and heading: how fast it turns now, from how its axes moved since the last frame.
  local w = vec3(0, 0, 0)
  if lastF then w = (lastF:cross(f) + lastU:cross(u) + lastS:cross(s)) * (0.5 / dt) end
  lastF, lastU, lastS = f, u, s
  local roll, pitch = M.lean(steer, push, brake)
  local wantUp = (zUp + r * math.tan(roll) + h * math.tan(pitch)):normalized()
  local slip = 0
  if speed > 0.5 then
    local dir = flat / speed
    if dir:dot(h) < 0 then dir = -dir end
    slip = math.atan2(h:cross(dir).z, h:dot(dir))
  end
  local wantW = u:cross(wantUp) * M.TURN_GAIN + zUp * M.yawRate(steer, speed, slip)
  local l = wantW:length()
  if l > M.TURN_SPEED then wantW = wantW * (M.TURN_SPEED / l) end
  local alpha = (wantW - w) * M.TURN_DAMP
  local a = alpha:length()
  if a > M.TURN_ACCEL then alpha = alpha * (M.TURN_ACCEL / a) end
  local dw = alpha * dt
  -- Each node's push is the turn about the middle, so together they turn it without shoving it anywhere.
  for i, n in ipairs(list) do
    if at[i] then obj:applyForceVector(n.cid, dw:cross(at[i] - mid) * (n.mass / STEP)) end
  end
end

return M
