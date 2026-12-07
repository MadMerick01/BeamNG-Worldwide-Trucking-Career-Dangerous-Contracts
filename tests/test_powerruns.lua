local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local P = require('earthFreight/persistence')
local places = require('earthFreight/places')
local goods = require('earthFreight/goods')
local business = require('earthFreight/business')
local fuelruns = require('earthFreight/fuelruns')
local powerruns = require('earthFreight/powerruns')
local location = require('earthFreight/location')
local A = P.DIRECTORY .. 'save-a.json'

-- Coal is only for power runs: never posted on a town's board.
do
  T.check(goods.get('coal') ~= nil and goods.get('coal').kind == 'parcel', 'coal is carried in cargo boxes')
  for _, g in ipairs(goods.carried()) do T.check(g.id ~= 'coal', 'coal is not a town good') end
end

-- The square degree a point is in, the same for everyone.
do
  local key, middle = powerruns.cell({ latitude = -33.75, longitude = 150.69 })
  T.eq(key, 's34e150:coalmine', 'named after its south-west corner')
  T.near(middle.latitude, -33.5, 1e-9, 'its middle'); T.near(middle.longitude, 150.5, 1e-9, 'its middle')
  T.eq(powerruns.cell({ latitude = 51.2, longitude = -0.4 }), 'n51w1:coalmine', 'north and west')
  T.eq(powerruns.cell({ latitude = 51.2, longitude = -0.4 }, 'sawmill'), 'n51w1:sawmill', 'one key for each source')
end

-- Earth's plants: only working coal plants, with ids safe for the HUD.
local PLANTS = {
  { id = 'osm:w1', lat = -32.395, lon = 150.95, name = 'Bayswater Power Station', fuel = 'C', mw = 2640, closed = false },
  { id = 'osm:w2', lat = -33.062, lon = 151.52, name = 'Eraring Power Station', fuel = 'C', mw = 2880, closed = false },
  { id = 'osm:w3', lat = -33.62, lon = 150.55, name = 'Test Coal', fuel = 'C', mw = 300, closed = false },
  { id = 'osm:w4', lat = -33.358, lon = 150.03, name = 'Mount Piper Power Station', fuel = 'C', mw = 1400, closed = false },
  { id = 'osm:w5', lat = -33.40, lon = 150.12, name = 'Wallerawang Power Station', fuel = 'C', mw = 1000, closed = true },
  { id = 'osm:w6', lat = -33.20, lon = 150.80, name = 'A Gas Plant', fuel = 'G', mw = 600, closed = false },
}
do
  local list = powerruns.cleanPlants(PLANTS, { C = true })
  T.eq(#list, 4, 'the closed plant and the gas plant are left out')
  T.eq(#powerruns.cleanPlants(PLANTS, { G = true, O = true }), 1, 'only the gas plant for other fuels')
  T.eq(list[1].id, 'osm_w1', 'ids made safe'); T.eq(list[1].latitude, -32.395, 'its position')
  T.eq(#powerruns.cleanPlants(nil), 0, 'no list'); T.eq(#powerruns.cleanPlants({ { fuel = 'C' } }), 0, 'no position')
end

-- Pay: a power run pays as a fuel run of the same weight and distance.
do
  local penrith = places.get(F.PENRITH.id) or places.nearest(F.PENRITH, 1)[1].place
  local far = places.nearest(location.destination(penrith, 0, 100000), 1)[1].place
  local job = { good = 'coal', from = penrith.id, to = far.id, km = 100, powerRun = true }
  local q = powerruns.quote(job, 60)
  local f = fuelruns.quote({ good = 'coal', from = penrith.id, to = far.id, km = 100, fuelRun = true }, 60)
  T.check(q.pay > 0 and q.pay == f.pay, 'pays as a fuel run would')
  T.eq(powerruns.quote(job, 0).pay, 0, 'nothing for no load')
end

-- A business kind bigger than a shop: a plant may be well out of town, and is delivered at within its radius.
do
  local town = places.nearest(F.PENRITH, 1)[1].place
  local far = location.destination(town, 90, 30000)
  T.check(business.clean({ name = 'Plant', kind = 'power_plant', latitude = far.latitude, longitude = far.longitude }, town) ~= nil, 'a plant 30 km out')
  T.eq(business.clean({ name = 'Shop', kind = 'hardware', latitude = far.latitude, longitude = far.longitude }, town), nil, 'a shop is not')
  T.eq(business.radius({ kind = 'power_plant' }), 500, 'a plant: 500 m'); T.eq(business.radius({ kind = 'fuel' }), business.RADIUS, 'a shop: as before')
end

-- The controller: the mine from the HUD, the plants from Earth, the card, GPS, loading, save and delivery.
do
  local a = F.adapter()
  a.plantAsks, a.answers, a.routes = {}, {}, {}
  function a:canAskPlants() return true end
  function a:askPlants(point, rKm) self.plantAsks[#self.plantAsks + 1] = { point = point, rKm = rKm }; return #self.plantAsks end
  function a:takePlants(id) return self.answers[id] end
  function a:setRoute(stops) self.routes[#self.routes + 1] = stops; return true end
  local c, io, _, g = F.controller({ adapter = a })
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  -- Plant supplies load in the town the truck is in: Earth is asked round it first (no plants for them here).
  T.eq(#a.plantAsks, 1, 'Earth asked round the town'); a.answers[1] = { items = {} }; c:tick(0.1)
  local v = c:view()
  T.check(v.powerRuns ~= nil, 'the Power runs card shows')
  T.eq(v.powerRuns.sources[1].name, nil, 'no mine yet'); T.check(v.powerRuns.searching, 'looking for one')
  T.eq(#v.powerRuns.lookups, 1, 'one lookup, for the mine: the town needs none')
  local want = v.powerRuns.lookups[1]
  T.check(want and want.good == 'coalmine' and want.key == 's34e150:coalmine', 'the HUD is asked for the square\'s mine')
  T.eq(want.metres, 150000, 'within 150 km of its middle')
  T.eq(want.widerMetres, 800000, 'then further out')
  -- The HUD finds Springvale.
  local spot = { latitude = -33.40, longitude = 150.10 }
  T.check(not c:setBusiness('s34e150:coalmine', 'Springvale', 'hardware', spot.latitude, spot.longitude), 'only a coal mine')
  T.check(not c:setBusiness('s1e1:coalmine', 'Springvale', 'coal_mine', spot.latitude, spot.longitude), 'only the square asked for')
  T.check(c:setBusiness(want.key, 'Springvale%20Colliery', 'coal_mine', spot.latitude, spot.longitude), 'the mine is remembered')
  v = c:view()
  T.eq(#v.powerRuns.lookups, 0, 'no more lookups for the mine')
  local mineView = v.powerRuns.sources[1]
  T.eq(mineView.name, 'Springvale Colliery', 'the card names it'); T.eq(mineView.kind, 'Coal mine', 'as a coal mine')
  T.check(not mineView.at, 'not there yet')
  T.eq(#v.powerRuns.runs, 0, 'no runs until Earth says where the plants are'); T.check(mineView.finding, 'finding them')
  -- Earth is asked once, round the mine, and answers.
  c:tick(0.1)
  T.eq(#a.plantAsks, 2, 'Earth asked'); T.near(a.plantAsks[2].point.latitude, spot.latitude, 1e-9, 'round the mine')
  T.eq(a.plantAsks[2].rKm, powerruns.PLANT_ASK_KM, 'as far as the longest run')
  c:tick(0.1); T.eq(#a.plantAsks, 2, 'not asked again while waiting')
  a.answers[2] = { items = PLANTS }
  c:tick(0.1)
  v = c:view()
  T.eq(#v.powerRuns.runs, 2, 'a shorter and a longer run')
  local short, long = v.powerRuns.runs[1], v.powerRuns.runs[2]
  T.eq(short.plant, 'Test Coal', 'the shorter one to the only plant 30 to 100 km out')
  T.check(long.plant == 'Bayswater Power Station' or long.plant == 'Eraring Power Station', 'the longer one to a big plant: ' .. long.plant)
  T.check(short.distanceMetres > 30000 and long.distanceMetres <= 250000, 'within 30 to 250 km')
  for _, r in ipairs(v.powerRuns.runs) do
    T.check(r.plant ~= 'Mount Piper Power Station', 'never a plant too close'); T.check(not r.allowed, 'not loadable from here')
  end
  T.check(c:view().powerRuns.runs[1].id == short.id, 'the same runs for the same seed')
  -- GPS to the mine, and on a run.
  T.check(c:gpsToMine(), 'GPS to the mine'); T.eq(a.gps[#a.gps].name, 'Springvale Colliery', 'to the mine')
  T.check(c:view().powerRuns.sources[1].gps, 'its button lights')
  T.check(c:gpsToPowerRun(short.id), 'GPS on a run')
  T.eq(a.routes[#a.routes][1].name, 'Springvale Colliery', 'the mine first'); T.eq(a.routes[#a.routes][2].name, 'Test Coal', 'then the plant')
  -- Teleport to the mine: free.
  local money = c.profile.progression.balance
  T.check(c:view().powerRuns.sources[1].teleportAllowed, 'Teleport is offered')
  T.check(c:teleportToMine(), 'teleport asked'); T.eq(c.profile.progression.balance, money, 'free')
  T.near(a.teleports[#a.teleports].latitude, spot.latitude, 1e-9, 'to the mine')
  a.pose = F.copy(spot); c:tick(0.1); c:tick(0.6); c:tick(0.6)
  T.eq(c.booking, nil, 'landed'); T.eq(c.stranded, nil, 'not stranded')
  v = c:view()
  T.check(v.powerRuns.sources[1].at and v.powerRuns.atSource == 'coalmine', 'at the mine'); T.eq(v.powerRuns.problem, nil, 'nothing in the way')
  local run = v.powerRuns.runs[1]
  T.check(run.allowed and run.units > 0, 'coal fits in the boot')
  T.check(not c:takePowerRun('power_nowhere'), 'only a run on offer')
  T.check(c:takePowerRun(run.id), 'loaded')
  T.check(c.load.powerRun and c.load.pay == run.pay and c.load.good == 'coal', 'coal, its pay locked in')
  T.eq(c.load.business.name, 'Test Coal', 'delivered at the plant'); T.eq(c.load.business.kind, 'power_plant', 'as a power plant')
  T.eq(a.gps[#a.gps].name, 'Test Coal, ' .. run.to, 'the GPS goes to the plant')
  T.eq(c:view().powerRuns, nil, 'the card is hidden on a job'); T.check(c:view().load.powerRun, 'the job card knows')
  T.eq(c:view().load.lookup, nil, 'no business lookup for it')
  -- Saved mid-run, and back after a reload.
  T.check(c:manualSave(), 'saved'); T.check(io.files[A].load.powerRun, 'the save keeps the power run')
  local r = F.controller({ io = io, adapter = a, garage = g })
  r:tick(0.1); r:tick(0.6); r:tick(0.6)
  T.check(r.load and r.load.powerRun and r.load.business and r.load.business.name == 'Test Coal', 'the run resumes, to its plant')
  -- Short of the plant is not there; within 500 m is.
  local plant = r.load.business
  F.drive(r, a, location.destination(plant, 0, 900))
  T.check(not r:deliver(), 'not 900 m out')
  F.drive(r, a, location.destination(plant, 0, 400))
  local before = r.profile.progression.balance
  T.check(r:deliver(), 'delivered 400 m from the plant'); T.eq(r.profile.progression.balance, before + run.pay, 'paid in full')
  T.check(r:view().flash.title:find('POWER RUN DELIVERED') ~= nil, 'the message says so')
end

-- An Earth without power plants: the mine shows, with no runs and no questions.
do
  local c = F.controller()
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  local want = c:view().powerRuns.lookups[1]
  T.check(c:setBusiness(want.key, 'Springvale', 'coal_mine', -33.40, 150.10), 'mine found')
  c:tick(0.1)
  local v = c:view()
  T.eq(#v.powerRuns.runs, 0, 'no runs'); T.eq(v.powerRuns.earth, nil, 'the card says Earth has no plants'); T.eq(v.powerRuns.sources[1].finding, nil, 'not finding')
  -- No mine in the square: remembered, and the card says so.
  local c2 = F.controller()
  c2:tick(0.1); c2:tick(0.6); c2:tick(0.6)
  T.check(c2:noBusiness(c2:view().powerRuns.lookups[1].key), 'none there')
  v = c2:view()
  T.eq(v.powerRuns.sources[1].name, nil, 'no mine'); T.eq(v.powerRuns.sources[1].searching, nil, 'not looking for one any more')
end

-- Plant supplies: from the town the truck is in to every other kind of plant, loaded at its pickup point.
do
  local a = F.adapter()
  a.plantAsks, a.answers = {}, {}
  function a:canAskPlants() return true end
  function a:askPlants(point, rKm) self.plantAsks[#self.plantAsks + 1] = { point = point }; return #self.plantAsks end
  function a:takePlants(id) return self.answers[id] end
  local c = F.controller({ adapter = a })
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  for _, w in ipairs(c:view().powerRuns.lookups) do T.check(w.good ~= 'town', 'nothing on the web to look up for the town') end
  local place = c:here()
  T.check(place ~= nil, 'in a town')
  local pickup = c:pickupSpot(place)
  T.eq(#a.plantAsks, 1, 'Earth asked round the town')
  T.near(a.plantAsks[1].point.latitude, pickup.latitude, 1e-9, 'round its pickup point')
  local gas = { id = 'osm:w9', lat = -34.20, lon = 150.90, name = 'Tallawarra', fuel = 'G', mw = 435, closed = false }
  local bio = { id = 'osm:w8', lat = -32.80, lon = 151.70, name = 'Bio Plant', fuel = 'B', mw = 50, closed = false }
  a.answers[1] = { items = { gas, bio, PLANTS[1] } }
  c:tick(0.1)
  local v = c:view()
  local runs, townView = {}, nil
  for _, r in ipairs(v.powerRuns.runs) do if r.source == 'town' then runs[#runs + 1] = r end end
  for _, s in ipairs(v.powerRuns.sources) do if s.id == 'town' then townView = s end end
  T.eq(#runs, 2, 'a shorter and a longer run')
  T.eq(runs[1].plant, 'Tallawarra', 'to the gas plant'); T.eq(runs[1].good, 'Plant supplies', 'with plant supplies')
  T.eq(runs[1].fuel, 'Gas', 'says it is a gas plant'); T.eq(runs[1].from, place.name, 'from the town')
  T.eq(runs[2].plant, 'Bio Plant', 'and the biomass plant, never the coal one')
  T.eq(townView.name, place.name, 'the card names the town'); T.eq(townView.kind, 'Pickup point', 'at its pickup point')
  T.check(townView.town and not townView.teleportAllowed, 'no Teleport within the town')
  T.check(not c:teleportToMine('town'), 'and none asked')
  F.drive(c, a, location.destination(pickup, 0, 300))
  v = c:view()
  T.check(v.powerRuns.atSource ~= 'town', 'not at the pickup point 300 m away')
  T.check(not c:takePowerRun(runs[1].id), 'so not loaded there'); T.check(c.tradeFeedback:find('pickup point') ~= nil, 'and told where to go')
  F.drive(c, a, pickup)
  v = c:view()
  T.eq(v.powerRuns.atSource, 'town', 'at the pickup point')
  T.check(c:takePowerRun(runs[1].id), 'loaded'); T.eq(c.load.good, 'plant_supplies', 'plant supplies')
  T.eq(c.load.business.name, 'Tallawarra', 'to the gas plant')
  T.eq(c:powerRunPickup().name, place.name, 'the navigation pin is the town')
end

-- Every source's good is a power run good, and each source goes to plants of its own kinds.
do
  local seen = {}
  for _, s in ipairs(powerruns.SOURCES) do
    local g = goods.get(s.good)
    T.check(g and g.run, s.id .. ': its good is only for power runs')
    T.check(business.KINDS[s.kind] ~= nil, s.id .. ': its kind is a business kind')
    for f in pairs(s.fuels) do T.check(not seen[f], 'one source for ' .. f); seen[f] = true end
  end
  T.check(seen.C and seen.B and seen.G and seen.O and seen.N and seen.T, 'every kind of plant gets runs')
end

T.done('power runs')
