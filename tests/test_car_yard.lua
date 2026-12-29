local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local Y = require('earthFreight/carYard')
local L = require('earthFreight/licence')

local list = {
  { model = 'covet', key = '13s_M', value = 18200, source = 'BeamNG - Official' },
  { model = 'us_semi', key = 't83s_flatbed' },
  { model = 'pickup', key = 'd15_fleet_M_facelift' },
  { model = 'roamer', key = 'i6_m' },
  { model = 'us_semi', key = 'tc82_base' },
  { model = 'hopper', key = 'xt4_M' },
}
local available = Y.available(list)
T.eq(#available, 6, 'only the versions the game has')
T.eq(available[5].preview, '/vehicles/us_semi/t83s_flatbed.jpg', "the T83s with the game's picture")
T.eq(available[1].price, 18200, "the game's price")
T.eq(available[1].preview, '/vehicles/covet/13s_M.jpg', 'matching fallback path')
T.eq(#Y.available({}), 0, 'no list, no yard')
T.eq(#Y.available({ { model = 'covet', key = 'covet_tutorial' } }), 0, 'no substitute for missing trim')
T.eq(#Y.available({ { model = 'covet', key = '13s_M', source = 'Custom' } }), 0, 'exclude player saves')
local shown = Y.available({
  { model = 'bx', key = 'diana_base_M', preview = 'diana.jpg' },
  { model = 'bx', key = '200bx_base_M', preview = 'liftback.jpg' },
  { model = 'bx', key = '200bx_base_M', source = 'Custom', preview = 'mine.jpg' },
  { model = 'sunburst2', key = 'base_EU_M', preview = 'sunburst.jpg' },
})
T.eq(shown[1].preview, 'liftback.jpg', '200BX thumbnail')
T.eq(shown[1].config, 'vehicles/bx/200bx_base_M.pc', '200BX spawn path')
T.eq(shown[2].preview, 'sunburst.jpg', 'current Sunburst')
T.eq(shown[3].preview, 'diana.jpg', 'Diana thumbnail')
T.eq(shown[3].config, 'vehicles/bx/diana_base_M.pc', 'Diana spawn path')
T.eq(#Y.CARS, 86, 'stock excludes the three deckless chassis cabs and the Stambecco')
for _, car in ipairs(Y.CARS) do
  T.check(L.MODEL_CLASS[car.model] ~= nil, car.name .. ' has a licence class')
  T.check(L.index(car.class or '') ~= nil, car.name .. ' has its fully loaded class')
  T.check(not Y.trailerLot(car.class or ''), car.name .. ' is not on the trailer lot')
end
local function yardClassOf(model, key)
  for _, car in ipairs(Y.CARS) do if car.model == model and car.key == key then return car.class end end
end
T.eq(yardClassOf('md_series', 'md_60_flatbed'), 'MR', 'the MD60 flatbed is Medium Rigid with its boxes on')
T.eq(yardClassOf('van', 'h15_vanster'), 'LR', 'an H-Series van is Light Rigid with its boxes on')
T.eq(yardClassOf('fullsize', 'fleet'), 'LC', 'the Grand Marshal is a Large Car')
T.eq(yardClassOf('etk800', '844_150_M'), 'LC', 'as is the ETK 800 wagon')
T.eq(yardClassOf('etki', '2400_M'), 'L', 'the ETK I-Series stays a Learner car')
T.eq(yardClassOf('md_series', 'md_70_regular_cab'), nil, 'a chassis cab with no deck is not sold')

-- The controller side, with a pretend garage.
local masses = { covet = 1100, roamer = 2000, pickup = 2300, us_semi = 9000, hopper = 1500 }
local bodies = { covet = 'Hatchback', roamer = 'SUV', pickup = 'Pickup', us_semi = 'Semi Truck', hopper = 'SUV' }
local spawned
local c = {
  clock = 0, arrived = true,
  profile = { progression = { totalDistanceKm = 30, balance = 20000, licence = { class = 'L', km = 60 }, licenceRules = L.RULES } },
  ownedParts = { id = 1, model = 'burnside', name = 'Burnside Rusty', parts = {} },
  garage = {
    configs = function() return list end,
    mass = function() return 1500 end, axles = function() return 2 end,
    configMass = function(_, model) return masses[model] end,
    bodyStyle = function(_, model) return bodies[model] end,
    spawnConfig = function(_, model, config) spawned = model .. ' ' .. config; return true end,
  },
  diag = { event = function() end },
  autoSaveSoon = function() end,
  takeProblem = function() return nil end,
  usedCarProblem = function() return nil end,
  openUsedCars = function(self, open) self.usedCarsOpen = open end,
  tradeIn = function() return 2000 end,
  carDamageNow = function() return 0 end,
  canAfford = function(self, n) return n <= self.profile.progression.balance end,
}
Y.attach(c)
L.attach(c)
T.eq(c:carYardView(), nil, 'closed until opened')
c:openCarYard(true)
local view = c:carYardView()
T.eq(#view.classes, #L.CLASSES, 'every class is listed')
T.eq(view.licence.id, 'L', 'with the licence held')
local function names(k) local out = {} for _, car in ipairs(k.cars) do out[#out + 1] = car.name end return table.concat(out, ', ') end
T.eq(names(view.classes[1]), 'Ibishu Covet', 'a light car is a Learner one')
T.eq(names(view.classes[2]), 'Ibishu Hopper', 'an SUV needs a Car licence')
T.eq(names(view.classes[3]), 'Gavril Roamer', 'a big 4x4 is a Large Car fully loaded')
T.eq(#view.classes[L.index('TrC')].cars, 0, 'no car needs a Trailer licence')
T.eq(names(view.classes[L.index('LR')]), 'Gavril D-Series', 'a ute is Light Rigid with its boxes on')
T.eq(#view.classes[L.index('MR')].cars, 0, 'no prime mover offered under MR')
T.eq(view.classes[1].mine, true, 'Learner is yours')
T.eq(view.classes[2].next, true, 'Car is next')
T.eq(view.classes[2].left, 40, 'with 40 km to go')
T.eq(view.classes[2].price, 1000, 'and its price')
T.eq(view.classes[1].cars[1].allowed, true, 'the Covet can be bought')
T.eq(view.classes[1].cars[1].cost, 16200, 'for its price less the trade-in')
T.eq(view.classes[2].cars[1].over, true, 'the Hopper is above the licence')
T.eq(view.classes[2].cars[1].allowed, false, 'so it cannot be bought')
T.eq(view.classes[L.index('HC')].trailers, true, 'the classes above Heavy Rigid point to trailers')
-- The dealerships: a budget and a premium lot for Learner and Car, then one for each class up to Heavy Rigid.
T.eq(#view.dealers, #Y.DEALERS, 'every dealership is listed')
local lots = {}
for _, d in ipairs(view.dealers) do lots[d.id] = d end
T.eq(lots.l_budget.cars[1].name, 'Ibishu Covet', 'an $18,200 Covet is on the budget Learner lot')
T.eq(#lots.l_premium.cars, 0, 'not the premium one')
T.eq(lots.c_premium.cars[1].name, 'Ibishu Hopper', 'a $37,800 Hopper is on the premium Car lot')
T.eq(lots.lc.cars[1].name, 'Gavril Roamer', 'the Roamer at the Large Car lot')
T.eq(lots.lr.cars[1].name, 'Gavril D-Series', 'utes at Light Duty Trucks')
T.eq(lots.trc.trailers, true, 'the Trailer lot sells trailers')
T.eq(#lots.trc.cars, 0, 'and no cars')
T.check(lots.trc.tow ~= nil, 'with the weight a Trailer licence tows')
T.eq(lots.hc.cars[1].name, 'Gavril T-Series TC82 prime mover', 'a prime mover is at the Heavy Combination lot')
T.eq(lots.hr.cars[1].name, 'Gavril T-Series T83s flatbed', 'and the three-axle flatbed at the Heavy Rigid lot')
T.eq(lots.hr.cars[1].preview, '/vehicles/us_semi/t83s_flatbed.jpg', "with the game's picture")
T.eq(lots.l_budget.mine, true, 'the Learner lots are the licence held')
T.eq(lots.c_budget.held, nil, 'the Car lots are locked')
T.eq(lots.c_budget.left, 40, 'with the km to go')
T.eq(Y.dealerFor(L.index('C'), 34999, L.index), 3, 'under $35,000 is the budget Car lot')
T.eq(Y.dealerFor(L.index('C'), 35000, L.index), 4, 'from $35,000 the premium one')
T.eq(Y.dealerFor(L.index('HC'), 1, L.index), 10, 'prime movers have their own lot')
T.eq(Y.dealerFor(L.index('MC'), 1, L.index), nil, 'no lot sells trailers')

-- Buying.
local hopper = view.classes[2].cars[1].index
T.eq(c:buyYardCar(hopper), false, 'a car above the licence is refused')
T.check(c.carFeedback:find('Car %(C%) licence to buy this car') ~= nil, 'with why')
T.eq(spawned, nil, 'and nothing comes out')
local covet = view.classes[1].cars[1].index
T.eq(c:buyYardCar(covet), true, 'the Covet comes out')
T.eq(spawned, 'covet vehicles/covet/13s_M.pc', 'from our base config')
T.eq(c.secondHand.new, true, 'as a new car, for the new car bill')
T.eq(c.secondHand.price, 18200, 'at its price')
T.eq(c.secondHand.km, nil, 'with no km, so it is not worn')
T.eq(c.carYardOpen, false, 'and the yard closes for the bill')
T.eq(c:buyYardCar(99), false, 'a car not in the yard')

-- The Used lot and the Car yard are never open together.
c:openCarYard(true)
c:openUsedCars(true)
T.eq(c.carYardOpen, false, 'opening the Used lot closes the yard')
c:openCarYard(true)
T.eq(c.usedCarsOpen, false, 'and the other way round')

-- While something is in the way, nothing can be bought.
c.usedCarProblem = function() return 'Stop the car to look at second-hand cars.' end
view = c:carYardView()
T.eq(view.problem, 'Stop the car to look at the Car yard.', 'the yard says why')
T.eq(view.classes[1].cars[1].allowed, false, 'and Buy is off')

c.usedCarProblem = function() end
-- The Aircraft yard and the Pilot licence, apart from the truck licences.
do
  local held, class = c.profile.progression.balance, c.profile.progression.licence.class
  c.profile.progression.balance = 3000000
  local spend = c.spend
  c.spend = function(self, n) if self.profile.progression.balance < n then return false end self.profile.progression.balance = self.profile.progression.balance - n; return true end
  T.eq(c:buyAircraft(1), false, 'only from its own yard')
  c:openAircraftYard()
  local v = c:carYardView()
  T.eq(v.aircraftYard, true, 'the Aircraft yard'); T.eq(v.aircraft[1].name, 'EF-2 Waler', 'sells the Waler')
  T.eq(v.aircraft[1].allowed, false, 'not without a Pilot licence'); T.eq(v.pilot.canBuy, true, 'which can be bought at once')
  spawned = nil
  T.eq(c:buyAircraft(1), false, 'refused'); T.check(c.carFeedback:find('Pilot licence', 1, true) ~= nil, 'with why'); T.eq(spawned, nil, 'and nothing comes out')
  T.eq(c:buyPilotLicence(), true, 'bought'); T.eq(c.profile.progression.balance, 2950000, 'for $50,000'); T.eq(c:buyPilotLicence(), false, 'only once')
  T.eq(c.profile.progression.licence.class, class, 'the truck licence is as it was')
  T.eq(c:buyAircraft(1), true, 'now it comes out'); T.eq(spawned, 'ef_packhorse vehicles/ef_packhorse/freight.pc', 'with its cargo boxes')
  T.eq(c.secondHand.price, 2400000, 'at its price')
  -- Owned: it takes jobs with a Learner licence and a Pilot licence, and its km add nothing.
  local owned, km = c.ownedParts, c.profile.progression.licence.km
  c.ownedParts = { id = 5, model = 'ef_packhorse', name = 'Waler', parts = {} }
  T.eq(c:jobLicenceProblem(), nil, 'jobs in it need no truck licence')
  c:licenceDrive(50); T.eq(c.profile.progression.licence.km, km, 'flying earns no truck licence km')
  T.eq((c:licenceView() or {}).rig, nil, 'and the licence card says nothing of its class')
  c.profile.progression.pilot = nil
  T.check(c:jobLicenceProblem():find('Pilot licence', 1, true) ~= nil, 'but a Pilot licence')
  c.ownedParts, c.spend, c.profile.progression.balance = owned, spend, held
  c:openCarYard(true)
end
-- Use the regular licence purchase while the selected yard remains open.
local upgrade = L.CLASSES[2]
local charged = 0
c.spend = function(_, amount) charged = charged + amount; return true end
c:licence().km = upgrade.km - 1
T.eq(c:buyLicence(), false, 'no early upgrade')
T.eq(charged, 0, 'no early payment')
c:licence().km = upgrade.km
T.eq(c:buyLicence(), true, 'eligible licence purchased')
T.eq(charged, upgrade.price, 'regular licence price')
T.eq(c:carYardView().licence.id, upgrade.id, 'yard remains open after upgrading')
T.eq(c:carYardView().classes[2].cars[1].over, nil, 'licence restriction lifted')
T.eq(c:carYardView().classes[2].cars[1].allowed, false, 'still needs enough money for the vehicle')
c.profile.progression.balance = 40000
T.eq(c:carYardView().classes[2].cars[1].allowed, true, 'new class unlocked immediately')

c.garage.configs = function() return {
  { model = 'pickup', config = 'pickup.pc' },
  { model = 'dolly', config = 'dolly.pc' },
  { model = 'box', config = 'box.pc', value = 15000 },
} end
c.garage.vehicleType = function(_, model) return model == 'box' and 'Trailer' or 'Car' end
c.trailerPickProblem = function() return c.blocked end
c:openTrailerYard()
view = c:carYardView()
T.eq(#view.trailers, 2, 'no cars in the Trailer Yard')
T.eq(view.trailers[1].price, 15000, 'estimated trailer price')
T.eq(view.trailers[2].dolly, true, 'dollies included')
T.eq(c:reviewYardTrailer(3), false, 'only stock can be reviewed')
c.blocked = 'Store your trailer first'
T.eq(c:reviewYardTrailer(1), false, 'rechecks storage')
c.blocked = nil
local spawn = c.garage.spawnConfig
c.garage.spawnConfig = function() return false end
c.carryCamera = function(self) self.cameraCarry = true end
T.eq(c:reviewYardTrailer(1), false, 'failed spawn')
T.eq(c.cameraCarry, nil, 'failed spawn clears camera carry')
T.eq(c:carYardView().trailerYard, true, 'can retry')
c.garage.spawnConfig = spawn
T.eq(c:reviewYardTrailer(1), true, 'review a trailer')
T.eq(spawned, 'box box.pc', 'correct config selected')
T.eq(c.cameraCarry, true, 'remembers camera')
T.eq(c:carYardView(), nil, 'yard closed for bill')
T.eq(c:reviewYardTrailer(1), false, 'no duplicate preview')

-- The EF-2 Waler was the EF-2 Packhorse: one saved under the old name comes back with the new one.
do
  local P = require('earthFreight/persistence')
  local car = { config = { model = 'ef_packhorse', parts = {} }, name = 'EF-2 Packhorse' }
  T.eq((P.storedCar(car) or {}).name, 'EF-2 Waler', 'a parked one is renamed')
  car.name = 'My truck'; T.eq((P.storedCar(car) or {}).name, 'My truck', 'nothing else is')
end

-- Return to dealer: a yard car bought before its lot moved up trades in for all it cost.
c.profile.progression.licence = { class = 'LR', km = 500 }
c.ownedParts = { id = 2, model = 'md_series', name = 'Gavril MD60 flatbed', value = 80000, paid = true, parts = {} }
T.eq(c:yardRefund(), true, 'an MD60 flatbed on a Light Rigid licence goes back for what it cost')
c.profile.progression.licence = { class = 'MR', km = 800 }
T.eq(c:yardRefund(), false, 'not once the licence covers it')
c.profile.progression.licence = { class = 'LR', km = 500 }
c.ownedParts.used = true
T.eq(c:yardRefund(), false, 'not a second-hand one')
c.ownedParts.used, c.ownedParts.value = nil, 85000
T.eq(c:yardRefund(), false, 'not one worth more than its yard price, with parts paid for since')
c.ownedParts = { id = 3, model = 'covet', value = 18200, paid = true, parts = {} }
T.eq(c:yardRefund(), false, 'not a car the licence covers')

T.done('car yard')
