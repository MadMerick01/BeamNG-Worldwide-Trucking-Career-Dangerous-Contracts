-- earthFreightRocket/flight: how MadMerick's EF-4 test rocket flies (docs/ROCKET.md). Engines, thin air, steering, and an
-- autopilot that holds still, falls belly first and lands on its engines. Pure maths: no game calls. SI units; the world's z is up.
local heli = require('earthFreightHeli/flight')      -- the vector and rigid body maths are the Waler's
local V = heli.vec
local v, add, sub, mul, dot, cross, len, unit = V.v, V.add, V.sub, V.mul, V.dot, V.cross, V.len, V.unit
local M = { vec = V, massProperties = heli.massProperties, rigidPush = heli.rigidPush }

-- One-line settings. Starting values; tune them after flying.
M.THRUST = 1.2e6                 -- newtons, all seven engines: four times its weight
M.SPOOL = 0.35                   -- seconds the engines take to follow the throttle
M.BURN_SECONDS = 420             -- a full tank lasts this long at full power
M.REFILL_SECONDS = 20            -- standing with its engines off, a test rocket fills itself
M.CEILING = 390000               -- metres: the engines cut when it would coast higher. The Earth looks wrong from above this
M.R, M.G = 6371000, 9.81
M.RHO, M.AIR_SCALE = 1.225, 8500 -- air at sea level (kg/m3), and the metres over which it thins by 2.7
M.DRAG_LONG, M.DRAG_SIDE = 9, 125        -- drag area (m2) nose first or tail first, and belly first
-- Assisted: let go below HOLD_BELOW and it stays where it is; let go higher and it coasts. It comes back belly first, turns
-- upright, brakes at BRAKE and stops HOVER metres up. Hold down to set it on the ground.
M.HOLD_BELOW, M.HOVER, M.BRAKE = 2000, 40, 11
M.CLIMB_LOW, M.CLIMB_MORE = 6, 0.4       -- going up by hand (m/s), and more for each metre of height: gentle off the ground
M.SINK_SHARE, M.SINK_LEAST, M.SINK_MOST = 0.3, 1.0, 14   -- going down by hand near the ground: metres a second for each metre of height
M.BELLY_FROM, M.BELLY_SPEED, M.UPRIGHT = 5000, 60, 2200  -- belly first from this high and this fast, until this height
M.AIR_BRAKES = 12000             -- above this the air is left to do the braking, however fast it falls
M.TILT, M.TILT_SPACE = math.rad(20), math.rad(80)
M.DRIFT, M.DRIFT_TILT = 0.05, math.rad(14)               -- lean (rad) against each m/s of drift, and the most of it
M.TURN, M.TURN_GAIN, M.TURN_HOLD, M.YAW = 0.35, 1.4, 3, 0.6      -- the fastest it swings (rad/s), and how firmly
M.MANUAL_TURN, M.LEVER = 0.45, 0.5
M.GLOW_FLUX = { 2.5e5, 2.5e6 }   -- half the air's density times speed cubed (W/m2) at which the belly glows, and glows bright

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

function M.gravity(z) local k = M.R / (M.R + math.max(0, z)); return M.G * k * k end
-- How high it coasts from height z with this climb (m/s), gravity easing as it goes.
function M.coast(z, climb)
  local from = M.R + math.max(0, z)
  return 1 / (1 / from - math.max(0, climb) ^ 2 / (2 * M.G * M.R * M.R)) - M.R
end
function M.air(z) return M.RHO * math.exp(-math.max(-500, z) / M.AIR_SCALE) end

-- Its engines off on the ground. mode: 'assisted' or 'simulation'.
function M.new()
  return { on = false, power = 0, fuel = 1, mode = 'assisted', lever = 0, belly = false, returning = false, heading = nil, ground = nil, most = 0 }
end

-- The most it may fall at, height metres above the ground, and still stop at HOVER.
function M.safeFall(height) return math.sqrt(2 * M.BRAKE * math.max(0, height - M.HOVER)) end

-- The turn (N m) that brings its front to wantF and its top to wantU, or that turns it at spin when that is given.
local function steer(b, wantF, wantU, spin, gain)
  local s, turn = cross(b.f, b.u), spin
  if not turn then
    local e = add(add(cross(b.u, wantU), cross(b.f, wantF)), cross(s, cross(wantF, wantU)))
    turn = mul(e, 0.5 * M.TURN_GAIN)
    -- Turned right round, the pull above fades away. The turn it needs is then about the line halfway between is and wanted.
    if dot(b.u, wantU) + dot(b.f, wantF) + dot(s, cross(wantF, wantU)) < 0 and len(turn) < M.TURN then
      local x, y = add(b.u, wantU), add(b.f, wantF)
      turn = mul(len(turn) > 0.05 and unit(turn) or unit(len(x) > len(y) and x or y), M.TURN)
    end
    local fast = len(turn)
    if fast > M.TURN then turn = mul(turn, M.TURN / fast) end
  end
  return heli.imul(b.I, mul(sub(turn, b.w), gain or M.TURN_HOLD))
end

-- The vertical speed Assisted wants (m/s), or nil to coast with the engines off.
local function wanted(s, up, height, climb, g)
  if up > 0.05 then
    s.returning = false
    s.hold = nil
    return (M.CLIMB_LOW + M.CLIMB_MORE * height) * up      -- soon more than all the power there is
  end
  if up < -0.05 and height < M.HOLD_BELOW and climb < 30 then
    s.returning, s.hold = false, nil
    return -clamp(height * M.SINK_SHARE, M.SINK_LEAST, math.min(M.SINK_MOST, 1 + M.safeFall(height + M.HOVER)))
  end
  local top = height + (climb > 0 and climb * climb / (2 * g) or 0)
  if top > M.HOLD_BELOW then s.returning = true end
  if not s.returning then
    if climb < -20 then return -M.safeFall(height) end
    if climb > 4 and not s.hold then return nil end       -- it coasts to a stop first
    s.hold = s.hold or math.max(height, 6)
    return clamp((s.hold - height) * 0.5, -6, 6)
  end
  s.hold = nil
  local safe = M.safeFall(height)
  if climb < 0 and -climb >= safe - 2 then
    if height < M.HOVER * 1.5 and climb > -3 then s.returning, s.hold = false, M.HOVER end
    return -safe
  end
  return nil
end

-- One frame. stick: up (-1 to 1), forward, right, yaw (-1 to 1 each), lever (0 to 1 from a throttle axis, or nil).
-- body: vel, w (turning), f, u (its front and top), total, I, z (height above the sea), height (its feet above the ground),
-- onGround. Returns the force (N, without gravity) and turn (N m) about its middle, and readings.
function M.update(s, stick, body, dt)
  local g, rho = M.gravity(body.z), M.air(body.z)
  local vel, u, f = body.vel, body.u, body.f
  local speed, climb = len(vel), vel.z
  local level = v(f.x, f.y, 0)
  if len(level) > 0.5 and not s.belly then level = unit(level); s.heading = s.heading or level end
  s.heading = s.heading or v(0, -1, 0)
  local assisted = s.mode == 'assisted'
  local wantF, wantU, spin, throttle
  local tooHigh = M.coast(body.z, climb + s.power * M.THRUST / body.total * M.SPOOL) > M.CEILING

  if assisted then
    s.heading = unit(add(s.heading, mul(cross(v(0, 0, -1), s.heading), stick.yaw * M.YAW * dt)))
    local ahead, right = s.heading, cross(s.heading, v(0, 0, 1))
    local aim = wanted(s, stick.up, body.height, climb, g)
    if stick.up > 0.05 and tooHigh then aim = nil end
    -- Belly first while it falls through the air fast and high.
    local brakes = body.height > M.AIR_BRAKES or -climb < math.sqrt(2 * 22 * math.max(1, body.height - 150))
    if s.belly then s.belly = s.returning and body.height > M.UPRIGHT and brakes and climb < 0
    else s.belly = s.returning and body.height > M.BELLY_FROM and climb < -M.BELLY_SPEED and brakes end
    if s.belly then
      aim = nil
      local lean = add(mul(ahead, -stick.forward * 0.35), mul(right, stick.right * 0.35))   -- the stick slides it a little
      wantF = unit(add(v(0, 0, 1), lean)); wantU = unit(sub(mul(ahead, -1), mul(wantF, dot(mul(ahead, -1), wantF))))
    else
      local tilt = rho < 0.02 and M.TILT_SPACE or M.TILT
      local lean = add(mul(ahead, stick.forward * tilt), mul(right, stick.right * tilt))
      if math.abs(stick.forward) + math.abs(stick.right) < 0.05 and body.height < 20000 and (stick.up <= 0.05 or body.height < 500) then
        local drift = mul(v(vel.x, vel.y, 0), -M.DRIFT)
        local much = len(drift)
        lean = much > M.DRIFT_TILT and mul(drift, M.DRIFT_TILT / much) or drift
      end
      local a = len(lean)
      wantU = a > 1e-6 and add(mul(v(0, 0, 1), math.cos(a)), mul(lean, math.sin(a) / a)) or v(0, 0, 1)
      wantF = unit(sub(ahead, mul(wantU, dot(ahead, wantU))))
    end
    if aim and not (body.onGround and stick.up <= 0.05) then
      local need = body.total * (g + (aim - climb) * 1.6 - (aim < -20 and climb < -20 and -M.BRAKE or 0)) - 0.5 * rho * M.DRAG_LONG * speed * -math.min(0, climb)
      throttle = u.z > 0.5 and clamp(need / (M.THRUST * u.z), 0, 1) or stick.up > 0.05 and stick.up or 0
    else throttle = 0 end
    s.lever = throttle
  else
    s.belly, s.returning, s.hold, s.heading = false, false, nil, nil
    s.lever = stick.lever or clamp(s.lever + stick.up * M.LEVER * dt, 0, 1)
    throttle = (tooHigh or body.z > M.CEILING) and u.z > 0 and 0 or s.lever       -- pointing down, they still bring it home
    local right = cross(f, u)
    spin = add(add(mul(right, -stick.forward * M.MANUAL_TURN), mul(f, stick.right * M.MANUAL_TURN)), mul(u, -stick.yaw * M.MANUAL_TURN))
  end

  if not s.on or s.fuel <= 0 then throttle = 0 end
  s.power = throttle + (s.power - throttle) * math.exp(-dt / M.SPOOL)
  if throttle == 0 and s.power < 0.01 then s.power = 0 end
  s.fuel = math.max(0, s.fuel - s.power * dt / M.BURN_SECONDS)
  if body.onGround and not s.on and s.power == 0 then s.fuel = math.min(1, s.fuel + dt / M.REFILL_SECONDS) end

  local F = mul(u, M.THRUST * s.power)
  -- The air's push, along and across it. Never more than would stop it within the frame.
  local along = dot(vel, u)
  local across = sub(vel, mul(u, along))
  local q = -0.5 * rho * speed
  local air = add(mul(u, q * M.DRAG_LONG * along), mul(across, q * M.DRAG_SIDE))
  local hardest = 0.3 * body.total * speed / dt
  if len(air) > hardest then air = mul(air, hardest / len(air)) end
  F = add(F, air)

  -- Standing, its legs hold it: steering starts once the engines carry it.
  local carried = not body.onGround or s.power * M.THRUST > 0.9 * body.total * g
  local T = v(0, 0, 0)
  if carried then T = steer(body, wantF, wantU, spin) end
  s.most = math.max(s.most, body.z)
  local flux = 0.5 * rho * speed ^ 3
  return F, T, {
    power = s.power, fuel = s.fuel, lever = s.lever, belly = s.belly, returning = s.returning, air = len(air) / body.total,
    glow = flux > M.GLOW_FLUX[2] and 2 or flux > M.GLOW_FLUX[1] and 1 or 0, speed = speed, climb = climb, flux = flux,
  }
end

return M
