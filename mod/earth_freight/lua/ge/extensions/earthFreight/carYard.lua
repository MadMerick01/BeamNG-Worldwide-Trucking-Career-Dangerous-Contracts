-- New stock uses exact BeamNG configurations from docs/earth_freight_vehicle_catalogue.json, each the
-- cheapest of its kind, at the game's own price for it (MadMerick, 21 Dec). Legacy base files remain
-- available to saved vehicles, but new orders never fall back to a model's default parts.
--
-- Each car's class is the one it has fully loaded (MadMerick, 27 Dec): what it weighs empty by the game's own info,
-- plus everything its body's biggest set of cargo boxes can carry (cargo.lua's weights: 2,500 kg an XL box, 400 an L,
-- 130 an M), trunk and rear seats included. So a player can fill a car they just bought without needing a higher
-- licence. The Burnside stays Learner whatever it carries (licence.MODEL_CAP).
local M = {}

M.CARS = {
  { model = 'wigeon', key = 'base', name = 'Ibishu Wigeon', price = 19000, class = 'L' },
  { model = 'autobello', key = '110a_m', name = 'Autobello Piccolina', price = 16500, class = 'L' },
  { model = 'miramar', key = 'base_M', name = 'Ibishu Miramar', price = 24500, class = 'L' },
  { model = 'covet', key = '13s_M', name = 'Ibishu Covet', price = 18200, class = 'L' },
  { model = 'bx', key = '200bx_base_M', name = 'Ibishu 200BX', price = 29000, class = 'L' },
  { model = 'pessima', key = 'DX_A', name = 'Ibishu Pessima', price = 24300, class = 'L' },
  { model = 'midsize', key = 'DX_A', name = 'Ibishu Pessima (1996)', price = 24300, class = 'L' },
  { model = 'burnside', key = '2door_utility_early_3M', name = 'Burnside Special', price = 41000, class = 'L' },
  { model = 'sunburst2', key = 'base_EU_M', name = 'Hirochi Sunburst', price = 25500, class = 'L' },
  { model = 'vivace', key = 'vivace_110_M', name = 'Cherrier Vivace', price = 23500, class = 'L' },
  { model = 'etki', key = '2400_M', name = 'ETK I-Series', price = 49900, class = 'L' },
  { model = 'bx', key = 'diana_base_M', name = 'Ibishu BX-Series Diana', price = 28500, class = 'L' },
  { model = 'sbr', key = 'base_RWD_M', name = 'Hirochi SBR4', price = 48500, class = 'L' },
  { model = 'bolide', key = '350', name = 'Civetta Bolide', price = 180000, class = 'L' },
  { model = 'pigeon', key = 'base', name = 'Ibishu Pigeon', price = 10000, class = 'C' },
  { model = 'nine', key = 'nine_pickup_short', name = 'Bruckell Nine', price = 45000, class = 'LC' },
  { model = 'legran', key = 'base_i4_M', name = 'Bruckell LeGran', price = 29800, class = 'C' },
  { model = 'bluebuck', key = 'i6a_2door', name = 'Gavril Bluebuck', price = 39000, class = 'LC' },
  { model = 'fullsize', key = 'fleet', name = 'Gavril Grand Marshal', price = 39900, class = 'LC' },
  { model = 'moonhawk', key = 'i6m', name = 'Bruckell Moonhawk', price = 36000, class = 'LC' },
  { model = 'hopper', key = 'xt4_M', name = 'Ibishu Hopper', price = 37800, class = 'C' },
  { model = 'wendover', key = 'base_v6_A', name = 'Soliad Wendover', price = 36000, class = 'C' },
  { model = 'lansdale', key = '22_cargo_A', name = 'Soliad Lansdale', price = 29800, class = 'C' },
  { model = 'bastion', key = 'base_v6_A', name = 'Bruckell Bastion', price = 34500, class = 'LC' },
  { model = 'barstow', key = 'i6a', name = 'Gavril Barstow', price = 34000, class = 'C' },
  -- The Autobello Stambecco is off sale (MadMerick, 30 Dec): it keeps taking damage on its own from the moment it
  -- spawns, and on a reset that damage was charged as a repair, which left a player $227,234 in insurance debt.
  { model = 'roamer', key = 'i6_m', name = 'Gavril Roamer', price = 40000, class = 'LC' },
  { model = 'etk800', key = '844_150_M', name = 'ETK 800-Series', price = 34000, class = 'LC' },
  { model = 'etkc', key = 'kc4_250_M', name = 'ETK K-Series', price = 50000, class = 'C' },
  { model = 'scintilla', key = 'gt', name = 'Civetta Scintilla', price = 180000, class = 'C' },
  { model = 'pickup', key = 'd15_fleet_M_facelift', name = 'Gavril D-Series', price = 31000, class = 'LR' },
  { model = 'van', key = 'h15_vanster', name = 'Gavril H-Series', price = 33000, class = 'LR' },
  { model = 'starlander', key = 'pickup_shortcab_softtop_base', name = 'Hirochi Starlander', price = 25000, class = 'LR' },
  { model = 'md_series', key = 'md_60_flatbed', name = 'Gavril MD60 flatbed', price = 80000, class = 'MR' },
  -- The Percheron's two-axle box truck (MadMerick, 21 Dec), for the Medium Rigid lot.
  { model = 'percheron', key = 's310_4x2_box_A', name = 'Cherrier Percheron S310 box truck', price = 295000, class = 'MR' },
  -- Big Rig Barn (Heavy Rigid) sells three- and four-axle rigid trucks (MadMerick, 21 Dec): first the cheapest flatbeds,
  -- the T-Series T83s and the Percheron L310, and more below. Their game weight isn't known before they're out, so they're listed as Heavy
  -- Rigid. Our earlier own T-Series 6x4 build stays in the mod for saves that own one.
  { model = 'us_semi', key = 't83s_flatbed', name = 'Gavril T-Series T83s flatbed', price = 265000, class = 'HR' },
  { model = 'percheron', key = 'l310_6x4_flatbed_M', name = 'Cherrier Percheron L310 6x4 flatbed', price = 340000, class = 'HR' },
  -- Prime movers are for semi trailers, so they're sold at the Heavy Combination lot: each make's cheapest.
  { model = 'us_semi', key = 'tc82_base', name = 'Gavril T-Series TC82 prime mover', price = 160000, class = 'HC' },
  { model = 'percheron', key = 's310_fifthwheel_m', name = 'Cherrier Percheron S310 prime mover', price = 285000, class = 'HC' },
  { model = 'citybus', key = 'base', name = 'Wentward DT40L', price = 400000, class = 'MR' },
  -- The new stock from MadMerick's list (21 Dec), each at the game's own price for its exact config.
  -- Prime movers for the Prime Mover Depot: every T-Series fifth wheel, and the MD70 as the cheapest of all.
  { model = 'us_semi', key = 't82_base', name = 'Gavril T-Series T82 Base', price = 170000, class = 'HC' },
  { model = 'us_semi', key = 't82_custom', name = 'Gavril T-Series T82 Custom', price = 223000, class = 'HC' },
  { model = 'us_semi', key = 't83_base', name = 'Gavril T-Series T83 Base', price = 235000, class = 'HC' },
  { model = 'us_semi', key = 't83_sleeper', name = 'Gavril T-Series T83 Sleeper', price = 302000, class = 'HC' },
  { model = 'us_semi', key = 't83_sleeper_alt', name = 'Gavril T-Series T83 Sleeper Custom', price = 317000, class = 'HC' },
  { model = 'us_semi', key = 't83_longhaul', name = 'Gavril T-Series T83 Long Haul', price = 325000, class = 'HC' },
  { model = 'us_semi', key = 't83_longhaul_special', name = 'Gavril T-Series T83 Long Haul Special', price = 350000, class = 'HC' },
  { model = 'us_semi', key = 't83_longhaul_custom', name = 'Gavril T-Series T83 Long Haul Custom', price = 375000, class = 'HC' },
  { model = 'us_semi', key = 't83_drag', name = 'Gavril T-Series T83 Drag', price = 460000, class = 'HC' },
  { model = 'us_semi', key = 't83_custom', name = 'Gavril T-Series T83 Hammer Lane Special', price = 480000, class = 'HC' },
  { model = 'us_semi', key = 't83_stretch', name = 'Gavril T-Series T83 Stretch', price = 480000, class = 'HC' },
  { model = 'us_semi', key = 'tc82_custom', name = 'Gavril T-Series TC82 Custom', price = 205000, class = 'HC' },
  { model = 'us_semi', key = 'tc83_base', name = 'Gavril T-Series TC83 Base', price = 225000, class = 'HC' },
  { model = 'us_semi', key = 'tc83_ext', name = 'Gavril T-Series TC83 Sleeper', price = 290000, class = 'HC' },
  { model = 'us_semi', key = 'tc83_longhaul', name = 'Gavril T-Series TC83 Long Haul', price = 320000, class = 'HC' },
  { model = 'us_semi', key = 'tc83_special', name = 'Gavril T-Series TC83 T600 Special', price = 400000, class = 'HC' },
  { model = 'us_semi', key = 'tc84_tridrive', name = 'Gavril T-Series TC84 Heavy Haul Special', price = 410000, class = 'HC' },
  { model = 'md_series', key = 'md_70_fifthwheel', name = 'Gavril MD70 Fifth Wheel', price = 72500, class = 'HC' },
  -- Three- and four-axle rigid trucks for Big Rig Barn.
  { model = 'us_semi', key = 't83_long', name = 'Gavril T-Series T83s Upfit Frame', price = 250000, class = 'HR' },
  { model = 'us_semi', key = 't83s_cargobox', name = 'Gavril T-Series T83s Cargo Box Upfit', price = 280000, class = 'HR' },
  { model = 'us_semi', key = 't83s_logging', name = 'Gavril T-Series T83s Logging Upfit', price = 280000, class = 'HR' },
  { model = 'us_semi', key = 't83s_dump', name = 'Gavril T-Series T83s Dump Bed Upfit', price = 290000, class = 'HR' },
  { model = 'us_semi', key = 't83s_rollback', name = 'Gavril T-Series T83s Car Hauler Upfit', price = 335000, class = 'HR' },
  { model = 'us_semi', key = 't83s_tanker', name = 'Gavril T-Series T83s Tanker Upfit', price = 348000, class = 'HR' },
  { model = 'us_semi', key = 't83s_mixer', name = 'Gavril T-Series T83s Concrete Mixer Upfit', price = 349500, class = 'HR' },
  { model = 'us_semi', key = 'tc83_long', name = 'Gavril T-Series TC83s Upfit Frame', price = 258000, class = 'HR' },
  { model = 'us_semi', key = 'tc83s_logging', name = 'Gavril T-Series TC83s Logging Upfit', price = 263000, class = 'HR' },
  { model = 'us_semi', key = 'tc83s_flatbed', name = 'Gavril T-Series TC83s Flatbed Upfit', price = 283000, class = 'HR' },
  { model = 'us_semi', key = 'tc83s_dump', name = 'Gavril T-Series TC83s Dump Bed Upfit', price = 286000, class = 'HR' },
  { model = 'us_semi', key = 'tc84s_dump', name = 'Gavril T-Series TC84s Dump Bed Upfit', price = 316000, class = 'HR' },
  { model = 'us_semi', key = 'tc83s_tanker', name = 'Gavril T-Series TC83s Tanker Upfit', price = 338000, class = 'HR' },
  { model = 'us_semi', key = 'tc83s_tanker_shuffleboard', name = 'Gavril T-Series TC83s Shuffleboard Tanker', price = 338000, class = 'HR' },
  { model = 'us_semi', key = 'tc84s_mixer', name = 'Gavril T-Series TC84s Concrete Mixer Upfit', price = 389000, class = 'HR' },
  { model = 'percheron', key = 's370_6x4_mixer_M', name = 'Cherrier Percheron S370HD 6x4 Mixer', price = 425000, class = 'HR' },
  { model = 'percheron', key = 's410_6x2_tag_tankerMilk_A', name = 'Cherrier Percheron S410 6x2-4 Milk Tanker', price = 420000, class = 'HR' },
  -- Two-axle rigid trucks for Rigid & Co.
  { model = 'us_semi', key = 'tc82s_cargobox', name = 'Gavril T-Series TC82s Cargo Box Upfit', price = 243000, class = 'MR' },
  { model = 'us_semi', key = 'tc82s_rollback', name = 'Gavril T-Series TC82s Car Hauler Upfit', price = 300000, class = 'MR' },
  { model = 'percheron', key = 's310_4x2_flatbed_M', name = 'Cherrier Percheron S310 4x2 Flatbed', price = 310000, class = 'MR' },
  -- MD-Series and the D45 box truck: Medium Rigid fully loaded (the MD flatbed takes 6 or 12 XL boxes, the D45 six).
  { model = 'md_series', key = 'md_70_pickup', name = 'Gavril MD70 Pickup', price = 73600, class = 'MR' },
  { model = 'pickup', key = 'd45_cargobox_A', name = 'Gavril D45 Cargo Box Upfit', price = 93200, class = 'MR' },
  -- Vans, utes and Starlanders: Light Rigid with their XL boxes on. The big Roamer is a Large Car.
  { model = 'starlander', key = 'pickup_softtop_utility_base', name = 'Hirochi Starlander Carrier Soft Top Base', price = 27500, class = 'LR' },
  { model = 'starlander', key = 'pickup_shortcab_softtop_heavyduty', name = 'Hirochi Starlander Short Cab Pickup Soft Top Heavy Duty', price = 30000, class = 'LR' },
  { model = 'starlander', key = 'pickup_crewcab_softtop_base', name = 'Hirochi Starlander Crew Cab Pickup Soft Top Base', price = 40000, class = 'LR' },
  { model = 'pickup', key = 'd30_ext_4wd_kentarch_A', name = 'Gavril Kentarch D30 V8 4WD', price = 77050, class = 'LR' },
  { model = 'van', key = 'h25_vanster', name = 'Gavril H25 Vanster', price = 42000, class = 'LR' },
  { model = 'van', key = 'h35_vanster', name = 'Gavril H35 Vanster', price = 57500, class = 'LR' },
  { model = 'roamer', key = 'v8_lxt', name = 'Gavril Roamer V8 LXT long wheelbase', price = 59000, class = 'LC' },
}

-- The Aircraft yard (MadMerick, 25 Dec): our own aircraft, shipped with this mod. They fly the same jobs as trucks and
-- need a Pilot licence (licence.lua), so they have no place on the truck licences' lots.
M.AIRCRAFT = {
  { model = 'ef_packhorse', key = 'freight', name = 'EF-2 Waler', price = 2400000, slots = 384, kg = 7500, tank = 3800,
    about = 'Heavy-lift helicopter with three XL cargo boxes in the hold' },
}

-- The dealerships in the yard (MadMerick, 20 Dec): one for each licence class up to Heavy Rigid, with Learner and Car
-- each split by price into a budget lot (below under, in dollars) and a premium one, and one for prime movers at Heavy
-- Combination (MadMerick, 21 Dec). The Trailer licence's lot sells no cars (trailers = true): it sends the player to the
-- Trailer Yard (MadMerick, 27 Dec). The trailers for the classes above Heavy Rigid are sold there too.
M.DEALERS = {
  { id = 'l_budget', class = 'L', name = 'Rust Bucket Motors', blurb = 'Cheap little runabouts', under = 25000 },
  { id = 'l_premium', class = 'L', name = 'Learner Lane Prestige', blurb = 'Small cars with some shine' },
  { id = 'c_budget', class = 'C', name = 'Family Wheels', blurb = 'Everyday sedans, wagons and hatches', under = 35000 },
  { id = 'c_premium', class = 'C', name = 'Grand Avenue Autos', blurb = 'SUVs, luxury and sports cars' },
  { id = 'lc', class = 'LC', name = 'Big Country Cars & Utes', blurb = 'Big cars, utes and 4x4s' },
  { id = 'trc', class = 'TrC', name = 'Tow & Go Trailers', blurb = 'Your first trailers', trailers = true },
  { id = 'lr', class = 'LR', name = 'Light Duty Trucks', blurb = 'Vans and utes you can fill to the roof' },
  { id = 'mr', class = 'MR', name = 'Rigid & Co.', blurb = 'Two-axle trucks and buses' },
  { id = 'hr', class = 'HR', name = 'Big Rig Barn', blurb = 'Three- and four-axle rigid trucks' },
  { id = 'hc', class = 'HC', name = 'Prime Mover Depot', blurb = 'Prime movers ready for a semi trailer' },
}

-- Whether a class's dealership sells trailers, not cars.
function M.trailerLot(id)
  for _, d in ipairs(M.DEALERS) do
    if d.class == id and d.trailers then return true end
  end
  return false
end

-- The yard's entry for a car the player owns, bought new at the yard: same model, still worth exactly its yard price
-- (parts paid for since add to its worth), not second-hand. Nil otherwise.
function M.entryFor(owned)
  if type(owned) ~= 'table' or not owned.paid or owned.used or type(owned.value) ~= 'number' then return nil end
  for _, car in ipairs(M.CARS) do
    if car.model == owned.model and car.price == owned.value then return car end
  end
  return nil
end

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

  -- The licence class of a car in the yard: the class it has fully loaded (its entry's class), raised by its model's
  -- (licence.MODEL_CLASS), its Body Style and the game's weight when known. Kept per car.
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

  -- Return to dealer (MadMerick, 27 Dec): a car bought new at the yard before its lot was set by its fully loaded class,
  -- which now needs a higher licence than the player holds, trades in for everything it cost, less any repair. The
  -- player can't fill it on their licence, so nobody is left out of pocket. A licence never goes down, and the yard
  -- only sells cars the licence covers now, so this only ever finds cars bought before the change.
  function c:yardRefund()
    local entry = M.entryFor(self.ownedParts)
    local state = entry and entry.class and self.licence and self:licence()
    if not state or licence.index(entry.class) <= (licence.index(state.class) or 1) then return false end
    return true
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

  -- The Aircraft yard: every aircraft, and the Pilot licence they need.
  function c:openAircraftYard()
    self:openCarYard(true)
    self.carYardOpen = 'aircraft'
  end

  local function aircraftYardProblem(self)
    local problem = self:yardProblem()
    return problem and (problem:gsub('the Car yard', 'the Aircraft yard'):gsub('The Car yard', 'The Aircraft yard')) or nil
  end

  function c:buyAircraft(index)
    local entry = M.AIRCRAFT[index]
    if self.carYardOpen ~= 'aircraft' or not entry then return false end
    return self:bringOut({ model = entry.model, key = entry.key, config = 'vehicles/' .. entry.model .. '/' .. entry.key .. '.pc',
      name = entry.name, price = entry.price },
      aircraftYardProblem(self) or (self.pilotProblem and self:pilotProblem(entry.model, 'to buy this')) or nil)
  end

  -- The Car yard for the Garage tab, while it is open: every class from Learner up, each with its cars, the licence
  -- held, and for a class above it how far off it is.
  function c:carYardView()
    if not self.carYardOpen then return nil end
    if self.carYardOpen == 'trailers' then
      return { trailers = self.yardTrailers, trailerYard = true, problem = trailerProblem(self) }
    end
    if self.carYardOpen == 'aircraft' then
      local tradeIn = self.ownedParts and self:tradeIn(self:carDamageNow()) or 0
      local balance = self.profile and self.profile.progression.balance or 0
      local pilot = self.pilotView and self:pilotView() or nil
      local problem, list = aircraftYardProblem(self), {}
      for i, a in ipairs(M.AIRCRAFT) do
        local cost = math.max(0, a.price - tradeIn)
        list[i] = { index = i, name = a.name, about = a.about, price = a.price, cost = cost, slots = a.slots, kg = a.kg,
          preview = '/vehicles/' .. a.model .. '/' .. a.key .. '.jpg', short = cost > balance and cost - balance or nil,
          allowed = problem == nil and pilot ~= nil and pilot.held and self:canAfford(cost) or false }
      end
      return { aircraftYard = true, aircraft = list, pilot = pilot, problem = problem, tradeIn = tradeIn,
        oldName = self.ownedParts and self.ownedParts.name or nil }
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
        -- A class whose lot sells only trailers has no cars of its own: a car of that class goes on the lot below.
        while class > 1 and M.trailerLot(licence.CLASSES[class].id) do class = class - 1 end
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
        held = k.held, mine = k.mine, next = k.next, left = k.left, km = k.km, price = k.price, trailers = d.trailers,
        tow = d.trailers and require('earthFreight/measurements').tonnes(licence.HEAVY_TRAILER_KG) or nil }
    end
    for class, k in ipairs(classes) do
      for _, car in ipairs(k.cars) do
        local i = M.dealerFor(class, car.price, licence.index)
        if i then local cars = dealers[i].cars; cars[#cars + 1] = car end
      end
    end
    return { classes = classes, dealers = dealers, tradeIn = tradeIn, oldName = self.ownedParts and self.ownedParts.name or nil,
      refund = self:yardRefund() or nil,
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
    return self:bringOut(entry, problem)
  end

  -- Brings a yard's vehicle out for its bill, unless there is a problem or too little money.
  function c:bringOut(entry, problem)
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
