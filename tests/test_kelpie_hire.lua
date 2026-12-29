-- Hire EF-5 Kelpie (kelpie.lua): finding water near the truck, and the hire that puts the boat there beside it.
local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local kelpie = require('earthFreight/kelpie')
local heli = require('earthFreight/heli')

-- A coast: dry land west of x = shore, water east of it this deep, its surface at height 2.
local function coast(shore, deep)
  return function(x, y)
    if x <= shore then return nil end
    return deep, 2
  end
end

-- The nearest water it fits in, with its bow towards the truck.
do
  local spot, nearest = kelpie.find({ x = 0, y = 0 }, coast(100, 6))
  T.check(spot ~= nil, 'found')
  T.check(spot.x - kelpie.LENGTH_METRES / 2 > 100, 'all of it over the water: ' .. spot.x)
  T.check(spot.x <= 100 + kelpie.LENGTH_METRES / 2 + 2 * kelpie.STEP_METRES, 'as near the shore as it fits: ' .. spot.x)
  T.check(math.abs(spot.heading - 270) < 10, 'its bow pointing back at the truck: ' .. spot.heading)
  T.eq(spot.z, 2, 'on the surface'); T.eq(spot.depth, 6, 'how deep'); T.eq(spot.direction, 'east', 'east of the truck')
  T.eq(nearest.metres, 105, 'the nearest water'); T.eq(nearest.direction, 'east', 'east too')
  -- Water too shallow, or too narrow, isn't used.
  local none, near = kelpie.find({ x = 0, y = 0 }, coast(100, 1.2))
  T.eq(none, nil, 'too shallow')
  T.eq(near.metres, 105, 'the nearest water is still told'); T.eq(near.depth, 1.2, 'with its depth')
  T.check(kelpie.noWater(near):find('105 m east, about 1 m deep', 1, true) ~= nil, kelpie.noWater(near))
  local river = function(x, y) if x > 100 and x < 108 then return 6, 2 end end
  T.eq(kelpie.find({ x = 0, y = 0 }, river), nil, 'a river too narrow for it')
  T.eq(kelpie.find({ x = 0, y = 0 }, coast(kelpie.SEARCH_METRES + 10, 6)), nil, 'nothing beyond the search')
  T.check(kelpie.noWater(nil):find('No water near you', 1, true) ~= nil, 'no water at all')
  T.eq(kelpie.depthText(math.huge), 'deep', 'no bottom found')
  -- A probe with no bottom in reach counts as deep.
  T.check(kelpie.find({ x = 0, y = 0 }, coast(100, math.huge)) ~= nil, 'deep water')
end

-- A game with the player in their pickup in Penrith, parked 100 m west of deep water.
local function game()
  local c, io, a, g = F.controller({ aircraft = F.aircraft() })
  g.where = { [1] = { x = 0, y = 0, z = 3, heading = 0 } }
  function g:depotVehicleGeometry(id)
    local w = self.where[id]
    if not w then return nil end
    return { x = w.x, y = w.y, z = w.z, cx = w.x, cy = w.y, heading = w.heading,
      halfLength = w.halfLength or 2.5, halfWidth = w.halfWidth or 1 }
  end
  g.boats, g.nextBoatId = {}, 900
  function g:spawnBoat(model, config, x, y, z, heading)
    if self.boatFails then return nil, 'spawn_failed' end
    local id = self.nextBoatId
    self.nextBoatId = id + 1
    self.boats[#self.boats + 1] = { id = id, model = model, config = config, x = x, y = y, z = z, heading = heading }
    -- A vehicle of its own: the fixture's garage can put the player in it and back, as with a trailer.
    self.trailers[id] = { model = model, config = config, damage = 0, fitted = {} }
    self.where[id] = { x = x, y = y, z = z, heading = heading, halfLength = 20.7, halfWidth = 5.2 }
    return id
  end
  function a:waterProbe(x, y, radius) return coast(100, 6) end
  local tick = c.tick
  c.tick = function(self, dt)
    a.vehicle = { id = g.vehicleId, model = g.model }
    return tick(self, dt)
  end
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  c.profile.progression.balance = 5000
  return c, a, g
end

-- Hiring: the first press finds the water and asks; Confirm puts the Kelpie there and the truck stays.
do
  local c, a, g = game()
  local v = c:view().heli.kelpie
  T.check(v and v.hireAllowed, 'on offer'); T.eq(v.searchMetres, kelpie.SEARCH_METRES, 'how far it looks')
  T.check(not c:hireKelpie(), 'the first press asks'); T.check(c:view().heli.kelpie.armed, 'Confirm hire shown')
  T.check(c:view().heli.kelpie.feedback:find('east of you', 1, true) ~= nil, 'says where: ' .. c:view().heli.kelpie.feedback)
  T.eq(c.profile.progression.balance, 5000, 'nothing paid yet')
  local spawns = #g.spawns
  T.check(c:hireKelpie(), 'hired'); T.eq(c.profile.progression.balance, 5000 - heli.HIRE_FEE, 'the hire fee paid')
  local boat = g.boats[1]
  T.eq(boat.model, 'ef_kelpie', 'the Kelpie'); T.eq(boat.config, kelpie.BOAT.config, 'its config')
  T.eq(boat.z, 2 + kelpie.CENTRE_HEIGHT + kelpie.DROP_METRES, 'put down floating')
  T.check(math.abs(boat.heading - 270) < 10, 'bow to the truck')
  T.eq(g.vehicleId, 1, 'the player stays in the truck'); T.eq(#g.spawns, spawns, 'the truck is not swapped')
  c:vehicleSpawned(boat.id); c:tick(0.1)
  T.eq(c.pendingCar, nil, 'no car bill for the boat'); T.eq(c.ownedParts.id, 1, 'the truck is still the player\'s')
  T.eq(c:view().flash.title, 'KELPIE HIRED', 'told so')
  T.check(not c:manualSave(), 'no Save while it is out')
  T.check(c.feedback:find("Mad Merick's Prototype Yard", 1, true) ~= nil, 'and says where to end it: ' .. c.feedback)
  T.check(c:hireProblem() ~= nil, 'no other hire'); T.check(not c:hireKelpie(), 'nor a second Kelpie')
  local hired = c:view().heli.hired
  T.check(hired.kelpie and not hired.aboard, 'in the truck'); T.check(hired.switchAllowed, 'can switch')
  -- Take the Kelpie's wheel: into the boat, which the garage doesn't take for a car to buy.
  T.check(c:kelpieSwitch(), 'switched'); T.eq(g.vehicleId, boat.id, 'at its wheel')
  c:vehicleSwitched(1, boat.id); c:tick(0.1)
  T.check(c:view().heli.hired.aboard, 'aboard'); T.eq(c.pendingCar, nil, 'still no car bill')
  -- Sailed off with the truck on board: Back to my car waits for it to come off.
  g.where[1] = { x = boat.x, y = boat.y, z = 4, heading = 0 }
  T.check(not c:backToCar(false), 'not with the truck on board')
  T.check(c:view().heli.hired.feedback:find('off the Kelpie', 1, true) ~= nil, 'says why')
  -- Far from the truck, not back in it either.
  g.where[1] = { x = -100, y = 0, z = 3, heading = 0 }
  g.where[boat.id].x = 3000
  T.check(not c:kelpieSwitch(), 'too far to switch'); T.eq(g.vehicleId, boat.id, 'still aboard')
  T.check(c:view().heli.hired.feedback:find('Sail back', 1, true) ~= nil, 'says to sail back')
  g.where[boat.id].x = boat.x
  -- Back to my car: asks, then puts the player in the truck and takes the boat away.
  T.check(not c:backToCar(false), 'asks first'); T.check(c:view().heli.hired.backArmed, 'Confirm shown')
  T.check(c:backToCar(false), 'going back'); T.eq(g.vehicleId, 1, 'in the truck'); T.eq(c.hire.stage, 'returning', 'on the way')
  c:vehicleSwitched(boat.id, 1); c:tick(0.1)
  T.eq(c.hire, nil, 'the hire is over'); T.eq(g.removed[#g.removed], boat.id, 'the Kelpie taken away')
  T.eq(c:view().flash.title, 'BACK IN YOUR TRUCK', 'told so')
  T.eq(c.pendingCar, nil, 'no bill after'); T.eq(c.profile.progression.balance, 5000 - heli.HIRE_FEE, 'nothing more paid')
end

-- The controls card: its buttons run the Kelpie's own controls in the Kelpie, and walking the deck needs you aboard.
do
  local c, a, g = game()
  T.check(not c:kelpieControl('bow'), 'nothing to control before the hire')
  c:hireKelpie(); c:hireKelpie()
  local id = g.boats[1].id
  T.check(c:kelpieControl('bow'), 'the bow from the truck')
  local last = g.vehicleLuas[#g.vehicleLuas]
  T.eq(last.id, id, 'run in the Kelpie'); T.check(last.command:find('c.toggle()', 1, true) ~= nil, last.command)
  T.check(c:kelpieControl('hold') and g.vehicleLuas[#g.vehicleLuas].command:find('c.hold()', 1, true) ~= nil, 'the autopilot')
  local n = #g.vehicleLuas
  T.check(not c:kelpieControl('walk'), 'no walking the deck from the truck'); T.eq(#g.vehicleLuas, n, 'nothing sent')
  T.check(c:view().heli.hired.feedback:find('wheel first', 1, true) ~= nil, 'says why')
  T.check(not c:kelpieControl('sink'), 'only its own controls')
  c:kelpieSwitch(); c:vehicleSwitched(1, id); c:tick(0.1)
  T.check(c:kelpieControl('walk') and g.vehicleLuas[#g.vehicleLuas].command:find('c.stepOut()', 1, true) ~= nil, 'aboard, out on deck')
  T.eq(c:view().heli.hired.feedback, nil, 'no complaint')
end

-- Ending it from the truck: straight away, once confirmed.
do
  local c, a, g = game()
  c:hireKelpie(); c:hireKelpie()
  local id = g.boats[1].id
  c:backToCar(false); T.check(c:backToCar(false), 'ended'); T.eq(c.hire, nil, 'over at once')
  T.eq(g.removed[#g.removed], id, 'the Kelpie gone')
end

-- No water: nothing is armed or paid, and the tab says how far the nearest water is.
do
  local c, a = game()
  function a:waterProbe() return coast(200, 1) end
  T.check(not c:hireKelpie(), 'no hire'); T.check(not c:view().heli.kelpie.armed, 'not armed')
  T.check(c:view().heli.kelpie.feedback:find('nearest water is 205 m east', 1, true) ~= nil, c:view().heli.kelpie.feedback)
  T.eq(c.profile.progression.balance, 5000, 'nothing paid')
end

-- The game refusing the spawn: nothing paid, no hire.
do
  local c, a, g = game()
  g.boatFails = true
  c:hireKelpie()
  T.check(not c:hireKelpie(), 'not hired'); T.eq(c.hire, nil, 'no hire')
  T.eq(c.profile.progression.balance, 5000, 'not charged')
  T.check(c:view().heli.kelpie.feedback:find('not been charged', 1, true) ~= nil, 'says so')
end

-- The Kelpie taken away in the game's own menus: the hire ends once the player is in their truck.
do
  local c, a, g = game()
  c:hireKelpie(); c:hireKelpie()
  g.trailers[g.boats[1].id] = nil
  c:tick(0.1)
  T.eq(c.hire, nil, 'over'); T.eq(c:view().flash.title, 'BACK IN YOUR TRUCK', 'told so')
end

-- The game side: BeamNG.Earth's sea tile (a WaterBlock, its surface at its position), the ground carved under it, and a
-- river with its own width and depth.
do
  local Adapter = require('earthFreight/earthAdapter')
  local function v3(x, y, z) return { x = x, y = y, z = z } end
  local block = { getPosition = function() return v3(0, 0, 2) end,
    getWorldBox = function() return { minExtents = v3(-4000, -4000, -98), maxExtents = v3(4000, 4000, 102) } end,
    getTransform = function() return { getColumn = function() return v3(0, 0, 1) end } end }
  _G.scenetree = { findClassObjects = function(class) return class == 'WaterBlock' and { 'tile' } or {} end,
    findObject = function() return block end }
  _G.vec3 = v3
  -- Ground at 10 m on land (x below 100), 6 m under the sea, 1 m in a hole where nothing is in reach of the ray.
  _G.core_terrain = { getTerrainHeight = function(p) return p.x < 100 and 10 or -4 end }
  _G.castRayStatic = function(from, dir, length) return length end
  local rivers = { r = { nodes = { { -500, 300, 5, 20, 2.5 }, { 500, 300, 5, 20, 2.5 } } } }
  local a = Adapter.new({ module = function(name) return name == 'sea' and { rivers = function() return rivers end } or nil end })
  local probe = a:waterProbe(0, 0, 400)
  T.eq(probe(50, 0), nil, 'dry land above the sea level')
  local d, top = probe(150, 0)
  T.eq(d, 6, 'six metres deep'); T.eq(top, 2, 'at the sea level')
  local rd, rtop = probe(0, 305)
  T.eq(rd, 2.5, 'the river\'s own depth'); T.eq(rtop, 5, 'and its surface')
  T.eq(probe(0, 330), nil, 'beside the river is dry')
  _G.core_terrain = nil
  T.eq(probe(150, 0), math.huge, 'no ground or bottom in reach: deep')
  _G.scenetree, _G.vec3, _G.castRayStatic = nil, nil, nil
end

T.done('kelpie hire')
