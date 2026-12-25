-- earthFreightPlane/gauges: what the dash of MadMerick's EF-3 Jahash reads for its engine and electrics, and which warning
-- lights are lit (docs/PLANE.md, "Cockpit"). One turbine warms, cools and makes oil pressure as each of the Waler's does,
-- so its maths does the work. Pure maths: no game calls.
local heli = require('earthFreightHeli/gauges')
local M = {}

function M.new() return heli.new() end

-- One step. now: engine (engine.lua's table), propeller (its speed, share of full), health (the engine's, 0 to 1), fuelled,
-- airborne, fuel (share left, or nil without a tank), hatch and brake (whether it is open, and set). Returns the dash's
-- values by name.
function M.step(s, now, dt)
  local e = now.engine
  local got = heli.step(s, {
    on = e.on, n = now.propeller, engines = { e }, health = { now.health }, fuelled = now.fuelled,
    starting = e.on and now.fuelled and not e.lit, airborne = now.airborne, fuel = now.fuel, ramp = now.hatch,
  }, dt)
  return { egt = got.egt1, oil_t = got.oil_t1, oil_p = got.oil_p1, volts = got.volts, w_engine = got.w_fire1, w_oil = got.w_oil,
           w_fuel = got.w_fuel, w_hatch = got.w_ramp, w_brake = now.brake and 1 or 0 }
end

return M
