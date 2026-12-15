local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local geo = require('earthFreight/location')
local depots = require('earthFreight/freightDepots')
local catalog = require('earthFreight/freightCatalog')
local places = require('earthFreight/places')
local origin = F.PENRITH
local function east(m) return geo.destination(origin, 90, m) end
local function record(i, point)
  return string.format('%032x\t%.9f\t%.9f\t1\tWarehouse %d\n', i, point.latitude, point.longitude, i)
end
local directory = F.freightCatalog({ s35e150 = record(1, origin) .. record(2, east(700)) })
local raw, broad = directory.within, 0
function directory:within(point, lo, hi, ...)
  if hi >= 8 then broad = broad + 1 end
  return raw(self, point, lo, hi, ...)
end
local a = F.adapter()
local c, _, _, garage = F.controller({ adapter = a, freightScene = {}, freightCatalog = directory })
garage.fitted.box = 'pickup_cargo_load_box_m'
F.advance(c, 4)
local warm = directory:cacheStats().searches
for i = 1, 100 do a.pose = east(i / 100); c:tick(0.1); c:view() end
T.eq(directory:cacheStats().searches, warm, 'jitter and repeated views use cached local results')
T.eq(broad, 0, 'no destination searches while closed at a business')
c:setFreightPanel('route')
c:setJobDistance('long') -- preference restore
F.advance(c, 2)
T.eq(broad, 0, 'restored filter and unrelated panel do not browse')
c:setFreightPanel('town')
c:setJobDistance('short')
F.advance(c, 1)
T.check(#c:view().town.jobs > 0 and broad > 0, 'opening eligible Dispatch produces jobs')
local after = broad
F.advance(c, 3)
T.eq(broad, after, 'unchanged board reuses destination results')
c:setJobDistance('long')
c:tick(0.1)
T.check(broad > after, 'filter refreshes the board')
local open = c.browsing.offers
local calls = broad
c:setFreightPanel(nil)
c:tick(0.1)
c:setFreightPanel('town')
c:tick(0.1)
T.eq(c.browsing.offers, open, 'reopening uses the cached board')
c.freight:invalidate()
c:tick(0.1)
T.eq(c.browsing.offers, open, 'local catalogue refresh leaves regional results intact')
T.eq(broad, calls, 'no repeated query on reopen or local refresh')
c.profile.progression.jobsDone = (c.profile.progression.jobsDone or 0) + 1
c:tick(0.1)
T.check(c.browsing.offers ~= open, 'progression invalidates an open board')
local advanced = c.browsing.offers
c.now = function() return 10000000000 end
c:tick(0.1)
T.check(c.browsing.offers ~= advanced, 'new shortage window invalidates an open board')
c:setFreightPanel(nil)
after = broad
F.drive(c, a, east(510))
T.eq(broad, after, 'driving after closing does not search destinations')

local made, deleted = 0, 0
local scene = {
  signSite = function() return {} end,
  showSign = function(_, old)
    if old then return old end
    made = made + 1
    return { delete = function() deleted = deleted + 1 end }
  end,
}
local one = F.freightCatalog({ s35e150 = record(1, origin) })
local d = depots.new({ watchEntranceFrame = function() return function() end end }, scene, function() end, one)
d:update(east(601), nil, 1)
T.eq(made, 0, 'outside activation')
d:update(east(599), nil, 2)
T.eq(made, 1, 'inside activation')
T.check(not d:proximity(one:within(origin, 0, 1)[1].place, east(599), false), 'flag visibility cannot enable pickup')
d:update(east(799), nil, 3)
T.eq(deleted, 0, 'retained in hysteresis band')
d:update(east(801), nil, 4)
T.eq(deleted, 1, 'unloaded beyond 800 m')
local generation = d.generation
d:update(east(1100), nil, 5)
T.eq(d.generation, generation, '499 metres from last search')
d:update(east(1102), nil, 5.1)
T.eq(d.generation, generation + 1, '501 metres forces immediate refresh')
local before = one:cacheStats().searches
d:invalidate()
d:update(east(1103), nil, 5.2)
T.eq(one:cacheStats().searches, before + 1, 'teleport refreshes even inside threshold')
for _, distance in ipairs({ 300, 9000, 90000 }) do
  local sparse = F.freightCatalog({ s35e150 = record(1, east(distance)) })
  local tracker = depots.new({}, {}, function() end, sparse)
  tracker:update(origin, nil, 0)
  local marker = tracker:compass(origin, 0, false)
  T.eq(marker ~= nil, distance < 50000, 'bounded compass at ' .. distance)
  local n = sparse:cacheStats().searches
  T.eq(n, distance == 300 and 1 or distance == 9000 and 3 or 4, 'expansion stops at first success')
  for i = 1, 20 do tracker:update(origin, nil, i); tracker:compass(origin, i, false) end
  T.eq(sparse:cacheStats().searches, n, 'positive and negative compass answers persist')
end

-- Compare the bounded selector against a full ordered scan of the shipped data.
for _, sample in ipairs({ {'Belgium', 50.65391, 5.43912, 35322}, {'Munich', 48.24042, 11.63064},
    {'Alice Springs', -23.77649, 133.87567, 16} }) do
  local point = { latitude = sample[2], longitude = sample[3] }
  local db = assert(catalog.new())
  local full = db:within(point, 0, 300)
  if sample[4] then T.eq(#full, sample[4], sample[1] .. ' coverage') end
  for _, ranked in ipairs({false, true}) do
    local rank = ranked and places.businessRank or nil
    if ranked then full = db:within(point, 0, 300, nil, nil, rank) end
    local function query() return db:within(point, 0, 300, 6, nil, rank, nil, ranked and 'ranked') end
    local first = query()
    for i = 1, 6 do T.eq(first[i].place.id, full[i].place.id, sample[1] .. ' ordered result ' .. i) end
    local stats = db:cacheStats()
    for i = 1, 30 do query() end
    T.eq(db:cacheStats().loads, stats.loads, 'no warm tile reconstruction')
    T.eq(db:cacheStats().evictions, stats.evictions, 'no warm eviction')
    T.check(stats.records <= catalog.CACHE_RECORDS, 'bounded record count')
  end
  print(sample[1], #full, db:cacheStats().records, db:cacheStats().reused)
end
T.done('Freight performance')
