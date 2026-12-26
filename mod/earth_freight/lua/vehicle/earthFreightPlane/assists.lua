-- earthFreightPlane/assists: help with flying the EF-3 Jahash (docs/PLANE.md, "Assist loops"). With assists on the stick
-- asks for a bank and a climb: let go and it flies level by itself, works the rudder and will not stall. Off, the stick
-- moves the surfaces and the trim shifts the elevator. Pure maths: no game calls. Radians and SI units.
local M = {}

M.BANK, M.CLIMB = math.rad(50), math.rad(14)      -- what full stick asks for
M.BANK_RATE = math.rad(90)       -- how fast the asked-for bank moves
M.ALPHA_MOST = math.rad(11.5)    -- stall protection: the steepest the wing may meet the air
M.FLARE = 3                      -- metres: below this the stall protection lets go, so the nose can come up to land
M.BLEND = 0.8                    -- seconds from the runway's straight controls to the assists, and back
M.FULL_SPEED, M.BOOST = 45, 2    -- the surfaces move less above this speed (m/s), at most this much more below it
M.TAIL = math.rad(9)            -- on the runway the nose is held below about this, as the tail strikes at 14 degrees
M.RUN_YAW = 0.5                  -- on the runway: how much rudder answers each rad/s of swing

-- How hard each surface answers: to being off the mark, to the rate it is turning at, and to being off it for a while.
M.PITCH, M.PITCH_RATE, M.PITCH_SUM, M.LEAD = 4, 1.2, 1, 1.2
M.ROLL, M.ROLL_RATE, M.ROLL_SUM = 0.9, 0.12, 0.1
M.LEAN_NEAR = math.rad(4)        -- the wings' slow correction works only this close to the bank asked for

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

function M.new() return { on = true, trim = 0, sum = 0, lean = 0, bank = 0, lead = nil, air = 0, elevator = 0 } end

-- Turns the help on or off without a jump: the trim takes over the elevator as it stands.
function M.toggle(s, stick)
  s.on = not s.on
  if not s.on then s.trim = clamp(s.elevator - (stick or 0), -0.6, 0.6) end
  s.sum, s.lean, s.lead = 0, 0, nil
end

-- pitch, roll, yaw = the stick and pedals (-1 to 1; pitch + = back, roll and yaw + = right). a = { speed, alpha, beta, bank,
-- nose, climb (the flight path's angle), p, q, r, onGround, height (of the wheels, or nil) }.
-- Returns elevator, aileron, rudder (-1 to 1; + = nose up, right wing down, nose right).
function M.step(s, pitch, roll, yaw, a, dt)
  s.air = clamp(s.air + (a.onGround and -dt or dt) / M.BLEND, 0, 1)
  if not s.on then
    if s.realistic and not a.onGround then
      -- Rate feedback only. No angle-of-attack limiter or auto-trim.
      pitch = pitch - 0.35*a.q
      roll = roll - 0.22*a.p
      yaw = yaw - 0.30*a.r
    end
    s.elevator = clamp(pitch + s.trim, -1, 1)
    return s.elevator, clamp(roll, -1, 1), clamp(yaw, -1, 1)
  end
  local bite = math.min(M.BOOST, (M.FULL_SPEED / math.max(10, a.speed)) ^ 2)
  -- The nose: the climb asked for, plus how far the nose has to stand above the flight path, which changes slowly.
  local above = a.nose - a.climb
  s.lead = s.lead and s.lead + (above - s.lead) * math.min(1, dt / M.LEAD) or above
  local err = pitch * M.CLIMB + s.lead - a.nose
  local free = a.height and a.height < M.FLARE
  if not free then err = math.min(err, (M.ALPHA_MOST - a.alpha) * 1.5) end
  local raw = M.PITCH * err - M.PITCH_RATE * a.q
  if s.air < 1 then s.sum = s.sum * math.max(0, 1 - 3 * dt)
  elseif math.abs((raw + s.sum) * bite) < 1 or err * s.sum < 0 then s.sum = clamp(s.sum + M.PITCH_SUM * err * dt, -1.5, 1.5) end
  local ele = (raw + s.sum) * bite
  s.bank = s.bank + clamp(roll * M.BANK - s.bank, -M.BANK_RATE * dt, M.BANK_RATE * dt)
  local off = s.bank - a.bank
  if s.air < 1 then s.lean = 0
  elseif math.abs(off) < M.LEAN_NEAR then s.lean = clamp(s.lean + M.ROLL_SUM * off * dt, -0.15, 0.15) end  -- against the propeller's steady pull
  local ail = (M.ROLL * off - M.ROLL_RATE * a.p + s.lean) * bite
  local turn = 9.81 / math.max(20, a.speed) * math.sin(a.bank)
  local rud = (0.6 * a.beta - 0.4 * (a.r - turn)) * bite * (1 - math.abs(yaw)) + yaw
  -- On the runway the controls go straight through, with a little rudder against a swing.
  local g = 1 - s.air
  if g > 0 then
    if a.onGround then s.bank = a.bank end
    local up = pitch - math.max(0, 4 * (a.nose - M.TAIL) + 1.5 * a.q)
    ele, ail = ele * s.air + (pitch > 0 and up or pitch) * g, ail * s.air + roll * g
    rud = rud * s.air + (yaw - M.RUN_YAW * a.r * (1 - math.abs(yaw))) * g
  end
  s.elevator = clamp(ele, -1, 1)
  return s.elevator, clamp(ail, -1, 1), clamp(rud, -1, 1)
end

return M
