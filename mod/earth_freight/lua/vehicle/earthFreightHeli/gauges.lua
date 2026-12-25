-- earthFreightHeli/gauges: what the dash of MadMerick's EF-2 Waler reads for its engines, hydraulics and electrics, and
-- which warning lights are lit (docs/HELICOPTER.md, "Cockpit instruments"). Each value follows what the engines and the
-- rotors are really doing, so a start, a failure or an empty tank shows on the dash. Pure maths: no game calls.
local M = {}

M.AIR = 15                                   -- degrees C outside
-- Exhaust heat (degrees C): at idle, what full power adds, while lighting up, and what a wrecked engine would add.
M.EGT_IDLE, M.EGT_FULL, M.EGT_START, M.EGT_HURT = 420, 360, 760, 200
M.LIGHTS_AT = 0.12                           -- the starter has an engine turning this fast before it burns
M.EGT_LAG, M.EGT_START_LAG, M.EGT_COOL = 1.5, 3, 25          -- seconds to follow the power, to light up and to cool
M.OIL_BAR = 6.2                              -- oil pressure at full engine speed
M.OIL_IDLE, M.OIL_FULL, M.OIL_HURT = 50, 45, 50              -- oil heat (degrees C), the same way
M.OIL_WARM, M.OIL_COOL = 45, 300             -- seconds
M.HYD_BAR, M.HYD_FROM = 205, 0.6             -- the pumps hang on the rotor gears: full pressure from this rotor speed
M.VOLTS_BATTERY, M.VOLTS_START, M.VOLTS_BOTH, M.VOLTS_GEN = 24.5, 20, 26, 28     -- alone, cranking, cranking with one engine up, generating
-- Warning lights come on below these: rotor speed (share of full), oil and hydraulics (bar), battery (volts), fuel (share of the tank).
M.LOW_RPM, M.LOW_OIL, M.LOW_HYD, M.LOW_VOLTS, M.LOW_FUEL = 0.9, 2, 120, 22, 0.12

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end
local function near(x, goal, seconds, dt) return x + (goal - x) * (1 - math.exp(-dt / seconds)) end
-- Rounded, because online every value that changes is sent to the other players.
local function round(x, step) return math.floor(x / step + 0.5) * step end

function M.new()
  return { egt = { M.AIR, M.AIR }, oil = { M.AIR, M.AIR }, volts = M.VOLTS_BATTERY }
end

-- One step. now: on (the engines are switched on), n (rotor speed, share of full), engines (turbine.lua's two: ng and
-- lit), health (each engine's, 0 to 1, or nil), fuelled, starting, airborne, fuel (share left, or nil without a tank),
-- ramp and doors (whether they are open or gone). Returns the dash's values by name; engine 1 is the left one.
function M.step(s, now, dt)
  local out, lit, dry = {}, 0, false
  for i, e in ipairs(now.engines) do
    local health = now.health and now.health[i] or 1
    if e.lit then
      lit = lit + 1
      local load = clamp((e.ng - 0.6) / 0.4, 0, 1) ^ 1.5
      s.egt[i] = near(s.egt[i], M.EGT_IDLE + M.EGT_FULL * load + M.EGT_HURT * (1 - health), M.EGT_LAG, dt)
      s.oil[i] = near(s.oil[i], M.OIL_IDLE + M.OIL_FULL * load + M.OIL_HURT * (1 - health), M.OIL_WARM, dt)
    else
      local lighting = now.on and now.fuelled and health > 0 and e.ng > M.LIGHTS_AT
      s.egt[i] = near(s.egt[i], lighting and M.EGT_START or M.AIR, lighting and M.EGT_START_LAG or M.EGT_COOL, dt)
      s.oil[i] = near(s.oil[i], M.AIR, M.OIL_COOL, dt)
    end
    local bar = M.OIL_BAR * clamp(e.ng, 0, 1) ^ 0.7 * (0.4 + 0.6 * health)
    dry = dry or bar < M.LOW_OIL
    out['ng' .. i], out['egt' .. i] = round(e.ng, 0.01), round(s.egt[i], 5)
    out['oil_p' .. i], out['oil_t' .. i] = round(bar, 0.1), round(s.oil[i], 1)
    out['w_fire' .. i], out['w_gen' .. i] = health <= 0, e.lit
  end
  local volts = now.starting and (lit > 0 and M.VOLTS_BOTH or M.VOLTS_START) or lit > 0 and M.VOLTS_GEN or M.VOLTS_BATTERY
  s.volts = near(s.volts, volts, 0.3, dt)
  local hyd = M.HYD_BAR * clamp(now.n / M.HYD_FROM, 0, 1)
  out.volts, out.hyd = round(s.volts, 0.5), round(hyd, 5)
  local awake = (now.on or now.airborne) == true     -- parked with the engines off, low readings are nothing to warn about
  out.w_rpm, out.w_hyd = awake and now.n < M.LOW_RPM, awake and hyd < M.LOW_HYD
  out.w_oil = awake and dry
  out.w_fuel = now.fuel ~= nil and now.fuel <= M.LOW_FUEL
  out.w_ramp, out.w_doors = now.ramp == true, now.doors == true
  out.w_batt = s.volts >= M.LOW_VOLTS
  for name, value in pairs(out) do if type(value) ~= 'number' then out[name] = value and 1 or 0 end end
  return out
end

return M
