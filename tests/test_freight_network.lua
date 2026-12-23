local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local jobs = require('earthFreight/jobs')
local goods = require('earthFreight/goods')
local places = require('earthFreight/places')
local location = require('earthFreight/location')
local persistence = require('earthFreight/persistence')

local town = places.at(F.PENRITH)
local pickup = location.destination(town, 90, 90)
local function pin(i, point, name)
  return places.business(string.format('%032x', i), name, point.latitude, point.longitude, 'warehouse')
end
local origin = pin(100, pickup, 'Pickup Freight')
local stops = { origin }
for i, km in ipairs({ 0.45, 0.49, 1, 3, 5, 7, 9, 9.5, 10, 11, 11.5, 12, 18, 20, 25, 32, 50, 90 }) do
  stops[#stops + 1] = pin(i, location.destination(pickup, 90, km * 1000 / places.ROAD_FACTOR), 'Warehouse ' .. i)
end
local tiles = {}
for _, stop in ipairs(stops) do
  local key = places.tileKey(stop.latitude, stop.longitude)
  tiles[key] = (tiles[key] or '') .. string.format('%s\t%.8f\t%.8f\t1\t%s\n',
    stop.id, stop.latitude, stop.longitude, stop.name)
end
local shortTile = places.tileKey(pickup.latitude, pickup.longitude)
for i = 1, 7 do
  local close = location.destination(pickup, 90, i * 10)
  tiles[shortTile] = tiles[shortTile] .. string.format('%032x\t%.8f\t%.8f\t1\tNearby Business %d\n',
    200 + i, close.latitude, close.longitude, i)
end
local catalog = F.freightCatalog(tiles)
T.eq(#catalog:within(pickup, 0, 0.14, 12), 8, 'very close businesses are still individually discoverable')
local a = F.adapter()
local requests, measuredMetres = {}, nil
function a:setRoute(points) requests[#requests + 1] = F.copy(points); return true end
function a:gpsRouteLength(point, start)
  if start then
    local pair = requests[#requests]
    T.near(location.distance(start, pair[1].point), 0, 0.01, 'pricing reads the requested origin leg')
    T.near(location.distance(point, pair[2].point), 0, 0.01, 'pricing reads the requested delivery leg')
    return measuredMetres, 'planning'
  end
  return nil, 'planning'
end
local c, io, _, garage = F.controller({ adapter = a, freightScene = {}, freightCatalog = catalog })
garage.fitted.box = 'pickup_cargo_load_box_m'
c.now = function() return 50000 end
F.advance(c, 3)
c:setFreightPanel('town')
c:setJobDistance('short')
local function find(list, predicate)
  for _, j in ipairs(list) do if predicate(j) then return j end end
end
T.check(find(c:board(town), function(j) return j.destination and j.destination.type == 'business' end), 'towns can generate direct business deliveries')
T.check(find(c:board(town), function(j) return j.drop end), 'the town keeps its off-road offer')
F.drive(c, a, pickup)
T.eq(c:view().town.id, origin.id, 'approaching selects the business board')
F.drive(c, a, location.destination(pickup, 0, 80))
local awayBoard = c:view()
T.eq(awayBoard.town.id, origin.id, 'the board remains browseable outside pickup range')
T.check(not awayBoard.town.jobs[1].allowed, 'moving away only disables collection')
F.drive(c, a, pickup)
local function count(set)
  local n = 0; for _ in pairs(set) do n = n + 1 end; return n
end
c:setJobDistance('any'); c:tick(0.1)
local any = c:view().town.jobs
T.eq(#any, 3 * jobs.ROUNDS + jobs.LONG_HAULS, 'Any uses the native cargo mix and the long hauls')
for i = #any - jobs.LONG_HAULS + 1, #any do
  T.check(any[i].long and any[i].distanceMetres > 20000 and any[i].distanceMetres <= 60000, 'native long haul')
end
-- Roll deals the board again: new drop-offs from the same pickup.
local before = {}
for _, j in ipairs(any) do before[#before + 1] = j.id end
T.check(c:rollJobs(), 'Roll works at the pickup'); c:tick(0.1)
local rolled = {}
for _, j in ipairs(c:view().town.jobs) do rolled[#rolled + 1] = j.id end
T.check(table.concat(rolled, ',') ~= table.concat(before, ','), 'Roll deals new jobs')
T.eq(#rolled, #before, 'and a full board')
T.eq(c:view().town.rolled, true, 'the HUD is told the roll is used')
T.check(not c:rollJobs(), 'only one roll between deliveries')
local again = {}
for _, j in ipairs(c:view().town.jobs) do again[#again + 1] = j.id end
T.eq(table.concat(again, ','), table.concat(rolled, ','), 'a refused roll keeps the board')
c.profile.progression.jobsDone = (c.profile.progression.jobsDone or 0) + 1
T.eq(c:view().town.rolled, nil, 'a delivery gives the roll back')
T.check(c:rollJobs(), 'and it can be used again')
for _, filter in ipairs({ 'short', 'medium', 'long' }) do
  c:setJobDistance(filter); c:tick(0.1)
  local ids, destinations, cargo, pairs_ = {}, {}, {}, {}
  local view = c:view()
  T.check(view.town.pickup.inZone and view.town.id == origin.id, 'the pickup opens the board for this origin')
  for _, j in ipairs(view.town.jobs) do
    local band = jobs.FILTERS[filter]
    T.check(j.distanceMetres > band[1] * 1000 and j.distanceMetres <= band[2] * 1000, 'offer is within ' .. filter)
    T.check(not ids[j.id], 'no duplicate offer IDs')
    T.check(not pairs_[j.goodId .. j.toId], 'a good goes to a destination once')
    ids[j.id], destinations[j.toId], cargo[j.goodId], pairs_[j.goodId .. j.toId] = true, true, true, true
    T.check(j.network and j.distanceMetres > 0, 'filtered freight keeps its endpoints')
    if j.fluid then T.check(not j.allowed, 'fluid jobs remain listed in a truck without a tank') end
  end
  T.check(count(destinations) >= 4, 'the offers spread over many destinations: ' .. count(destinations))
  T.eq(count(cargo), 3, 'parcels and the pickup fluid')
end

-- Find a seed that selects the two short, in-town fixture stops for the pricing tests.
c.profile.progression.rolledAt = nil
c:setJobDistance('short')
local view, first, other
for seed = 152, 400 do
  c.profile.progression.jobsDone = seed
  c:tick(0.1)
  view = c:view()
  first = find(view.town.jobs, function(j) return j.allowed and j.toId == stops[2].id end)
  other = find(view.town.jobs, function(j) return j.allowed and j.toId == stops[3].id end)
  if first and other then break end
end
assert(first and other)
local theBoard = c:board(c:boardOrigin(c:here(), c.lastSample))
T.eq(c:board(c:boardOrigin(c:here(), c.lastSample)), theBoard, 'unchanged board refresh reuses its offers')
T.check(c:gpsToFreightDrop(first.id), 'start road measurement from Delivery GPS')
T.check(c:gpsToFreightDrop(first.id), 'repeated preview reuses pending request')
local sameRoute = F.copy(assert(c:freightOffer(origin, first.id)))
sameRoute.id = 'second_cargo'
T.check(c:routeFreightOffer(sameRoute), 'another cargo for the same pair shares the route')
T.eq(#requests, 1, 'the preview submitted one route')
T.near(location.distance(requests[1][1].point, pickup), 0, 0.1, 'GPS uses the exact business origin')
T.near(location.distance(requests[1][2].point, stops[2]), 0, 0.1, 'GPS uses the exact business destination')
measuredMetres = 1250
F.advance(c, 1.2)
local quoted = find(c:view().town.jobs, function(j) return j.id == first.id end)
T.check(quoted.byRoad and quoted.pay > first.pay, 'longer actual road raises the shared quote')
T.eq(quoted.distanceMetres, 1250, 'the measured distance is displayed')

local destinationTown = assert(places.economicTown(stops[3]))
local offerGood = goods.get(other.goodId)
local shortageAt
for tick = 0, 20000 do
  local now = tick * jobs.SHORTAGE_SECONDS
  if jobs.shortage(destinationTown, offerGood, now)
      and not jobs.shortage(destinationTown, offerGood, now + jobs.SHORTAGE_SECONDS) then
    shortageAt = now
    break
  end
end
assert(shortageAt, 'fixture finds a temporary shortage for the accepted commodity')
c.now = function() return shortageAt end
local shortageOffer = assert(find(c:view().town.jobs, function(j) return j.id == other.id end))
T.check(shortageOffer.shortage, 'an eligible business offer advertises its shortage bonus')

measuredMetres = nil
T.check(c:takeJob(other.id), 'acceptance starts road measurement if not previewed')
T.eq(c.load, nil, 'acceptance waits asynchronously')
T.check(not c:takeJob(other.id), 'repeat click cannot bypass pending pricing')
T.eq(#requests, 2, 'acceptance submits once')
measuredMetres = 1500
F.advance(c, 1.2)
local accepted = assert(c.load)
T.eq(accepted.jobId, other.id, 'measurement preserves the selected offer')
T.eq(accepted.roadKm, 1.5, 'accepted job costs use the measured route')
T.check(accepted.pay > shortageOffer.pay, 'pay is agreed after measurement')
local expected = c:jobQuote(assert(c:freightOffer(origin, other.id)))
T.eq(accepted.pay, expected.pay, 'accepted pay matches the measured shortage quote')
c.now = function() return shortageAt + jobs.SHORTAGE_SECONDS end
T.check(not c:jobQuote(assert(c:freightOffer(origin, other.id))).shortage, 'the offer bonus expires')
local pay = accepted.pay
T.check(not c:repriceLoad(accepted.from, accepted.to, 4), 'a later route cannot reprice the accepted job')
T.eq(c.load.pay, pay, 'payout remains locked')
T.check(c:manualSave(), 'save the locked payout')
local restored = F.controller({ io = io, adapter = F.adapter(F.copy(a.pose)) })
T.check(persistence.equal(restored.load, accepted), 'reload keeps the complete measured job without discovery')
T.eq(restored.load.pay, pay, 'reload preserves the locked payout')

local economicTown = assert(places.economicTown(accepted.destination))
local deliveredGood = goods.get(accepted.good)
local before = jobs.saturation(c.needs, economicTown, deliveredGood, c.now())
F.drive(c, a, accepted.destination)
T.check(c:deliver(), 'delivery uses the saved business point')
T.near(jobs.saturation(c.needs, economicTown, deliveredGood, c.now()), before + jobs.DELIVERY_DROP, 1e-9,
  'business delivery credits the town once')
T.eq(c.needs[accepted.destination.id .. ':' .. deliveredGood.id], nil, 'business has no duplicate economic state')
T.check(not c:deliver(), 'a finished delivery cannot be credited again')
T.near(jobs.saturation(c.needs, economicTown, deliveredGood, c.now()), before + jobs.DELIVERY_DROP, 1e-9,
  'second delivery attempt cannot change town saturation')

F.advance(c, 1)
local fallback = assert(find(c:view().town.jobs, function(j) return j.allowed and not j.byRoad end))
measuredMetres = nil
T.check(c:takeJob(fallback.id), 'an unmeasured fallback offer starts a route')
F.advance(c, 10)
T.eq(c.load.jobId, fallback.id, 'routing timeout still collects the requested job')
T.eq(c.load.pay, fallback.pay, 'routing failure locks the existing estimated quote')

-- Only one mapped business in a remote non-town origin, with a town available in this synthetic band.
local townFallback = c.freight:candidates(stops[#stops], jobs.FILTERS.medium)
for _, row in ipairs(townFallback) do T.check(row.place.id ~= stops[#stops].id, 'fallback excludes the origin') end
local townOrigin = pin(1000, location.destination(town, 90, 251), 'Town fallback test')
local solo = jobs.board(townOrigin, 0, {}, 1, 'short', function()
  return { { place = town, km = jobs.roadKm(townOrigin, town) } }
end)
T.eq(#solo, 3, 'one eligible fallback serves one offer of each good')
T.eq(solo[1].destination.id, town.id, 'business-to-town uses the same generator')
local tooClose = pin(1010, location.destination(pickup, 90, 249.9), 'Short of minimum')
local exact = pin(1011, location.destination(pickup, 90, 250), 'Minimum distance')
local function candidates(from)
  return { { place = tooClose, km = jobs.roadKm(from, tooClose) }, { place = exact, km = jobs.roadKm(from, exact) } }
end
local minimum = jobs.board(origin, 0, {}, 1, 'short', candidates)
T.eq(#minimum, 3, 'only the eligible destination gets offers')
T.eq(minimum[1].to, exact.id, 'exactly 250 geographic metres is allowed')
local townToBusiness = jobs.board(town, 0, {}, 1, 'short', function()
  return { { place = origin, km = jobs.roadKm(town, origin) } }
end)
T.check(not find(townToBusiness, function(j) return j.to == origin.id end), 'the minimum also applies to town-to-business offers')
local remote = pin(9999, { latitude = 1, longitude = -140 }, 'Remote pickup')
local remoteTo = pin(9998, location.destination(remote, 90, 150000), 'Remote warehouse')
local remoteBoard = jobs.board(remote, 0, {}, 0, 'long', function()
  return { { place = remoteTo, km = jobs.roadKm(remote, remoteTo) } }
end)
T.eq(remoteBoard[1].from, remote.id, 'a remote business generates its own offers without a town')
T.check(remoteBoard[1].id ~= first.id, 'different origins have different offer identities')

-- The catalogue pin, not a routed road position or shared entrance, determines the economy.
local bricks, parts = goods.get('bricks'), goods.get('parts')
local shortTime
for i = 0, 20000 do
  local now = i * jobs.SHORTAGE_SECONDS
  if jobs.shortage(town, bricks, now) and not jobs.shortage(town, parts, now)
      and not jobs.shortage(town, bricks, now + jobs.SHORTAGE_SECONDS) then
    shortTime = now
    break
  end
end
assert(shortTime, 'fixture finds a brick-only shortage that expires')
local function quote(stop, good, now)
  return jobs.quote({ from = remote.id, origin = remote, to = stop.id, destination = stop,
    good = good.id, km = 10 }, 20, {}, now)
end
local townQuote = quote(town, bricks, shortTime)
local businessQuote = quote(origin, bricks, shortTime)
T.eq(places.economicTown(origin), town, 'business takes the economy of its town circle')
T.check(townQuote.shortage and businessQuote.shortage, 'the same shortage reaches town and business offers')
T.near(businessQuote.factor, townQuote.factor, 1e-9, 'exactly the native shortage multiplier and cap')
T.check(not quote(origin, parts, shortTime).shortage, 'other commodities are ineligible')
local expired = shortTime + jobs.SHORTAGE_SECONDS
T.check(not quote(town, bricks, expired).shortage and not quote(origin, bricks, expired).shortage,
  'town and business shortages expire together')
T.eq(places.economicTown(remoteTo), nil, 'the remote business belongs to no town')
T.eq(quote(remoteTo, bricks, shortTime).factor, 1, 'remote business has neutral demand')
T.done('Unified freight boards and routing')
