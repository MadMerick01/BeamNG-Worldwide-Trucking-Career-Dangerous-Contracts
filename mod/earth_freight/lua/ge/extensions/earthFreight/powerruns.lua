-- Power runs (MadMerick, 7 Dec: "mine to power plant deliveries of solids, as a parallel task like fuel runs"): coal
-- loaded at a real coal mine and hauled 30 to 250 km to a real, working coal-fired power plant, for BeamNG.Earth's
-- steam plumes and cooling towers. Shown on their own Power runs card, never on a town's board, and paid like a fuel
-- run: in a straight line with distance past 20 km.
-- Where things are:
-- - The mine: OpenStreetMap's mapped coal mines (resource=coal), which the HUD looks up on the web as it does for real
--   businesses. One mine is found for each square degree the truck is in (the nearest to the square's middle, so the
--   same for every player), remembered with the businesses, and loaded at the road nearest its middle.
-- - The plants: BeamNG.Earth's own world list of power plants (1.11 and later, the list its map's Power plants layer
--   and its steam plumes come from), asked around the mine. That is not part of Earth's modding API yet, so the
--   adapter reads it from Earth's core and an Earth without it simply offers no runs.
-- A run is delivered stopped within business.RADII.power_plant metres of the plant's middle. Pure maths and picks
-- first, then the controller's side.
local location = require('earthFreight/location')
local places = require('earthFreight/places')
local goods = require('earthFreight/goods')
local jobs = require('earthFreight/jobs')
local business = require('earthFreight/business')
local trailers = require('earthFreight/trailers')
local rockets = require('earthFreight/rockets')
local fuelruns = require('earthFreight/fuelruns')
local distanceUnits = require('earthFreight/distanceUnits')
local M = {}

-- One-line settings. Tune these after testing in game.
-- A run is this many km by road (the straight line times places.ROAD_FACTOR), from the mine to the plant.
M.MIN_KM, M.MAX_KM = 30, 250
-- The card offers one run in each band (road km), a shorter and a longer one, each to one of the PICK_FROM biggest
-- plants in it. The runs change after every job.
M.BANDS = { { 30, 100 }, { 100, 250 } }
M.PICK_FROM = 4
-- Pay as a fuel run (fuelruns.distanceFactor and roadBonus), times BONUS.
M.BONUS = 1
-- The mine is looked for within MINE_SEARCH_KM of the middle of the square degree the truck is in, then once more
-- within MINE_WIDER_KM, and shown on the card while it is within MINE_REACH_KM of the truck: a far mine is still
-- offered, as its Teleport is free (MadMerick, 7 Dec: "even if it's 500 km away or more"). A mine already on the
-- card stays while the truck is within KEEP_MINE_KM of it, so crossing into the next square on the way in doesn't
-- swap it.
M.CELL_DEGREES, M.MINE_SEARCH_KM, M.MINE_WIDER_KM, M.MINE_REACH_KM, M.KEEP_MINE_KM = 1, 150, 800, 1000, 20
-- Earth is asked for the plants within this many km of the mine (the longest run in a straight line), and asked
-- again after PLANT_RETRY_SECONDS when it gave no answer.
M.PLANT_ASK_KM = math.ceil(M.MAX_KM / places.ROAD_FACTOR)
M.PLANT_RETRY_SECONDS = 60
-- The fuel letter of Earth's coal plants, and the good a run carries.
M.COAL_FUEL, M.GOOD = 'C', 'coal'

local function round10(n) return math.floor(n / 10 + 0.5) * 10 end

-- The square degree a point is in, as a business key ('n33e151:coalmine'), and its middle.
function M.cell(point)
  if not location.valid(point) then return nil end
  local d = M.CELL_DEGREES
  local row, col = math.floor(point.latitude / d), math.floor(point.longitude / d)
  local key = (row < 0 and ('s' .. -row) or ('n' .. row)) .. (col < 0 and ('w' .. -col) or ('e' .. col)) .. ':coalmine'
  return key, { latitude = math.min(89.9, (row + 0.5) * d), longitude = (col + 0.5) * d }
end

-- A clean copy of the plants Earth gave: its working coal plants, as { id, name, latitude, longitude, mw }. An id
-- is made safe for the HUD (letters, digits and _), and a plant with no name is called after its kind.
function M.cleanPlants(items)
  local out = {}
  for _, p in ipairs(type(items) == 'table' and items or {}) do
    if type(p) == 'table' and p.fuel == M.COAL_FUEL and p.closed ~= true and location.valid({ latitude = p.lat, longitude = p.lon }) then
      local id = tostring(p.id or ''):lower():gsub('[^%w]', '_'):sub(1, 40)
      if id == '' then id = string.format('%d_%d', math.floor(p.lat * 1e4), math.floor(p.lon * 1e4)):gsub('-', 'm') end
      local name = type(p.name) == 'string' and p.name or ''
      out[#out + 1] = { id = id, name = name, latitude = p.lat, longitude = p.lon, mw = tonumber(p.mw) }
    end
  end
  return out
end

-- A plant as the business it is delivered at; nil when it doesn't check out.
function M.plantBusiness(plant, town)
  local name = plant.name ~= '' and plant.name or 'Coal power plant'
  return business.clean({ name = name, kind = 'power_plant', latitude = plant.latitude, longitude = plant.longitude }, town)
end

-- The town a mine or plant belongs to: the nearest place to it, with its tiles loaded first.
function M.townOf(point)
  places.ensure(point)
  local n = places.nearest(point, 1)[1]
  return n and n.place or nil
end

-- What a power run pays for this many units of coal: its distance as a fuel run, BONUS and its road bonus, plus the
-- base bonus (see jobs.quote; shareAt is the same). Shaped like jobs.quote's answer.
function M.quote(job, units, shareAt)
  local good, from, to = goods.get(job.good), places.get(job.from), places.get(job.to)
  local extra = jobs.baseExtra(shareAt, from, to)
  local road = fuelruns.roadBonus(from, to) + extra
  local base = jobs.weightPay(units * (good.payKg or good.kg)) * (good.rate or 1) * jobs.PAY_PERCENT / 100 * fuelruns.distanceFactor(job.km)
  return { pay = units > 0 and math.max(10, round10(base * M.BONUS * road)) or 0, base = round10(base), factor = M.BONUS,
    need = 1, road = road, baseBonus = extra > 0 and extra or nil, shortage = false, level = 'power' }
end

-- The runs on offer from a mine to these plants, for a seed (the controller's count of jobs done): one in each band,
-- to one of its PICK_FROM biggest plants, nearest first. mine is the mine's business, mineTown its town.
function M.offers(mine, mineTown, plants, seed)
  seed = tostring(seed or 0)
  local inBand = {}
  for i in ipairs(M.BANDS) do inBand[i] = {} end
  for _, p in ipairs(plants or {}) do
    local km = (places.roadEstimate(mine, p) or 0) / 1000
    for i, band in ipairs(M.BANDS) do
      if km > band[1] and km <= band[2] then table.insert(inBand[i], { plant = p, km = km }) end
    end
  end
  local out = {}
  for i, list in ipairs(inBand) do
    table.sort(list, function(a, b)
      local am, bm = a.plant.mw or 0, b.plant.mw or 0
      if am ~= bm then return am > bm end
      return a.plant.id < b.plant.id
    end)
    local pool = {}
    for k = 1, math.min(M.PICK_FROM, #list) do pool[k] = list[k] end
    local tries = #pool
    local start = #pool > 0 and math.floor(jobs.hash01(mineTown.id .. ':' .. seed .. ':powerrun:' .. i) * #pool) or 0
    for t = 0, tries - 1 do
      local x = pool[(start + t) % #pool + 1]
      local town = M.townOf(x.plant)
      local plant = town and M.plantBusiness(x.plant, town)
      if plant then
        out[#out + 1] = { id = 'power_' .. x.plant.id, good = M.GOOD, from = mineTown.id, to = town.id, km = x.km,
          powerRun = true, plant = plant, mw = x.plant.mw }
        break
      end
    end
  end
  table.sort(out, function(a, b) if a.km ~= b.km then return a.km < b.km end return a.id < b.id end)
  return out
end

local ON_FOOT = 'You are on foot. Get back in your car first.'

-- The controller's side: the Power runs card, the mine and the plants, the GPS and loading at the mine. Delivery
-- itself is a town job's at a business (core.lua deliver), at the plant.
function M.attach(c)
  -- The mine for the card, or nil, and how far it is: the one already shown while the truck is near it, else the
  -- one found for the truck's square degree, when it is within MINE_REACH_KM.
  function c:powerMine(current)
    local list = self:businesses()
    local kept = self.powerMineKey and list[self.powerMineKey]
    if kept and not kept.none then
      local d = location.distance(current, kept)
      if d and d <= M.KEEP_MINE_KM * 1000 then return business.clean(kept), d, self.powerMineKey end
    end
    local key = M.cell(current)
    local found = key and list[key]
    if not found or found.none then self.powerMineKey = nil; return nil end
    local d = location.distance(current, found)
    if not d or d > M.MINE_REACH_KM * 1000 then self.powerMineKey = nil; return nil end
    self.powerMineKey = key
    return business.clean(found), d, key
  end

  -- What the HUD should look up: the coal mine of the truck's square degree, while none is known for it.
  function c:powerMineWanted(current)
    if self.load or not location.valid(current) then return nil end
    local key, middle = M.cell(current)
    if not key or self:businesses()[key] then return nil end
    return { key = key, latitude = middle.latitude, longitude = middle.longitude, good = 'coalmine',
      metres = M.MINE_SEARCH_KM * 1000, widerMetres = M.MINE_WIDER_KM * 1000 }
  end

  -- The HUD found the coal mine for a square degree (name percent-encoded, as for a business).
  function c:setMine(key, name, kind, latitude, longitude)
    local current = self.lastSample and self.lastSample.valid and self.lastSample or nil
    local wanted = self:powerMineWanted(current)
    if not wanted or key ~= wanted.key or kind ~= 'coal_mine' then return false end
    local found = business.clean({ name = business.decode(name), kind = kind, latitude = latitude, longitude = longitude })
    local middle = select(2, M.cell(current))
    local d = found and location.distance(middle, found)
    if not found or not d or d > (M.MINE_WIDER_KM + 10) * 1000 then
      self.diag:event('coal_mine', 'refused:' .. key, 'W')
      return false
    end
    self:rememberBusiness(key, found)
    self.diag:event('coal_mine', key)
    return true
  end

  function c:noMine(key)
    local current = self.lastSample and self.lastSample.valid and self.lastSample or nil
    local wanted = self:powerMineWanted(current)
    if not wanted or key ~= wanted.key then return false end
    self:rememberBusiness(key, { none = true })
    self.diag:event('coal_mine', 'none:' .. key)
    return true
  end

  -- Whether Earth can be asked for its power plants.
  function c:earthPlants()
    return self.adapter.askPlants ~= nil and self.adapter:canAskPlants() == true
  end

  -- Asks Earth for the plants round the mine on the card, once a mine, and picks up its answer.
  function c:watchPlants()
    if self.load or not self.powerMineKey or not self:earthPlants() then return end
    local key = self.powerMineKey
    local mine = business.clean(self:businesses()[key] or {})
    if not mine then return end
    local p = self.powerPlants
    if p and p.key == key and p.list then return end
    if p and p.key == key and p.ask then
      local answer = self.adapter:takePlants(p.ask)
      if answer then
        if answer.error then
          self.diag:event('power_plants', 'failed:' .. tostring(answer.error), 'W')
          self.powerPlants = { key = key, failedAt = self.clock }
        else
          self.powerPlants = { key = key, list = M.cleanPlants(answer.items) }
          self.diag:event('power_plants', key .. ':' .. #self.powerPlants.list)
        end
      elseif self.clock - p.at > M.PLANT_RETRY_SECONDS then
        self.powerPlants = nil
      end
      return
    end
    if p and p.key == key and p.failedAt and self.clock - p.failedAt < M.PLANT_RETRY_SECONDS then return end
    local ask = self.adapter:askPlants(mine, M.PLANT_ASK_KM)
    -- Not sent (Earth's companion server not connected yet): asked again a little later.
    self.powerPlants = ask and { key = key, ask = ask, at = self.clock } or { key = key, failedAt = self.clock - M.PLANT_RETRY_SECONDS + 5 }
  end

  -- The runs on offer from the mine on the card now.
  function c:powerRunOffers(mine)
    local p = self.powerPlants
    if not mine or not p or p.key ~= self.powerMineKey or not p.list then return {} end
    local town = M.townOf(mine)
    if not town then return {} end
    local progression = self.profile and self.profile.progression
    return M.offers(mine, town, p.list, progression and progression.jobsDone or 0)
  end

  function c:atMine(current, mine)
    local d = current and mine and location.distance(current, mine)
    return d ~= nil and d <= business.radius(mine)
  end

  -- Why a power run cannot be loaded now, or nil when it can.
  function c:powerRunProblem(current, mine)
    if not self.profile or self.error or self.state ~= 'READY' or not self.arrived then return 'Power runs are unavailable right now.' end
    if self.load then return 'Deliver or abandon your job first.' end
    if self.vipRun then return 'Drop your VIP off first.' end
    if self.rockets then return rockets.TAKE_PROBLEM end
    if not mine then return 'There is no coal mine within ' .. distanceUnits.km(M.MINE_REACH_KM, '%d') .. '.' end
    if self.hire then return self:awayText() end
    if self.onFoot then return ON_FOOT end
    if not self:atMine(current, mine) then
      return 'Drive to ' .. mine.name .. ' and stop within ' .. business.radius(mine) .. ' m of the spot to load.'
    end
    if not self.odometer:stopped() then return 'Stop the truck to load.' end
    if self.pendingParts or self.pendingCar or self.pendingTrailerParts or self.pendingTrailer then return 'Settle your garage bill first.' end
    if self.stranded then return 'You teleported without paying for a relocation. Pay in the pop-up, or go back to where you left from.' end
    return nil
  end

  -- The Power runs card: the mine, how far, and the runs with what they pay this truck. Not shown while on a job.
  function c:powerRunsView(current)
    if not current or self.load or not self.profile or self.error or self.state ~= 'READY' or not self.arrived then return nil end
    local out = { minKm = M.MIN_KM, maxKm = M.MAX_KM, reachKm = M.MINE_REACH_KM, earth = self:earthPlants() or nil }
    out.lookup = self:powerMineWanted(current)
    local mine, away = self:powerMine(current)
    out.searching = out.lookup ~= nil or nil
    if not mine then return out end
    local problem = self:powerRunProblem(current, mine)
    out.mine = { name = mine.name, latitude = mine.latitude, longitude = mine.longitude }
    out.distanceMetres = away
    out.direction = away and away > 0 and location.compassPoint(location.bearing(current, mine)) or nil
    out.atMine = self:atMine(current, mine)
    out.gps = self.gpsMine == self.powerMineKey or nil
    out.teleportAllowed = not out.atMine and self:mineTripProblem(current, mine) == nil
    out.teleporting = self.booking ~= nil and self.booking.id == 'mine' and self.bookingTeleportAt ~= nil
      and self.clock - self.bookingTeleportAt < 30 or nil
    out.problem = problem
    local p = self.powerPlants
    out.finding = out.earth and not (p and p.key == self.powerMineKey and p.list) or nil
    out.runs = {}
    for _, job in ipairs(self:powerRunOffers(mine)) do
      local q, to, good = self:jobQuote(job), places.get(job.to), goods.get(job.good)
      local road = q.road - (q.baseBonus or 0)
      out.runs[#out.runs + 1] = { id = job.id, plant = job.plant.name, to = to.name, toId = to.id, region = to.region,
        mw = job.mw, distanceMetres = job.km * 1000, pay = q.pay, units = q.units, kg = q.kg, unitKg = good.kg,
        road = road > 1.005 and road or nil,
        basePercent = q.baseBonus and math.floor(q.baseBonus / road * 100 + 0.5) or nil,
        tollTo = q.toll and q.toll.owner or nil, gps = self.gpsPowerRun == job.id or nil,
        allowed = problem == nil and q.units > 0 }
    end
    return out
  end

  local function sampleNow(self) return self.lastSample and self.lastSample.valid and self.lastSample or nil end

  -- Sets the GPS to the mine on the card.
  function c:gpsToMine()
    local current = sampleNow(self)
    local mine = current and self:powerMine(current)
    if not mine or not self.adapter.setDestination or self.state ~= 'READY' or not self.arrived or self.hire then
      self.gpsFeedback = 'The GPS cannot be set right now.'
      return false
    end
    local ok, why = self.adapter:setDestination(mine, mine.name)
    self.diag:event('gps', ok and ('coal_mine:' .. self.powerMineKey) or tostring(why), ok and 'I' or 'W')
    self.gpsTown, self.gpsContract, self.gpsDepot, self.gpsRun, self.gpsPowerRun = nil, nil, nil, nil, nil
    self.gpsMine = ok and self.powerMineKey or nil
    self.gpsPickup, self.vipGpsId = nil, nil
    self.gpsFeedback = ok and ('The GPS is set to ' .. mine.name .. '.')
      or ('Could not set the GPS. Paste ' .. string.format('%.5f, %.5f', mine.latitude, mine.longitude) .. ' into the BeamNG.Earth map instead.')
    return ok == true
  end

  -- Why the truck cannot be teleported to the mine now, or nil.
  function c:mineTripProblem(current, mine)
    if not mine then return 'There is no coal mine within ' .. distanceUnits.km(M.MINE_REACH_KM, '%d') .. '.' end
    if not self.adapter.teleport then return 'BeamNG.Earth cannot teleport right now.' end
    if self:atMine(current, mine) then return 'You are at the mine.' end
    if self.booking and self.booking.id == 'mine' then return nil end
    return self:shippingProblem()
  end

  -- Teleport to the mine: a free relocation to the mine's loading spot, and the teleport there, in one press, so the
  -- player starts the run there (as the fuel depot's Teleport).
  function c:teleportToMine()
    local current = sampleNow(self)
    local mine, _, key = nil, nil, nil
    if current then mine, _, key = self:powerMine(current) end
    local problem = self:mineTripProblem(current, mine)
    if not problem and not self.booking then
      local town = M.townOf(mine)
      if not self:book({ id = 'mine', name = mine.name, region = town and town.region,
        latitude = mine.latitude, longitude = mine.longitude }, true, true) then problem = self.shippingFeedback end
    end
    if problem then
      self.tradeFeedback = problem
      return false
    end
    -- The card stays on this mine while the truck is away.
    self.powerMineKey = key
    local ok = self:teleportToBooking()
    self.tradeFeedback = ok and ('Off to ' .. mine.name .. '. The terrain takes a few seconds to load.')
      or (self.shippingFeedback or 'BeamNG.Earth did not take the teleport.')
    return ok
  end

  local function offerById(self, jobId)
    local current = sampleNow(self)
    local mine = current and self:powerMine(current)
    for _, j in ipairs(mine and self:powerRunOffers(mine) or {}) do if j.id == jobId then return j, mine, current end end
    return nil, mine, current
  end

  -- GPS on a run, to check the route before going: the mine then the plant as one route where Earth can plan
  -- through stops, else straight to the plant.
  function c:gpsToPowerRun(jobId)
    local job, mine = offerById(self, jobId)
    if not job or not self.adapter.setDestination or self.state ~= 'READY' or not self.arrived or self.hire then
      self.gpsFeedback = 'The GPS cannot be set right now.'
      return false
    end
    local ok, why, both
    if self.adapter.setRoute then
      ok, why = self.adapter:setRoute({ { point = mine, name = mine.name }, { point = job.plant, name = job.plant.name } })
      both = ok
    end
    if not ok then ok, why = self.adapter:setDestination(job.plant, job.plant.name) end
    self.diag:event('gps', ok and ('power_run:' .. job.id .. (both and ':route' or '')) or tostring(why), ok and 'I' or 'W')
    self.gpsTown, self.gpsContract, self.gpsDepot, self.gpsRun, self.gpsMine = nil, nil, nil, nil, nil
    self.gpsPowerRun = ok and job.id or nil
    self.gpsPickup, self.vipGpsId = nil, nil
    self.gpsFeedback = ok and (both and ('The GPS shows the whole run: ' .. mine.name .. ', then ' .. job.plant.name .. '.')
      or ('The GPS is set to ' .. job.plant.name .. '.')) or 'Could not set the GPS.'
    return ok == true
  end

  -- Loads a power run at the mine: the truck and its trailer filled with coal, or the share of a full load picked on
  -- the slider (a percentage, 100 when not given) for that share of the pay, the pay locked in, and the GPS set to
  -- the plant.
  function c:takePowerRun(jobId, share)
    share = share or 100
    local job, mine, current = offerById(self, jobId)
    local problem = self:powerRunProblem(current, mine)
    if not problem and not job then problem = 'That power run is no longer on offer.' end
    local quote = job and not problem and self:jobQuote(job) or nil
    local good = goods.get(M.GOOD)
    if quote and quote.units == 0 then
      problem = 'Not enough cargo space or payload for coal: one unit takes ' .. good.slots .. ' slot and '
        .. string.format('%g', good.kg) .. ' kg. Fit a cargo box in the parts menu.'
    end
    if problem then
      self.tradeFeedback = problem
      return false
    end
    local full = quote.units
    local units, pay = jobs.share(quote.units, quote.pay, share)
    quote.units, quote.slots, quote.kg, quote.pay = units, units * good.slots, units * good.kg, pay
    self.load = { good = good.id, units = quote.units, slots = quote.slots, kg = quote.kg, pay = quote.pay,
      from = job.from, to = job.to, drivenKm = 0, toll = quote.toll, powerRun = true, business = job.plant }
    local inTrailer = trailers.split(units, full, quote.trailerUnits)
    if inTrailer > 0 then self.load.trailerUnits = inTrailer end
    self.abandonArmed, self.gpsMine, self.gpsPowerRun = false, nil, nil
    self:applyWeight()
    self.tradeFeedback = nil
    self:gpsToJob()
    self.diag:event('job_taken', string.format('power run %d kg %s -> %s %.0f km for %d', quote.kg, job.from, job.plant.name,
      job.km, quote.pay))
    self:saveNowOrSoon('your new job')
    return true
  end
end

return M
