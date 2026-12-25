-- earthFreightHeli/rotor: one rotor of MadMerick's EF-2 Packhorse as a disc, by blade-element and momentum theory
-- (docs/HELICOPTER.md, "Flight model: rotor physics"). From blade pitch, rotor speed, the air through the disc and the
-- height above the ground it gives thrust, rotor drag, blowback and power. Translational lift, ground effect, the climb
-- penalty, vortex ring state and autorotation all come out of the same few equations. Pure maths: no game calls, so
-- tests/test_heli_rotor.lua flies it with plain numbers. SI units throughout: metres, seconds, newtons, radians.
local M = {}

-- One-line settings (section 3 and 7 of the design document). Tune these after flying.
M.RADIUS, M.BLADES, M.CHORD = 8.0, 3, 0.65
M.OMEGA = 240 * math.pi / 30           -- 240 rpm at 100%
M.LIFT_SLOPE, M.CD0 = 5.7, 0.010       -- per radian; blade profile drag
M.INDUCED_K, M.OVERLAP_K = 1.15, 1.08  -- uneven inflow; the two discs sharing air
M.CT_SIGMA_MAX = 0.14                  -- blade stall: thrust stops rising past this
M.RHO0 = 1.225                         -- sea-level air, kg/m3
-- Retreating blade stall: the thrust limit falls from CT_SIGMA_MAX at STALL_MU_START to STALL_CT_SIGMA_END at STALL_MU_END.
M.STALL_MU_START, M.STALL_MU_END, M.STALL_CT_SIGMA_END = 0.38, 0.45, 0.08
-- Vortex ring state: descending between VRS_LOW and VRS_HIGH times the hover inflow, slower sideways than VRS_SIDE of it.
M.VRS_LOW, M.VRS_HIGH, M.VRS_SIDE = 0.3, 1.5, 0.6
M.ITERATIONS = 24

local pi = math.pi
local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

function M.area() return pi * M.RADIUS * M.RADIUS end
function M.solidity() return M.BLADES * M.CHORD / (pi * M.RADIUS) end

-- Air density at z metres above sea level (the standard atmosphere).
function M.density(z)
  z = clamp(tonumber(z) or 0, -500, 11000)
  return M.RHO0 * (1 - 2.2558e-5 * z) ^ 4.2559
end

-- Ground effect: how much of the free-air inflow is left at height h above the ground (Cheeseman and Bennett), fading
-- with forward speed (the cushion blows away). 1 from two radii up, or with no ground found.
function M.groundFactor(h, side, vh)
  if not h or h >= 2 * M.RADIUS then return 1 end
  h = math.max(h, M.RADIUS / 2)
  local fade = 1 / (1 + (side / math.max(vh, 0.1)) ^ 2)
  return 1 - (M.RADIUS / (4 * h)) ^ 2 * fade
end

-- Induced velocity (m/s, down through the disc) for thrust t at axial speed vc (m/s, positive climbing: air coming down
-- through the disc) and edgewise speed side (m/s). vh = hover inflow for this thrust. Low edgewise speed uses the axial
-- results (climb, vortex ring state by Johnson's curve fit, windmill brake); fast edgewise flight uses Glauert's
-- formula; in between they are blended. Also says whether the rotor is in vortex ring state.
function M.inducedVelocity(t, vc, side, rho)
  local a = M.area()
  local vh = math.sqrt(math.abs(t) / (2 * rho * a))
  if vh < 1e-3 then return 0, vh, false end
  local sign = t >= 0 and 1 or -1
  local x = vc / vh
  -- Axial flight.
  local axial
  if x >= 0 then
    axial = -x / 2 + math.sqrt(x * x / 4 + 1)
  elseif x > -2 then
    -- Johnson's fit through the vortex ring and turbulent wake states, scaled to 1 at x = 0.
    axial = 1 - 0.978 * x - 1.193 * x ^ 2 - 1.494 * x ^ 3 - 0.570 * x ^ 4
  else
    axial = -x / 2 - math.sqrt(x * x / 4 - 1)    -- windmill brake: air flows up through the disc
  end
  -- Edgewise flight (Glauert), solved by a few fixed-point steps.
  local vi = vh
  for _ = 1, 12 do
    local total = math.sqrt(side * side + (vc + vi) ^ 2)
    vi = 0.5 * vi + 0.5 * vh * vh / math.max(total, 0.05 * vh)
  end
  local s = clamp(side / vh, 0, 1)
  local vrs = x < -M.VRS_LOW and x > -M.VRS_HIGH and side < M.VRS_SIDE * vh
  return sign * ((1 - s) * axial * vh + s * vi), vh, vrs
end

-- The thrust limit (CT over solidity) at advance ratio mu: blade stall, then retreating blade stall.
function M.ctSigmaLimit(mu)
  if mu <= M.STALL_MU_START then return M.CT_SIGMA_MAX end
  local f = clamp((mu - M.STALL_MU_START) / (M.STALL_MU_END - M.STALL_MU_START), 0, 1)
  return M.CT_SIGMA_MAX + (M.STALL_CT_SIGMA_END - M.CT_SIGMA_MAX) * f
end

-- The rotor in one step. theta = collective at 75% radius (rad); vc = air speed along the shaft, positive when the air
-- comes down through the disc (climbing); side = air speed across the disc; h = height above the ground along the shaft
-- (nil = none found); rho = air density; omega = rotor speed (rad/s); extraInflow = induced velocity added from another
-- rotor's wake (m/s). Returns a table: thrust, inflow (vi), power, hForce, blowback (rad), vrs, stalled.
function M.step(theta, vc, side, h, rho, omega, extraInflow)
  rho, omega = rho or M.RHO0, omega or M.OMEGA
  side = math.abs(side or 0)
  local a, sigma, r = M.area(), M.solidity(), M.RADIUS
  local tip = omega * r
  if tip < 1 then return { thrust = 0, vi = 0, power = 0, hForce = 0, blowback = 0, vrs = false, stalled = false } end
  local q = rho * a * tip * tip
  local mu, muz = side / tip, (vc or 0) / tip
  local limit = M.ctSigmaLimit(mu) * sigma
  local ct, vi, vh, vrs = 0, 0, 0, false
  -- Thrust needs the inflow and the inflow needs the thrust: iterate, damped, from a hover-like guess.
  local t = sigma * M.LIFT_SLOPE / 2 * theta / 3 * q * 0.5
  for _ = 1, M.ITERATIONS do
    local v, vhNow, inVrs = M.inducedVelocity(t, vc or 0, side, rho)
    v = v * M.groundFactor(h, side, vhNow) + (extraInflow or 0)
    local lambda = muz + v / tip
    local newCt = sigma * M.LIFT_SLOPE / 2 * (theta * (1 / 3 + mu * mu / 2) - lambda / 2)
    newCt = clamp(newCt, -limit, limit)
    t = 0.5 * t + 0.5 * newCt * q
    ct, vi, vh, vrs = t / q, v, vhNow, inVrs
  end
  local stalled = math.abs(ct) >= limit * 0.999
  local lambda = muz + vi / tip
  local cq = M.INDUCED_K * M.OVERLAP_K * ct * (vi / tip) + ct * muz + sigma * M.CD0 / 8 * (1 + 4.65 * mu * mu)
  local blowback = mu * (8 / 3 * theta - 2 * lambda) / (1 + 1.5 * mu * mu)
  return {
    thrust = ct * q, vi = vi, vh = vh, power = cq * q * tip, hForce = sigma * M.CD0 / 4 * mu * q,
    blowback = blowback, vrs = vrs, stalled = stalled, ct = ct,
  }
end

-- The collective (rad) that gives thrust t, worked backwards from the same equations (the height loop's feed-forward).
function M.collectiveFor(t, vc, side, h, rho, omega)
  rho, omega = rho or M.RHO0, omega or M.OMEGA
  side = math.abs(side or 0)
  local a, sigma = M.area(), M.solidity()
  local tip = omega * M.RADIUS
  local q = rho * a * tip * tip
  local mu = side / tip
  local ct = clamp(t / q, -M.ctSigmaLimit(mu) * sigma, M.ctSigmaLimit(mu) * sigma)
  local v, vh = M.inducedVelocity(ct * q, vc or 0, side, rho)
  v = v * M.groundFactor(h, side, vh)
  local lambda = (vc or 0) / tip + v / tip
  return (2 * ct / (sigma * M.LIFT_SLOPE) + lambda / 2) / (1 / 3 + mu * mu / 2)
end

return M
