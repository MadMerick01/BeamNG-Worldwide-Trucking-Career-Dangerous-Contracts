-- Crash cover (crashCover.lua): a claim on the insurance uses one of 20 points, however many crashes it repairs. Each
-- crash a claim repairs on a job takes 10% of its pay at delivery, at most 30%; with no job on, a claim costs the
-- crash's price, at most the licence limit of the vehicle (owed when short). Paying in full uses no point and takes
-- nothing off the job. A reset claims by itself when that saves money. A reset while moving counts as a crash.
-- Abandoning a job charges its claimed crashes. Dangerous contracts keep their own rules.
local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local places = require('earthFreight/places')
local location = require('earthFreight/location')
local cover = require('earthFreight/crashCover')
local P = require('earthFreight/persistence')

local function placeNamed(name)
  for _, p in ipairs(places.list) do if p.name == name then return p end end
end
local stClair = placeNamed('St Clair')

-- The sums.
do
  T.eq(cover.jobCut(10000, 0), 0, 'no crash, nothing off')
  T.eq(cover.jobCut(10000, 1), 1000, 'one crash: 10%')
  T.eq(cover.jobCut(10000, 2), 2000, 'two: 20%')
  T.eq(cover.jobCut(10000, 3), 3000, 'three: 30%')
  T.eq(cover.jobCut(10000, 9), 3000, 'never more than 30%')
  T.eq(cover.jobCut(0, 3), 0, 'a job that pays nothing loses nothing')
  -- Licence limits (Hobo's table, MadMerick 31 Dec).
  T.eq(cover.licenceLimit('L'), 500, 'Learner: $500'); T.eq(cover.licenceLimit('C'), 1000, 'Car: $1,000')
  T.eq(cover.licenceLimit('LC'), 2000, 'Large Car: $2,000'); T.eq(cover.licenceLimit('TrC'), 2000, 'Trailer: $2,000')
  T.eq(cover.licenceLimit('LR'), 4000, 'Light Rigid'); T.eq(cover.licenceLimit('MR'), 7500, 'Medium Rigid')
  T.eq(cover.licenceLimit('HR'), 15000, 'Heavy Rigid'); T.eq(cover.licenceLimit('HC'), 30000, 'Heavy Combination')
  T.eq(cover.licenceLimit('MC'), 50000, 'Multi Combination'); T.eq(cover.licenceLimit(10), 50000, 'Road Train Master, by index')
  T.eq(cover.licenceLimit(nil), 500, 'unknown: the least')
  -- Points come back: 1 a day, 2 for every 100 km, never past 20.
  local day = cover.DAY_SECONDS
  local p, d, k = cover.recover(nil, nil, nil, 1000, 0)
  T.eq(p, 20, 'a new career has 20'); T.eq(d, 1000, 'counting from now'); T.eq(k, 0, 'no km')
  p, d = cover.recover(5, 0, 0, day * 3 + 50, 0)
  T.eq(p, 8, 'three days: three points'); T.eq(d, day * 3, 'the part day carries on')
  p, d, k = cover.recover(5, 0, 30, 10, 250)
  T.eq(p, 9, '280 km: two lots of 2'); T.check(math.abs(k - 80) < 1e-9, '80 km toward the next')
  p, d, k = cover.recover(19, 0, 0, day * 10, 500)
  T.eq(p, 20, 'never past 20'); T.eq(k, 0, 'and full, km don\'t wait')
  p = cover.recover(0, day * 5, 0, day, 0)
  T.eq(p, 0, 'a clock set back gives nothing')
end

-- On a job: crashes are counted, the job is kept, repairs are free and the cut comes off at delivery.
do
  local c, io, a, g = F.controller()
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  T.check(c:takeJob(F.offer(c, stClair, 'food')), 'a job')
  local pay = c.load.pay
  T.check(c:view().crashCover ~= nil, 'the Garage tab explains the cover'); T.eq(c:view().crashCover.percent, 10, '10% a crash')
  g.damage = 500; c:tick(0.1)
  T.eq(c:view().crashes, nil, 'a scrape is no crash')
  -- Damage that creeps up as a heavy truck settles under its load is no crash, however far it creeps (Hobo, 24 Dec).
  for _ = 1, 20 do g.damage = g.damage + 300; c:tick(1) end
  T.eq(c:view().crashes, nil, 'slow creep is no crash'); T.eq(c.load.crashes, nil, 'nothing counted')
  -- A hit spread over a few frames still counts.
  local from = g.damage
  for i = 1, 5 do g.damage = from + i * 220; c:tick(0.1) end
  T.eq(c.load.crashes, 1, 'a hit over half a second is a crash'); c.load.crashes = nil
  -- Start again from a mended truck for the rest.
  g.damage = 0; for _ = 1, 3 do c:tick(1) end
  c.owedDamage, c.insured, c.flash, c.resetCharges = 0, nil, nil, nil
  c.profile.progression.insurancePoints, c.load.claimedCrashes, c.load.repairedCrashes = 20, nil, nil
  g.damage = 1600; c:tick(0.1)
  T.eq(c.load.crashes, 1, 'a crash'); T.eq(c:view().flash.title, 'CRASH', 'told so')
  T.check(c:view().flash.text:find('1 point and ', 1, true), 'that a claim costs a point and part of the pay')
  T.eq(c:insurancePoints(), 20, 'the crash uses no point')
  T.eq(c:view().crashes.cut, cover.jobCut(pay, 1), 'the job card shows the cut')
  T.eq(c:view().insurance, nil, 'no claim to make'); T.eq(c:view().repairOwed, nil, 'no repair owed')
  -- Hits that keep coming straight after are the same crash (JAGUZZ1, 30 Dec: 18 crashes on one job).
  g.damage = 3000; c:tick(0.5); g.damage = 4500; c:tick(1)
  T.eq(c.load.crashes, 1, 'more hits within seconds are the same crash')
  for _ = 1, 6 do c:tick(1) end
  -- One big crash counts once.
  g.damage = 40000; c:tick(0.1); c:tick(0.1)
  T.eq(c.load.crashes, 2, 'a big crash is one crash')
  T.check(c.load ~= nil, 'the job is kept'); T.eq(c:view().insurance, nil, 'still no claim')
  -- A claim costs nothing but a point; paying in full is offered too.
  local balance = c:view().balance
  T.check(c:requestRepairQuote(), 'quoted'); T.eq(c.quote.cost, 0, 'free with insurance')
  T.check(c.quote.claim, 'a claim is on offer'); T.check(c.quote.full > 0, 'and the full price')
  T.eq(c:view().repairChoice.full, c.quote.full, 'the Repair drawer shows both')
  T.check(c:repairVehicle('insurance'), 'repaired'); T.eq(c:view().balance, balance, 'nothing charged')
  T.eq(c:insurancePoints(), 19, 'one point for both crashes')
  T.eq(c.load.claimedCrashes, 2, 'both claimed')
  c:vehicleSpawned(); g.damage = 0; c:tick(0.1); c:tick(0.6); c:tick(0.6)
  T.eq(c.load.crashes, 2, 'the repair is no crash')
  -- Stopped, a reset of a damaged truck is free: its crash was already counted, and nothing is owed.
  g.damage = 3000; c:tick(0.1); c:tick(0.6); c:tick(0.6)
  T.eq(c.load.crashes, 3, 'a third crash')
  T.check(c.odometer:stopped(), 'stopped')
  c:crashCoverReset(1); c:vehicleReset(1); g.damage = 0
  for _ = 1, 10 do c:tick(0.6) end
  T.eq(c.load.crashes, 3, 'the reset once stopped is free'); T.eq(c.owedDamage, 0, 'and owes nothing')
  T.eq(c:insurancePoints(), 18, 'the reset claimed by itself'); T.eq(c.load.claimedCrashes, 3, 'so the crash is claimed')
  T.check(not (c:view().flash and c:view().flash.title == 'REPAIR STILL OWED'), 'no repair warning')
  -- Other damage is not insured: a normal repair, paid. Small knocks that are no crash...
  for _ = 1, 4 do g.damage = g.damage + 300; c:tick(1) end
  local balance2 = c:view().balance
  T.check(c:requestRepairQuote(), 'quoted'); local price = c.quote.cost
  T.eq(price, c:repairPrice(1200, c:carValueOf(1)), 'the knocks are priced as a normal repair')
  -- ...are charged by a reset once stopped.
  for _ = 1, 3 do c:tick(0.6) end
  c:crashCoverReset(1); c:vehicleReset(1); g.damage = 0
  for _ = 1, 10 do c:tick(0.6) end
   T.eq(c:view().balance, balance2 - price, 'the reset charged the repair'); T.eq(c.load.crashes, 3, 'and is no crash')
  T.check(c:view().flash.title:find('REPAIRED', 1, true), 'told so')
  -- A tow's reset leaves them owed on the Garage tab instead.
  for _ = 1, 4 do g.damage = g.damage + 300; c:tick(1) end
  c.towedAt = c.clock; c:crashCoverReset(1); c:vehicleReset(1); g.damage = 0
  for _ = 1, 10 do c:tick(0.6) end
  T.check(c:view().repairOwed ~= nil, 'owed after a tow'); c.towedAt = nil
  balance2 = c:view().balance
  T.check(c:requestRepairQuote(), 'quoted'); local owedPrice = c.quote.cost; T.check(owedPrice > 0, 'at a price')
  T.check(c:repairVehicle(), 'paid'); T.eq(c:view().balance, balance2 - owedPrice, 'charged'); T.eq(c:view().repairOwed, nil, 'nothing owed now')
  c:vehicleSpawned(); for _ = 1, 3 do c:tick(0.6) end
  -- A fourth crash takes nothing more.
  g.damage = 2000; c:tick(0.1)
  T.eq(c.load.crashes, 4, 'counted'); T.check(not c:view().flash.text:find('of the pay', 1, true), 'but the cut is capped')
  -- Saved and reloaded, the crashes are still there.
  T.check(c:manualSave(), 'saved')
  local sa, sb = io.files[P.DIRECTORY .. 'save-a.json'], io.files[P.DIRECTORY .. 'save-b.json']
  local newest = (not sa or (sb and sb.generation > sa.generation)) and sb or sa
  T.eq(newest.load.crashes, 4, 'the save keeps them')
  -- Delivered: 30% off, and the message says so.
  local before = c:view().balance
  F.drive(c, a, stClair); T.check(c:deliver(), 'delivered')
  local net = pay - cover.jobCut(pay, 4)
  T.eq(c:view().balance, before + net, 'paid less 30%')
  T.check(c:view().flash.title:find(tostring(net):sub(1, 1), 1, true) ~= nil, 'the headline shows what was paid')
  T.check(c:view().flash.text:find('Insurance took', 1, true), 'the message says why')
end

-- A reset while moving is a crash; with no job on, a crash's repair costs at most the licence limit, paid by the
-- reset or repair that fixes it, and owed when short.
do
  local c, _, a, g = F.controller()
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  local limit = c:crashLimit()
  T.eq(limit, 500, 'the starter car is a Learner\'s: $500')
  T.eq(c:view().crashCover.limit, limit, 'the Garage tab shows the limit')
  T.eq(c:view().crashCover.points, 20, 'and 20 points')
  -- Moving, with damage on the truck: a crash, and the reset fixes it for its price, at most the limit.
  for _ = 1, 4 do g.damage = g.damage + 300; c:tick(1) end
  for _ = 1, 5 do a.pose = location.destination(a.pose, 0, 20); c:tick(1) end
  T.check(not c.odometer:stopped(), 'moving')
  local balance = c:view().balance
  c:crashCoverReset(1); c:vehicleReset(1)
  T.eq(c:view().balance, balance, 'nothing charged at the crash itself')
  T.eq(c:view().flash.title, 'RESET WHILE MOVING', 'told why')
  T.check(c:view().flash.text:find('insurance pays above $500', 1, true), 'told the limit')
  T.eq(c:insurancePoints(), 20, 'no point for the crash')
  g.damage = 0
  for _ = 1, 3 do c:tick(0.6) end
  local price = c:repairPrice(1200, c:carValueOf(1)) - require('earthFreight/pricing').REPAIR_CALLOUT_FEE
  T.check(price <= limit, 'a small crash, under the limit')
  T.eq(c:view().balance, balance - price, 'the reset charged the crash in full')
  T.eq(c:insurancePoints(), 20, 'no claim: it would save nothing')
  T.check(c:view().flash.title:find('CRASH REPAIRED', 1, true), 'told so')
  -- Stopped: a reset of a clean truck is free.
  for _ = 1, 10 do c:tick(0.6) end
  T.check(c.odometer:stopped(), 'stopped')
  balance = c:view().balance
  c:crashCoverReset(1); c:vehicleReset(1)
  for _ = 1, 3 do c:tick(0.6) end
  T.eq(c:view().balance, balance, 'a reset once stopped is free')
  -- A reset caused by the mod's own move (a tow, Recover rig) is not the player's.
  for _ = 1, 10 do c:tick(0.6) end
  for _ = 1, 5 do a.pose = location.destination(a.pose, 0, 20); c:tick(1) end
  c.towedAt = c.clock; balance = c:view().balance
  c:crashCoverReset(1); c:vehicleReset(1)
  T.eq(c:view().balance, balance, 'a tow is not a crash'); T.eq(c:insurancePoints(), 20, 'and uses no point'); c.towedAt = nil
  -- A big crash with no job: the repair costs the limit, not its price. Short of it, owed as insurance debt.
  for _ = 1, 10 do c:tick(0.6) end
  g.damage = 20000; c:tick(0.1)
  T.eq(c:insurancePoints(), 20, 'no point for the crash')
  for _ = 1, 8 do c:tick(1) end
  T.check(c:requestRepairQuote(), 'quoted'); T.eq(c.quote.cost, limit, 'with insurance the repair costs the limit')
  T.check(c.quote.full > limit, 'in full, much more')
  -- Paying in full needs the whole price: no debt.
  c.profile.progression.balance = 30
  T.check(c:requestRepairQuote(), 'quoted short')
  T.eq(c:repairVehicle('full'), false, 'not paid in full short of it'); T.eq(c:insurancePoints(), 20, 'no point used')
  T.check(c:repairVehicle('insurance'), 'a claim repairs even short of it')
  T.eq(c:view().balance, 0, 'took what there was'); T.eq(c:insuranceOwed(), limit - 30, 'the rest is owed')
  T.eq(c:insurancePoints(), 19, 'the claim used a point')
  T.check(c:view().insuranceDebt ~= nil, 'shown as insurance debt')
end

-- Insurance points: a claim uses one, however many crashes it repairs; paying in full uses none and takes nothing off
-- the job; with none left, crash damage is paid in full.
do
  local c, io, _, g = F.controller()
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  T.check(c:takeJob(F.offer(c, stClair, 'food')), 'a job')
  local pay = c.load.pay
  c.profile.progression.insurancePoints = 1
  g.damage = 1600; c:tick(0.1); g.damage = 3000; c:tick(0.5)
  T.eq(c.load.crashes, 1, 'a crash'); T.eq(c:insurancePoints(), 1, 'no point for it')
  T.check(c:view().flash.text:find('1 point left', 1, true), 'the flash says what is left')
  -- Paid in full: no point, the whole price, and the job loses nothing for it.
  T.check(c:requestRepairQuote(), 'quoted'); T.check(c.quote.claim, 'a claim on offer')
  local full, balance = c.quote.full, c:view().balance
  T.check(full > 0, 'the full price')
  T.check(c:repairVehicle('full'), 'paid in full'); c:vehicleSpawned(); g.damage = 0
  for _ = 1, 3 do c:tick(0.6) end
  T.eq(c:view().balance, balance - full, 'charged the full price'); T.eq(c:insurancePoints(), 1, 'the point kept')
  T.eq(c.load.repairedCrashes, 1, 'repaired'); T.eq(c.load.claimedCrashes or 0, 0, 'not claimed')
  T.eq(c:crashCut(), 0, 'nothing off the job for it')
  -- Two more crashes, one claim: one point.
  g.damage = 3000; c:tick(0.1); for _ = 1, 8 do c:tick(1) end
  g.damage = 6000; c:tick(0.1); for _ = 1, 8 do c:tick(1) end
  T.eq(c.load.crashes, 3, 'two more')
  T.eq(c:crashCut(), cover.jobCut(pay, 2), 'not yet repaired, they count as claimed')
  T.check(c:requestRepairQuote(), 'quoted'); T.eq(c.quote.cost, 0, 'free with insurance')
  T.check(c:repairVehicle(), 'repaired as quoted: a claim'); c:vehicleSpawned(); g.damage = 0
  for _ = 1, 3 do c:tick(0.6) end
  T.eq(c:insurancePoints(), 0, 'the last point, for both'); T.eq(c.load.claimedCrashes, 2, 'two claimed')
  -- None left: no claim on offer, and crash damage is full price.
  g.damage = 9000; c:tick(0.1)
  T.eq(c.load.crashes, 4, 'counted'); T.check(c:view().flash.text:find('No insurance points left', 1, true), 'told why')
  for _ = 1, 8 do c:tick(1) end
  T.check(c:requestRepairQuote(), 'quoted')
  T.check(not c.quote.claim, 'no claim on offer'); T.eq(c:view().repairChoice, nil, 'one Repair button')
  T.eq(c.quote.cost, c:repairPrice(c:vehicleDamage().damage, c:carValueOf(1)), 'the crash at its full price')
  T.eq(c:repairVehicle('insurance'), false, 'a claim is refused')
  -- Points are saved, and come back with km driven.
  T.check(c:manualSave(), 'saved')
  local sa, sb = io.files[P.DIRECTORY .. 'save-a.json'], io.files[P.DIRECTORY .. 'save-b.json']
  local newest = (not sa or (sb and sb.generation > sa.generation)) and sb or sa
  T.eq(newest.progression.insurancePoints, 0, 'the save keeps them')
  c:insurancePointsDrive(120)
  T.eq(c:insurancePoints(), 2, '100 km gives 2 back')
  T.check(math.abs(c.profile.progression.insurancePointsKm - 20) < 1e-6, '20 km toward the next')
  c.profile.progression.insurancePointsDay = c.now() - cover.DAY_SECONDS * 2 - 5
  T.eq(c:insurancePoints(), 4, 'two days give 2 more')
end

-- Abandoning a job charges what its repaired crashes would have taken off the pay, as well as the fee; short, it is
-- owed. A crash not yet repaired is not charged: its damage stays on the truck as a normal repair (Hobo's rule).
do
  local c, _, _, g = F.controller()
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  T.check(c:takeJob(F.offer(c, stClair, 'food')), 'a job')
  local pay = c.load.pay
  -- Two crashes, repaired for free.
  g.damage = 3000; c:tick(0.1); for _ = 1, 8 do c:tick(1) end
  g.damage = 6000; c:tick(0.1); for _ = 1, 8 do c:tick(1) end
  T.eq(c.load.crashes, 2, 'two crashes')
  T.check(c:requestRepairQuote(), 'quoted'); T.eq(c.quote.cost, 0, 'free on the job')
  T.check(c:repairVehicle(), 'repaired'); c:vehicleSpawned(); g.damage = 0
  for _ = 1, 3 do c:tick(0.6) end
  T.eq(c.load.repairedCrashes, 2, 'both count as repaired'); T.eq(c.load.claimedCrashes, 2, 'and claimed')
  -- A third, not repaired.
  g.damage = 4000; c:tick(0.1); for _ = 1, 8 do c:tick(1) end
  T.eq(c.load.crashes, 3, 'a third crash')
  T.check(c:requestRepairQuote(), 'quoted'); T.eq(c.quote.cost, 0, 'covered while the job is on')
  local cut = cover.jobCut(pay, 2)
  local balance = c:view().balance
  T.eq(c:abandonJob(), false, 'asks first')
  T.check(c.tradeFeedback:find(require('earthFreight/pricing').dollars(cut), 1, true), 'the warning names the repaired crashes\' cost')
  T.check(c.tradeFeedback:find('normal repair', 1, true), 'and says the rest becomes a normal repair')
  T.check(c:abandonJob(), 'abandoned')
  T.eq(c:view().balance, balance - cut - require('earthFreight/jobs').ABANDON_FEE, 'the two repaired crashes and the fee are charged')
  T.check(c:requestRepairQuote(), 'quoted after')
  T.eq(c.quote.cost, c:repairPrice(4000, c:carValueOf(1)), 'the third crash\'s damage is a normal repair now')
  -- Short of it: the crashes become insurance debt.
  c.quote = nil
  T.check(c:takeJob(F.offer(c, stClair, 'food')), 'another job')
  c.load.crashes, c.load.repairedCrashes, c.load.claimedCrashes = 3, 3, 3
  cut = cover.jobCut(c.load.pay, 3)
  c.profile.progression.balance = 50
  c:abandonJob(); T.check(c:abandonJob(), 'abandoned')
  T.eq(c:insuranceOwed(), cut - 50, 'what could not be paid is owed')
end

-- No points left: a reset charges the crash's damage in full, past the reset cap; the cap still holds for the rest.
do
  local c, _, _, g = F.controller()
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  c.profile.progression.insurancePoints = 0
  c.profile.progression.balance = 100000
  local value = c:carValueOf(1)
  g.damage = 9000; c:tick(0.1); for _ = 1, 8 do c:tick(1) end
  local full = c:repairPrice(9000, value) - require('earthFreight/pricing').REPAIR_CALLOUT_FEE
  T.check(full > cover.resetCap(c:carWorth()), 'dearer than the reset cap')
  local balance = c:view().balance
  c:crashCoverReset(1); c:vehicleReset(1); g.damage = 0
  for _ = 1, 10 do c:tick(0.6) end
  T.eq(balance - c:view().balance, full, 'the reset charged the uncovered crash in full')
  T.check(c:view().flash.text:find('no insurance points', 1, true), 'told why')
  -- Knocks that are no crash are still capped.
  for _ = 1, 11 do c:tick(60) end
  for _ = 1, 30 do g.damage = g.damage + 300; c:tick(1) end
  balance = c:view().balance
  c:crashCoverReset(1); c:vehicleReset(1); g.damage = 0
  for _ = 1, 10 do c:tick(0.6) end
  T.eq(balance - c:view().balance, cover.resetCap(c:carWorth()), 'other damage is capped as before')
end

-- A crash stays with the time it happened: an off-job crash still costs its limit when repaired on a job, and a job's
-- crash is still free when repaired after delivery.
do
  local c, _, a, g = F.controller()
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  g.damage = 20000; c:tick(0.1)
  for _ = 1, 8 do c:tick(1) end
  T.check(c:takeJob(F.offer(c, stClair, 'food')), 'a job after the crash')
  T.check(c:requestRepairQuote(), 'quoted'); T.eq(c.quote.cost, c:crashLimit(), 'the off-job crash still costs its limit')
  T.check(c:repairVehicle(), 'repaired'); c:vehicleSpawned(); g.damage = 0
  for _ = 1, 3 do c:tick(0.6) end
  g.damage = 20000; c:tick(0.1)
  T.eq(c.load.crashes, 1, 'a job crash')
  for _ = 1, 8 do c:tick(1) end
  F.drive(c, a, stClair); T.check(c:deliver(), 'delivered')
  T.check(c:requestRepairQuote(), 'quoted after delivery'); T.eq(c.quote.cost, 0, 'the job\'s crash is still free')
end

-- A crash needs an impact (JAGUZZ1, 30 Dec: 18 crashes, 30% of a $564,630 job, with no crash). Damage that jumps
-- while the truck's speed barely changes, as on hitching a trailer, is no crash; hitching settles the truck.
do
  local c, _, _, g = F.controller()
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  T.check(c:takeJob(F.offer(c, stClair, 'food')), 'a job')
  g.speed = 20; for _ = 1, 3 do c:tick(0.1) end
  -- Damage jumps at a steady speed, again and again: no crash.
  for _ = 1, 18 do g.damage = g.damage + 1500; c:tick(0.1); c:tick(1); c:tick(1) end
  T.eq(c.load.crashes, nil, 'damage with no impact is no crash')
  local damage = g.damage
  -- Hard braking is no impact either.
  for i = 1, 10 do g.speed = 20 - i * 0.6; g.damage = g.damage + 150; c:tick(0.1) end
  T.eq(c.load.crashes, nil, 'hard braking is no crash')
  for _ = 1, 3 do c:tick(1) end
  -- A real impact: the truck stops dead as the damage comes.
  g.speed = 20; c:tick(0.1); c:tick(0.1)
  g.speed = 2; g.damage = g.damage + 2500; c:tick(0.1)
  T.eq(c.load.crashes, 1, 'an impact with damage is a crash')
  -- The damage can come a moment after the impact.
  for _ = 1, 8 do c:tick(1) end
  g.speed = 15; c:tick(0.1); c:tick(0.1); g.speed = 9; c:tick(0.1)
  g.damage = g.damage + 2000; c:tick(0.3)
  T.eq(c.load.crashes, 2, 'damage just after an impact is a crash')
  T.check(damage > 0, 'the jumps were real damage')
  g.speed = nil
end

-- Hitching a trailer: the jolt is no crash, and the damage it gives is not billed.
do
  local c, _, _, g = F.controller({ settle = true })
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  for _ = 1, 8 do c:tick(1) end
  T.check(c:takeJob(F.offer(c, stClair, 'food')), 'a job')
  for _ = 1, 8 do c:tick(1) end
  g.speed = 0; c:tick(0.1)
  c.load.crashes = 2
  local before = c:vehicleDamage().damage
  c:couplerChanged(1, 777, true)
  g.speed = 3.5; c:tick(0.05); g.speed = 0; g.damage = g.damage + 3000; c:tick(0.05)
  for _ = 1, 10 do c:tick(1) end
  T.eq(c.load.crashes, 2, 'hitching is no crash')
  T.eq(c:vehicleDamage().damage, before, 'and its damage is not billed')
  -- Coming off the hitch settles nothing: a trailer torn off in a crash can't hide it.
  c:couplerChanged(1, 777, false)
  g.speed = 20; c:tick(0.1); c:tick(0.1); g.speed = 0; g.damage = g.damage + 4000; c:tick(0.1)
  T.eq(c.load.crashes, 3, 'a crash as the trailer comes off counts')
  g.speed = nil
end

-- Resets charge at most 10% of the truck's worth in 10 minutes, however many there are (tnmgaming's $227,234 debt).
do
  local c, _, _, g = F.controller()
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  local cap = cover.resetCap(c:carWorth())
  T.eq(cap, 2000, 'a $20,000 truck: $2,000')
  T.eq(cover.resetCap(nil), 100, 'worth unknown: the least')
  c.profile.progression.balance = 100000
  local function creepAndReset(points)
    for _ = 1, points / 300 do g.damage = g.damage + 300; c:tick(1) end
    for _ = 1, 3 do c:tick(0.6) end
    local before = c:view().balance
    c:crashCoverReset(1); c:vehicleReset(1); g.damage = 0
    for _ = 1, 10 do c:tick(0.6) end
    return before - c:view().balance
  end
  local full = c:repairPrice(9000, c:carValueOf(1))
  T.check(full > cap, 'the repair is dearer than the cap')
  T.eq(creepAndReset(9000), cap, 'the first reset charges the cap')
  T.check(c:view().flash.text:find('the rest is free', 1, true), 'told so')
  T.eq(creepAndReset(3000), 0, 'another reset straight after is free')
  T.eq(c.load and c.load.crashes or nil, nil, 'and no crash')
  for _ = 1, 11 do c:tick(60) end
  T.eq(creepAndReset(9000), cap, 'ten minutes on, a reset charges again')
  -- A small repair is charged in full, and counts towards the cap.
  for _ = 1, 11 do c:tick(60) end
  local small = c:repairPrice(1200, c:carValueOf(1))
  T.eq(creepAndReset(1200), small, 'a small repair in full')
  T.eq(creepAndReset(9000), cap - small, 'then only what is left of the cap')
  -- Owed after a tow: capped the same way.
  for _ = 1, 11 do c:tick(60) end
  for _ = 1, 30 do g.damage = g.damage + 300; c:tick(1) end
  c.towedAt = c.clock; c:crashCoverReset(1); c:vehicleReset(1); g.damage = 0
  for _ = 1, 10 do c:tick(0.6) end
  c.towedAt = nil
  T.check(c:repairPrice(c.owedDamage, c:carValueOf(1)) <= cap, 'owed after a tow is capped too')
end

-- Slow damage with no hit, as a big truck's frame flexes while reversing, is never billed (stickman, 30 Dec: a
-- $427,990 truck's repair went from $3,113 to $9,422 touching nothing, and came back after Repair).
do
  local c, _, _, g = F.controller()
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  g.speed = 1; c:tick(0.1)
  for _ = 1, 120 do g.damage = g.damage + 6; c:tick(0.1) end
  T.eq(g.damage, 720, 'the game reads 720 damage')
  T.eq(c:vehicleDamage().damage, 0, 'none of it is billed')
  T.check(not c:requestRepairQuote() or c.quote.cost <= 100, 'nothing to repair but the call-out')
  c.quote = nil
  -- A scrape is quick: a normal repair.
  for _ = 1, 4 do g.damage = g.damage + 150; c:tick(0.25) end
  for _ = 1, 3 do c:tick(1) end
  local scraped = c:vehicleDamage().damage
  T.check(scraped >= 400, 'a quick scrape is billed')
  -- Creep on top of it still isn't, once the scrape is over.
  for _ = 1, 50 do g.damage = g.damage + 6; c:tick(0.1) end
  T.eq(c:vehicleDamage().damage, scraped, 'creep after the scrape is not billed')
  -- After a reset the slate is clean: new damage shows in full.
  g.damage = 0; for _ = 1, 3 do c:tick(0.6) end
  g.damage = 600; c:tick(0.1)
  T.eq(c:vehicleDamage().damage, 600, 'after a reset, a hit counts in full')
  g.speed = nil
end

-- Saved, the uninsured repair stays owed with the car; an older save's unpaid repairs are written off once.
do
  local c, io, _, g = F.controller()
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  for _ = 1, 3 do g.damage = g.damage + 200; c:tick(1) end
  T.check(c:manualSave(), 'saved')
  local sa, sb = io.files[P.DIRECTORY .. 'save-a.json'], io.files[P.DIRECTORY .. 'save-b.json']
  local newest = (not sa or (sb and sb.generation > sa.generation)) and sb or sa
  T.eq(newest.vehicle.damage, 600, 'the knocks are saved'); T.eq(newest.progression.damageRules, cover.DAMAGE_RULES, 'under these rules')
  local r = F.controller({ io = io }); r:tick(0.1); r:tick(0.6); r:tick(0.6)
  T.eq(r.owedDamage, 600, 'still owed after a reload')
  newest.progression.damageRules = nil
  local old = F.controller({ io = io }); old:tick(0.1); old:tick(0.6); old:tick(0.6)
  T.eq(old.owedDamage, 0, 'an older save owes nothing')
end

-- Saved, crash damage not yet repaired stays with the car, so a reload doesn't mend it for nothing (MadMerick and
-- Hobo, 1 Jan): it can still be claimed, or paid in full.
do
  local c, io, _, g = F.controller()
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  g.damage = 20000; c:tick(0.1); for _ = 1, 8 do c:tick(1) end
  T.check(c:requestRepairQuote(), 'quoted'); local insured, full = c.quote.cost, c.quote.full
  T.eq(insured, c:crashLimit(), 'with insurance, the limit')
  T.check(c:manualSave(), 'saved')
  local sa, sb = io.files[P.DIRECTORY .. 'save-a.json'], io.files[P.DIRECTORY .. 'save-b.json']
  local newest = (not sa or (sb and sb.generation > sa.generation)) and sb or sa
  T.eq(newest.vehicle.damage, 20000, 'all the damage is saved'); T.check(newest.vehicle.claim and newest.vehicle.claim.own > 0, 'with its crash part')
  local r = F.controller({ io = io }); r:tick(0.1); r:tick(0.6); r:tick(0.6)
  T.eq(r:view().repairOwed, nil, 'not shown as owed: it can still be claimed')
  T.check(r:requestRepairQuote(), 'quoted after a reload')
  T.eq(r.quote.cost, insured, 'the claim costs the same'); T.eq(r.quote.full, full, 'and in full too')
  T.check(r:repairVehicle('insurance'), 'claimed'); T.eq(r:insurancePoints(), 19, 'for a point')
  T.eq(r.savedClaim, nil, 'nothing left of it')
  -- An odd claim in a save is dropped.
  T.eq(P.cleanClaim({ job = -5, own = 'x' }), nil, 'odd: dropped')
  T.eq(P.cleanClaim({ own = 300, limit = 500 }).limit, 500, 'kept')
end

-- A dangerous contract keeps its own rules: no crash cut, and repairs priced as before.
do
  local c, _, _, g = F.controller()
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  c.load = { good = 'food', units = 1, slots = 1, kg = 1, pay = 5000, from = stClair.id, drivenKm = 0,
    drop = location.copy(stClair), contract = 'test' }
  T.check(not c:repairCovered(), 'not covered')
  g.damage = 5000; c:tick(0.1)
  T.eq(c.load.crashes, nil, 'no crash counted'); T.eq(c:view().crashCover, nil, 'no cover shown')
  T.check(c:carRepairPrice(5000, 20000) > 0, 'repairs cost money')
  -- A failed part with next to no damage showing (a clutch) can still be repaired, for the call-out fee.
  g.damage = 0; for _ = 1, 3 do c:tick(1) end
  c.owedDamage = 0
  T.check(c:requestRepairQuote(), 'quoted with no damage'); T.eq(c.quote.cost, 100, 'the call-out fee')
  T.check(c:repairVehicle(), 'repaired')
  c.load = nil
end

T.done('crash cover')
