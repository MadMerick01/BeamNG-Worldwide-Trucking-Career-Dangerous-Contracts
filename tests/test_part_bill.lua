-- The repair bill by part (partBill.lua): each damaged part is billed once, at its own price, however many times it is
-- hit again, as in the game's own career (stickman, 30 Dec). Without part data the truck is priced by points.
local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local places = require('earthFreight/places')
local bill = require('earthFreight/partBill')
local pricing = require('earthFreight/pricing')

local function placeNamed(name)
  for _, p in ipairs(places.list) do if p.name == name then return p end end
end
local stClair = placeNamed('St Clair')

-- Pure parts.
do
  T.eq(bill.price({ id = 'x', value = 650 }), 650, 'a part at its own price')
  T.eq(bill.price({ id = 'x' }), pricing.DEFAULT_PART_PRICE, 'no price: the flat price')
  T.check(bill.excluded({ id = 'pickup_paint_design', name = 'Paint' }), 'paint is never billed')
  T.check(bill.excluded({ id = 'x', helper = true }), 'nor the base')
  T.check(not bill.excluded({ id = 'pickup_wheeldata_f', why = 'flat' }), 'a flat tyre is')
  T.eq(bill.name({ id = 'pickup_bumper_f' }, 'a/b'), 'Pickup bumper f', 'a name from the part when it has none')
end

-- A controller whose truck answers the part probe.
local function controller()
  local c, io, a, g = F.controller()
  g.asked = {}
  function g:probeParts(id, serial) self.asked[#self.asked + 1] = { id = id, serial = serial }; return true end
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  return c, io, a, g
end
local function answer(c, g, parts)
  local last = g.asked[#g.asked]
  c:partsReading(last.serial, last.id, { valid = true, parts = parts })
end
local bumper = { id = 'pickup_bumper_f', name = 'Front bumper', value = 650, why = 'bent' }
local radiator = { id = 'pickup_radiator', name = 'Radiator', value = 400, why = 'leaking' }

-- Points that keep climbing on a wrecked part add nothing: the bumper is billed once.
do
  local c, _, _, g = controller()
  T.check(#g.asked > 0, 'the truck is asked')
  answer(c, g, {})
  local worth = c:carValueOf(1)
  for _ = 1, 3 do g.damage = g.damage + 300; c:tick(1) end
  answer(c, g, { bumper = bumper }); c:tick(0.1)
  T.check(c:requestRepairQuote(), 'quoted')
  T.eq(c.quote.cost, pricing.REPAIR_CALLOUT_FEE + 650, 'the bumper and the call-out')
  for _ = 1, 20 do g.damage = g.damage + 300; c:tick(1); answer(c, g, { bumper = bumper }) end
  c:tick(0.1)
  T.check(c:requestRepairQuote(), 'quoted again')
  T.eq(c.quote.cost, pricing.REPAIR_CALLOUT_FEE + 650, 'hitting the bumper again adds nothing')
  answer(c, g, { bumper = bumper, radiator = radiator }); c:tick(0.1)
  T.check(c:requestRepairQuote(), 'quoted'); T.eq(c.quote.cost, pricing.REPAIR_CALLOUT_FEE + 1050, 'the radiator is a separate item')
  local view = c:view()
  T.eq(#view.repairParts, 2, 'the Garage tab lists both'); T.eq(view.repairParts[1].name, 'Front bumper', 'dearest first')
  -- A reset once stopped charges the parts, and the truck starts clean.
  local balance = c:view().balance
  for _ = 1, 3 do c:tick(0.6) end
  c:crashCoverReset(1); c:vehicleReset(1); g.damage = 0
  for _ = 1, 10 do c:tick(0.6) end
  T.eq(c:view().balance, balance - (pricing.REPAIR_CALLOUT_FEE + 1050), 'the reset charged the parts')
  answer(c, g, {}); c:tick(0.1)
  T.eq(c:vehicleDamage().damage, 0, 'nothing on the bill after')
  -- An answer asked before the reset can't put the old parts back.
  c:partsReading(1, 1, { valid = true, parts = { bumper = bumper } })
  T.eq(c:vehicleDamage().damage, 0, 'an old answer is ignored')
  T.check(worth > 0, 'worth known')
end

-- A crash's parts are insured: on a job they are fixed free.
do
  local c, _, _, g = controller()
  answer(c, g, {})
  T.check(c:takeJob(F.offer(c, stClair, 'food')), 'a job')
  g.speed = 20; c:tick(0.1); c:tick(0.1)
  g.speed = 0; g.damage = g.damage + 4000; c:tick(0.1)
  T.eq(c.load.crashes, 1, 'a crash')
  answer(c, g, { bumper = bumper, radiator = radiator }); c:tick(0.5)
  T.check(c:requestRepairQuote(), 'quoted'); T.eq(c.quote.cost, 0, 'the crash\'s parts are free')
  for _ = 1, 10 do c:tick(1) end
  -- A part that breaks later, with no crash, is a normal repair.
  local lamp = { id = 'pickup_headlight', name = 'Headlight', value = 120, why = 'broken' }
  g.damage = g.damage + 400; c:tick(0.1)
  answer(c, g, { bumper = bumper, radiator = radiator, lamp = lamp }); c:tick(0.1)
  T.check(c:requestRepairQuote(), 'quoted')
  T.eq(c.quote.cost, pricing.repairCost(bill.points(120, c:carValueOf(1)), c:carValueOf(1)), 'only the headlight is charged')
  g.speed = nil
end

-- Repair with no quote yet (MadMerick, 1 Jan): a free crash repair is done on the first press; one that costs money
-- shows its price first, and the second press pays.
do
  local c, _, _, g = controller()
  answer(c, g, {})
  T.check(c:takeJob(F.offer(c, stClair, 'food')), 'a job')
  g.speed = 20; c:tick(0.1); c:tick(0.1)
  g.speed = 0; g.damage = g.damage + 4000; c:tick(0.1)
  answer(c, g, { bumper = bumper, radiator = radiator }); c:tick(0.5)
  for _ = 1, 5 do c:tick(1) end
  T.check(c:view().repairAllowed, 'Repair can be pressed before a quote')
  T.check(c:repairVehicle(), 'free: repaired on the first press')
  T.eq(c.repairFeedback, 'Repaired, covered by your insurance.', 'says it was free')
  for _ = 1, 10 do c:tick(1) end
  local lamp = { id = 'pickup_headlight', name = 'Headlight', value = 120, why = 'broken' }
  g.damage = g.damage + 400; c:tick(0.1)
  answer(c, g, { lamp = lamp }); c:tick(0.1)
  local before = c.profile.progression.balance
  T.check(not c:repairVehicle(), 'costs money: the first press only quotes')
  T.check(c.quote ~= nil and c.quote.cost > 0, 'the price is shown')
  T.eq(c.profile.progression.balance, before, 'nothing paid yet')
  local cost = c.quote.cost
  T.check(c:repairVehicle(), 'the second press repairs')
  T.eq(c.profile.progression.balance, before - cost, 'paid the quote')
  g.speed = nil
end

-- No part data: priced by points, as before.
do
  local c, _, _, g = controller()
  local last = g.asked[#g.asked]
  c:partsReading(last.serial, last.id, { reason = 'no part damage data' })
  for _ = 1, 4 do g.damage = g.damage + 300; c:tick(1) end
  T.check(c:requestRepairQuote(), 'quoted'); T.eq(c.quote.cost, c:repairPrice(1200, c:carValueOf(1)), 'priced by points')
  -- A truck that never answers is priced by points too.
  local d = F.controller(); local dg = select(4, F.controller())
  T.check(d ~= nil and dg ~= nil, 'made')
end
do
  local c, _, _, g = controller()
  for _ = 1, 8 do c:tick(1) end
  for _ = 1, 4 do g.damage = g.damage + 300; c:tick(1) end
  T.eq(c.partBill.mode, 'points', 'no answer: points')
  T.check(c:requestRepairQuote(), 'quoted'); T.eq(c.quote.cost, c:repairPrice(1200, c:carValueOf(1)), 'priced by points')
end

-- A part bent by the truck flexing, with no hit, is never billed (Hobo, 31 Dec: three exhaust parts, $2,200).
-- The receipt lists what is charged and what the crash covers, and the crash fee already paid.
do
  local c, _, _, g = controller()
  answer(c, g, {})
  g.speed = 2; c:tick(0.1)
  local exhaust = { id = 'us_semi_exhaust', name = 'Dual Exhaust', value = 800, why = 'bent' }
  for _ = 1, 20 do g.damage = g.damage + 10; c:tick(0.5) end
  answer(c, g, { exhaust = exhaust }); c:tick(0.1)
  T.eq(c:vehicleDamage().damage, 0, 'the flexed exhaust is not on the bill')
  for _ = 1, 5 do c:tick(1); answer(c, g, { exhaust = exhaust }) end
  T.eq(c:vehicleDamage().damage, 0, 'nor later')
  -- A crash with no job on: nothing is paid now; its parts cost at most the licence limit when repaired.
  local balance = c:view().balance
  g.speed = 20; c:tick(0.1); c:tick(0.1); g.speed = 0; g.damage = g.damage + 6000; c:tick(0.1)
  T.eq(c:view().balance, balance, 'no fee at the crash')
  answer(c, g, { exhaust = exhaust, bumper = bumper }); c:tick(0.5)
  for _ = 1, 8 do c:tick(1) end
  -- A knock later: the headlight is charged.
  local lamp = { id = 'us_semi_headlight', name = 'Headlight', value = 270, why = 'broken' }
  g.damage = g.damage + 400; c:tick(0.1)
  answer(c, g, { exhaust = exhaust, bumper = bumper, lamp = lamp }); c:tick(0.1)
  T.check(c:requestRepairQuote(), 'quoted')
  local lines, sum, kinds = c:view().repairReceipt, 0, {}
  for _, l in ipairs(lines) do kinds[l.kind] = (kinds[l.kind] or 0) + 1; if l.kind ~= 'fee' then sum = sum + l.price end end
  T.eq(sum, c.quote.cost, 'the receipt adds up to the quote')
  T.eq(kinds.part, 1, 'the headlight is charged'); T.eq(kinds.own, 1, 'the bumper shows its price')
  T.eq(kinds.callout, 1, 'and the call-out')
  local limit = c:crashLimit()
  T.check(limit < 650, 'the bumper costs more than the limit')
  T.eq(kinds.excess, 1, 'so the insurance pays the rest')
  for _, l in ipairs(lines) do
    if l.kind == 'excess' then T.eq(l.price, limit - 650, 'everything above the licence limit') end
  end
  T.eq(c.profile.progression.insurancePoints, 19, 'the crash used a point')
  -- All of it a crash's: the Garage tab doesn't say "No damage".
  g.speed = nil
end
do
  local c, _, _, g = controller()
  answer(c, g, {})
  T.check(c:takeJob(F.offer(c, stClair, 'food')), 'a job')
  g.speed = 20; c:tick(0.1); c:tick(0.1); g.speed = 0; g.damage = g.damage + 6000; c:tick(0.1)
  answer(c, g, { bumper = bumper }); c:tick(0.5); c:tick(0.6)
  local card = c:carCard()
  T.eq(card.repair, 0, 'nothing to pay'); T.check(card.insured, 'but it is damaged, insured')
  g.speed = nil
end

-- No insurance points left: the crash's parts are charged in full by a reset, past the reset cap.
do
  local c, _, _, g = controller()
  answer(c, g, {})
  c.profile.progression.insurancePoints = 0
  c.profile.progression.balance = 100000
  local engine = { id = 'pickup_engine', name = 'Engine', value = 9000, why = 'broken' }
  g.speed = 20; c:tick(0.1); c:tick(0.1); g.speed = 0; g.damage = g.damage + 6000; c:tick(0.1)
  answer(c, g, { engine = engine }); c:tick(0.5)
  for _ = 1, 8 do c:tick(1) end
  T.check(9000 > require('earthFreight/crashCover').resetCap(c:carWorth()), 'dearer than the cap')
  local balance = c:view().balance
  c:crashCoverReset(1); c:vehicleReset(1); g.damage = 0
  for _ = 1, 10 do c:tick(0.6) end
  T.eq(balance - c:view().balance, 9000, 'the engine is charged in full')
  g.speed = nil
end

T.done('part bill')
