local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local location = require('earthFreight/location')
local layout = require('earthFreight/depotLayout')
local scene = require('earthFreight/depotScene')
local placement = require('earthFreight/depotPlacement')
local forestSite = require('earthFreight/depotSite')
local design = layout.design('classic')

local anchor = { latitude = -19.248, longitude = 146.773 }
local earth = { anchor = {}, anchorId = 41 }
local wakes = 0
local forest = { hiders = {}, refreshNear = function() end, refresh = function(group)
  if group == 'earthFreightDepotWake' then wakes = wakes + 1 end
end }
local function xy(p)
  local heading = math.rad(location.bearing(anchor, p) or 0)
  local distance = location.distance(anchor, p)
  return math.sin(heading) * distance, math.cos(heading) * distance
end
local adapter = { noTerrain = false, vegetation = true }
function adapter:depotSite() return forestSite.new(function() return forest, earth end) end
function adapter:depotFrame(p, altitude) local x,y=xy(p); return x,y,altitude or 17 end
function adapter:depotHeading(_, heading) return heading end
function adapter:depotTerrainReady() return not self.noTerrain end
function adapter:depotGround() return 15 end
function adapter:depotRoads() return self.roads or {} end
function adapter:entrancePoint(lat, lon) return xy({ latitude = lat, longitude = lon }) end
function adapter:depotSurface(x, y)
  if self.obstacle then return 15, 21 end
  if self.vegetation and not (forest.suppress and forest.suppress('palm', x, y)) then return 15, 21 end
  return 15, 15
end
function adapter:depotVehicles() return self.vehicles or {} end
function adapter:freightFootprints(_, cb)
  cb({ buildings = self.buildings or {} })
  return true
end
function adapter:depotAnchor(x, y, z)
  return location.destination(anchor, math.deg(math.atan2(x, y)), math.sqrt(x*x + y*y)), z
end
function adapter:depotSupport() return not self.noSupport end

local created, removed = 0, 0
scene.spawn = function()
  created = created + 1
  return { solid = {} }
end
scene.remove = function(mesh) if mesh then removed = removed + 1 end end
scene.ghost = function() return {} end
scene.draw = function() end
scene.drawMarkings = function() end

local d = placement.new(adapter)
anchor.valid = true
d:aim(anchor, 20, design)
T.check(d:adjust('fix', anchor), 'fix the site before confirming')
d:check(1, anchor, true)
T.eq(d.preview.state, 'clearance', 'a site with raw scenery collision is provisional')
T.eq(forest.suppress, nil, 'moving and fixed previews leave forest alone')
T.eq(d:build(1, anchor), nil, 'confirmation begins reversible clearance without exposing a purchase')
T.check(forest.suppress and wakes > 0, 'confirmation wakes the affected Earth forest pass')
d:cancel()
T.eq(forest.suppress, nil, 'cancelling an active clearance restores the world')
T.eq(created, 0, 'cancelling adds no scene collider')

d:aim(anchor, 20, design)
d:adjust('fix', anchor)
d:build(2, anchor)
adapter.obstacle = true
d:update(12, anchor)
T.check(d.preview.state == 'invalid' and forest.suppress == nil, 'persistent collision aborts clearance and restores scenery')
T.eq(created, 0, 'protected obstruction never receives a slab')
d:cancel()
adapter.obstacle = false

d:aim(anchor, 20, design)
d:adjust('fix', anchor)
local x, y = xy(d.preview.point)
adapter.roads = { a = { pos = {x=x-170,y=y,z=15}, radius=4, links={b={}} },
  b = { pos = {x=x+170,y=y,z=15}, radius=4, links={a={}} } }
d:check(13, anchor, true)
T.check(d.preview.status:find('obstruct an existing road'), 'road check runs before provisional clearance')
T.eq(forest.suppress, nil, 'road validation never suppresses infrastructure')
adapter.roads = nil
local building = {}
for _, p in ipairs({{-3,0},{3,0},{3,3},{-3,3}}) do
  local q = adapter:depotAnchor(x+p[1], y+p[2], 15)
  building[#building+1] = {q.latitude, q.longitude}
end
adapter.buildings = { { outline = building } }
d.preview.lookupDone = nil
d:check(13.2, anchor, true)
T.check(d.preview.status:find('mapped building'), 'unclassified Earth buildings remain protected')
T.eq(forest.suppress, nil, 'building validation never suppresses structures')
d:cancel()
adapter.buildings = nil

d:aim(anchor, 20, design)
d:adjust('fix', anchor)
d:build(15, anchor)
d:update(15.7, anchor)
T.eq(d.preview.state, 'valid', 'raw collision is rechecked after reversible clearing')
local point, data, mesh, frame = d:build(15.8, anchor)
T.check(mesh and not data.connection, 'constructs four terrain ramps after validation')
point.depot = data
T.check(d:use(point, mesh, frame, function() return true end), 'paid site is adopted')
T.eq(d:diagnostics(point).siteClearance, 'active', 'ownership retains the clearance region')
d:clear()
T.check(forest.suppress == nil, 'clearing a career restores the Earth callback')

for _, heading in ipairs({0, 90, 180, 270}) do
  local player = location.destination(point, heading, 470)
  player.valid = true
  local cold = placement.new(adapter)
  local count = created
  adapter.noTerrain = true
  cold:update(20, player, point)
  T.eq(cold.state, 'waiting_for_collision_terrain', 'missing terrain waits without constructing')
  adapter.noTerrain, adapter.noSupport = false, true
  cold:update(21, player, point)
  T.eq(created, count+1, 'cold reconstruction works from heading ' .. heading)
  T.eq(cold:diagnostics(point).state, 'checking_collision', 'new mesh is not treated as supported')
  cold:update(25, player, point)
  T.eq(cold.state, 'retrying_collision', 'unsupported unoccupied mesh enters retry')
  adapter.noSupport = false
  cold:update(28, player, point)
  cold:update(29, player, point)
  T.check(cold.verified and created == count+2, 'retry succeeds without duplicates')
  cold:clear()
end

do
  local cold=placement.new(adapter)
  local far=location.destination(point,0,3000)
  far.valid=true
  local near=location.destination(point,90,230)
  near.valid=true
  local before=created
  local exists=scene.exists
  scene.exists=function(m) return not m.lost end
  cold:update(35,far,point)
  adapter.noTerrain=true
  cold:update(36,near,point)
  T.eq(cold.state,'waiting_for_collision_terrain','direct jump waits')
  adapter.noTerrain=false
  local x,y=xy(point)
  adapter.vehicles={{x=x,y=y,id=83}}
  cold:update(37,near,point)
  T.eq(cold.state,'vehicle_in_unbuilt_footprint','arrival inside held safely')
  adapter.vehicles=nil
  cold:update(38,near,point)
  cold:update(39,near,point)
  T.check(cold.verified and created==before+1,'rebuild once when clear')
  cold.mesh.lost=true
  cold:update(40,near,point)
  T.check(cold.verified and created==before+2,'detect missing slab')
  for i=1,3 do
    cold:update(40+i*3,far,point)
    cold:update(41+i*3,near,point)
    cold:update(42+i*3,near,point)
    T.check(cold.verified and created==before+2+i,'repeat jump without duplication')
  end
  cold:clear()
  scene.exists=exists
end
-- Issue 391: a yard whose collision never confirms is rebuilt only MAX_REBUILDS times a visit, then stays standing
-- and keeps being checked, instead of flashing in and out for ever.
do
  local player = location.destination(point, 0, 470)
  player.valid = true
  local cold = placement.new(adapter)
  local before = created
  adapter.noSupport = true
  local t = 100
  for _ = 1, 40 do cold:update(t, player, point); t = t + 0.5 end
  T.eq(created - before, 1 + placement.MAX_REBUILDS, 'an unconfirmed yard is rebuilt only a few times')
  T.check(cold.mesh ~= nil, 'and then stays standing')
  T.eq(cold.state, 'checking_collision', 'while it keeps being checked')
  local standing = created
  for _ = 1, 20 do cold:update(t, player, point); t = t + 0.5 end
  T.eq(created, standing, 'no more flashing in and out')
  adapter.noSupport = false
  cold:update(t, player, point); cold:update(t + 2.5, player, point)
  T.check(cold.verified and created == standing, 'it comes online once its collision confirms, without a rebuild')
  T.eq(cold.rebuilds, nil, 'and the count starts again')
  cold:clear()
  -- A vehicle on an unconfirmed standing yard keeps it up, and isn't told to move out of a yard that is built.
  local x, y = xy(point)
  adapter.noSupport, adapter.vehicles = true, { { x = x, y = y, id = 7 } }
  local held = placement.new(adapter)
  adapter.vehicles = nil
  held:update(200, player, point)
  adapter.vehicles = { { x = x, y = y, id = 7 } }
  held:update(204, player, point)
  T.check(held.mesh ~= nil and held.state == 'checking_collision', 'a truck on a standing yard is not told to move out')
  adapter.vehicles, adapter.noSupport = nil, false
  held:clear()
end

-- Issue 391: a standing yard whose probes never pass comes online once the player's own vehicle has stood on its
-- deck, at deck height, for a few seconds.
do
  local player = location.destination(point, 0, 470)
  player.valid = true
  local yard = placement.new(adapter)
  adapter.noSupport = true
  local t = 300
  for _ = 1, 40 do yard:update(t, player, point); t = t + 0.5 end
  T.check(yard.mesh and not yard.verified, 'a yard that stands but never confirms')
  local pose
  function adapter:depotVehiclePose() return nil, nil, pose end
  local f = yard.frame
  pose = { x = f.x, y = f.y, z = f.z - 1.2 }
  for _ = 1, 12 do yard:update(t, player, point); t = t + 0.5 end
  T.check(not yard.verified, 'a vehicle below the deck (fallen through) proves nothing')
  pose = { x = f.x, y = f.y, z = f.z + 0.8 }
  yard:update(t, player, point); t = t + 0.5
  T.check(not yard.verified, 'not at once')
  for _ = 1, 8 do yard:update(t, player, point); t = t + 0.5 end
  T.check(yard.verified and yard.state == 'ready', 'standing on the deck brings the yard online')
  pose = nil
  for _ = 1, 8 do yard:update(t, player, point); t = t + 0.5 end
  T.check(yard.verified, 'and it stays online after driving off')
  adapter.depotVehiclePose, adapter.noSupport = nil, false
  yard:clear()
end

-- Support probes: ground or a fixed object at deck height holds a vehicle up too; nothing at deck height does not.
do
  T.check(placement.covered(10, nil, 10.02), 'ground a few centimetres through the deck holds')
  T.check(placement.covered(10, 10.3, 9), 'a fixed object on the deck holds')
  T.check(not placement.covered(10, nil, 9), 'bare ground below the deck does not')
  T.check(not placement.covered(10, 9, 9), 'hitting the ground under a missing deck does not')
  T.check(not placement.covered(10, nil, 12), 'a deck buried deep under the ground does not')
  local probe = placement.new(adapter)
  local f = layout.frame(0, 0, 17, 0)
  local data, built = point.depot, layout.savedDesign(point.depot)
  local old = adapter.depotSupport
  local calls = 0
  adapter.depotSupport = function(_, _, _, z)
    calls = calls + 1
    if calls == 1 then return true end
    return false, 'terrain too close', nil, z
  end
  T.check(probe:supports(f, data, built), 'a yard with the deck found and ground level elsewhere is supported')
  adapter.depotSupport = function(_, _, _, z) return false, 'terrain too close', nil, z end
  local ok, why = probe:supports(f, data, built)
  T.check(not ok and why:find('deck itself'), 'a yard where no probe finds the deck is not')
  adapter.depotSupport = function(_, _, _, z) return false, 'missing collision', nil, z - 2 end
  ok, why = probe:supports(f, data, built)
  T.check(not ok and why:find('missing collision'), 'missing collision says why')
  adapter.depotSupport = old
end
T.done('Depot construction, clearance leases and directional reconstruction')
