local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local jobs = require('earthFreight/jobs')
local places = require('earthFreight/places')


local catalog = require('earthFreight/freightCatalog')
local depots = require('earthFreight/freightDepots')
local depot = require('earthFreight/depotFreight')

-- Compare the bounded provider with exhaustive distance ordering. Use the
-- native board itself as reference, with town-only jobs and shortages skipped
-- for independent business IDs. Keep the actual quote on production offers.
local function exhaustive(origin, list, seed, filter)
  local destinations, shortage, drop, quote = jobs.destinations, jobs.shortage, jobs.dropJob, jobs.quote
  jobs.destinations = function() return list end
  jobs.shortage = function() return false end
  jobs.dropJob = function() end
  jobs.quote = function() return {factor=1} end
  local board = jobs.board(origin, seed, {}, 50000, filter)
  jobs.destinations, jobs.shortage, jobs.dropJob, jobs.quote = destinations, shortage, drop, quote
  return board
end
for _, spec in ipairs({{'Belgium',50.65391,5.43912}, {'Munich',48.24042,11.63064},
    {'Alice Springs',-23.77649,133.87567}}) do
  local origin = depot.stop({latitude=spec[2],longitude=spec[3],depot={heading=0,height=10}},'Test')
  origin.latitude, origin.longitude = spec[2], spec[3]
  T.check(depot.isStop(origin), 'owned pickup')
  places.ensure(origin)
  local db = catalog.new()
  local provider = depots.new({}, {}, function() end, db)
  local reference = catalog.new():within(origin,0,300,nil,origin.id)
  local function supply(...) return provider:candidates(...) end
  for _, filter in ipairs({'any','short','medium','long'}) do
    local band = jobs.FILTERS[filter] or {0,60}
    local list = {}
    for _, row in ipairs(reference) do
      local km = row.metres / 1000
      if km > band[1] and km <= band[2] and jobs.freightDistanceAllowed(origin,row.place,row.metres) then
        list[#list+1] = {place=row.place,km=km}
      end
    end
    T.check(#list > 0, spec[1] .. ' fixture has businesses in ' .. filter)
    -- A business pickup sends loads to towns too.
    local towns = 0
    for _, town in ipairs(places.within(origin, band[2] * 1000 / places.ROAD_FACTOR)) do
      local metres = places.roadEstimate(origin, town)
      if metres > band[1] * 1000 and metres <= band[2] * 1000 and jobs.freightDistanceAllowed(origin, town, metres) then
        list[#list+1] = {place=town,km=metres/1000}
        towns = towns + 1
      end
    end
    table.sort(list, function(a, b) return a.km < b.km or a.km == b.km and a.place.id < b.place.id end)
    local distances = {}
    for _, seed in ipairs({0,1,17}) do
      -- Town shortages move the first job of a good; the reference skips them, so both do here.
      local shortage = jobs.shortage
      jobs.shortage = function() return false end
      local board = jobs.board(origin,seed,{},50000,filter,supply)
      jobs.shortage = shortage
      local expected = exhaustive(origin,list,seed,filter)
      T.eq(#board,#expected,'standard cargo count')
      if #list >= 3*jobs.ROUNDS+jobs.LONG_HAULS then T.eq(#board,3*jobs.ROUNDS+jobs.LONG_HAULS,spec[1] .. ' ' .. filter .. ' a full board') end
      local kinds = {}
      for _, j in ipairs(board) do kinds[j.destination.type == 'business' and 'business' or 'town'] = true end
      if towns > 0 then T.check(kinds.town and kinds.business, spec[1] .. ' ' .. filter .. ' sends loads to towns and businesses') end
      for i,j in ipairs(board) do
        T.eq(j.to, expected[i].to, spec[1] .. ' ' .. filter .. ' target ' .. i)
        T.eq(j.good, expected[i].good,'native cargo')
        T.eq(j.jackpot, expected[i].jackpot,'native seeded jackpot')
        T.check(j.km > band[1] and j.km <= band[2], 'in band')
        if seed==0 then distances[i]=string.format('%.2f',j.km) end
      end
      if filter=='long' then
        local farthest = 0
        for _, j in ipairs(board) do farthest = math.max(farthest, j.km) end
        T.check(farthest>60,'regional reach')
        local before=db:cacheStats()
        jobs.shortage = function() return false end
        local repeated=jobs.board(origin,seed,{},50000,filter,supply)
        jobs.shortage = shortage
        T.eq(repeated[1].id,board[1].id,'same seed')
        T.eq(db:cacheStats().loads,before.loads,'no equivalent reload')
        T.eq(db:cacheStats().searches,before.searches,'no equivalent rescan')
        T.eq(db:cacheStats().evictions,before.evictions,'no warm eviction')
      end
    end
    print(spec[1],filter,#list,table.concat(distances,', '))
  end
end
T.done('Regional freight selection')
