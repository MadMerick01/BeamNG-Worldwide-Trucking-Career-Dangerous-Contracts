-- earthFreightPlane/ground: the EF-3 Jahash on its wheels (docs/PLANE.md, "Landing gear and ground handling"): the brakes,
-- the parking brake, reverse thrust and how far the nose wheel steers. Pure maths: no game calls.
local M = {}

M.STILL = 0.4                    -- m/s: slower than this counts as stopped
M.STEER_DEG = 35                 -- the nose wheel at full pedal
-- It is tall on three wheels and tips over a front corner at about 0.6 g. So the faster it rolls the less the pedals steer
-- it: never into a turn of more than TURN_G.
M.TURN_G, M.WHEELBASE = 0.28, 4.86
M.STEER_RATE = 2.5               -- full locks a second
M.HOLD, M.HOLD_SPEED = 0.25, 6   -- with assists on and the power closed it brakes this much below this speed (m/s)
M.BACK_UP = 3                    -- m/s: reverse thrust fades out as it backs up towards this, or it would sit on its tail
M.OPEN = 0.04                    -- the power lever is open from here

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- input = { yaw (-1 to 1), brake (0 to 1), lever (0 to 1), back (0 to 1: the power key held down) }; state = { onGround,
-- speed (m/s forward), running (the engine), assisted }. Returns brake (0 to 1), park, steer (-1 to 1, + = right),
-- reverse (0 to 1).
function M.controls(input, state)
  if not state.onGround then return 0, false, 0, 0 end
  local fast = math.abs(state.speed)
  local most = math.deg(math.atan(M.TURN_G * 9.81 * M.WHEELBASE / math.max(0.01, fast * fast))) / M.STEER_DEG
  local steer = clamp(input.yaw or 0, -1, 1) * math.min(1, most)
  local brake = clamp(input.brake or 0, 0, 1)
  local closed = (input.lever or 0) < M.OPEN or not state.running
  local reverse = closed and state.running and brake == 0 and clamp(input.back or 0, 0, 1) * clamp((state.speed + M.BACK_UP) / 2, 0, 1) or 0
  if closed and reverse == 0 then
    if fast < M.STILL then return brake, true, steer, 0 end
    if (state.assisted or not state.running) and fast < M.HOLD_SPEED then brake = math.max(brake, M.HOLD) end
  end
  return brake, brake > 0 and fast < M.STILL, steer, reverse
end

-- Coming down: which wheels carry weight and how hard each one last met the ground, for the sounds. A wheel counts as
-- having flown once it has hung free for ALOFT seconds, so a bump in the road is not a landing.
M.ALOFT = 0.3                    -- seconds
M.SOFT, M.HARD = 0.3, 3          -- m/s of sinking: the quietest touch and the loudest
M.FADE = 4                       -- m/s each second: how soon the fastest sinking is forgotten, as the legs give before it is felt

-- s = {} to begin with; on = wheel to whether it carries weight; sink = how fast the aircraft comes down (m/s). Returns
-- wheel to 0 with it in the air, or how hard it came down, 0.05 to 1. A wheel first seen on the ground stands at 0.05.
function M.touch(s, on, sink, dt)
  s.sink = math.max(sink, (s.sink or 0) - M.FADE * dt, 0)
  s.free, s.down = s.free or {}, s.down or {}
  for wheel, carries in pairs(on) do
    if not carries then
      s.free[wheel] = (s.free[wheel] or 0) + dt
      if s.free[wheel] >= M.ALOFT or not s.down[wheel] then s.down[wheel] = 0 end
    else
      if s.down[wheel] == nil then s.down[wheel] = 0.05
      elseif s.down[wheel] == 0 then s.down[wheel] = clamp((s.sink - M.SOFT) / (M.HARD - M.SOFT), 0.05, 1) end
      s.free[wheel] = 0
    end
  end
  return s.down
end

-- The steering (-1 to 1) moved towards where the pedals want it.
function M.steer(now, want, dt)
  local most = M.STEER_RATE * dt
  return now + clamp(want - now, -most, most)
end

return M
