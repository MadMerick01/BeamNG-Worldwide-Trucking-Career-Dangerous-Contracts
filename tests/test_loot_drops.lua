local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local geo = require('earthFreight/location')
local loot = require('earthFreight/lootDrops')

-- Which parts can drop: CarKov's rules, and nothing that changes a delivery.
T.eq(loot.kindOf({ 'pickup_engine' }, 'pickup_engine'), 'Engine', 'an engine drops')
T.eq(loot.kindOf({ 'pickup_door_FL' }, 'pickup_door_FL'), 'Door', 'a door drops')
T.check(loot.isBody('Door') and not loot.isBody('Engine'), 'a door is a body part, an engine is not')
for _, slot in ipairs({ 'pickup_frame', 'pickup_subframe_F', 'pickup_body', 'pickup_axle_R', 'pickup_steering',
  'pickup_cargo_load_box', 'pickup_fluid_tank', 'semi_fifthwheel', 'pickup_hitch', 'pickup_bed', 'pickup_flatbed_deck',
  'pickup_fueltank', 'pickup_driveshaft', 'pickup_jato' }) do
  T.eq(loot.kindOf({ slot }, slot), nil, slot .. ' never drops')
end
T.eq(loot.kindOf({ 'pickup_body_trim' }, 'pickup_body_trim'), 'Body part', 'trim is not the body shell')
T.eq(loot.kindOf({ 'odd_slot' }, 'odd_slot', 'Cargo tray'), nil, 'nor a slot whose description is a cargo one')

-- Choosing: an upgrade of the sort wanted where there is one.
local seq = { 0.0, 0.0, 0.0, 0.0 }
local function fixed(v) return function() return v end end
local slots = {
  { path = 'door', kind = 'Door', value = 200, options = { { part = 'door_cheap', value = 100 }, { part = 'door_good', value = 400 } } },
  { path = 'engine', kind = 'Engine', value = 4000, options = { { part = 'engine_small', value = 2000 } } },
}
local s, o = loot.choose(slots, 'body', fixed(0))
T.eq(s.path, 'door', 'body part from the body slot'); T.eq(o.part, 'door_good', 'the upgrade')
s, o = loot.choose(slots, 'other', fixed(0))
T.eq(s.path, 'engine', 'mechanical from the engine slot'); T.eq(o.part, 'engine_small', 'any part when no upgrade fits')
s = loot.choose(slots, 'body', fixed(0), { door = true })
T.eq(s.path, 'engine', 'another slot when the body one is used')
T.eq(loot.choose({}, 'body', fixed(0)), nil, 'nothing from no slots')

-- Where a drop goes: in the standard band, within 60 degrees either side, toward the drop-off.
local here = F.position(-33.75, 150.69)
for _, r in ipairs({ 0, 0.25, 0.5, 0.75, 0.999 }) do
  local p = loot.pick(here, 90, nil, fixed(r))
  local away, bearing = geo.distance(here, p), geo.bearing(here, p)
  T.check(away >= loot.TIERS[1].min - 1 and away <= loot.TIERS[1].max + 1, 'in the standard band at ' .. r)
  T.check(math.abs(loot.turn(90, bearing)) <= loot.CONE + 0.5, 'within 60 degrees of the heading at ' .. r)
end
local far = geo.destination(here, 0, 30000)
T.eq(loot.pick(here, 180, far, fixed(0.5)), nil, 'never behind the job')
T.check(loot.pick(here, 20, far, fixed(0.5)) ~= nil, 'ahead, toward the drop-off')
T.eq(loot.pick(here, 0, geo.destination(here, 0, 5000), fixed(0.5)), nil, 'none with the drop-off under 6 km away')

-- Off road: a spot on the road moves beside it; one already 40 to 150 m off stays.
local road = { x = 0, y = 0, dx = 0, dy = 1, metres = 0 }
local x, y = loot.offRoad(road, 0, 0, fixed(0.5))
local off = math.abs(x)
T.check(off >= loot.OFF_ROAD_MIN and off <= loot.OFF_ROAD_MAX, 'moved off the road: ' .. off)
x, y = loot.offRoad({ x = 0, y = 0, dx = 0, dy = 1, metres = 80 }, 80, 0, fixed(0.5))
T.eq(x, 80, 'already off road stays')
x = loot.offRoad({ x = 0, y = 0, dx = 0, dy = 1, metres = 400 }, -400, 0, fixed(0.5))
T.check(x < 0 and -x <= loot.OFF_ROAD_MAX, 'too far off comes closer, on the same side')

-- In the game: a road running north through where the truck is, flat ground everywhere.
local world = {}
function world:where() return { x = 0, y = 0, z = 0 } end
function world:road(px, py) return { x = 0, y = py, dx = 0, dy = 1, radius = 4, metres = math.abs(px) } end
function world:ground() return 0 end
function world:wet() return false end
-- Check tier boundaries, limits on short jobs and the history exclusion.
local blue, amber, gold = unpack(loot.TIERS)
T.eq(loot.tier(0.7999, 30000), blue, '80 percent standard')
T.eq(loot.tier(0.80, 30000), amber, 'amber lower boundary')
T.eq(loot.tier(0.9699, 30000), amber, 'amber upper boundary')
T.eq(loot.tier(0.97, 30000), gold, 'gold threshold')
T.eq(loot.tier(0.99, 8500), amber, 'downgrade on short route')
T.eq(loot.tier(0.99, 5500), blue, 'no room for amber')
local history, names = {}, {}
for _, tier in ipairs(loot.TIERS) do
  for _, story in ipairs(tier.stories) do
    T.check(not names[story[1]] and #story[2]>15, 'distinct story '..story[1])
    names[story[1]]=true
  end
  for i=1,10 do
    local last=table.concat(history,'|')
    local story=loot.story(tier, history, fixed(0))
    T.check(not last:find(story[1],1,true) and #history<=4,'skip recent stories')
  end
  for _, r in ipairs({0,0.5,0.99999}) do
    local point=loot.pick(here,0,far,fixed(r),tier)
    local distance=geo.distance(here,point)
    T.near(distance,tier.min+(tier.max-tier.min)*r,1,'tier distance')
  end
end
local short=geo.destination(here,0,10000)
T.check(geo.distance(here,loot.pick(here,0,short,fixed(0.999),gold))<=9001,'leave room for delivery')
local choice={{path='door',kind='Door',value=1,options={{part='one',value=2},{part='two',value=9}}}}
local calls=0
local selected=loot.rewards(choice,amber,function() calls=calls+1; return calls==2 and 0.95 or 0 end)
T.eq(selected[1].part,'two','best of three')
T.eq(calls,3,'three amber rolls')
T.eq(#loot.rewards(slots,gold,fixed(0)),2,'fewer slots than promised maximum')
local three=F.copy(slots)
three[3]={path='brakes',kind='Brakes',options={{part='brakes_new',value=90}}}
local prizes=loot.rewards(three,gold,fixed(0))
T.eq(#prizes,3,'third gold part')
T.check(prizes[2].path~=prizes[3].path,'distinct mechanical slots')
T.eq(loot.rewards({},gold,fixed(0)),nil,'no parts')
local rolls = 0.1
local places = require('earthFreight/places')
local penrith
for _, p in ipairs(places.list) do if p.name == 'Penrith' then penrith = p.id end end
local g = F.garage()
g.fitted.door, g.values.pickup_door, g.values.pickup_door_carbon = 'pickup_door', 300, 900
local c, io, a = F.controller({ pickupWorld = world, garage = g, random = function() return rolls end })
F.advance(c, 4)
g.lootList = {
  { path = 'intake', kind = 'Intake', replaces = 'Stock intake', options = { { part = 'pickup_intake_race', name = 'Race intake', value = 800 } } },
  { path = 'door', kind = 'Door', replaces = 'Door', options = { { part = 'pickup_door_carbon', name = 'Carbon door', value = 900 } } },
}
T.eq(c.pendingParts, nil, 'no bill to start with')
a.pose = F.copy(a.pose); a.pose.heading, a.pose.speed = 0, 20
c:tick(0.1)
T.eq(c:lootView(), nil, 'no drop without a job')
local drop = geo.destination(a.pose, 0, 40000)
c.load = { good = 'food', units = 1, slots = 1, kg = 10, pay = 1000, from = penrith, to = penrith, drivenKm = 0,
  drop = { latitude = drop.latitude, longitude = drop.longitude } }
c:tick(0.1)
T.eq(c:lootView(), nil, 'not before 5 km driven')
c.load.drivenKm = 5.1
c:tick(0.1)
local v = c:lootView()
T.check(v and v.at, 'a drop after 5 km')
T.eq(v.message, c.lootDrop.message, 'the locals offer free parts')
T.check(v.distanceMetres >= loot.TIERS[1].min - 1 and v.distanceMetres <= loot.TIERS[1].max + 1, 'in the standard band')
T.check(v.arrow ~= nil and v.direction ~= nil, 'with a needle')
T.eq(c:view().loot.message, c.lootDrop.message, 'the HUD gets the card')
a.beams = {}; c:drawLootBeam()
T.eq(#a.beams, 0, 'no beam from 5 km')
T.check(not v.folded and v.color==blue.color and v.title,'initial story')
c.clock=c.clock+15
T.check(c:lootView().folded,'auto fold after 15 seconds')
T.check(c:toggleLoot() and not c:lootView().folded,'reopen')
T.check(c:toggleLoot() and c:lootView().folded,'minimise')
T.check(c:toggleLoot(),'open before GPS')
T.check(c:lootGps(), 'GPS to the drop'); T.eq(a.gps[#a.gps].name, 'Loot drop', 'named')
T.check(c:lootView().folded,'GPS folds')
c.load.drivenKm = 12
c:tick(0.1)
T.eq(geo.distance(c:lootView().at, v.at), 0, 'one drop at a time')

-- Nearing it: it moves off the road onto flat ground, and the blue beam shows.
-- Drives in 100 m steps (a jump would be a teleport), facing the way it goes.
local function goTo(to, speed)
  local left = geo.distance(a.pose, to)
  while left > 100 do
    local b = geo.bearing(a.pose, to)
    a.pose = geo.destination(a.pose, b, 100); a.pose.heading, a.pose.speed = b, 50
    c:tick(2)
    left = geo.distance(a.pose, to)
  end
  local h = a.pose.heading
  a.pose = F.copy(to); a.pose.heading, a.pose.speed = h, speed
  c:tick(1.1)
end
local spot = c.lootDrop.point
goTo(geo.destination(spot, 180, 1000), 20)
T.check(c.lootDrop.settled, 'settled off the road')
a.beams = {}; c:drawLootBeam()
T.eq(#a.beams, 1, 'beam within 2 km'); T.eq(a.beams[1].color, 'blue', 'in CarKov loot blue, not the World Tour yellow')
spot = c.lootDrop.point
T.eq(c:lootView().parts, nil, 'no parts before getting there')
goTo(spot, 5)
T.eq(c:lootView().arrived, nil, 'only once stopped')
a.pose.speed = 0
c:tick(0.1)
v = c:lootView()
T.check(v.arrived, 'stopped at the drop')
T.check(not v.folded and not c:toggleLoot(), 'arrival forces full card')
a.pose.speed=6; c:tick(0.1)
T.check(not c:lootFit(1) and #g.fits==0,'moving after arrival blocks Fit')
a.pose.speed=0; c:tick(0.1)
T.eq(#v.parts, 2, 'two parts')
T.eq(v.parts[1].kind, 'Door', 'a body part first'); T.eq(v.parts[1].name, 'Carbon door', 'an upgrade')
T.eq(v.parts[2].kind, 'Intake', 'then a mechanical one')

-- Fit: free, no bill, and the truck keeps it.
local balance = c.profile.progression.balance
T.check(c:lootFit(1), 'fitted')
T.eq(g.fits[#g.fits].part, 'pickup_door_carbon', 'the part went on')
c:vehicleSpawned(); c:tick(0.1); c:tick(0.1)
T.eq(c.pendingParts, nil, 'no parts bill')
T.eq(c.ownedParts.parts.door, 'pickup_door_carbon', 'owned as paid for')
T.eq(c.profile.progression.balance, balance, 'free')
T.check(not c:lootFit(1), 'not twice'); T.eq(c:lootView().parts[1].fitted, true, 'shown as fitted')
-- Driving away: the other part is gone, never stored.
goTo(geo.destination(spot, 0, loot.LEAVE_METRES + 20), 10)
T.eq(c.lootDrop, nil, 'the drop ends')
T.eq(a.gps[#a.gps].name,'Delivery','restore delivery GPS')
T.check(c:lootView().note:find('gone'), 'its parts are gone')
T.check(not c:lootFit(2), 'and cannot be fitted later')
T.check(c:dismissLootNote(), 'the note can be closed'); T.eq(c:lootView(), nil, 'and goes')

-- The ✕ ends a drop for good.
c.load.drivenKm = 20; c:tick(0.1)
T.check(c.lootDrop ~= nil, 'another drop')
T.check(c:lootGps(),'choose detour again')
a.destinationMatches=function() return false end
local routes=#a.gps
T.check(c:closeLoot(), 'closed')
T.eq(#a.gps,routes,'preserve changed destination'); T.eq(c:lootView(), nil, 'gone, with no note')

-- None on a Dangerous Contract, and a drop ends with the job.
c.load.drivenKm = 30; c:tick(0.1)
T.check(c.lootDrop ~= nil, 'a drop on the job')
c.load = nil; c:tick(0.1)
T.eq(c.lootDrop, nil, 'ends with the job')
c.load = { good = 'food', units = 1, slots = 1, kg = 10, pay = 1000, from = penrith, to = penrith, drivenKm = 50,
  contract = 'death_road', drop = { latitude = drop.latitude, longitude = drop.longitude } }
c:tick(0.1); c.load.drivenKm = 80; c:tick(0.1)
T.eq(c.lootDrop, nil, 'none on a Dangerous Contract')

-- No time limit: a drop waits however long it takes, and goes once the truck is 10 km from it heading away.
c.load.contract = nil
c:tick(0.1); c.load.drivenKm = 90; c:tick(0.1)
T.check(c.lootDrop ~= nil, 'a drop')
T.eq(c:lootView().secondsLeft, nil, 'no countdown on the card')
c.clock = c.clock + 3 * 3600; c:tick(0.1)
T.check(c.lootDrop ~= nil, 'still there hours later')
do
  local p = c.lootDrop.point
  -- Jump the truck about (the controller's teleport rules are not what is tested here): set the sample directly.
  local s = F.copy(c.lastSample)
  local function at(metres, facing)
    local q = geo.destination(p, 180, metres)
    s.latitude, s.longitude, s.heading, s.speed = q.latitude, q.longitude, facing, 20
    c:watchLoot(s)
  end
  at(9000, 180)
  T.check(c.lootDrop ~= nil, 'under 10 km away, heading away: kept')
  at(12000, 0)
  T.check(c.lootDrop ~= nil, '12 km away but heading toward it: kept')
  at(10500, 180)
  T.eq(c.lootDrop, nil, '10 km away and heading away: gone')
  T.check(c:lootView().note:find('drove on past'), 'told why')
end
rolls = 0.5
c.load.drivenKm = 200; c:tick(0.1)
T.eq(c.lootDrop, nil, 'a roll over 1 in 6 brings none')

-- Force a gold opportunity through the normal controller and HUD.
local draws = { 0.1, 0.99 }
c.random = function() return table.remove(draws, 1) or 0.5 end
c.lastSample.heading = geo.bearing(c.lastSample, drop)
c.load.drivenKm = 210
c:watchLoot(c.lastSample)
local offer = c:lootView()
T.eq(offer.color, gold.color, "gold marker")
T.eq(offer.count, 3, "three potential parts")
T.eq(offer.parts, nil, "parts hidden until arrival")

-- Never called off for want of a spot: steep ground is fine, and with no road (or only water) beside it the drop
-- stays where it was picked.
do
  local saved = { road = world.road, ground = world.ground, wet = world.wet }
  local s = F.copy(c.lastSample)
  local function near(p)
    local q = geo.destination(p, 180, 1000)
    s.latitude, s.longitude, s.heading, s.speed = q.latitude, q.longitude, 0, 20
  end
  local function fresh()
    c.lootDrop = { point = geo.destination(c.lastSample, 0, 5000), at = c.clock, tier = loot.TIERS[1], title = 'Test', message = 'Test' }
    c.lootDrop.point = { latitude = c.lootDrop.point.latitude, longitude = c.lootDrop.point.longitude }
    return c.lootDrop.point
  end
  -- Steep: the ground drops 30 m every 6 m around the spot.
  world.ground = function(_, x) return x * 5 end
  local p = fresh(); near(p); c:watchLoot(s)
  T.check(c.lootDrop and c.lootDrop.settled, 'steep ground is fine: placed at the first go')
  T.check(geo.distance(c.lootDrop.point, p) > 1, 'and moved off the road')
  world.ground = saved.ground
  -- No road map there.
  world.road = function() return nil end
  p = fresh(); near(p)
  for _ = 1, loot.TRIES do c.clock = c.clock + loot.SETTLE_SECONDS + 0.01; c:watchLoot(s) end
  T.check(c.lootDrop ~= nil, 'no road: the offer is not called off')
  T.check(c.lootDrop.settled, 'it is placed where it was picked')
  T.eq(geo.distance(c.lootDrop.point, p), 0, 'right there')
  world.road = saved.road
  -- Only water beside the road.
  world.wet = function() return true end
  p = fresh(); near(p)
  for _ = 1, loot.TRIES do c.clock = c.clock + loot.SETTLE_SECONDS + 0.01; c:watchLoot(s) end
  T.check(c.lootDrop ~= nil and c.lootDrop.settled, 'water: kept where it was picked, not called off')
  world.wet = saved.wet
  c.lootDrop = nil
end

-- The help page has the numbers.
local rules = c:view().rules
T.eq(rules.lootCone, 60, '60 degrees'); T.eq(rules.lootGoneKm, 10, 'gone 10 km past'); T.eq(rules.lootEveryKm, 30, 'about every 30 km')
T.done('Loot drops')
