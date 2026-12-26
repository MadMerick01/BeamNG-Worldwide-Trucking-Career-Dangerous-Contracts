-- earthFreightPlane/sound: how loud and how high each of the EF-3 Jahash's sounds plays, and its propeller's angle.
-- Pure maths: efPlaneFlight.lua does the playing. prop, stall, wind, flap_motor and the wheels' sounds are made by tools/make_jahash_sounds.py; the turbine and
-- its starter are the Waler's.
local M = {}

M.PROP_RPM = 2000                -- the propeller's speed in prop.ogg. Must match tools/make_jahash_sounds.py
M.BLUR_RPM = 500                 -- the blades give way to the blur from here
M.STARTER_OUT = 1.2              -- seconds the starter takes to fade once the engine runs
M.WIND_SPEED = 270               -- km/h at which the wind is at its loudest
M.ROLL_SPEED = 120               -- km/h at which the wheels rumble loudest
M.SPUN = 0.8                    -- seconds a tyre keeps spinning in the air
M.CREAKS = 0.45                  -- the legs groan from a landing this hard (ground.lua's touch, 0 to 1)
M.WAILS = math.rad(12.5)         -- the stall horn sounds from this angle between the wing and the air
M.PATHS = {
  prop = '/vehicles/ef_jahash/sounds/prop.ogg', stall = '/vehicles/ef_jahash/sounds/stall.ogg',
  wind = '/vehicles/ef_jahash/sounds/wind.ogg', flap_motor = '/vehicles/ef_jahash/sounds/flap_motor.ogg',
  wheels = '/vehicles/ef_jahash/sounds/wheels.ogg', tyre_chirp = '/vehicles/ef_jahash/sounds/tyre_chirp.ogg',
  gear_thump = '/vehicles/ef_jahash/sounds/gear_thump.ogg', gear_creak = '/vehicles/ef_jahash/sounds/gear_creak.ogg',
  turbine = '/vehicles/ef_packhorse/sounds/turbine.ogg', starter = '/vehicles/ef_packhorse/sounds/starter.ogg',
  engine_start = '/vehicles/ef_packhorse/sounds/engine_start.ogg',
  blade_hit = '/vehicles/ef_packhorse/sounds/blade_hit.ogg', blade_break = '/vehicles/ef_packhorse/sounds/blade_break.ogg',
  glass_break = '/vehicles/ef_packhorse/sounds/glass_break.ogg',
  hatch_motor = '/vehicles/ef_packhorse/sounds/ramp_motor.ogg', hatch_latch = '/vehicles/ef_packhorse/sounds/ramp_latch.ogg',
}
M.LOOPS = { 'prop', 'turbine', 'starter', 'stall', 'hatch_motor', 'wind', 'flap_motor', 'wheels' }

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end
local function set(out, name, volume, pitch)
  out[name] = out[name] or {}
  out[name][1], out[name][2] = volume, pitch
end

function M.turn(angle, rpm, dt) return (angle + rpm * 6 * dt) % 360 end

function M.fadeStarter(now, starting, dt) return starting and 1 or math.max(0, now - dt / M.STARTER_OUT) end

-- Fills out with { volume, pitch } for each loop. share = engine power, 0 to 1; ng = how fast the engine turns, 0 to 1.
function M.levels(out, rpm, share, ng, starter, stalling, hatch)
  local turn = clamp(rpm / M.PROP_RPM, 0, 1.2)
  set(out, 'prop', turn < 0.02 and 0 or (0.25 + 0.6 * clamp(share, 0, 1)) * turn, clamp(turn, 0.15, 1.3))
  set(out, 'turbine', clamp(ng, 0, 1) ^ 0.8 * 0.35, 0.35 + 0.8 * clamp(ng, 0, 1))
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
