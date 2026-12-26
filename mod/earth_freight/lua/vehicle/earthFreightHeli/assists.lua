-- earthFreightHeli/assists: the pilot assists of MadMerick's EF-2 Waler (docs/HELICOPTER.md, "Controls, input and
-- stability augmentation"). In Assisted mode the stick sets a lean angle, letting go levels it out, the pedal sets a turn
-- rate and the collective sets a climb rate (centred holds height). Off passes the controls straight to the mixer.
-- Pure maths: no game calls. Angles in radians, rates in rad/s, speeds in m/s.
-- Sign conventions: pitch + = nose up, roll + = right side down, yaw rate + = nose turning right.
local M = {}

-- One-line settings. Starting values; tune them after flying.
M.MAX_PITCH, M.MAX_ROLL = math.rad(25), math.rad(35)   -- lean at full stick
M.MAX_PITCH_RATE, M.MAX_ROLL_RATE = math.rad(20), math.rad(40)
M.MAX_YAW_RATE = math.rad(25)                          -- turn rate at full pedal
M.CLIMB, M.SINK = 8, 6                                 -- m/s at full collective up and down
-- PID gains { P, I, D, output limit }.
M.PITCH_ANGLE = { 2.0, 0, 0, M.MAX_PITCH_RATE }
M.ROLL_ANGLE = { 2.5, 0, 0, M.MAX_ROLL_RATE }
M.PITCH_RATE = { 2.0, 0.5, 0.05, 1 }
M.ROLL_RATE = { 1.5, 0.4, 0.03, 1 }
M.YAW_RATE = { 3.0, 0.8, 0, 1 }
M.CLIMB_RATE = { 0.06, 0.03, 0, 0.4 }
-- On the ground: cyclic limited to this share of full, so holding a key while spooling up cannot tip it over.
M.GROUND_CYCLIC = 0.25
-- Collective lever on the ground with the collective centred: low, so it sits.
M.GROUND_LEVER = 0.1
-- Off mode: how fast the collective keys move the lever, per second at full deflection.
M.LEVER_RATE = 0.5
-- A joystick's throttle used as the collective lever: with assists on, this much either side of the middle holds height;
-- with them off, the lever follows the throttle this fast (per second), so it never jumps.
M.THROTTLE_HOLD, M.THROTTLE_FOLLOW = 0.08, 2

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- A PID loop's memory.
function M.newPid() return { i = 0, last = nil } end

-- One step of a PID loop on error e with gains g = { P, I, D, limit }. The integral stops growing at the limit.
function M.pid(state, g, e, dt)
  local d = (state.last and dt > 0) and (e - state.last) / dt or 0
  state.last = e
  local out = g[1] * e + state.i + g[3] * d
  local limited = clamp(out, -g[4], g[4])
  if out == limited or (out > g[4] and e < 0) or (out < -g[4] and e > 0) then
    state.i = clamp(state.i + g[2] * e * dt, -g[4], g[4])
  end
  return limited
end

function M.new()
  return { mode = 'assisted', lever = M.GROUND_LEVER,
           pitchRate = M.newPid(), rollRate = M.newPid(), yawRate = M.newPid(), climb = M.newPid() }
end

function M.reset(s)
  s.pitchRate, s.rollRate, s.yawRate, s.climb = M.newPid(), M.newPid(), M.newPid(), M.newPid()
end

-- The climb rate (m/s) the collective stick asks for, -1 to 1.
function M.wantClimb(stick)
  stick = clamp(stick, -1, 1)
  return stick >= 0 and stick * M.CLIMB or stick * M.SINK
end

-- What a throttle at place (0 to 1) asks for as a collective stick, -1 to 1: nothing round the middle, full at the ends.
function M.throttleStick(place)
  local x = clamp(place, 0, 1) * 2 - 1
  local past = math.max(0, math.abs(x) - M.THROTTLE_HOLD) / (1 - M.THROTTLE_HOLD)
  return x < 0 and -past or past
end

-- One step. input = { forward, right, pedal, collective } (each -1 to 1, forward = nose down, collective + = up; throttle = a joystick
-- throttle's place, 0 to 1, or nil without one);
-- state = { pitch, roll, pitchRate, rollRate, yawRate, climb (vertical speed), onGround };
-- leverHold = the collective lever (0 to 1) the rotor model says would hold the current weight (feed-forward).
-- Returns cyclicForward, cyclicRight, pedalRight (-1 to 1) and the lever (0 to 1) for the mixer.
function M.step(s, input, state, leverHold, dt)
  local fwd, right, pedal, coll = input.forward or 0, input.right or 0, input.pedal or 0, input.collective or 0
  local throttle = input.throttle
  if s.mode ~= 'assisted' then
    if throttle and coll == 0 then
      local most = M.THROTTLE_FOLLOW * dt
      s.lever = clamp(s.lever + clamp(clamp(throttle, 0, 1) - s.lever, -most, most), 0, 1)
    else
      s.lever = clamp(s.lever + coll * M.LEVER_RATE * dt, 0, 1)
    end
    -- Counter rotation, without commanding a target attitude or climb.
    if s.mode == 'realistic' and not state.onGround then
      fwd = fwd + 0.28 * state.pitchRate
      right = right - 0.24 * state.rollRate
      pedal = pedal - 0.32 * state.yawRate
    end
    return clamp(fwd, -1, 1), clamp(right, -1, 1), clamp(pedal, -1, 1), s.lever
  end
  if throttle and coll == 0 then coll = M.throttleStick(throttle) end    -- the keys win while one is held
  if state.onGround then
    M.reset(s)
    local lever = coll > 0 and clamp(leverHold + coll * M.CLIMB_RATE[4], 0, 1) or M.GROUND_LEVER
    s.lever = lever
    local g = M.GROUND_CYCLIC
    return clamp(fwd, -g, g), clamp(right, -g, g), clamp(pedal, -1, 1), lever
  end
  -- Lean angle to turn rate (outer loop), then turn rate to cyclic (inner loop).
  local wantPitch, wantRoll = -clamp(fwd, -1, 1) * M.MAX_PITCH, clamp(right, -1, 1) * M.MAX_ROLL
  local wantPitchRate = clamp(M.PITCH_ANGLE[1] * (wantPitch - state.pitch), -M.PITCH_ANGLE[4], M.PITCH_ANGLE[4])
  local wantRollRate = clamp(M.ROLL_ANGLE[1] * (wantRoll - state.roll), -M.ROLL_ANGLE[4], M.ROLL_ANGLE[4])
  local cyclicForward = M.pid(s.pitchRate, M.PITCH_RATE, state.pitchRate - wantPitchRate, dt)
  local cyclicRight = M.pid(s.rollRate, M.ROLL_RATE, wantRollRate - state.rollRate, dt)
  local pedalRight = M.pid(s.yawRate, M.YAW_RATE, clamp(pedal, -1, 1) * M.MAX_YAW_RATE - state.yawRate, dt)
  -- Climb rate to collective, around the lever that would hold the weight.
  local lever = clamp(leverHold + M.pid(s.climb, M.CLIMB_RATE, M.wantClimb(coll) - state.climb, dt), 0, 1)
  s.lever = lever
  return cyclicForward, cyclicRight, pedalRight, lever
end

return M
