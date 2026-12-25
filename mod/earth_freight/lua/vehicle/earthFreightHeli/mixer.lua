-- earthFreightHeli/mixer: turns the pilot's four controls into each rotor's collective and disc tilt, for MadMerick's
-- tandem-rotor EF-2 Packhorse (docs/HELICOPTER.md, "Tandem control mixing"). A tandem has no tail rotor:
-- pitch moves thrust between the rotors, roll tilts both discs the same way, yaw tilts them opposite ways.
-- Pure maths: no game calls. Angles out are radians.
local M = {}

-- One-line settings, in degrees (section 8).
M.PITCH_MIN, M.PITCH_MAX = -2, 16       -- collective range at 75% radius
M.DCP_DEG = 4                           -- differential collective at full cyclic forward or back
M.LAT_DEG = 7                           -- both discs sideways at full cyclic left or right
M.YAW_DEG = 6                           -- discs opposite ways at full pedal
-- Speed schedules (m/s, degrees): extra collective on the rear rotor, to beat its front-wake penalty, and both discs
-- tipped forward so the cabin stays near level in cruise.
M.REAR_TRIM = { { 0, 0 }, { 42, 1.5 } }
M.FWD_TILT = { { 11, 0 }, { 42, 4 } }

local rad = math.rad
local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- A value from a two-point schedule, flat beyond its ends.
function M.schedule(points, x)
  local a, b = points[1], points[#points]
  if x <= a[1] then return a[2] end
  if x >= b[1] then return b[2] end
  return a[2] + (b[2] - a[2]) * (x - a[1]) / (b[1] - a[1])
end

-- Collective lever (0 to 1) to blade pitch (rad), and back.
function M.pitchOf(lever) return rad(M.PITCH_MIN + clamp(lever, 0, 1) * (M.PITCH_MAX - M.PITCH_MIN)) end
function M.leverOf(pitch) return (math.deg(pitch) - M.PITCH_MIN) / (M.PITCH_MAX - M.PITCH_MIN) end

-- lever 0 to 1; cyclic forward (+, nose down) and right (+), pedal right (+) -1 to 1; speed = forward airspeed m/s.
-- Returns front and rear rotor commands: { theta, forward tilt, right tilt } (rad).
function M.mix(lever, cyclicForward, cyclicRight, pedalRight, speed)
  local base = M.PITCH_MIN + clamp(lever, 0, 1) * (M.PITCH_MAX - M.PITCH_MIN)
  local p, r, y = clamp(cyclicForward, -1, 1), clamp(cyclicRight, -1, 1), clamp(pedalRight, -1, 1)
  local trim = M.schedule(M.REAR_TRIM, speed or 0)
  local tilt = M.schedule(M.FWD_TILT, speed or 0)
  local front = { theta = rad(base - M.DCP_DEG * p - trim / 2), forward = rad(tilt), right = rad(M.LAT_DEG * r + M.YAW_DEG * y) }
  local rear = { theta = rad(base + M.DCP_DEG * p + trim / 2), forward = rad(tilt), right = rad(M.LAT_DEG * r - M.YAW_DEG * y) }
  return front, rear
end

return M
