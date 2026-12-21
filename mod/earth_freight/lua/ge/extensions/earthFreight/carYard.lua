-- New stock uses exact BeamNG configurations from docs/earth_freight_vehicle_catalogue.json, each the
-- cheapest of its kind, at the game's own price for it (MadMerick, 21 Dec). Legacy base files remain
-- available to saved vehicles, but new orders never fall back to a model's default parts.
local M = {}

M.CARS = {
  { model = 'wigeon', key = 'base', name = 'Ibishu Wigeon', price = 19000 },
  { model = 'autobello', key = '110a_m', name = 'Autobello Piccolina', price = 16500 },
  { model = 'miramar', key = 'base_M', name = 'Ibishu Miramar', price = 24500 },
  { model = 'covet', key = '13s_M', name = 'Ibishu Covet', price = 18200 },
  { model = 'bx', key = '200bx_base_M', name = 'Ibishu 200BX', price = 29000 },
  { model = 'pessima', key = 'DX_A', name = 'Ibishu Pessima', price = 24300 },
  { model = 'midsize', key = 'DX_A', name = 'Ibishu Pessima (1996)', price = 24300 },
  { model = 'burnside', key = '2door_utility_early_3M', name = 'Burnside Special', price = 41000 },
  { model = 'sunburst2', key = 'base_EU_M', name = 'Hirochi Sunburst', price = 25500 },
  { model = 'vivace', key = 'vivace_110_M', name = 'Cherrier Vivace', price = 23500 },
  { model = 'etki', key = '2400_M', name = 'ETK I-Series', price = 49900 },
  { model = 'bx', key = 'diana_base_M', name = 'Ibishu BX-Series Diana', price = 28500 },
  { model = 'sbr', key = 'base_RWD_M', name = 'Hirochi SBR4', price = 48500 },
  { model = 'bolide', key = '350', name = 'Civetta Bolide', price = 180000 },
  { model = 'pigeon', key = 'base', name = 'Ibishu Pigeon', price = 10000 },
  { model = 'nine', key = 'nine_pickup_short', name = 'Bruckell Nine', price = 45000 },
  { model = 'legran', key = 'base_i4_M', name = 'Bruckell LeGran', price = 29800 },
  { model = 'bluebuck', key = 'i6a_2door', name = 'Gavril Bluebuck', price = 39000 },
  { model = 'fullsize', key = 'fleet', name = 'Gavril Grand Marshal', price = 39900 },
  { model = 'moonhawk', key = 'i6m', name = 'Bruckell Moonhawk', price = 36000 },
  { model = 'hopper', key = 'xt4_M', name = 'Ibishu Hopper', price = 37800 },
  { model = 'wendover', key = 'base_v6_A', name = 'Soliad Wendover', price = 36000 },
  { model = 'lansdale', key = '22_cargo_A', name = 'Soliad Lansdale', price = 29800 },
  { model = 'bastion', key = 'base_v6_A', name = 'Bruckell Bastion', price = 34500 },
  { model = 'barstow', key = 'i6a', name = 'Gavril Barstow', price = 34000 },
  { model = 'midtruck', key = '4x4_van_petrol', name = 'Autobello Stambecco', price = 60000 },
  { model = 'roamer', key = 'i6_m', name = 'Gavril Roamer', price = 40000 },
  { model = 'etk800', key = '844_150_M', name = 'ETK 800-Series', price = 34000 },
  { model = 'etkc', key = 'kc4_250_M', name = 'ETK K-Series', price = 50000 },
  { model = 'scintilla', key = 'gt', name = 'Civetta Scintilla', price = 180000 },
  { model = 'pickup', key = 'd15_fleet_M_facelift', name = 'Gavril D-Series', price = 31000 },
  { model = 'van', key = 'h15_vanster', name = 'Gavril H-Series', price = 33000 },
  { model = 'starlander', key = 'pickup_shortcab_softtop_base', name = 'Hirochi Starlander', price = 25000 },
  { model = 'md_series', key = 'md_60_flatbed', name = 'Gavril MD60 flatbed', price = 80000 },
  -- The Percheron's two-axle box truck (MadMerick, 21 Dec), for the Medium Rigid lot.
  { model = 'percheron', key = 's310_4x2_box_A', name = 'Cherrier Percheron S310 box truck', price = 295000, class = 'MR' },
  { model = 'us_semi', key = 'tc82_base', name = 'Gavril T-Series TC82 prime mover', price = 160000, class = 'HR' },
  -- A three-axle flatbed T-Series, so the Heavy Rigid lot has a truck: BeamNG's own T83s flatbed (MadMerick, 21 Dec:
  -- only BeamNG's own versions, at the game's prices). Its game weight isn't known before it's out, so it's listed as
  -- a Heavy Rigid. Our earlier own 6x4 build stays in the mod for saves that own one.
  { model = 'us_semi', key = 't83s_flatbed', name = 'Gavril T-Series T83s flatbed', price = 265000, class = 'HR' },
  -- The Percheron at Big Rig Barn (MadMerick, 21 Dec), like the T-Series: its cheapest prime mover, ready to hitch a
  -- trailer, and its cheapest three-axle flatbed.
  { model = 'percheron', key = 's310_fifthwheel_m', name = 'Cherrier Percheron S310 prime mover', price = 285000, class = 'HR' },
  { model = 'percheron', key = 'l310_6x4_flatbed_M', name = 'Cherrier Percheron L310 6x4 flatbed', price = 340000, class = 'HR' },
  -- The Percheron's three-axle box truck (MadMerick, 21 Dec), for the Heavy Rigid lot.
  { model = 'percheron', key = 'l370_6x2_tag_box_M', name = 'Cherrier Percheron L370 6x2 box truck', price = 350000, class = 'HR' },
  { model = 'citybus', key = 'base', name = 'Wentward DT40L', price = 400000 },
}

-- The dealerships in the yard (MadMerick, 20 Dec): one for each licence class up to Heavy Rigid, with Learner and Car
-- each split by price into a budget lot (below under, in dollars) and a premium one. The classes above Heavy Rigid are
-- about trailers, sold at the Trailer Yard.
M.DEALERS = {
  { id = 'l_budget', class = 'L', name = 'Rust Bucket Motors', blurb = 'Cheap little runabouts', under = 25000 },
  { id = 'l_premium', class = 'L', name = 'Learner Lane Prestige', blurb = 'Small cars with some shine' },
  { id = 'c_budget', class = 'C', name = 'Family Wheels', blurb = 'Big cars, SUVs and people movers', under = 35000 },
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

-- Match both keys so two trims of the same model can never borrow each other's picture.
-- Skip unavailable trims. The bundled flatbed only needs the underlying T-Series model.
function M.available(list)
  local models, factory = {}, {}
  for _, info in ipairs(list or {}) do
    if type(info) == 'table' and type(info.model) == 'string' and type(info.key) == 'string' then
      models[info.model] = true
      if info.source == nil or info.source == 'BeamNG' or info.source == 'BeamNG - Official' then
        factory[info.model .. '/' .. info.key] = info
      end
    end
  end
  local out = {}
  for _, car in ipairs(M.CARS) do
    local id = car.model .. '/' .. car.key
    local info = factory[id]
    if info or (car.preview and models[car.model]) then
      local path = 'vehicles/' .. id
      local preview = info and info.preview
      if type(preview) ~= 'string' or preview == '' then preview = '/' .. path .. '.jpg' end
      out[#out + 1] = { model = car.model, key = car.key, config = path .. '.pc',
        name = car.name, price = car.price, class = car.class, preview = car.preview or preview }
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
