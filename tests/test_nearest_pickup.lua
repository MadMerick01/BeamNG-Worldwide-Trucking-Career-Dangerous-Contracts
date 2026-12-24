-- The dash's compass and Nearby's local preview pick the nearest pickup the same way, towns and businesses alike.
local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local location = require('earthFreight/location')
local places = require('earthFreight/places')
local origin = F.PENRITH
local function record(i, point)
  return string.format('%032x\t%.9f\t%.9f\t1\tWarehouse %d\n', i, point.latitude, point.longitude, i)
end
local far = location.destination(origin, 0, 9000)
local directory = F.freightCatalog({ s35e150 = record(1, far) })
local a = F.adapter()
local c = F.controller({ adapter = a, freightScene = {}, freightCatalog = directory })
F.advance(c, 4)
local function at(metres)
  F.drive(c, a, location.destination(origin, 0, metres))
  F.advance(c, 1.2)
  local v = c:view()
  return v.nearbyRows, v.freightCompass
end
local function listed(rows, name)
  for _, row in ipairs(rows) do if row.name == name then return true end end
  return false
end
-- With no business within 3 km, Nearby still lists the nearest one, 8 km away, beside the towns.
local rows, dash = at(1000)
T.check(listed(rows, 'Warehouse 1'), 'Nearby lists a business beyond 3 km when none is closer')
for _, metres in ipairs({ 1000, 3000, 5000, 7000, 8000 }) do
  rows, dash = at(metres)
  T.eq(dash and dash.name, rows[1].name, 'the dash points at the top of Nearby, ' .. metres .. ' m north of Penrith')
  T.near(dash and dash.distanceMetres, rows[1].distanceMetres, 1, 'and shows the same estimated road distance')
end
T.eq(dash.type, 'business', 'a business nearer than every town wins')
T.near(dash.distanceMetres, places.roadEstimate(location.destination(origin, 0, 8000), far), 1,
  'far off, the distance is the estimate by road')
rows, dash = at(8700)
T.near(dash.distanceMetres, 300, 1, 'close to the pickup, the dash counts down the metres to it')
rows, dash = at(3000)
T.eq(dash.type, 'town', 'a town nearer than every business wins')
T.done('Nearest pickup')
