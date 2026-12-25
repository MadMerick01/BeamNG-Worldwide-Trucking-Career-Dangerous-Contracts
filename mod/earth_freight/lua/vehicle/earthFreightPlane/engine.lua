-- earthFreightPlane/engine: the EF-3 Jahash's turbine, its fuel and its constant-speed propeller (docs/PLANE.md,
-- "Engine"). Pure maths: no game calls. SI units. One engine table per aircraft, made by new().
local M = {}

-- One-line settings. Starting values; tune them after flying.
M.MAX_POWER = 500e3              -- W at sea level
M.IDLE_POWER = 12e3              -- W with the lever closed: enough to creep forward
M.IDLE = 0.6                     -- how fast it turns at idle, as a share of full
M.START_SECONDS = 12             -- from the starter to idle
M.LAG = 0.6                      -- seconds it takes to answer a small move of the lever
M.UP, M.DOWN = 0.4, 0.8          -- the most its power can rise or fall in a second, as a share of full
M.RUN_DOWN = 4                   -- seconds a stopped engine takes to lose most of its speed
M.RPM, M.IDLE_RPM = 2000, 1100   -- the propeller, governed and at idle
M.GOVERNED = 0.2                 -- the share of full power from which the governor holds it at full speed
M.FUEL_PER_KWH, M.FUEL_IDLE = 0.35, 25       -- kg for each kWh, and kg an hour just to stay alight
M.FUEL_KG_PER_LITRE = 0.85       -- it burns diesel

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

function M.new() return { on = false, lit = false, ng = 0, share = 0, rpm = 0, out = {} } end

-- Running at idle at once (after a reset with the engine on).
function M.runUp(s) s.on, s.lit, s.ng, s.rpm = true, true, M.IDLE, M.IDLE_RPM end

-- One step. lever = 0 to 1, air = density as a share of sea level's, fuelled = whether there is fuel. Returns
-- { power (W at the shaft), flow (kg/s), rpm, ng (0 to 1), starting, running }, the same table every time.
function M.step(s, lever, air, fuelled, dt)
  if not s.on or not fuelled then s.lit = false end
  local starting = s.on and fuelled and not s.lit
  local wantRpm = 0
  if starting then
    s.ng = math.min(M.IDLE, s.ng + M.IDLE / M.START_SECONDS * dt)
    s.lit = s.ng >= M.IDLE
    wantRpm = M.IDLE_RPM * clamp((s.ng - 0.15) / (M.IDLE - 0.15), 0, 1)
  end
  if s.lit then
    local move = (clamp(lever, 0, 1) - s.share) * math.min(1, dt / M.LAG)
    s.share = s.share + clamp(move, -M.DOWN * dt, M.UP * dt)
    s.ng = s.ng + (M.IDLE + (1 - M.IDLE) * s.share - s.ng) * math.min(1, dt / 0.3)
    wantRpm = M.IDLE_RPM + (M.RPM - M.IDLE_RPM) * clamp(s.share / M.GOVERNED, 0, 1)
  elseif not starting then
    s.share = 0
    s.ng = s.ng * math.exp(-dt * 3 / M.RUN_DOWN)
    if s.ng < 0.005 then s.ng = 0 end
  end
  s.rpm = s.rpm + (wantRpm - s.rpm) * math.min(1, dt / (wantRpm < s.rpm and 1.5 or 0.5))
  if wantRpm == 0 and s.rpm < 5 then s.rpm = 0 end
  local out = s.out
  out.power = s.lit and M.IDLE_POWER + (M.MAX_POWER * math.max(0.1, air) ^ 0.8 - M.IDLE_POWER) * s.share or 0
  out.flow = s.lit and (M.FUEL_IDLE + M.FUEL_PER_KWH * out.power / 1000) / 3600 or 0
  out.rpm, out.ng, out.starting, out.running = s.rpm, s.ng, starting and not s.lit, s.lit
  return out
end

return M
