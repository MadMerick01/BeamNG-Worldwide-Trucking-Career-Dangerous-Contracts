-- earthFreightPlane/sound: how loud and how high each of the EF-3 Jahash's sounds plays, and its propeller's angle.
-- Pure maths: efPlaneFlight.lua does the playing. prop, prop_power, prop_flat, spool_down, stall, wind, flap_motor and the wheels' sounds are made by tools/make_jahash_sounds.py; the turbine and
-- its starter are the Waler's.
local M = {}

M.PROP_RPM = 2000                -- the propeller's speed in prop.ogg. Must match tools/make_jahash_sounds.py
M.BLUR_RPM = 500                 -- the blades give way to the blur from here
M.BLUR_MID, M.BLUR_FULL = 0.35, 0.75     -- the blur thickens from these shares of full power
M.FALL_SMOOTH = 0.3             -- seconds over which a fall in power is felt for the wind-down sound
M.FALL_LOUDEST = 0.5             -- power falling by this share of full a second plays the wind-down at its loudest
M.STARTER_OUT = 1.2              -- seconds the starter takes to fade once the engine runs
M.WIND_SPEED = 270               -- km/h at which the wind is at its loudest
M.ROLL_SPEED = 120               -- km/h at which the wheels rumble loudest
M.SPUN = 0.8                    -- seconds a tyre keeps spinning in the air
M.CREAKS = 0.45                  -- the legs groan from a landing this hard (ground.lua's touch, 0 to 1)
M.WAILS = math.rad(12.5)         -- the stall horn sounds from this angle between the wing and the air
M.PATHS = {
  prop = '/vehicles/ef_jahash/sounds/prop.ogg', prop_power = '/vehicles/ef_jahash/sounds/prop_power.ogg',
  prop_flat = '/vehicles/ef_jahash/sounds/prop_flat.ogg', spool_down = '/vehicles/ef_jahash/sounds/spool_down.ogg', stall = '/vehicles/ef_jahash/sounds/stall.ogg',
  wind = '/vehicles/ef_jahash/sounds/wind.ogg', flap_motor = '/vehicles/ef_jahash/sounds/flap_motor.ogg',
  wheels = '/vehicles/ef_jahash/sounds/wheels.ogg', tyre_chirp = '/vehicles/ef_jahash/sounds/tyre_chirp.ogg',
  gear_thump = '/vehicles/ef_jahash/sounds/gear_thump.ogg', gear_creak = '/vehicles/ef_jahash/sounds/gear_creak.ogg',
  turbine = '/vehicles/ef_packhorse/sounds/turbine.ogg', starter = '/vehicles/ef_packhorse/sounds/starter.ogg',
  engine_start = '/vehicles/ef_packhorse/sounds/engine_start.ogg',
  blade_hit = '/vehicles/ef_packhorse/sounds/blade_hit.ogg', blade_break = '/vehicles/ef_packhorse/sounds/blade_break.ogg',
  glass_break = '/vehicles/ef_packhorse/sounds/glass_break.ogg',
  hatch_motor = '/vehicles/ef_packhorse/sounds/ramp_motor.ogg', hatch_latch = '/vehicles/ef_packhorse/sounds/ramp_latch.ogg',
}
M.LOOPS = { 'prop', 'prop_power', 'prop_flat', 'spool_down', 'turbine', 'starter', 'stall', 'hatch_motor', 'wind', 'flap_motor', 'wheels' }

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end
local function set(out, name, volume, pitch)
  out[name] = out[name] or {}
  out[name][1], out[name][2] = volume, pitch
end

function M.turn(angle, rpm, dt) return (angle + rpm * 6 * dt) % 360 end

function M.fadeStarter(now, starting, dt) return starting and 1 or math.max(0, now - dt / M.STARTER_OUT) end

-- 0 below lo, 1 above hi, smooth between.
local function ease(x, lo, hi)
  local k = clamp((x - lo) / (hi - lo), 0, 1)
  return k * k * (3 - 2 * k)
end

-- How fast the power is falling, as a share of full a second, smoothed: was = this a frame ago, before and now = the power
-- a frame ago and now. Rising power counts as none.
function M.falling(was, before, now, dt)
  if dt <= 0 then return was end
  return was + (math.max(0, (before - now) / dt) - was) * math.min(1, dt / M.FALL_SMOOTH)
end

-- The turbine's pitch: up to idle while it starts, then much higher with power, so every move of the lever is heard.
function M.whine(ng)
  ng = clamp(ng, 0, 1)
  if ng < 0.6 then return 0.35 + 0.5 * ng / 0.6 end
  return 0.85 + 0.55 * (ng - 0.6) / 0.4
end

-- Fills out with { volume, pitch } for each loop. share = engine power, 0 to 1; ng = how fast the engine turns, 0 to 1;
-- falling = how fast the power is falling (M.falling). The propeller has three layers: the plain buzz all the time, a
-- rasping roar that only comes in towards full power, and a hollow whup at idle that goes by half power. Going down,
-- the turbine also lets out a breath and a whistle.
function M.levels(out, rpm, share, ng, starter, stalling, hatch, falling)
  local turn = clamp(rpm / M.PROP_RPM, 0, 1.2)
  local p = clamp(share, 0, 1)
  local spun = turn < 0.02 and 0 or turn
  set(out, 'prop', (0.2 + 0.35 * p) * spun, clamp(turn * (0.95 + 0.1 * p), 0.15, 1.3))
  set(out, 'prop_power', 0.9 * ease(p, 0.3, 1) ^ 1.3 * ease(turn, 0.5, 0.9), clamp(turn * (0.92 + 0.12 * p), 0.15, 1.3))
  set(out, 'prop_flat', 0.5 * (1 - ease(p, 0.05, 0.5)) * spun, clamp(turn, 0.15, 1.3))
  set(out, 'spool_down', 0.55 * clamp((falling or 0) / M.FALL_LOUDEST, 0, 1) * clamp(ng / 0.6, 0, 1), 0.75 + 0.45 * p)
  set(out, 'turbine', clamp(ng, 0, 1) ^ 0.8 * 0.22 + 0.25 * p, M.whine(ng))
  set(out, 'starter', 0.55 * clamp(starter, 0, 1), 0.6 + 0.5 * clamp(ng / 0.6, 0, 1))
  set(out, 'stall', stalling and 0.6 or 0, 1)
  set(out, 'hatch_motor', hatch and 0.4 or 0, 1.25)
  return out
end

-- And for the wind over the cabin and the flaps' motor. speed in km/h; slip = how far the slip ball is off (degrees):
-- flying sideways is louder.
function M.air(out, speed, slip, flaps)
  local q = clamp(speed / M.WIND_SPEED, 0, 1.2)
  set(out, 'wind', q < 0.12 and 0 or clamp(0.6 * q ^ 2 * (1 + slip / 20), 0, 0.9), 0.7 + 0.45 * q)
  set(out, 'flap_motor', flaps and 0.35 or 0, 1)
  return out
end

-- The wheels rolling. speed over the ground in km/h, 0 in the air.
function M.rolling(out, speed)
  local q = clamp(speed / M.ROLL_SPEED, 0, 1.2)
  set(out, 'wheels', q < 0.03 and 0 or clamp(0.12 + 0.5 * q, 0, 0.65), 0.55 + 0.6 * q)
  return out
end

-- A wheel meeting the ground: how loud the tyre's chirp, the thump and the legs' groan are. hard = 0 to 1 from ground.lua;
-- speed over the ground in km/h, as a slow tyre does not chirp.
-- aloft = seconds it was in the air: after a skip it is still spinning, so it does not chirp either.
function M.landing(hard, speed, aloft)
  return aloft < M.SPUN and 0 or 0.8 * clamp((speed - 30) / 70, 0, 1), 0.12 + 0.88 * clamp(hard, 0, 1),
         hard >= M.CREAKS and clamp(0.3 + 0.7 * hard, 0, 1) or 0
end

return M
