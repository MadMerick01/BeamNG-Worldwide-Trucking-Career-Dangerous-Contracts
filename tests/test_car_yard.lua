local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local Y = require('earthFreight/carYard')
local L = require('earthFreight/licence')

-- The yard's cars are our own fixed configs, the same for every player; a model the game doesn't have is left out.
local list = {
  { model = 'covet', key = 'mine', config = 'vehicles/covet/mine.pc', name = 'My own Covet', value = 100, type = 'Car' },
  { model = 'pickup', key = 'd15', config = 'vehicles/pickup/d15.pc', name = 'Gavril D-Series D15', value = 33000, type = 'Truck' },
  { model = 'roamer', key = 'base', config = 'vehicles/roamer/base.pc', name = 'Gavril Roamer Base', value = 25000, type = 'Car' },
  { model = 'us_semi', key = 'tractor', config = 'vehicles/us_semi/tractor.pc', name = 'Gavril T-Series Tractor', value = 90000, type = 'Truck' },
}
local available = Y.available(list)
local keys = {}
for i, b in ipairs(available) do keys[i] = b.model .. ' ' .. b.config end
T.eq(table.concat(keys, ', '), 'covet vehicles/covet/earth_freight_base.pc, roamer vehicles/roamer/earth_freight_base.pc, '
  .. 'pickup vehicles/pickup/earth_freight_base.pc, us_semi vehicles/us_semi/earth_freight_base.pc, '
  .. 'us_semi vehicles/us_semi/earth_freight_base_6x4.pc',
  'our own base config of each model the game has, never the player\'s own')
T.eq(available[1].price, 12000, 'at our price, not the config\'s')
T.eq(available[1].name, 'Ibishu Covet', 'under the name players know')
T.eq(#Y.available({}), 0, 'no list, no yard')
local shown = Y.available({
  { model = 'covet', key = 'dxi', value = 14000, source = 'BeamNG - Official', preview = '/vehicles/covet/dxi.jpg' },
  { model = 'covet', key = 'base', value = 11000, source = 'BeamNG - Official', preview = '/vehicles/covet/base.jpg' },
  { model = 'covet', key = 'mine', value = 10, source = 'Custom', preview = '/vehicles/covet/mine.jpg' },
})
T.eq(shown[1].preview, '/vehicles/covet/base.jpg', 'its picture is the game\'s own cheapest config of it, never the player\'s')

-- Every car in the yard has its config and info file in the mod, and a licence class.
local root = (arg[0]:match('^(.*)[/\\]') or '.') .. '/../mod/earth_freight/'
for _, car in ipairs(Y.CARS) do
  local key = car.key or Y.KEY
  local pc = io.open(root .. 'vehicles/' .. car.model .. '/' .. key .. '.pc')
  local info = io.open(root .. 'vehicles/' .. car.model .. '/info_' .. key .. '.json')
  T.check(pc ~= nil, car.name .. ' has its config')
  T.check(info ~= nil, car.name .. ' has its info file')
  if info then
    local text = info:read('*a')
    T.check(text:find('"Value": ' .. car.price, 1, true) ~= nil, car.name .. ' costs the same in the game\'s menu')
    info:close()
  end
  if pc then pc:close() end
  T.check(L.MODEL_CLASS[car.model] ~= nil, car.name .. ' has a licence class')
end

-- The controller side, with a pretend garage.
local masses = { covet = 1100, roamer = 2000, pickup = 2300, us_semi = 9000 }
local bodies = { covet = 'Hatchback', roamer = 'SUV', pickup = 'Pickup', us_semi = 'Semi Truck' }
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
T.eq(names(view.classes[2]), 'Gavril Roamer', 'an SUV needs a Car licence')
T.eq(names(view.classes[3]), 'Gavril D-Series', 'a ute needs Light Commercial')
T.eq(names(view.classes[L.index('MR')]), 'Gavril T-Series', 'a T-Series is at least a Medium Rigid')
T.eq(view.classes[1].mine, true, 'Learner is yours')
T.eq(view.classes[2].next, true, 'Car is next')
T.eq(view.classes[2].left, 40, 'with 40 km to go')
T.eq(view.classes[2].price, 1000, 'and its price')
T.eq(view.classes[1].cars[1].allowed, true, 'the Covet can be bought')
T.eq(view.classes[1].cars[1].cost, 10000, 'for its price less the trade-in')
T.eq(view.classes[2].cars[1].over, true, 'the Roamer is above the licence')
T.eq(view.classes[2].cars[1].allowed, false, 'so it cannot be bought')
T.eq(view.classes[L.index('HC')].trailers, true, 'the classes above Heavy Rigid point to trailers')
-- The dealerships: a budget and a premium lot for Learner and Car, then one for each class up to Heavy Rigid.
T.eq(#view.dealers, #Y.DEALERS, 'every dealership is listed')
local lots = {}
for _, d in ipairs(view.dealers) do lots[d.id] = d end
T.eq(lots.l_budget.cars[1].name, 'Ibishu Covet', 'a $12,000 Covet is on the budget Learner lot')
T.eq(#lots.l_premium.cars, 0, 'not the premium one')
T.eq(lots.c_premium.cars[1].name, 'Gavril Roamer', 'a $35,000 Roamer is on the premium Car lot')
T.eq(lots.lc.cars[1].name, 'Gavril D-Series', 'utes at the van and ute lot')
T.eq(lots.mr.cars[1].name, 'Gavril T-Series', 'the T-Series at the rigid truck lot')
T.eq(lots.hr.cars[1].name, 'Gavril T-Series 6x4 flatbed', 'and the three-axle one at the Heavy Rigid lot')
T.eq(lots.hr.cars[1].preview, '/vehicles/us_semi/earth_freight_base_6x4.jpg', 'with its own picture')
T.eq(lots.l_budget.mine, true, 'the Learner lots are the licence held')
T.eq(lots.c_budget.held, nil, 'the Car lots are locked')
T.eq(lots.c_budget.left, 40, 'with the km to go')
T.eq(Y.dealerFor(L.index('C'), 29999, L.index), 3, 'under $30,000 is the budget Car lot')
T.eq(Y.dealerFor(L.index('C'), 30000, L.index), 4, 'from $30,000 the premium one')
T.eq(Y.dealerFor(L.index('HC'), 1, L.index), nil, 'no lot sells trailers')

-- Buying.
local roamer = view.classes[2].cars[1].index
T.eq(c:buyYardCar(roamer), false, 'a car above the licence is refused')
T.check(c.carFeedback:find('Car %(C%) licence to buy this car') ~= nil, 'with why')
T.eq(spawned, nil, 'and nothing comes out')
local covet = view.classes[1].cars[1].index
T.eq(c:buyYardCar(covet), true, 'the Covet comes out')
T.eq(spawned, 'covet vehicles/covet/earth_freight_base.pc', 'from our base config')
T.eq(c.secondHand.new, true, 'as a new car, for the new car bill')
T.eq(c.secondHand.price, 12000, 'at its price')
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

T.done('car yard')
