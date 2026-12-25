-- earthFreightHeli/ground: MadMerick's EF-2 Packhorse on its wheels (docs/HELICOPTER.md, "Ground handling"). From the pilot's
-- controls it works out the wheel brakes, the parking brake, how far the front wheels steer and how hard the rotors
-- pull it along the ground. With assists on, the stick taxis it: forward rolls it forward, back stops it and then rolls
-- it backwards, and letting go stops it and parks it. Pure maths: no game calls.
local M = {}

M.DEAD = 0.1                     -- a stick this close to the middle is let go
M.STILL = 0.3                    -- m/s: slower than this counts as stopped
M.LET_GO_BRAKE = 0.35            -- how hard it brakes with the stick let go
M.TAXI_SPEED = 8                 -- m/s: the rotors stop pulling at this speed (about 30 km/h)
M.STEER_DEG = 35                 -- the front wheels at full pedal
M.STEER_FADE = { 3, 12 }         -- m/s: full steering up to the first, a tenth of it from the second
M.STEER_RATE = 2                 -- full locks a second

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- input = { forward, pedal (-1 to 1), collective, brake (0 to 1) }; state = { onGround, speed (m/s forward), ready
-- (rotors at speed), assisted }. Returns { brake (0 to 1), park, steer (-1 to 1, + = right), taxi (-1 to 1) }.
function M.controls(input, state)
  local out = { brake = clamp(input.brake or 0, 0, 1), park = false, steer = 0, taxi = 0 }
  if not state.onGround then return out end
  local speed, fast = state.speed or 0, math.abs(state.speed or 0)
  local fade = clamp((fast - M.STEER_FADE[1]) / (M.STEER_FADE[2] - M.STEER_FADE[1]), 0, 1)
  out.steer = clamp(input.pedal or 0, -1, 1) * (1 - 0.9 * fade)
  local still = fast < M.STILL
  if not state.ready then
    out.brake, out.park = math.max(out.brake, still and 0 or M.LET_GO_BRAKE), still
    return out
  end
  if out.brake > 0 then out.park = still return out end
  if not state.assisted then return out end
  local stick = clamp(input.forward or 0, -1, 1)
  if (input.collective or 0) > 0 then return out end          -- lifting off: wheels free
  if math.abs(stick) < M.DEAD then
    out.brake, out.park = still and 0 or M.LET_GO_BRAKE, still
  elseif stick * speed < 0 and not still then
    out.brake = math.abs(stick)
  else
    out.taxi = stick * clamp((M.TAXI_SPEED - fast) / 2, 0, 1)
  end
  return out
end

-- The steering (-1 to 1) moved towards where the pedal wants it.
function M.steer(now, want, dt)
  local most = M.STEER_RATE * dt
  return now + clamp(want - now, -most, most)
end

return M
