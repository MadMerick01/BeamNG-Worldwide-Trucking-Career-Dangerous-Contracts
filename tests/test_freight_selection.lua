local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local jobs = require('earthFreight/jobs')
local places = require('earthFreight/places')


local depots = require('earthFreight/freightDepots')
local depot = require('earthFreight/depotFreight')
local location = require('earthFreight/location')

-- The business catalogue isn't shipped for now, so each origin gets a made-up one: businesses on many bearings, from
-- 1 km to about 290 km out, so every distance band has plenty to choose from.
local function nearbyCatalog(origin)
  local tiles, n = {}, 0
  for ring = 1, 60 do
    local metres = ring * ring * 80 + ring * 300
    for bearing = 0, 330, 30 do
      n = n + 1
      local p = location.destination(origin, (bearing + ring * 7) % 360, metres)
      local key = places.tileKey(p.latitude, p.longitude)
      tiles[key] = (tiles[key] or '') .. string.format('%032x\t%.7f\t%.7f\t1\tBusiness %d\n', n, p.latitude, p.longitude, n)
    end
  end
  return F.freightCatalog(tiles)
end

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
  local db = nearbyCatalog(origin)
  local provider = depots.new({}, {}, function() end, db)
  local reference = nearbyCatalog(origin):within(origin,0,300,nil,origin.id)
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
    local distances = {}
    for _, seed in ipairs({0,1,17}) do
      local board = jobs.board(origin,seed,{},50000,filter,supply)
      local expected = exhaustive(origin,list,seed,filter)
      T.eq(#board,4,'standard cargo count')
      for i,j in ipairs(board) do
        T.eq(j.to, expected[i].to, spec[1] .. ' ' .. filter .. ' target ' .. i)
        T.eq(j.good, expected[i].good,'native cargo')
        T.eq(j.jackpot, expected[i].jackpot,'native seeded jackpot')
        T.check(j.km > band[1] and j.km <= band[2], 'in band')
        if seed==0 then distances[i]=string.format('%.2f',j.km) end
      end
      if filter=='long' then
        T.check(math.max(board[1].km,board[2].km,board[3].km,board[4].km)>60,'regional reach')
        local before=db:cacheStats()
        local repeated=jobs.board(origin,seed,{},50000,filter,supply)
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
