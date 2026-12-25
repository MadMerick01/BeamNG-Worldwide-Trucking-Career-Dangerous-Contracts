-- Concept 05. Blender metres aft and above the ground. Mass stations are
-- estimates for symmetric loads, to be replaced by measured JBeam totals.
local M = {}
local parts = {
  -- kg, aft, height
  hull = {380, 1.16, 1.75},
  wings = {290, 0.3, 2.8},
  turbine = {190, -3.45, 1.56},
  gear = {165, 0.1, 0.67},
  systems = {155, -1, 1.7},
  tail = {75, 6.5, 2.75},
  prop = {65, -4.7, 1.605},
  hatch = {40, 3.8, 1.48},
  trim = {40, 0.4, 1.55},
}

function M.load(fuel, cargo, station, pilot)
  station, pilot = station or 0.216, pilot or 90
  assert(fuel >= 0 and fuel <= 390 and cargo >= 0 and pilot >= 0)
  assert(station >= -0.825 and station <= 2.675, "outside deck")
  local mass, moment, vertical = 0, 0, 0
  local function add(m, y, z)
    mass = mass + m
    moment = moment + m*y
    vertical = vertical + m*z
  end
  for _, part in pairs(parts) do add(part[1], part[2], part[3]) end
  add(pilot, -1.266, 1.98)
  add(fuel, 0, 2.85)
  add(cargo, station, 1.5)
  local y = moment/mass
  local chord = (y + 0.535)/1.9
  local nose = (1.25-y)/4.86
  return {mass=mass, aft=y, height=vertical/mass, chord=chord,
    noseKg=mass*nose, mainKg=mass*(1-nose)/2,
    withinLimits=mass <= 2800 and chord >= 0.23 and chord <= 0.38}
end
return M
