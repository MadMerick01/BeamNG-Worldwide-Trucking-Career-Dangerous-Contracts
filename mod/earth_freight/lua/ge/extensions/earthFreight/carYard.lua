-- The Car yard on the Garage page (MadMerick, 20 Dec): the base version of every car and truck the game comes with,
-- new, sorted by the licence each needs, so the player sees what the next licence lets them buy instead of guessing.
-- Every player sees the same cars at the same prices: each is our own config in the mod's vehicles folder
-- (earth_freight_base.pc, with the model's own default parts, and an info file with its price and Body Style), never a
-- config from the player's own folders. A model the player's game doesn't have is left out. Buy brings the car out in
-- place of the player's and opens the usual new car bill (workshop.lua): Buy keeps it, Get my car back undoes it.
local M = {}

-- The config every car in the yard comes out as.
M.KEY = 'earth_freight_base'

-- The cars, by the game's model names, at their prices. The licence each needs is licence.MODEL_CLASS with its Body
-- Style, as for any car.
M.CARS = {
  { model = 'wigeon', name = 'Ibishu Wigeon', price = 6000 },
  { model = 'autobello', name = 'Autobello Piccolina', price = 9000 },
  { model = 'miramar', name = 'Ibishu Miramar', price = 11000 },
  { model = 'covet', name = 'Ibishu Covet', price = 12000 },
  { model = 'coupe', name = 'Ibishu 200BX', price = 14000 },
  { model = 'pessima', name = 'Ibishu Pessima', price = 15000 },
  { model = 'burnside', name = 'Burnside Special', price = 15000 },
  { model = 'sunburst', name = 'Hirochi Sunburst', price = 21000 },
  { model = 'vivace', name = 'Cherrier Vivace', price = 22000 },
  { model = 'etki', name = 'ETK I-Series', price = 23000 },
  { model = 'bx', name = 'Ibishu BX-Series', price = 24000 },
  { model = 'sbr', name = 'Hirochi SBR4', price = 45000 },
  { model = 'bolide', name = 'Civetta Bolide', price = 60000 },
  { model = 'pigeon', name = 'Ibishu Pigeon', price = 8000 },
  { model = 'nine', name = 'Bruckell Nine', price = 12000 },
  { model = 'legran', name = 'Bruckell LeGran', price = 20000 },
  { model = 'bluebuck', name = 'Gavril Bluebuck', price = 22000 },
  { model = 'fullsize', name = 'Gavril Grand Marshal', price = 24000 },
  { model = 'moonhawk', name = 'Bruckell Moonhawk', price = 25000 },
  { model = 'hopper', name = 'Ibishu Hopper', price = 25000 },
  { model = 'wendover', name = 'Soliad Wendover', price = 26000 },
  { model = 'lansdale', name = 'Soliad Lansdale', price = 28000 },
  { model = 'bastion', name = 'Bruckell Bastion', price = 30000 },
  { model = 'barstow', name = 'Gavril Barstow', price = 30000 },
  { model = 'midtruck', name = 'Autobello Stambecco', price = 32500 },
  { model = 'roamer', name = 'Gavril Roamer', price = 35000 },
  { model = 'etk800', name = 'ETK 800-Series', price = 45000 },
  { model = 'etkc', name = 'ETK K-Series', price = 55000 },
  { model = 'scintilla', name = 'Civetta Scintilla', price = 120000 },
  { model = 'pickup', name = 'Gavril D-Series', price = 30000 },
  { model = 'van', name = 'Gavril H-Series', price = 32000 },
  { model = 'md_series', name = 'Gavril MD-Series', price = 70000 },
  { model = 'us_semi', name = 'Gavril T-Series', price = 120000 },
  -- A three-axle flatbed T-Series (MadMerick, 20 Dec), so the Heavy Rigid lot has a truck: our own config with the
  -- game's own parts and its picture. Its game weight isn't known before it's out, so it's listed as a Heavy Rigid.
  { model = 'us_semi', key = 'earth_freight_base_6x4', name = 'Gavril T-Series 6x4 flatbed', price = 140000, class = 'HR',
    preview = '/vehicles/us_semi/earth_freight_base_6x4.jpg' },
  { model = 'citybus', name = 'Wentward DT40L', price = 150000 },
}

-- The dealerships in the yard (MadMerick, 20 Dec): one for each licence class up to Heavy Rigid, with Learner and Car
-- each split by price into a budget lot (below under, in dollars) and a premium one. The classes above Heavy Rigid are
-- about trailers, sold at the Trailer Yard.
M.DEALERS = {
  { id = 'l_budget', class = 'L', name = 'Rust Bucket Motors', blurb = 'Cheap little runabouts', under = 20000 },
  { id = 'l_premium', class = 'L', name = 'Learner Lane Prestige', blurb = 'Small cars with some shine' },
  { id = 'c_budget', class = 'C', name = 'Family Wheels', blurb = 'Big cars, SUVs and people movers', under = 30000 },
  { id = 'c_premium', class = 'C', name = 'Grand Avenue Autos', blurb = 'Luxury and sports cars' },
  { id = 'lc', class = 'LC', name = 'Workhorse Vans & Utes', blurb = 'Vans and utes for real work' },
  { id = 'lr', class = 'LR', name = 'Light Duty Trucks', blurb = 'Your first proper truck' },
  { id = 'mr', class = 'MR', name = 'Rigid & Co.', blurb = 'Two-axle trucks and buses' },
  { id = 'hr', class = 'HR', name = 'Big Rig Barn', blurb = 'Three-axle trucks and prime movers' },
}

-- The dealership that sells a car of class index class at price, or nil.
function M.dealerFor(class, price, index)
  local fallback
  for i, d in ipairs(M.DEALERS) do
    if index(d.class) == class then
      if not d.under or price < d.under then return i end
      fallback = fallback or i
    end
  end
  return fallback
end

-- The yard's cars the game has: { model, key, config, name, price, preview }, in the order of CARS. list is the game's
-- configs (garage.lua's configs): a model is there when the game lists any config of it. Its picture is the one of the
-- game's own cheapest config of that model, the same on every machine: never one from the player's own folders.
function M.available(list)
  local have, picture = {}, {}
  for _, info in ipairs(list or {}) do
    if type(info) == 'table' and type(info.model) == 'string' then
      have[info.model] = true
      local official = info.source == nil or (type(info.source) == 'string' and info.source:find('BeamNG', 1, true))
      local ours = type(info.key) == 'string' and info.key:find(M.KEY, 1, true) == 1
      if official and type(info.preview) == 'string' and info.preview ~= '' and not ours then
        local best, value = picture[info.model], tonumber(info.value) or math.huge
        if not best or value < best.value or (value == best.value and info.key < best.key) then
          picture[info.model] = { value = value, key = info.key, preview = info.preview }
        end
      end
    end
  end
  local out = {}
  for _, car in ipairs(M.CARS) do
    if have[car.model] then
      local key = car.key or M.KEY
      out[#out + 1] = { model = car.model, key = key, config = 'vehicles/' .. car.model .. '/' .. key .. '.pc',
        name = car.name, price = car.price, class = car.class,
        preview = car.preview or (picture[car.model] and picture[car.model].preview) or nil }
    end
  end
  return out
end

function M.attach(c)
  local licence = require('earthFreight/licence')
  local dollars = require('earthFreight/pricing').dollars

  -- The base versions, read once.
  function c:yardBases()
    if not self.yardList and self.garage and self.garage.configs then
      local list = M.available(self.garage:configs())
      if #list > 0 then self.yardList = list end
      return list
    end
    return self.yardList or {}
  end

  -- The licence class of a car in the yard: its model's (licence.MODEL_CLASS), raised by its Body Style and the game's
  -- weight when known. A car can only turn out bigger on its bill, which checks it again. Kept per car.
  function c:yardClass(entry)
    self.yardClasses = self.yardClasses or {}
    local id = entry.model .. '/' .. entry.key
    local known = self.yardClasses[id]
    if known == nil then
      local g = self.garage
      local kg = g and g.configMass and g:configMass(entry.model, entry.config) or nil
      local body = g and g.bodyStyle and g:bodyStyle(entry.model, entry.config) or nil
      known = licence.classify({ kg = kg, body = body, model = entry.model })
      if entry.class then known = math.max(known, licence.index(entry.class)) end
      self.yardClasses[id] = known
    end
    return known
  end

  -- The Used lot and the Car yard are never open together.
  local openUsedCars = c.openUsedCars
  if openUsedCars then
    c.openUsedCars = function(self, open)
      if open then self.carYardOpen = false end
      return openUsedCars(self, open)
    end
  end

  function c:openCarYard(open)
    self.carYardOpen = open
    if open then self.usedCarsOpen = false end
    self.carFeedback = nil
  end

  -- Why a car from the yard can't be bought now, or nil: the same as for a second-hand car.
  function c:yardProblem()
    local problem = self.usedCarProblem and self:usedCarProblem()
    if problem then return (problem:gsub('Second%-hand cars are', 'The Car yard is'):gsub('second%-hand cars', 'the Car yard')) end
  end

  -- Use the same model check as workshop.checkParts. Replacing the vehicle with
  -- a trailer runs vehiclePicked, which strips loads and restores the truck.
  local trailers = require('earthFreight/trailers')
  function c:openTrailerYard()
    self:openCarYard(true)
    self.carYardOpen = 'trailers'
    local offers, kinds = {}, {}
    local g = self.garage
    for _, info in ipairs(g:configs()) do
      local model = info.model
      if kinds[model] == nil then
        kinds[model] = trailers.pickKind(g:vehicleType(model), model) == 'trailer'
      end
      if kinds[model] and info.config then
        offers[#offers + 1] = { model = model, config = info.config, name = info.name or model,
          preview = info.preview, price = trailers.pickPrice(info.value), dolly = trailers.isDolly(model) }
      end
    end
    table.sort(offers, function(a, b)
      if a.name ~= b.name then return a.name < b.name end
      return a.config < b.config
    end)
    self.yardTrailers = offers
  end

  local function trailerProblem(self)
    if self.trailerPick or self.truckBack then return 'Please wait for your truck and trailer.' end
    local problem = self:yardProblem() or self:trailerPickProblem()
    if problem then return (problem:gsub('the Car yard', 'the Trailer Yard')) end
  end

  function c:reviewYardTrailer(index)
    if self.carYardOpen ~= 'trailers' then return false end
    local offer = self.yardTrailers[index]
    if not offer or trailerProblem(self) then return false end
    if self.carryCamera then self:carryCamera() end
    if not self.garage:spawnConfig(offer.model, offer.config) then
      self.cameraCarry = nil
      self.carFeedback = 'Could not bring that trailer out. Try another one.'
      return false
    end
    self:openCarYard(false)
    return true
  end

  -- The Car yard for the Garage tab, while it is open: every class from Learner up, each with its cars, the licence
  -- held, and for a class above it how far off it is.
  function c:carYardView()
    if not self.carYardOpen then return nil end
    if self.carYardOpen == 'trailers' then
      return { trailers = self.yardTrailers, trailerYard = true, problem = trailerProblem(self) }
    end
    local list = self:yardBases()
    local problem = self:yardProblem()
    local state = self.licence and self:licence() or nil
    local held = state and licence.index(state.class) or #licence.CLASSES
    local tradeIn = self.ownedParts and self:tradeIn(self:carDamageNow()) or 0
    local balance = self.profile and self.profile.progression.balance or 0
    local classes = {}
    for i, k in ipairs(licence.CLASSES) do
      classes[i] = { id = k.id, name = k.name, cars = {}, held = i <= held or nil, mine = state and i == held or nil }
      if state and i > held then
        local left = math.max(0, k.km - (tonumber(state.km) or 0))
        classes[i].km, classes[i].price = k.km, k.price
        classes[i].left = left > 0 and math.ceil(left) or nil
        classes[i].next = i == held + 1 or nil
      end
    end
    for index, entry in ipairs(list) do
      local class = self:yardClass(entry)
      if class then
        local cost = math.max(0, entry.price - tradeIn)
        local over = class > held
        local cars = classes[class].cars
        cars[#cars + 1] = { index = index, name = entry.name, price = entry.price, preview = entry.preview,
          cost = cost, short = cost > balance and cost - balance or nil, over = over or nil,
          allowed = problem == nil and not over and self:canAfford(cost) }
      end
    end
    -- The trailers open the classes above Heavy Rigid: available from the Trailer Yard.
    for i = licence.index('HC'), #licence.CLASSES do classes[i].trailers = true end
    -- The dealerships: each one's cars, and its class's lock and how far off it is.
    local dealers = {}
    for i, d in ipairs(M.DEALERS) do
      local k = classes[licence.index(d.class)]
      dealers[i] = { id = d.id, name = d.name, blurb = d.blurb, class = d.class, className = k.name, cars = {},
        held = k.held, mine = k.mine, next = k.next, left = k.left, km = k.km, price = k.price }
    end
    for class, k in ipairs(classes) do
      for _, car in ipairs(k.cars) do
        local i = M.dealerFor(class, car.price, licence.index)
        if i then local cars = dealers[i].cars; cars[#cars + 1] = car end
      end
    end
    return { classes = classes, dealers = dealers, tradeIn = tradeIn, oldName = self.ownedParts and self.ownedParts.name or nil,
      licence = state and { id = licence.CLASSES[held].id, name = licence.CLASSES[held].name } or nil,
      problem = problem, empty = #list == 0 or nil }
  end

  -- Brings the yard's car at this place in the list out in place of the player's car. Its bill then shows up as a new
  -- car's: Buy keeps it, Get my car back undoes it.
  function c:buyYardCar(index)
    local entry = self:yardBases()[index]
    if not entry then
      self.carFeedback = 'That car is not in the yard.'
      return false
    end
    local problem = self:yardProblem()
      or (self.licenceProblem and self:licenceProblem(self:yardClass(entry), 'to buy this car')) or nil
    if problem then
      self.carFeedback = problem
      return false
    end
    local cost = math.max(0, entry.price - self:tradeIn(self:carDamageNow()))
    if not self:canAfford(cost) then
      self.carFeedback = 'Not enough money. You need ' .. dollars(cost - self.profile.progression.balance) .. ' more.'
      return false
    end
    if self.carryCamera then self:carryCamera() end
    -- A new car rides on the second-hand car's way out (workshop.lua): new = true, so it has no km and no wear, and its
    -- bill is a new car bill. Set before the spawn: the game may report it before spawnConfig returns.
    self.secondHand = { id = 'yard:' .. entry.model .. '/' .. entry.key, model = entry.model, name = entry.name,
      price = entry.price, newPrice = entry.price, new = true, at = self.clock }
    self.ourRespawn = true
    local ok, why, detail = self.garage:spawnConfig(entry.model, entry.config)
    if not ok then
      self.secondHand, self.ourRespawn = nil, nil
      self.cameraCarry = nil
      self.carFeedback = 'Could not bring that car out. Try again in a moment.'
      self.diag:event('yard_car_failed', tostring(why) .. (detail and (': ' .. detail) or ''), 'E')
      return false
    end
    self.carYardOpen, self.carFeedback = false, nil
    self.diag:event('yard_car', entry.model .. '/' .. entry.key .. ' ' .. entry.price)
    return true
  end
end

return M
