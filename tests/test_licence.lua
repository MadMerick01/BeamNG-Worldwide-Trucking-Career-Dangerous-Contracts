local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local L = require('earthFreight/licence')

local function class(rig) return L.CLASSES[L.classify(rig)].id end

-- The ladder: Car at 100 km up to Road Train Master at 4,500 km, each step about 1.47 times the one before.
local km = {}
for _, c in ipairs(L.CLASSES) do km[#km + 1] = c.id .. '=' .. c.km end
T.eq(table.concat(km, ' '), 'L=0 C=100 LC=247 TrC=350 LR=465 MR=786 HR=1258 HC=1956 MC=2984 RT=4500', 'the ladder')

-- Which class a rig is.
T.eq(class({ kg = 1700 }), 'L', 'a small car is a Learner')
T.eq(class({}), 'L', 'an unknown weight reads as light')
T.eq(class({ kg = 2900 }), 'L', 'a car up to 2.9 t loaded is a Learner')
T.eq(class({ kg = 2950 }), 'C', 'just over it is a Car')
T.eq(class({ kg = 3100 }), 'LC', 'over 3 t is a Large Car')
T.eq(class({ kg = 1700, trailers = { { kg = 900, hitch = 'ball' } } }), 'TrC', 'any trailer needs a Trailer licence')
T.eq(class({ kg = 2600, trailers = { { kg = 3600, hitch = 'ball' } } }), 'TrC', 'a trailer up to 9 t is a Trailer')
T.eq(class({ kg = 2600, trailers = { { kg = 2000, hitch = 'gooseneck' } } }), 'TrC', 'a gooseneck too')
T.eq(class({ kg = 6000, trailers = { { kg = 2000, hitch = 'ball' } } }), 'LR', 'a truck keeps its own class with a light trailer')
T.eq(class({ kg = 4000 }), 'LC', 'a heavy dually is a Large Car')
T.eq(class({ kg = 3400, model = 'burnside' }), 'L', 'the Burnside is always a Learner car')
T.eq(class({ kg = 3400, model = 'burnside', trailers = { { kg = 900, hitch = 'ball' } } }), 'TrC', 'but not with a trailer')
T.eq(class({ kg = 6000 }), 'LR', 'a light truck is a Light Rigid')
T.eq(class({ kg = 12000, axles = 2 }), 'MR', 'a 2-axle truck over 8 t is a Medium Rigid')
T.eq(class({ kg = 20000, axles = 3 }), 'HR', 'a 3-axle truck is a Heavy Rigid')
T.eq(class({ kg = 9000, axles = 3, fifthWheel = true }), 'HR', 'a prime mover alone is a Heavy Rigid')
T.eq(class({ kg = 9000, axles = 3, fifthWheel = true, trailers = { { kg = 30000, hitch = 'fifthwheel' } } }), 'HC', 'a semi is a Heavy Combination')
T.eq(class({ kg = 12000, axles = 2, trailers = { { kg = 20000, hitch = 'pintle' } } }), 'HC', 'a rigid with a heavy drawbar trailer is a Heavy Combination')
T.eq(class({ kg = 9000, fifthWheel = true, trailers = { { kg = 30000, hitch = 'fifthwheel' }, { kg = 1500, dolly = true },
  { kg = 30000, hitch = 'fifthwheel' } } }), 'MC', 'an A-double is a Multi Combination; the dolly is not a trailer')
T.eq(class({ kg = 9000, fifthWheel = true, trailers = { { kg = 20000, hitch = 'fifthwheel' }, { kg = 20000, hitch = 'fifthwheel' },
  { kg = 20000, hitch = 'fifthwheel' } } }), 'RT', 'a triple is a Road Train Master')
T.eq(class({ kg = 9000, fifthWheel = true, trailers = { { kg = 95000, hitch = 'fifthwheel' } } }), 'RT', 'over 100 t is a Road Train Master')

-- Learner is for light cars: an SUV or people mover needs a Car licence, and a light van, ute or truck a Large Car
-- one, like the D-Series and H-Series (MadMerick, 20 Dec).
T.eq(class({ kg = 2300, body = 'Van' }), 'LC', 'a light van is a Large Car')
T.eq(class({ kg = 2300, body = 'Pickup' }), 'LC', 'as is a pickup')
T.eq(class({ kg = 2300, body = 'Box Truck' }), 'LC', 'and a small box truck')
T.eq(class({ kg = 2100, body = 'SUV' }), 'C', 'an SUV is a Car')
T.eq(class({ kg = 1900, body = 'Minivan' }), 'C', 'as is a people mover')
T.eq(class({ kg = 1600, body = 'Coupe' }), 'L', 'a coupe is a Learner car')
T.eq(class({ kg = 2300, body = 'Sedan' }), 'L', 'a sedan that light is')
T.eq(class({ kg = 2300, body = 'Cabriolet' }), 'L', 'and a cabriolet is a car, not a cab')
T.eq(class({ kg = 4000, body = 'Van' }), 'LC', 'a heavier van goes by its weight')
T.eq(class({ kg = 6000, body = 'Van' }), 'LR', 'up to a Light Rigid')

-- The classes were split again on 20 Dec: a save from before is raised, once, to cover what the player owns.
local kept = { class = 'C', km = 120 }
T.eq(L.keep(kept, L.index('LC')).id, 'LC', 'a Car licence with a van becomes Large Car')
T.eq(kept.class .. ' ' .. kept.km, 'LC 247', 'with the km of its class')
kept = { class = 'C', km = 300 }
L.keep(kept, L.index('LC'))
T.eq(kept.km, 300, 'km driven toward the next licence are kept')
kept = { class = 'LR', km = 500 }
T.eq(L.keep(kept, L.index('LC')), nil, 'a licence that covers the rig stays as it is')
T.eq(kept.class, 'LR', 'never lowered')

-- Km count only in the highest class held, and carry over from class to class. Reaching the next
-- number makes it ready to buy; the km wait there until it's bought.
local L_, C, LC, TrC, LR, MR, HR, HC = 1, 2, 3, 4, 5, 6, 7, 8
local s = { class = 'L', km = 0 }
T.eq(L.drive(s, L_, 99), nil, 'not yet a Car licence')
T.eq(L.ready(s), nil, 'nothing to buy yet')
T.eq(L.drive(s, L_, 1).id, 'C', 'the Car licence is ready at 100 km')
T.eq(s.class, 'L', 'but not held until it is bought')
T.eq(L.ready(s).price, 1000, 'it costs $1,000')
T.eq(L.drive(s, L_, 500), nil, 'driving on says nothing new')
T.eq(s.km, 100, 'and the km wait at its number')
T.eq(L.buy(s).id, 'C', 'buying it')
T.eq(s.class, 'C', 'makes it yours')
T.eq(L.buy(s), nil, 'and there is nothing more to buy')
T.eq(L.drive(s, L_, 500), nil, 'a Learner car no longer counts')
T.eq(s.km, 100, 'so the km stay put')
T.eq(L.drive(s, LC, 500), nil, 'nor does a rig above the licence')
T.eq(L.drive(s, C, 147).id, 'LC', 'Large Car is ready at 247 km in all')
local t = { class = 'LC', km = 247 }
T.eq(L.drive(t, LC, 103).id, 'TrC', 'Trailer is ready at 350 km in all')
L.buy(t)
T.eq(L.drive(t, LC, 50), nil, 'a Large Car no longer counts for a Trailer licence')
T.eq(L.drive(t, TrC, 115).id, 'LR', 'a car with a trailer counts toward Light Rigid')
s = { class = 'HR', km = 1258 }
T.eq(L.drive(s, MR, 697), nil, 'with Heavy Rigid, a Medium Rigid still counts')
T.eq(L.drive(s, MR, 1).id, 'HC', 'toward Heavy Combination')
T.eq(L.drive(s, MR, 2000), nil, 'and km saved up past it')
T.eq(s.km, 1956, 'do not count, so no class is skipped')
T.eq(L.drive({ class = 'RT', km = 4500 }, 10, 10), nil, 'nothing past the top')
T.eq(L.drive(s, HC, -5), nil, 'no km back')
for i = 2, #L.CLASSES do T.check(L.CLASSES[i].price > L.CLASSES[i - 1].price, L.CLASSES[i].id .. ' costs more than the class below') end

-- A career from before licences: the class of the biggest rig owned, with its km up to the next number.
local e = L.existing(1500, HC)
T.eq(e.class, 'HC', 'a semi owner gets Heavy Combination')
T.eq(e.km, 1956, 'with at least its number')
e = L.existing(1500, C)
T.eq(e.class .. ' ' .. e.km, 'C 247', 'a car owner who drove far gets Car, ready to move up')
e = L.existing(40, L_)
T.eq(e.class .. ' ' .. e.km, 'L 40', 'a new player keeps their km')
T.eq(L.clean({ class = 'XX', km = 3 }), nil, 'an unknown class is dropped')
T.eq(L.clean({ class = 'MC', km = 3100 }).km, 3100, 'a good one is kept')
T.eq(L.clean({ class = 'HC', km = 950 }).km, 1956, 'one saved before the numbers went up starts from its class\'s new number')

-- Locks and the HUD's view.
T.eq(L.problem('C', C), nil, 'a Car licence covers a car')
T.check(L.problem('C', HC, 'to buy this'):find('Heavy Combination %(HC%) licence to buy this') ~= nil, 'and says what is needed')
local v = L.view({ class = 'LR', km = 600 }, HC)
T.eq(v.next.id .. ' ' .. v.next.km, 'MR 786', 'the next class')
T.near(v.share, (600 - 465) / (786 - 465), 1e-9, 'the bar to it')
T.eq(v.rig.allowed, false, 'the semi is not allowed')
T.eq(#v.badges, 10, 'every badge')
T.eq(v.badges[5].held, true, 'LR held')
T.eq(v.badges[6].held, false, 'MR not yet')

-- What would make a rig count toward the next licence (lift).
T.eq(L.lift({ kg = 1700 }, 'L'), nil, 'a Learner car counts for a Learner')
local hint = L.lift({ kg = 1700 }, 'C')
T.check(hint:find('about 1.3 t more %(over 2.9 t loaded%)') and hint:find('SUV or people mover'), 'a Learner car for a Car licence: boxes or a bigger car')
T.check(hint:find('Loading cargo on a job does not change the class') ~= nil, 'and loading cargo does not help')
hint = L.lift({ kg = 2950, body = 'Sedan' }, 'LC')
T.check(hint:find('about 0.1 t more %(over 3 t loaded%)') and hint:find('van or ute'), 'a Car for Large Car')
T.check(L.lift({ kg = 3500 }, 'TrC'):find('hitch a trailer') ~= nil, 'a Large Car for a Trailer licence')
T.check(L.lift({ kg = 1500 }, 'LR'):find('drive a truck over 4.5 t loaded') ~= nil, 'too far to upfit: names the vehicle instead')
T.check(L.lift({ kg = 6000 }, 'MR'):find('2%-axle truck over 8 t') ~= nil, 'Medium Rigid needs a truck over 8 t')
T.eq(L.lift({ kg = 12000, axles = 2 }, 'HR'), nil, 'a Medium Rigid counts for Heavy Rigid')
T.check(L.lift({ kg = 20000, axles = 3 }, 'HC'):find('hitch a semi trailer') ~= nil, 'a Heavy Rigid for Heavy Combination')
T.eq(L.lift({ kg = 20000, axles = 3 }, 'RT'), nil, 'no next licence, no hint')
T.eq(L.lift({ kg = 20000, axles = 3 }, 'C'), nil, 'a rig above the licence has no hint')

-- The controller side, with a pretend garage.
local masses, axles = {}, {}
local flashes = {}
local c = {
  clock = 0, arrived = true,
  profile = { progression = { totalDistanceKm = 30, balance = 0 } },
  garage = {
    mass = function(_, id) return masses[id] end,
    axles = function(_, id) return axles[id] end,
    configMass = function() return nil end,
  },
  showFlash = function(_, kind, title) flashes[#flashes + 1] = title end,
  autoSaveSoon = function() end,
  takeProblem = function() return nil end,
  takeJob = function() return true end,
  buyCar = function() return true end,
  buyCarAllowed = function() return true end,
  usedOffers = function() return { name = 'Hilltown' }, {
    { id = 'h:1', model = 'van', config = 'vehicles/van/h.pc' }, { id = 'h:2', model = 'semi', config = 'vehicles/semi/t.pc' } } end,
  usedCarsView = function() return { offers = { { slot = 1, allowed = true }, { slot = 2, allowed = true } } } end,
  buyUsedCar = function() return true end,
  canAfford = function(self, n) return n <= self.profile.progression.balance end,
  spend = function(self, n)
    if n > self.profile.progression.balance then return false end
    self.profile.progression.balance = self.profile.progression.balance - n
    return true
  end,
}
masses[1], axles[1] = 1500, 2
c.ownedParts = { id = 1, model = 'burnside', parts = {} }
L.attach(c)
T.eq(c:licence().class, 'L', 'an old save in the starter gets Learner')
T.eq(c.profile.progression.licence.km, 30, 'with its km')
c:licenceDrive(80)
T.eq(c.profile.progression.licence.class, 'L', 'driving far enough makes the Car licence ready')
T.eq(flashes[1], 'LICENCE READY: C', 'with a big note')
local view = c:licenceView()
T.eq(view.ready, true, 'the Licence card offers it')
T.eq(view.canBuy, false, 'with no money it cannot be bought')
T.eq(c:buyLicence(), false, 'and pressing Get licence does nothing')
T.check(c.licenceFeedback:find('%$1,000') ~= nil, 'but says what it costs')
c.profile.progression.balance = 1500
T.eq(c:licenceView().canBuy, true, 'with $1,500 it can be bought')
T.eq(c:buyLicence(), true, 'Get licence buys it')
T.eq(c.profile.progression.balance, 500, 'for $1,000')
T.eq(c.profile.progression.licence.class, 'C', 'the Car licence is yours')
view = c:licenceView()
T.eq(view.congrats.id, 'C', 'a card congratulates you')
T.check(view.congrats.unlocks:find('SUVs and people movers') ~= nil, 'and says what you can now drive')
T.eq(view.congrats.next.id, 'LC', 'and what comes next')
T.eq(view.congrats.oldRig.id, 'L', 'and that the Learner Burnside no longer counts')
T.check(view.congrats.oldRig.lift:find('SUV or people mover') ~= nil, 'with what would make it count')
T.check(view.lift:find('cargo boxes') ~= nil, 'the Licence card says it too')
T.eq(view.ready, nil, 'nothing else is ready')
c:closeLicenceCongrats()
T.eq(c:licenceView().congrats, nil, 'the card closes')
-- A semi on the car bill.
masses[2], axles[2] = 9000, 3
c.pendingCar = { id = 2, model = 'us_semi' }
c.fittedParts = { id = 2, model = 'us_semi', parts = { 'us_semi_fifthwheel' } }
T.eq(c:buyCarAllowed(), false, 'a Car licence cannot buy a prime mover')
T.eq(c:buyCar(), false, 'and paying is refused')
T.check(type(c.carFeedback) == 'string' and c.carFeedback:find('Heavy Rigid') ~= nil, 'with why')
c.pendingCar, c.fittedParts = nil, nil
T.eq(c:buyCarAllowed(), true, 'no bill, no lock')
-- Jobs in a rig above the licence (a friend's semi).
c.ownedParts = { id = 2, model = 'us_semi', parts = { 'us_semi_fifthwheel' } }
c.clock = 10
T.check(c:takeProblem({}) ~= nil, 'the jobs board says why')
T.eq(c:takeJob('x'), false, 'and the job is refused')
T.check(c.tradeFeedback:find('to take jobs') ~= nil, 'with why')
c:licenceDrive(500)
T.eq(c.profile.progression.licence.km, 100, 'and its km do not count')

-- The parts bill says what class the car is with the new parts (a Covet: the Burnside is always a Learner's).
c.ownedParts = { id = 1, model = 'covet', parts = {} }
c.pendingParts = { cost = 500 }
c.fittedParts = { id = 1, model = 'covet', parts = {} }
local text, over = c:partsLicenceLine()
T.check(text:find('your car is Learner %(L%)') and text:find('Your licence: Car %(C%)'), 'the parts bill names both classes')
T.eq(over, false, 'and is not over the licence')
T.check(text:find("won't count toward your Large Car licence") ~= nil, 'and says a Learner car will not count')
T.eq(c:licenceView().partsCounts, false, 'so the line is not green')
masses[1] = 2900
c.clock, c.licenceBills = 15, nil
text = c:partsLicenceLine()
T.check(text:find('your car is Car %(C%)') and text:find('Its km count toward your Large Car licence'), 'boxes that make it a Car rig make its km count')
T.eq(c:licenceView().partsCounts, true, 'and the line turns green')
masses[1] = 5000
c.clock, c.licenceBills = 20, nil
text, over = c:partsLicenceLine()
T.eq(over, true, 'parts that make it a Light Rigid are over a Car licence')
T.check(text:find('need a Light Rigid licence') ~= nil, 'and it says so')
T.eq(c:licenceView().partsLine, text, 'the Garage tab shows the same line')
c.pendingParts = nil
T.eq(c:partsLicenceLine(), nil, 'no bill, no line')

-- Rough roads and hills: km count times the rough roads number of the nearest town.
T.eq(L.terrainFactor(nil), 1, 'no number counts once')
T.eq(L.terrainFactor(2.46), 2.5, 'the number is rounded to one decimal, as the HUD shows it')
T.eq(L.terrainFactor(7), 3, 'at most three times')
T.eq(L.terrainFactor(0.5), 1, 'never less than once')
local P = require('earthFreight/places')
local at, nearest = P.at, P.nearest
local here = { id = 'h', name = 'Hilltown', region = 'Hills', boost = 2.5, latitude = -33, longitude = 150 }
P.at = function() return nil end
P.nearest = function() return { { place = here, metres = 4000 } } end
c.ownedParts = { id = 1, model = 'covet', parts = {} }
masses[1], axles[1] = 2900, 2
c.profile.progression.licence = { class = 'C', km = 100 }
c.clock, c.licenceRig, c.licenceTerrainCache = 30, nil, nil
T.eq(c:licenceView().rig.id, 'C', 'a Car rig, so its km count')
local hills = { latitude = -33, longitude = 150 }
T.eq(c:licenceView().terrain, nil, 'no number shows before driving')
c:licenceDrive(2, hills)
T.check(math.abs(c.profile.progression.licence.km - 105) < 1e-9, '2 km in a x2.5 region count as 5')
T.eq(c:licenceView().terrain, 2.5, 'and the Licence card shows x2.5')
here.boost = 1
c:licenceDrive(2, hills)
T.check(math.abs(c.profile.progression.licence.km - 110) < 1e-9, 'the number is kept for a few seconds in the same spot')
c.clock = 40
c:licenceDrive(2, hills)
T.check(math.abs(c.profile.progression.licence.km - 112) < 1e-9, 'then flat ground counts 1 for 1')
T.eq(c:licenceView().terrain, nil, 'and the card shows no number')
P.at, P.nearest = at, nearest

-- A light van on the car bill needs a Large Car licence (an H-Series could be bought on L plates).
c.garage.bodyStyle = function(_, model) return model == 'van' and 'Van' or 'Sedan' end
c.profile.progression.licence = { class = 'L', km = 10 }
masses[9], axles[9] = 2200, 2
c.pendingCar = { id = 9, model = 'van' }
c.fittedParts = { id = 9, model = 'van', parts = {} }
c.clock, c.licenceBills = 200, nil
T.eq(c:buyCarAllowed(), false, 'a Learner cannot buy a light van')
T.check(c:billLicenceProblem('car'):find('Large Car %(LC%) licence') ~= nil, 'and the bill says a Large Car licence is needed')
c.pendingCar = { id = 10, model = 'sunburst' }
c.fittedParts = { id = 10, model = 'sunburst', parts = {} }
masses[10], axles[10] = 1400, 2
c.licenceBills = nil
T.eq(c:buyCarAllowed(), true, 'but can buy a small car')
c.pendingCar, c.fittedParts = nil, nil

-- Road trains on Your trailers (#420): a dolly carries no load, so two long tankers behind a dolly are a Multi
-- Combination, like a tanker and a dry van.
do
  local T2 = require('earthFreight/trailers')
  c.ownedParts = { id = 2, model = 'us_semi', parts = { 'us_semi_fifthwheel' } }
  masses[2], axles[2] = 9000, 3
  masses[20], axles[20] = 9000, 3
  masses[21], axles[21] = 1500, 2
  c.profile.progression.licence = { class = 'MC', km = 1400 }
  c.trailer = { model = 'tanker', config = 'vehicles/tanker/empty.pc', name = 'Long tanker' }
  c.trailerOut = { id = 20, hitched = true }
  c.train = { { t = { model = 'dolly', config = 'vehicles/dolly/base.pc', name = 'Dolly' }, out = { id = 21, hitched = true } } }
  c.spareTrailers = { { model = 'tanker', config = 'vehicles/tanker/empty.pc', name = 'Long tanker' },
    { model = 'dryvan', config = 'vehicles/dryvan/earth_freight_53ft_boxes.pc', name = 'Dry van 53 ft' } }
  local added = {}
  c.rigAddProblem = function() return nil end
  c.addToRig = function(_, index) added[#added + 1] = index; return true end
  -- rigAddProblem and addToRig are wrapped when licences attach: attach again over the pretend ones.
  local limitOf = T2.limitOf
  T2.limitOf = function(model) return model == 'tanker' and 34000 or model == 'dryvan' and 22400 or nil end
  L.attach(c)
  c.clock, c.licenceRig = 300, nil
  T.eq(c:rigAddProblem(1), nil, 'a second long tanker behind the dolly needs only Multi Combination')
  T.eq(c:addToRig(1), true, 'and it can be added')
  T.eq(c:rigAddProblem(2), nil, 'as can a dry van')
  T.eq(c:rigClass(), L.index('HC'), 'a tanker and a dolly alone are a Heavy Combination: the dolly is not a trailer')
  T2.limitOf = limitOf
  c.trailer, c.trailerOut, c.train, c.spareTrailers = nil, nil, nil, nil
end

-- Second-hand cars show their class before they are bought, and one above the licence can't be.
c.garage.configMass = function(_, model) return model == 'van' and 2200 or model == 'semi' and 9000 or nil end
c.profile.progression.licence = { class = 'LC', km = 175 }
local used = c:usedCarsView()
T.eq(used.offers[1].licence.id, 'LC', 'a light van needs a Light Commercial licence')
T.eq(used.offers[1].allowed, true, 'which a Light Commercial licence covers')
T.eq(used.offers[2].licence.id, 'MR', 'a 9 t truck is at least a Medium Rigid')
T.eq(used.offers[2].licence.over, true, 'above a Light Commercial licence')
T.eq(used.offers[2].allowed, false, 'so Buy this one is off')
T.eq(used.licence.id, 'LC', 'and the list names the licence held')
T.eq(c:buyUsedCar(2), false, 'buying it is refused')
T.check(c.carFeedback:find('Medium Rigid %(MR%) licence to buy this car') ~= nil, 'with why')
T.eq(c:buyUsedCar(1), true, 'the van can be bought')
c.profile.progression.licence = { class = 'C', km = 100 }
T.eq(c:usedCarsView().offers[1].allowed, false, 'but not on a Car licence')

-- Until the car's parts are read, its config gives the bill a class.
masses[11] = nil
c.pendingCar = { id = 11, model = 'semi', base = { configFile = 'vehicles/semi/t.pc' } }
c.fittedParts, c.licenceBills = nil, nil
T.check(c:billLicenceProblem('car') ~= nil, 'a truck not weighed yet is still checked')
c.pendingCar = nil

-- A save from before the split of 20 Dec: a Car licence driving a van is raised to Light Commercial once, with a note.
do
  local toasts = {}
  local old = {
    clock = 0, arrived = true,
    profile = { progression = { totalDistanceKm = 400, balance = 0, licence = { class = 'C', km = 150 } } },
    garage = { mass = function() return 2300 end, axles = function() return 2 end, configMass = function() return nil end,
      bodyStyle = function() return 'Van' end },
    autoSaveSoon = function() end,
    toast = function(_, _, title, text) toasts[#toasts + 1] = title .. ': ' .. text end,
    takeProblem = function() return nil end,
  }
  old.ownedParts = { id = 1, model = 'van', parts = {} }
  L.attach(old)
  T.eq(old:licence().class, 'LC', 'the van keeps its driver')
  T.eq(old.profile.progression.licence.km, 247, 'at the start of Large Car')
  T.eq(old.profile.progression.licenceRules, L.RULES, 'checked once')
  T.check(toasts[1] and toasts[1]:find('Large Car %(LC%) licence free') ~= nil, 'and a note says why')
  old.profile.progression.licence = { class = 'C', km = 150 }
  T.eq(old:licence().class, 'C', 'never checked again')
  T.eq(#toasts, 1, 'so one note only')
end

-- Licence rules in the Car yard: every licence in order, with what it lets the player drive.
c.profile.progression.licence = { class = 'LC', km = 200 }
local rules = c:licenceView().rules
T.eq(#rules, 10, 'every licence is listed')
T.eq(rules[1].id .. ' ' .. rules[10].id, 'L RT', 'from Learner to Road Train Master')
T.check(rules[4].covers:find('any trailer') ~= nil, 'Trailer says it tows any trailer')
T.check(rules[1].covers:find('no trailer') ~= nil, 'Learner says what it covers')
T.eq(rules[3].mine, true, 'your own licence is marked')
T.eq(rules[4].next, true, 'and the next one')
T.eq(rules[5].held, nil, 'licences above the next are not held')

T.done('licence classes')
