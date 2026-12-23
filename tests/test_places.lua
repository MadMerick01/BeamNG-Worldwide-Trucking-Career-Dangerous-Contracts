local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local places = require('earthFreight/places')
local goods = require('earthFreight/goods')
local config = require('earthFreight/config')
local location = require('earthFreight/location')
local contracts = require('earthFreight/contracts')

-- The generated list: the Sydney region around Penrith, about 3 km apart.
T.check(#places.list > 30, 'a useful number of places'); T.eq(places.list[1].id:sub(1, 2), 'gn', 'GeoNames ids')
local seen, names = {}, {}
for _, p in ipairs(places.list) do
  T.check(location.valid(p), p.name .. ' has valid coordinates')
  T.check(places.ARRIVAL_METRES[p.size] ~= nil, p.name .. ' has a known size')
  T.check(not seen[p.id], p.name .. ' id is unique'); seen[p.id] = true; names[p.name] = p
end
for _, name in ipairs({ 'Penrith', 'Katoomba', 'Lithgow', 'Richmond', 'Sydney', 'Parramatta' }) do
  T.check(names[name] ~= nil, name .. ' is in the list')
end
local closest = math.huge
for i, a in ipairs(places.list) do
  for j = i + 1, #places.list do closest = math.min(closest, location.distance(a, places.list[j])) end
end
T.check(closest >= 2980, 'places are at least 3 km apart (to the 11 m the tiles round to): ' .. math.floor(closest))

-- The start is Penrith.
local penrith = places.get(config.START_PLACE)
T.eq(penrith.name, config.START_TOWN, 'start place is Penrith')
T.eq(penrith.latitude, config.START.latitude, 'start coordinates are Penrith')

-- Lookups.
T.eq(places.at(penrith).id, penrith.id, 'at Penrith')
T.eq(places.at(location.destination(penrith, 0, 400)).id, penrith.id, 'inside the town circle')
T.eq(places.at(location.destination(penrith, 0, 3000)), nil, 'outside every circle')
local near = places.nearest(penrith, 6, penrith.id)
T.eq(#near, 6, 'six nearest'); T.check(near[1].metres <= near[6].metres, 'nearest first')
for _, n in ipairs(near) do T.check(n.place.id ~= penrith.id, 'the place itself left out') end
T.near(places.roadEstimate(penrith, near[1].place), near[1].metres * 1.3, 1e-6, 'road estimate is 1.3 times straight line')

-- Job pay: a good's pay per unit, for every unit the car takes, growing faster than distance.
local jobs = require('earthFreight/jobs')
local cargo = require('earthFreight/cargo')
local food, parts, bricks = goods.get('food'), goods.get('parts'), goods.get('bricks')
T.near(jobs.distanceFactor(5), 1, 1e-9, '5 km is the base')
T.near(jobs.distanceFactor(20), 6, 1e-9, '20 km pays six times 5 km')
T.check(jobs.distanceFactor(10) > 2 and jobs.distanceFactor(15) > 3 * jobs.distanceFactor(5), 'pay grows faster than distance')
T.near(jobs.distanceFactor(40), 6 * math.sqrt(2), 1e-9, 'and flattens past 20 km')
local starter = { slots = 20, kg = 1000 }
T.eq(cargo.fits(starter, parts), 20, 'the starter car takes 20 parts')
T.eq(cargo.fits(starter, food), 10, '10 food')
local units, slots, kg = cargo.fits(starter, bricks)
T.eq(units, 6, '6 bricks: the slots run out first'); T.eq(slots, 18, 'in 18 slots'); T.eq(kg, 765, 'weighing 765 kg')
T.eq(cargo.fits({ slots = 2, kg = 60 }, bricks), 0, 'no bricks in the boot')
T.near(jobs.basePay(parts, 20, 5), 1500 * 300 / 780, 1e-6, '20 slots of parts (300 kg) pay about $580 over 5 km')
-- The starter Burnside with 52 slots of boxes (3 L and an M: 1,330 kg).
local big = { slots = 52, kg = 3 * cargo.BOXES[2].kg + cargo.BOXES[3].kg }
T.eq(big.kg, 1330, 'L boxes take 400 kg and M 130 kg')
T.eq(cargo.fits(big, parts), 52, '52 parts'); T.eq(cargo.fits(big, bricks), 10, '10 bricks: the weight runs out first')
T.eq(jobs.PAY_PERCENT, 75, 'jobs pay 75% of the curve (a quarter less, MadMerick, 11 Nov)')
T.near(jobs.basePay(parts, 52, 5), 1500, 1e-6, '52 slots of parts (780 kg) pay $1,500 over 5 km')
T.near(jobs.basePay(bricks, 8, 5), 1861, 1, 'bricks (1,200 kg) about $1,860')
T.near(jobs.basePay(parts, 52, 20), 9000, 1e-6, 'parts $9,000 over 20 km')
-- Pay by weight: heavier loads pay more, but less a kg; lighter ones a straight share.
T.near(jobs.weightPay(30), 2000 * 30 / 780, 1e-6, 'a 30 kg boot load pays about $77')
T.eq(jobs.WEIGHT_POWER, 0.5, 'heavy loads pay by the square root of their weight (MadMerick, 12 Nov)')
T.near(jobs.weightPay(8000), 6405, 1, 'an 8,000 kg load about $6,400')
T.near(jobs.weightPay(16000), 9058, 1, 'a 16,000 kg load about $9,100: 4.5 times the Burnside, not 6.6')
T.near(jobs.weightPay(22400), 10718, 1, 'a 22,400 kg load about $10,700')
T.check(jobs.weightPay(12000) / 12000 < jobs.weightPay(780) / 780 / 2.5, 'the truck earns well under half as much a kg')
do
  local percent = jobs.PAY_PERCENT
  jobs.PAY_PERCENT = 120
  T.near(jobs.basePay(parts, 52, 5), 2400, 1e-6, 'the pay percentage scales every job')
  jobs.PAY_PERCENT = percent
end
do
  -- A shortage in a town that badly needs the good, on a jackpot job: still twice at most.
  local shortage, need = jobs.shortage, jobs.need
  jobs.shortage = function() return true, 60 end
  jobs.need = function() return jobs.MAX_NEED end
  local job = jobs.board(places.get(config.START_PLACE) or places.list[1], 0, {}, 5000)[1]
  job.jackpot = jobs.JACKPOT_MAX
  local q = jobs.quote(job, 10, {}, 5000)
  T.eq(q.factor, 2, 'bonuses no longer stack past twice')
  T.check(q.shortage and q.jackpot ~= nil, 'the shortage and jackpot still show')
  jobs.shortage, jobs.need = shortage, need
end
-- Fluids: litres in a tank, paid by their weight like any load.
local water, fuel = goods.get('water'), goods.get('fuel')
local tank = { slots = 20, kg = 1000, litres = 800, tankKg = 800 }
T.eq(cargo.fits(starter, water), 0, 'no fluid without a tank')
units, slots, kg = cargo.fits(tank, water)
T.eq(units, 80, '80 units of 10 L'); T.eq(slots, 800, 'filling 800 L'); T.eq(kg, 680, 'weighing 680 kg, 15% under a kg a litre')
units, slots, kg = cargo.fits(tank, fuel); T.eq(slots, 800, 'fuel fills the tank too'); T.eq(kg, 680, 'as heavy as water: 680 kg')
T.near(jobs.basePay(water, 80, 5), 1500 * (800 / 780) ^ 0.5, 1e-6, 'a full tank of water (800 kg) pays about $1,520 over 5 km')
T.near(jobs.basePay(fuel, 80, 5), 1500 * 600 / 780, 1e-6, 'fuel (600 kg) about $1,150')
-- Goods weigh 15% less than their pay weight, so a unit pays what it did.
T.eq(goods.WEIGHT_PERCENT, 85, 'goods are 15% lighter')
T.near(parts.kg, 12.75, 1e-9, 'a part weighs 12.75 kg'); T.eq(parts.payKg, 15, 'and pays as 15 kg')
T.near(bricks.kg, 127.5, 1e-9, 'a brick weighs 127.5 kg'); T.eq(bricks.payKg, 150, 'and pays as 150 kg')
T.check(goods.get('food').retired and not goods.ofKind('parcel')[3], 'food is no longer posted, but still known')
local fluidsSeen = {}
for _, n in ipairs(places.nearest(penrith, 40)) do fluidsSeen[jobs.fluid(n.place).id] = true end
T.check(fluidsSeen.water and fluidsSeen.fuel, 'some towns post water, others fuel')
T.eq(jobs.fluid(penrith).id, jobs.fluid(penrith).id, 'a town keeps its fluid')
-- Rough roads: half the region boost above 1, at most 2x.
T.near(jobs.roadBonusFor(1), 1, 1e-9, 'flat roads add nothing'); T.near(jobs.roadBonusFor(1.5), 1.5, 1e-9, 'the Blue Mountains pay their whole boost')
T.near(jobs.roadBonusFor(3), 3, 1e-9, 'Death Road triples'); T.near(jobs.roadBonusFor(5), 3, 1e-9, 'never more than 3x')

-- Town need: within 30% of the base, lowered by each delivery, recovering over the hours after.
do
  local differ = false
  for _, n in ipairs(near) do
    for _, good in ipairs(goods.carried()) do
      local need = jobs.need(n.place, good, {}, 0)
      T.check(need >= 0.7 - 1e-9 and need <= 1.3 + 1e-9, n.place.name .. ' needs ' .. good.id .. ' within 30%')
      if math.abs(need - jobs.need(penrith, food, {}, 0)) > 1e-6 then differ = true end
    end
  end
  T.check(differ, 'needs differ between towns')
  local town, needs, now = near[1].place, {}, 100000
  local first = jobs.need(town, food, needs, now)
  jobs.delivered(needs, town, food, now); local second = jobs.need(town, food, needs, now)
  jobs.delivered(needs, town, food, now); local third = jobs.need(town, food, needs, now)
  T.check(second < first and third < second, 'each delivery lowers the need')
  T.check(first - third >= 0.25 or third <= jobs.MIN_NEED + 1e-9, 'the third run pays clearly less')
  T.near(jobs.saturation(needs, town, food, now + 3600), jobs.saturation(needs, town, food, now) / 2, 1e-9, 'half recovers in an hour')
  T.eq(jobs.need(town, parts, needs, now), jobs.need(town, parts, {}, now), 'other goods are not touched')
  jobs.delivered(needs, town, parts, now + 86400)
  T.eq(needs[town.id .. ':food'], nil, 'recovered deliveries are cleared')
  T.eq(select(2, jobs.character({ id = 'x', size = 'city' })), 'parts', 'cities want parts')
end

-- Shortages: rare, fixed for their hour, and paying double.
do
  local count, total = 0, 0
  for hour = 0, 199 do
    for _, n in ipairs(near) do
      total = total + 1
      local short, left = jobs.shortage(n.place, food, hour * 3600 + 10)
      if short then
        count = count + 1
        T.eq(left, 3590, 'a shortage lasts to the end of its hour')
        T.eq(jobs.shortage(n.place, food, hour * 3600 + 3000), true, 'the whole hour')
      end
    end
  end
  T.check(count > 0 and count < total * 0.03, 'shortages are rare: ' .. count .. ' of ' .. total)
end

-- The board: ROUNDS jobs of each good within 20 km, spread over the distance bands, and LONG_HAULS
-- long hauls of 20 to 60 km, always one decent, the same until a job is done. Dangerous contracts
-- are off for now, so the board ends with the drop.
do
  T.eq(jobs.CONTRACTS, false, 'dangerous contracts are off for now')
  T.check(jobs.ROUNDS >= 3 and jobs.LONG_HAULS >= 3, 'boards are full: ' .. jobs.ROUNDS .. ' rounds, ' .. jobs.LONG_HAULS .. ' long hauls')
  local jackpots, jobsSeen, sweet = 0, 0, 0
  local perBand = { 0, 0, 0 }
  for _, n in ipairs(places.nearest(penrith, 20)) do
    for seed = 0, 9 do
      local board = jobs.board(n.place, seed, {}, 5000)
      for _, j in ipairs(board) do T.eq(j.contract, nil, n.place.name .. ' offers no dangerous contract') end
      -- The contract job still works, for when they come back.
      local contract = jobs.contractJob(n.place, seed)
      T.check(contract.contract ~= nil and contract.drop ~= nil and contract.to == n.place.id, 'a dangerous contract can still be made')
      local section = contracts.get(contract.contract)
      T.near(contract.drop.latitude, section.finish.latitude, 1e-12, 'delivered at the section finish')
      T.eq(jobs.quote(contract, 10, {}, 5000).pay, math.floor(jobs.basePay(goods.get(contract.good), 10, 5) * section.pay / 10 + 0.5) * 10, 'paid its multiple of a 5 km job')
      local drop = table.remove(board)
      T.check(drop.drop ~= nil and drop.to == n.place.id and drop.id:match('^drop_%l+_[%w_]+$') ~= nil, n.place.name .. ' ends its board with an off-road drop')
      local metres = location.distance(n.place, drop.drop)
      T.check(metres >= jobs.DROP_MIN - 1 and metres <= jobs.DROP_MAX + 1, 'the drop spot is 1.8 to 3.2 km out: ' .. math.floor(metres))
      T.near(drop.km, metres / 1000, 1e-9, 'its distance is the straight line')
      local longs = {}
      while board[#board] and board[#board].long do table.insert(longs, 1, table.remove(board)) end
      T.eq(#longs, jobs.LONG_HAULS, n.place.name .. ' posts its long hauls before the drop')
      local long = longs[1]
      local longTo = {}
      for _, l in ipairs(longs) do
        T.check(l.id:match('^long_') ~= nil, 'a long haul')
        T.check(l.good == 'parts' or l.good == 'bricks', 'of parts or bricks')
        T.check(l.km > jobs.LONG_HAUL[1] and l.km <= jobs.LONG_HAUL[2] and l.to ~= n.place.id, 'to a town 20 to 60 km away: ' .. l.km)
        T.check(not longTo[l.to], 'each long haul to a town of its own'); longTo[l.to] = true
      end
      T.eq(#board, 3 * jobs.ROUNDS, n.place.name .. ' posts ' .. jobs.ROUNDS .. ' rounds of town jobs')
      for r = 0, jobs.ROUNDS - 1 do
        T.eq(board[r * 3 + 1].good, 'parts', 'parts'); T.eq(board[r * 3 + 2].good, 'bricks', 'bricks')
        T.eq(board[r * 3 + 3].good, jobs.fluid(n.place).id, 'and the town fluid')
      end
      local towns = {}
      for _, j in ipairs(board) do
        T.check(not longTo[j.to], 'the long hauls go to towns of their own')
        for b, band in ipairs(jobs.BANDS) do if j.km > band[1] and j.km <= band[2] then perBand[b] = perBand[b] + 1 end end
        T.check(not towns[j.good .. j.to], 'a good goes to a town once'); towns[j.good .. j.to] = true
      end
      local plan = jobs.boardPlan(n.place, seed)
      for i = 1, 3 do
        local bands = {}
        for r = 0, jobs.ROUNDS - 1 do bands[plan[r * 3 + i].band] = true end
        T.check(bands[1] and bands[2] and bands[3], 'each good is offered in every distance band')
      end
      local ids, decent = { [drop.id] = true }, false
      for _, l in ipairs(longs) do
        T.check(not ids[l.id], 'each job once'); ids[l.id] = true
        if jobs.quote(l, 10, {}, 5000).factor >= 1 then decent = true end
      end
      for _, j in ipairs(board) do
        T.check(not ids[j.id], 'each job once'); ids[j.id] = true
        T.check(j.km <= jobs.MAX_KM + 1e-9 and j.to ~= n.place.id, 'jobs go to another town within 20 km')
        local q = jobs.quote(j, 10, {}, 5000)
        if q.factor >= 1 then decent = true end
        T.check(q.factor <= jobs.MAX_BONUS, 'need, shortage and jackpot together pay at most twice')
        if j.jackpot then
          jackpots = jackpots + 1
          T.check(j.jackpot >= 1.5 and j.jackpot <= 2, 'a jackpot pays 1.5x to 2x')
        end
        jobsSeen = jobsSeen + 1
      end
      T.check(decent, n.place.name .. ' has a decent job')
    end
  end
  T.check(jackpots > 0 and jackpots < jobsSeen * 0.12, 'about one job in 20 is a jackpot: ' .. jackpots .. ' of ' .. jobsSeen)
  local least, most = math.min(perBand[1], perBand[2], perBand[3]), math.max(perBand[1], perBand[2], perBand[3])
  T.check(least > most * 0.6, 'town jobs spread evenly over the distance bands: ' .. table.concat(perBand, ', '))
  local a, b = jobs.board(penrith, 3, {}, 5000), jobs.board(penrith, 3, {}, 5000)
  T.eq(a[1].id, b[1].id, 'a board stays the same')
  local changed = false
  for seed = 4, 8 do if jobs.board(penrith, seed, {}, 5000)[1].id ~= a[1].id then changed = true end end
  T.check(changed, 'and changes after a job')
  -- A job's pay: base times need, shortage and jackpot, times the road bonus, in tens of dollars.
  local j = a[1]
  local q = jobs.quote(j, 10, {}, 5000)
  T.eq(q.pay % 10, 0, 'whole tens of dollars')
  T.near(q.pay, jobs.basePay(goods.get(j.good), 10, j.km) * q.factor * q.road, 5, 'pay is the base times the bonuses')
  T.eq(jobs.quote(j, 0, {}, 5000).pay, 0, 'nothing for an empty car')
  local bigger = jobs.quote(j, 20, {}, 5000).pay
  T.check(bigger > q.pay * 1.3, 'a bigger car earns more')
end
-- The off-road drop: any good, fixed for a seed, paying like a 5 km job times the steep-ground bonus.
do
  local seen, bearings = {}, {}
  for seed = 0, 59 do
    local d = jobs.dropJob(penrith, seed)
    seen[d.good] = true
    bearings[math.floor(location.bearing(penrith, d.drop) / 90)] = true
    T.check(goods.get(d.good).kind == 'parcel', 'a good that can be carried')
  end
  T.check(seen.parts and seen.bricks and not seen.food and not seen.water, 'the drop carries parts or bricks')
  T.check(bearings[0] and bearings[1] and bearings[2] and bearings[3], 'the spot can be any way out of town')
  local a, b = jobs.dropJob(penrith, 7), jobs.dropJob(penrith, 7)
  T.eq(a.drop.latitude, b.drop.latitude, 'the same spot for the same board'); T.eq(a.id, b.id, 'and the same job')
  T.check(jobs.dropJob(penrith, 8).drop.latitude ~= a.drop.latitude, 'a new spot after a job')
  local good = goods.get(a.good)
  local q = jobs.quote(a, 6, {}, 5000)
  T.near(q.pay, jobs.basePay(good, 6, 5) * (a.jackpot or 1) * jobs.steepBonus(penrith), 5, 'pays like a 5 km job')
  T.eq(q.shortage, false, 'no shortages off road'); T.eq(q.need, 1, 'and no town need')
  T.eq(jobs.steepBonus({ id = 'x', boost = 1 }), 1, 'flat ground pays the base')
  T.eq(jobs.steepBonus({ id = 'x', boost = 1.5 }), 1.5, 'steep ground pays the whole region boost')
  T.eq(jobs.steepBonus({ id = 'x', boost = 3 }), 3, 'Death Road pays three times')
  T.eq(jobs.steepBonus({ id = 'x', boost = 5 }), 3, 'at most three times')
end
T.near(jobs.drivenNeeded(penrith, near[1].place), near[1].metres * 0.7, 1e-6, '70% of the straight line must be driven')
-- The Distance filter: every town job in the band picked, each to a different town where it can,
-- and the town closest to the band, marked outside, when no town is that far.
do
  local farthest = 0
  for name, band in pairs(jobs.FILTERS) do
    for _, n in ipairs(places.nearest(penrith, 10)) do
      local list = jobs.destinations(n.place, math.max(jobs.MAX_KM, band[2]))
      local count = 0
      for _, x in ipairs(list) do if x.km > band[1] and x.km <= band[2] then count = count + 1 end end
      for seed = 0, 4 do
        local board = jobs.board(n.place, seed, {}, 5000, name)
        local townJobs = 3 * jobs.ROUNDS + jobs.LONG_HAULS
        T.check(#board <= townJobs + 1 and #board - 1 >= math.min(townJobs, 3), 'the town jobs and the drop: ' .. #board)
        local towns = {}
        for i = 1, #board - 1 do
          local j = board[i]
          if count > 0 then
            T.check(j.km > band[1] and j.km <= band[2], n.place.name .. ' ' .. name .. ' job in its band: ' .. j.km)
            T.check(not j.outside, 'not marked outside')
            if name == 'long' then farthest = math.max(farthest, j.km) end
          else
            T.eq(j.outside, true, n.place.name .. ' ' .. name .. ' job outside its band is marked')
          end
          towns[j.to] = true
        end
        local distinct = 0
        for _ in pairs(towns) do distinct = distinct + 1 end
        T.check(distinct >= math.min(#board - 1, count > 0 and count or #list), n.place.name .. ' ' .. name .. ' jobs go to different towns: ' .. distinct)
      end
    end
  end
  T.eq(jobs.FILTERS.long[2], 300, 'Long reaches 300 km')
  T.check(farthest > 150, 'long runs go well past 20 km: ' .. farthest)
  local any, none = jobs.board(penrith, 3, {}, 5000), jobs.board(penrith, 3, {}, 5000, 'any')
  for i = 1, #any do T.eq(none[i].id, any[i].id, 'Any keeps the usual mix'); T.eq(any[i].outside, nil, 'never outside') end
  local far = jobs.board({ id = 'lonely', name = 'Lonely', latitude = penrith.latitude + 0.05, longitude = penrith.longitude, size = 'village' }, 0, {}, 5000)
  T.check(#far >= 3, 'a board away from the list still has jobs')
end
T.done('places and jobs')
