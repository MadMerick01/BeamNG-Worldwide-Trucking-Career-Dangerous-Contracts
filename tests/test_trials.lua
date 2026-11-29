local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local trials = require('earthFreight/trials')
local trialRuns = require('earthFreight/trialRuns')
local persistence = require('earthFreight/persistence')
local location = require('earthFreight/location')

-- ----- The week and the tracks ----------------------------------------------------------------------------------
-- 2026-11-29 13:00 UTC is Monday 30 November 00:00 in Sydney (summer time, UTC+11).
local MONDAY = 1795957200
T.eq(trials.sydneyOffset(MONDAY), 11 * 3600, 'Sydney is on summer time in November')
T.eq(trials.week(MONDAY).starts, MONDAY, 'the week starts at Monday midnight in Sydney')
T.eq(trials.week(MONDAY - 1).index, trials.week(MONDAY).index - 1, 'a second before is last week')
T.eq(trials.week(MONDAY).ends - MONDAY, 7 * 86400, 'and lasts seven days')
-- Winter: 2026-06-14 14:00 UTC is Monday 15 June 00:00 (UTC+10).
T.eq(trials.sydneyOffset(1781445600), 10 * 3600, 'winter time in June')
T.eq(trials.week(1781445600).starts, 1781445600, 'a winter week starts at Monday midnight too')
-- The week the clocks go forward (Sunday 4 October 2026) is an hour short.
local w = trials.week(1791158400) -- 2026-10-05 00:00 UTC
T.eq(w.ends - w.starts, 7 * 86400, 'the week after the change is a whole week')
local before = trials.week(w.starts - 1)
T.eq(before.ends - before.starts, 7 * 86400 - 3600, 'the week the clocks go forward is an hour short')

do
  local index = trials.week(MONDAY).index
  local last
  for i = index, index + 20 do
    local ids = trials.pick(i)
    T.eq(#ids, 3, 'three tracks a week')
    local circuit, seen = false, {}
    for _, id in ipairs(ids) do
      T.check(trials.BY_ID[id] ~= nil, 'a real track: ' .. id)
      T.check(not seen[id], 'no track twice in a week')
      seen[id] = true
      circuit = circuit or trials.BY_ID[id].type == 'circuit'
      if last then T.check(not last[id], 'none of last week\'s tracks: ' .. id) end
    end
    T.check(circuit, 'at least one circuit each week')
    last = seen
    T.eq(table.concat(trials.pick(i), ','), table.concat(ids, ','), 'the same week always gets the same tracks')
  end
end
T.eq(#trials.TRACKS, 6, 'the six tracks from Time Trials for BeamNG.Earth')
T.eq(trials.clock(192.4081), '3:12.408', 'times read as minutes, seconds and milliseconds')
T.eq(trials.clock(48.02), '48.020', 'under a minute, just seconds')

do
  local track = trials.BY_ID.turini
  local sections = trials.sections(track)
  T.eq(#sections, #track.checkpoints - 1, 'a sprint has a section to each checkpoint after the start')
  T.eq(#trials.sections(trials.BY_ID.bushey), #trials.BY_ID.bushey.checkpoints, 'a circuit goes back to the start too')
  local splits, total = {}, 0
  for i, m in ipairs(sections) do total = total + m / 30; splits[i] = total end
  T.check(trials.believable(track, total, splits), 'a run at 108 km/h is believed')
  local fast = {}
  for i, m in ipairs(sections) do fast[i] = (i == 1 and 0 or fast[i - 1]) + m / 200 end
  local ok, why = trials.believable(track, fast[#fast], fast)
  T.check(not ok and why == 'too_fast', 'one at 720 km/h is not')
  ok, why = trials.believable(track, total, { 1, 2 })
  T.check(not ok and why == 'splits', 'nor one with checkpoints missing')
  local medals = trials.medalTimes(track)
  T.eq(#medals, 3, 'gold, silver and bronze')
  T.check(medals[1].seconds < medals[2].seconds and medals[2].seconds < medals[3].seconds, 'gold is the fastest')
  T.eq(#trials.medalsFor(track, medals[1].seconds), 3, 'a gold time wins all three')
  T.eq(trials.medalsFor(track, medals[2].seconds + 1)[1].id, 'bronze', 'just slower than silver is bronze')
end

-- ----- A run in single player -------------------------------------------------------------------------------
local RACE = trials.RACE_CAR
local function game(options)
  options = options or {}
  local track = trials.BY_ID[options.track or 'turini']
  local start = track.checkpoints[1]
  local world = F.trialWorld(start.lat, start.lon)
  local c, io, a, g = F.controller({ aircraft = F.aircraft(), trialWorld = world, multiplayer = options.multiplayer })
  -- The race car's two configs: the same car, Road or Rally tyres.
  local tyreOf = { [trials.TYRES.road.config] = 'tire_sport', [trials.TYRES.rally.config] = 'tire_rally' }
  for file, tire in pairs(tyreOf) do g.configParts[file] = { body = 'etki_body', tire_F = tire } end
  g.carValues.etki = 69000
  function g:readConfig(path) if tyreOf[path] then return { model = 'etki', parts = { body = 'etki_body', tire_F = tyreOf[path] } } end end
  function g:stockParts(snap) return { body = 'etki_body', tire_F = tyreOf[snap.configFile] } end
  local tick = c.tick
  c.tick = function(self, dt)
    a.vehicle = { id = g.vehicleId, model = g.model }
    return tick(self, dt)
  end
  c.now = function() return MONDAY + 3600 end
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  c.profile.progression.balance = options.balance or 100000
  c:fuelReading(1, 30, 50)
  return c, a, g, io, world, track
end

-- Drives the car in a straight line from one route point to another at 40 m/s, 20 m a step.
local function lerp(p, q, f) return { lat = p.lat + (q.lat - p.lat) * f, lon = p.lon + (q.lon - p.lon) * f, alt = p.alt + (q.alt - p.alt) * f } end
local function driveTo(c, world, from, to)
  local d = location.distance({ latitude = from.lat, longitude = from.lon }, { latitude = to.lat, longitude = to.lon })
  local n = math.max(1, math.ceil(d / 20))
  for i = 1, n do
    world:at(lerp(from, to, i / n), 40)
    c.clock = c.clock + 0.5
    c:trialUpdate(0.5, 0.5 * (d / n) / 20)
  end
end
-- From standing in the start: Start, the countdown, and every checkpoint in turn (and a circuit back to the start).
local function race(c, world, track)
  world:at(track.checkpoints[1], 0)
  c:trialUpdate(0.1, 0.1)
  T.check(c:trialStart(), 'Start')
  for _ = 1, 10 do c.clock = c.clock + 0.5; c:trialUpdate(0.5, 0.5) end
  T.eq(c.trial.session.state, 'running', 'GO after the countdown')
  local cps = track.checkpoints
  for i = 2, #cps do driveTo(c, world, cps[i - 1], cps[i]) end
  if track.type == 'circuit' then driveTo(c, world, cps[#cps], cps[1]) end
end
-- From the Time Trials tab into the race car, at the start of a track.
local function toStart(c, a, g, world, track)
  T.check(c:raceTrack(track.id), 'Race')
  c:vehicleSpawned(); c:tick(0.1)
  T.eq(c.hire.stage, 'flying', 'in the race car')
  c:tick(0.1)
  T.eq(c.trial.stage, 'teleporting', 'off to the start')
  local cp = track.checkpoints[1]
  a.pose = { latitude = cp.lat, longitude = cp.lon }
  F.advance(c, 3)
  T.eq(c.trial.stage, 'ready', 'at the start')
end

do
  local c, a, g, io, world, track = game()
  local v = c:view().trials
  T.check(v ~= nil, 'the Time Trials tab')
  T.eq(#v.tracks, 3, 'three tracks this week')
  T.check(not v.car.owned and v.car.buyAllowed, 'the race car is for sale')
  T.eq(v.car.price, 69000, 'for the config\'s value')
  T.check(not v.tracks[1].raceAllowed and v.tracks[1].problem:find('Buy the race car', 1, true) ~= nil, 'no racing without it')
  T.check(not c:buyRaceCar(), 'the first press asks to confirm'); T.eq(c.profile.progression.balance, 100000, 'nothing paid yet')
  T.check(c:buyRaceCar(), 'bought'); T.eq(c.profile.progression.balance, 31000, 'for $69,000')
  T.check(c.profile.raceCar ~= nil, 'and kept with the career')
  local saved = c.store:load()
  T.check(saved and saved.raceCar ~= nil, 'saved straight away')
  T.check(not c:buyRaceCar(), 'not twice')
  -- A track not on this week can't be raced.
  local off
  for _, t in ipairs(trials.TRACKS) do
    local on = false
    for _, id in ipairs(c:trialWeek().tracks) do on = on or id == t.id end
    if not on then off = t.id end
  end
  T.check(not c:raceTrack(off), 'not a track from another week')
  local onWeek = c:trialWeek().tracks
  local id
  for _, t in ipairs(onWeek) do if trials.BY_ID[t].type == 'sprint' then id = t end end
  track = trials.BY_ID[id]
  world = F.trialWorld(track.checkpoints[1].lat, track.checkpoints[1].lon)
  c.trialWorld = world
  local writes = io.writes
  toStart(c, a, g, world, track)
  T.check(io.writes > writes, 'the game was saved before leaving the car')
  T.eq(g.spawns[#g.spawns].model, 'etki', 'the race car took the car\'s place')
  T.eq(a.teleports[#a.teleports].latitude, track.checkpoints[1].lat, 'teleported to the start for free')
  T.eq(c.profile.progression.balance, 31000, 'nothing charged for it')
  T.check(world.placed >= 1, 'set down on the start line')
  T.check(not c:view().saveAllowed, 'no Save in the race car')
  T.check(not c:goSightseeing(), 'no sightseeing from the race car')
  -- Damaged: Start waits for the free repair.
  g.damage = 5000
  world:at(track.checkpoints[1], 0); c:trialUpdate(0.1, 0.1)
  T.check(c:trialStartProblem():find('Repair for free', 1, true) ~= nil, 'a damaged car needs the free repair')
  T.check(c:trialRepair(), 'repaired'); T.eq(g.damage, 0, 'as new'); T.eq(c.profile.progression.balance, 31000, 'for free')
  race(c, world, track)
  local snap = c.trial.session:snapshot()
  T.eq(snap.state, 'finished', 'the run finished at the last checkpoint')
  local result = c.trial.result
  T.check(result ~= nil and result.time > 0, 'with a time')
  T.check(result.best and result.record, 'the week\'s best and the track\'s record')
  local medals = trials.medalsFor(track, result.time)
  T.check(#medals > 0, 'fast enough for a medal')
  local pay = 0
  for _, m in ipairs(medals) do pay = pay + m.pay end
  T.eq(c.profile.progression.balance, 31000 + pay, 'medals pay out')
  T.eq(c.profile.trials.best[id], result.time, 'kept as this week\'s best')
  -- The same medals don't pay again this week.
  T.eq(#c.profile.trials.splits[id], #track.checkpoints - 1, 'the record\'s checkpoint times are kept')
  T.eq(c.trial.result.first, true, 'the first time on a track says so')
  T.check(c:trialAgain(), 'Run again'); c:tick(0.1); F.advance(c, 3)
  race(c, world, track)
  T.eq(c.profile.progression.balance, 31000 + pay, 'medals pay once a week')
  T.check(c.trial.ref ~= nil, 'the second run is timed against the record')
  T.eq(type(c:view().trials.run.delta), 'number', 'with the gap to it at each checkpoint')
  T.check(math.abs(c:view().trials.run.delta) < 5, 'which is small for the same drive')
  T.eq(type(c.trial.result.delta), 'number', 'and at the finish')
  T.eq(c.trial.result.first, nil, 'and is not the first')
  local tv = c:view().trials
  local row
  for _, r in ipairs(tv.tracks) do if r.id == id then row = r end end
  T.check(row.here and row.best ~= nil, 'the tab shows your best')
  T.check(row.medals[#row.medals].won, 'and the medals won')
  -- Back to my car: the car and the career come back, and the times are saved.
  world:at(track.checkpoints[#track.checkpoints], 0)
  T.check(c:trialBack(), 'Back to my car'); F.advance(c, 1)
  a.pose = F.copy(F.PENRITH); F.advance(c, 5)
  T.eq(c.hire, nil, 'back in the pickup'); T.eq(c.trial, nil, 'the run is over')
  T.eq(g.model, 'pickup', 'the pickup came back')
  F.advance(c, 5)
  local s2 = c.store:load()
  T.check(s2 and s2.trials and s2.trials.best[id] ~= nil, 'the week\'s best was saved')
  T.check(s2.trials.medals[id] ~= nil, 'and the medals')
  T.eq(#s2.trials.splits[id], #track.checkpoints - 1, 'and the record\'s checkpoint times')
  T.eq(s2.raceCar.worth, 69000, 'the race car\'s worth goes in the save')
  -- A new week starts the best and medals again; the record stays.
  c.now = function() return MONDAY + 7 * 86400 + 60 end
  local t2 = trialRuns.weekly(c.profile, trials.week(c.now()).index)
  T.eq(next(t2.best), nil, 'a new week, no best yet'); T.check(t2.records[id] ~= nil, 'the record stays')
end

-- A circuit is one lap from a standing start; a reset costs the penalty.
do
  local c, a, g, io, world = game()
  c:buyRaceCar(); c:buyRaceCar()
  local id
  for _, t in ipairs(c:trialWeek().tracks) do if trials.BY_ID[t].type == 'circuit' then id = t end end
  local track = trials.BY_ID[id]
  world = F.trialWorld(track.checkpoints[1].lat, track.checkpoints[1].lon)
  c.trialWorld = world
  toStart(c, a, g, world, track)
  world:at(track.checkpoints[1], 0); c:trialUpdate(0.1, 0.1)
  c:trialStart(); for _ = 1, 10 do c.clock = c.clock + 0.5; c:trialUpdate(0.5, 0.5) end
  local cps = track.checkpoints
  driveTo(c, world, cps[1], cps[2])
  c:trialVehicleReset(1)
  T.eq(c.trial.resets, 1, 'a reset is counted')
  for i = 3, #cps do driveTo(c, world, cps[i - 1], cps[i]) end
  driveTo(c, world, cps[#cps], cps[1])
  T.eq(c.trial.session.state, 'finished', 'one lap and the circuit is done')
  T.check(c.trial.result and c.trial.result.time > 0, 'with the lap time')
  -- A teleport during a run cancels it.
  T.check(c:trialAgain(), 'again'); F.advance(c, 3)
  world:at(cps[1], 0); c:trialUpdate(0.1, 0.1)
  c:trialStart(); for _ = 1, 10 do c:trialUpdate(0.5, 0.5) end
  c:trialTeleported()
  T.eq(c.trial.session.state, 'cancelled', 'a teleport cancels the run')
  T.check(c:view().trials.run.feedback:find('teleported', 1, true) ~= nil, 'and says so')
  -- Restart during a run (off the road, say): the run stops and the car goes back to the start.
  T.check(c:trialAgain(), 'Run again after a cancel'); F.advance(c, 3)
  world:at(cps[1], 0); c:trialUpdate(3, 0.1); c:trialUpdate(0.1, 0.1)
  c:trialStart(); for _ = 1, 10 do c.clock = c.clock + 0.5; c:trialUpdate(0.5, 0.5) end
  driveTo(c, world, cps[1], cps[2])
  T.eq(c.trial.session.state, 'running', 'racing')
  T.check(c:view().trials.run.againAllowed, 'Restart can be pressed during a run')
  T.check(c:trialAgain(), 'Restart')
  T.check(c.trial.session.state ~= 'running', 'the run is stopped')
  T.eq(c.trial.stage, 'going', 'and the car goes back to the start')
  T.check(not c:view().trials.run.againAllowed, 'not again while it goes')
  F.advance(c, 3)
  world:at(cps[1], 0); c:trialUpdate(0.1, 0.1)
  T.check(c:trialStart(), 'and a new run starts')
end

-- Road or Rally tyres: picked before Race, or between runs in the race car, never during one.
do
  local c, a, g, io, world = game()
  T.eq(c:setRaceTyres('rally'), false, 'no tyres before owning the race car')
  c:buyRaceCar(); c:buyRaceCar()
  local v = c:view().trials.car
  T.eq(v.picture, '/vehicles/etki/earth_freight_racecar_rally.jpg', 'the race car\'s picture')
  T.eq(v.tyres, 'road', 'Road to start with'); T.eq(#v.tyreChoices, 2, 'Road or Rally'); T.eq(v.tyresAllowed, true, 'and can be changed')
  T.eq(c:setRaceTyres('snow'), false, 'only those two')
  T.eq(c:setRaceTyres('rally'), true, 'Rally picked')
  T.eq(c.profile.raceCar.tyres, 'rally', 'kept with the car')
  local id = c:trialWeek().tracks[1]
  local track = trials.BY_ID[id]
  world = F.trialWorld(track.checkpoints[1].lat, track.checkpoints[1].lon)
  c.trialWorld = world
  toStart(c, a, g, world, track)
  T.eq(g.spawns[#g.spawns].config.parts.tire_F, 'tire_rally', 'the race car comes out on rally tyres')
  T.eq(c:raceCarPartsOk(), true, 'which are its own parts')
  T.eq(c:view().trials.run.tyres, 'Rally', 'the run card says so')
  T.eq(c:view().trials.run.pickTyres, true, 'the race start screen asks for the tyres')
  T.eq(c:view().trials.run.id, id, 'for this track')
  T.eq(c:setRaceTyres('road'), true, 'Road, at the start')
  T.eq(c:view().trials.run.pickTyres, nil, 'and goes once they are picked')
  T.eq(g.fitted.tire_F, 'tire_sport', 'put on straight away')
  T.eq(c:raceCarPartsOk(), true, 'and still its own parts, so Start is allowed')
  T.check(c.trial.feedback:find('Road tyres on', 1, true), 'the card says so')
  world:at(track.checkpoints[1], 0); c:trialUpdate(0.1, 0.1)
  c:trialStart(); for _ = 1, 10 do c.clock = c.clock + 0.5; c:trialUpdate(0.5, 0.5) end
  T.eq(c.trial.tyres, 'road', 'the run is on Road tyres')
  T.eq(c:setRaceTyres('rally'), false, 'no change during a run')
  T.eq(c:view().trials.run.pickTyres, nil, 'no race start screen during a run')
  T.eq(c:view().trials.car.tyresAllowed, nil, 'and the buttons say so')
  T.eq(g.fitted.tire_F, 'tire_sport', 'the tyres stay')
end

-- The race start screen: picking the tyres already on closes it too, and Start without picking does as well.
do
  for _, how in ipairs({ 'same', 'start' }) do
    local c, a, g, io, world = game()
    c:buyRaceCar(); c:buyRaceCar()
    local track = trials.BY_ID[c:trialWeek().tracks[1]]
    world = F.trialWorld(track.checkpoints[1].lat, track.checkpoints[1].lon)
    c.trialWorld = world
    toStart(c, a, g, world, track)
    T.eq(c:view().trials.run.pickTyres, true, how .. ': asked at the start')
    if how == 'same' then
      local spawns = #g.spawns
      T.eq(c:setRaceTyres('road'), true, 'Road again'); T.eq(#g.spawns, spawns, 'nothing to change')
    else
      world:at(track.checkpoints[1], 0); c:trialUpdate(0.1, 0.1); T.check(c:trialStart(), 'Start')
      c:trialAbort(); c:trialUpdate(0.1, 0.1)
      T.eq(c:view().trials.run.state, 'approach', 'stopped, back at the start')
    end
    T.eq(c:view().trials.run.pickTyres, nil, how .. ': and the screen is gone')
  end
end

-- Back to the start sets the car down on the ground at the start, not at the height the car was at.
do
  local world = require('earthFreight/timeTrial/world')
  local asked
  local ground = function(x, y, top) asked = top; return 410.2 end
  T.eq(world.startHeight(ground, 0, 0, 380, 410), 410.7, 'a car that went down the hill goes back up to the road')
  T.eq(asked, 410 + world.NEAR, 'looking from just above the start, under any bridge or tree')
  T.eq(world.startHeight(ground, 0, 0, 470, 410), 410.7, 'and one up the hill comes down to it')
  local tries = {}
  local high = function(x, y, top) tries[#tries + 1] = top; if top > 450 then return 418 end end
  T.eq(world.startHeight(high, 0, 0, 470, 410), 418.5, 'the road a bit higher than BeamNG.Earth says: found from high up')
  T.eq(tries[2], 470 + world.ABOVE, 'above the car')
  T.eq(world.startHeight(function() return nil end, 0, 0, 380, 410), 410.5, 'no ground yet: the start\'s own height')
  T.eq(world.startHeight(nil, 0, 0, 380, nil), 380, 'nothing better: where the car is')
  T.eq(world.startHeight(ground, 0, 0, 0 / 0, 0 / 0), nil, 'and nonsense gives nothing')
end

-- The save keeps the race car's tuning and paint, and refuses nonsense.
do
  local base = F.save(3)
  base.raceCar = { model = 'moonhawk', vars = { ['$tirepressure_F'] = 30 }, paints = { { baseColor = { 1, 0, 0, 1 } } }, worth = 56000 }
  base.trials = { week = 2970, best = { turini = 300.5 }, medals = { turini = 2 }, records = { turini = 290 } }
  local clean = persistence.validate(base)
  T.check(clean ~= nil, 'a save with the race car and times loads')
  T.eq(clean.raceCar.vars['$tirepressure_F'], 30, 'with its tuning')
  base.raceCar.tyres = 'rally'
  T.eq(persistence.validate(base).raceCar.tyres, 'rally', 'and its tyres')
  base.raceCar.tyres = 'snow'
  T.eq(persistence.validate(base).raceCar.tyres, nil, 'tyres that don\'t exist are forgotten')
  base.raceCar.tyres = nil
  T.eq(clean.trials.medals.turini, 2, 'and the medals')
  base.trials.splits = { turini = { 50, 120.5, 290 }, pikes = { 10, 5 }, bushey = 'x' }
  clean = persistence.validate(base)
  T.eq(#clean.trials.splits.turini, 3, 'the record\'s checkpoint times')
  T.eq(clean.trials.splits.pikes, nil, 'times without a record, or going backwards, are dropped')
  T.eq(clean.trials.splits.bushey, nil, 'and nonsense'); base.trials.splits = nil
  base.trials.best = { ['../x'] = 1 }
  T.eq(persistence.validate(base), nil, 'a bad track id is refused')
  base.trials.best, base.trials.medals = {}, { turini = 7 }
  T.eq(persistence.validate(base), nil, 'and a medal that does not exist')
end

-- Online: the server's week, its board, and the run sent to it.
do
  local sent, body = {}, nil
  local MPC = require('earthFreight/multiplayer')
  local session = MPC.new({ io = F.io(), send = function(event) sent[#sent + 1] = { event, body } end,
    encode = function(t) body = t; return 'json' end, decode = function(t) return t end })
  session.state = 'server'
  local c, a, g, io, world = game()
  c.mp = session
  session.trialsRaw = { week = 2970, left = 3600, tracks = { 'bushey', 'turini', 'pikes' }, prizes = { 500000, 250000, 100000 },
    boards = { turini = { { name = 'Ann', time = 400.25 }, { name = 'Bob', time = 410 } } }, mine = { turini = 2 } }
  c:trialsReceived()
  T.eq(c:trialWeek().tracks[2], 'turini', 'the server\'s tracks')
  T.eq(c:trialWeek().ends, MONDAY + 3600 + 3600, 'and when its week ends')
  c:buyRaceCar(); c:buyRaceCar()
  local v = c:view().trials
  T.check(v.online, 'online')
  T.eq(v.prizes[1], 500000, 'the prizes')
  local row = v.tracks[2]
  T.eq(row.board[1].name, 'Ann', 'the board'); T.eq(row.place, 2, 'and your place')
  T.eq(row.medals, nil, 'no medals online')
  local track = trials.BY_ID.turini
  world = F.trialWorld(track.checkpoints[1].lat, track.checkpoints[1].lon)
  c.trialWorld = world
  toStart(c, a, g, world, track)
  local money = c.profile.progression.balance
  race(c, world, track)
  local function find(event) for _, e in ipairs(sent) do if e[1] == event then return e end end end
  local go, done = find('wwtcTrialGo'), find('wwtcTrialDone')
  T.check(go ~= nil and go[2].track == 'turini', 'GO is sent, for the track')
  sent = { go, done }
  T.check(done ~= nil, 'and the time'); T.eq(#sent[2][2].splits, #track.checkpoints - 1, 'with its splits')
  T.eq(sent[2][2].car, RACE.config, 'and the car'); T.check(sent[2][2].parts, 'with its own parts')
  T.eq(c.profile.progression.balance, money, 'no medal money online')
  c:trialAnswered({ track = 'turini', ok = true, place = 1 })
  T.eq(c.trial.result.place, 1, 'the server\'s place')
  c:trialAnswered({ track = 'turini', ok = false, why = 'too_fast' })
  T.check(c.trial.result.refused:find('faster', 1, true) ~= nil, 'or why it was not taken')
  T.eq(trialRuns.clean({ week = 1 }), nil, 'a message with no tracks is dropped')
  local odd = trialRuns.clean({ week = 2970, tracks = { 'nowhere', 'turini' }, boards = { turini = { { name = 'x', time = -1 } } } }, 0)
  T.eq(#odd.tracks, 1, 'unknown tracks are dropped'); T.eq(#odd.boards.turini, 0, 'and impossible times')
end

-- Tracks players make: checked, sent to the server, raced for review on Player tracks and rated, and when the admin
-- puts one in the weekly pick, sent by the server with the week and raced like the built-in ones.
do
  local function line(n, step, lat0)
    local cps = {}
    for i = 1, n do cps[i] = { lat = (lat0 or 44) + (i - 1) * step, lon = 7.4, alt = 100, heading = 0, width = 12 } end
    return cps
  end
  local made, why = trials.checkTrack({ id = 'c1', name = '  Col de "Test"  ', type = 'sprint', checkpoints = line(4, 0.005) })
  T.check(made ~= nil, 'a made track checks out')
  T.eq(made.name, 'Col de Test', 'its name is tidied')
  T.check(made.length > 1600 and made.length < 1700, 'its length is the straight lines between checkpoints')
  made, why = trials.checkTrack({ id = 'c1', name = 'Short', type = 'sprint', checkpoints = line(3, 0.001) })
  T.check(made == nil and why:find('short', 1, true), 'a track under 1 km is refused')
  made, why = trials.checkTrack({ id = 'c1', name = 'Loop', type = 'circuit', checkpoints = line(2, 0.01) })
  T.check(made == nil and why:find('circuit', 1, true), 'a circuit needs three checkpoints')
  made, why = trials.checkTrack({ id = 'c1', name = 'Close', type = 'sprint', checkpoints = { line(1, 0)[1], line(1, 0, 44.0001)[1], line(1, 0, 44.02)[1] } })
  T.check(made == nil and why:find('too close', 1, true), 'checkpoints on top of each other are refused')
  local bad = line(3, 0.005); bad[2].width = 500
  T.eq(trials.checkTrack({ id = 'c1', name = 'Wide', type = 'sprint', checkpoints = bad }), nil, 'and a checkpoint too wide')
  T.eq(trials.register({ { id = 'turini', name = 'Fake', type = 'sprint', checkpoints = line(4, 0.005) } }), 0, 'a built-in track is never replaced')
  T.eq(trials.BY_ID.turini.made, nil, 'turini is still the real one')

  -- Online, any player makes one, and the next week's message brings it.
  local sent, body = {}, nil
  local MPC = require('earthFreight/multiplayer')
  local session = MPC.new({ io = F.io(), send = function(event) sent[#sent + 1] = { event, body } end,
    encode = function(t) body = t; return 'json' end, decode = function(t) return t end })
  local c, a, g, io, world = game()
  T.eq(c:view().trials.maker, nil, 'no track maker in single player')
  T.eq(c:view().trials.community, nil, 'and no Player tracks')
  c:makerAdd()
  T.eq(c.maker.points[1], nil, 'and no checkpoints')
  session.state = 'server'
  c.mp = session
  session.trialsRaw = { week = 2970, left = 3600, tracks = { 'bushey', 'turini', 'pikes' } }
  c:trialsReceived()
  local v = c:view().trials.maker
  T.check(v ~= nil and v.count == 0, 'every player online has the track maker')
  T.eq(c:view().trials.community.waiting, true, 'Player tracks wait for the server')
  T.check(not v.sendAllowed, 'nothing to send yet')
  c.trialWorld.poseNow = nil
  T.eq(c:makerAdd(), false, 'no position from BeamNG.Earth, no checkpoint')
  local pts = line(4, 0.005)
  c.trialWorld.poseNow = { lat = pts[1].lat, lon = pts[1].lon, alt = 100.123, heading = 371.25 }
  T.eq(c:makerAdd(), true, 'the start is added at the car')
  T.eq(c.maker.points[1].heading, 11.3, 'facing the way the car does')
  T.eq(c:makerAdd(), false, 'not twice in the same spot')
  for i = 2, 4 do c.trialWorld.poseNow = { lat = pts[i].lat, lon = pts[i].lon, alt = 100, heading = 0 }; c:makerAdd() end
  T.eq(c:view().trials.maker.count, 4, 'four checkpoints')
  T.check(c:view().trials.maker.km > 1.6, 'with the length so far')
  c:makerUndo(); T.eq(#c.maker.points, 3, 'Undo removes the last')
  c:makerClear(); T.eq(#c.maker.points, 3, 'Start over asks first')
  c.maker.clearArmed = nil
  c.trialWorld.poseNow = { lat = pts[4].lat, lon = pts[4].lon, alt = 100, heading = 0 }; c:makerAdd()
  T.check(not c:view().trials.maker.sendAllowed, 'no name, no sending')
  c:makerSet('Admin Hill <b>', false, 20)
  T.eq(c.maker.name, 'Admin Hill b', 'the name is tidied')
  T.eq(c.maker.width, 20, 'the width for new checkpoints')
  T.check(c:view().trials.maker.sendAllowed, 'ready to send')
  T.eq(c:makerSend(), true, 'sent')
  local add = sent[#sent]
  T.eq(add[1], 'wwtcTrackAdd', 'as a new track')
  T.eq(add[2].name, 'Admin Hill b', 'its name'); T.eq(#add[2].checkpoints, 4, 'with its checkpoints')
  T.eq(add[2].type, 'sprint', 'and its type')
  T.check(not c:view().trials.maker.sendAllowed, 'not twice while waiting')
  c:multiplayerEvent('wwtcTrackAdded', { ok = false, why = 'A track has that name already.' })
  T.check(c.maker.feedback:find('name already', 1, true) ~= nil, 'the server\'s reason when it refuses')
  T.eq(#c.maker.points, 4, 'and the checkpoints are kept')
  c:makerSend()
  c:multiplayerEvent('wwtcTrackAdded', { ok = true, id = 'c1', name = 'Admin Hill b' })
  T.eq(#c.maker.points, 0, 'saved on the server: the maker starts again')
  T.check(c.maker.feedback:find('Player tracks', 1, true) ~= nil, 'and says where it is')
  c:multiplayerEvent('wwtcCommunity', { tracks = {}, left = 0, perWeek = 2 })
  T.eq(c:view().trials.maker.left, 0, 'none left to send this week')
  c.maker.points = line(4, 0.005); c.maker.name = 'Third'
  T.check(c:view().trials.maker.sendProblem:find('sent 2 tracks this week', 1, true) ~= nil, 'and the maker says so')
  T.eq(c:makerSend(), false, 'and does not send')
  c.maker.points, c.maker.name = {}, ''

  -- The next week brings it, with its checkpoints, and it can be raced.
  local def = { id = 'c1', name = 'Admin Hill', type = 'sprint', checkpoints = line(4, 0.005) }
  session.trialsRaw = { week = 2971, left = 3600, tracks = { 'c1', 'turini', 'bushey' }, defs = { def },
    lastWeek = { { track = 'c0', winners = { { name = 'Ann', time = 99, prize = 500000 } } } }, names = { c0 = 'Old Made Track' } }
  c:trialsReceived()
  v = c:view().trials
  T.eq(v.tracks[1].name, 'Admin Hill', 'the made track is on the tab')
  T.eq(v.lastWeek[1].name, 'Old Made Track', 'last week\'s made track keeps its name')
  c:buyRaceCar(); c:buyRaceCar()
  local track = trials.BY_ID.c1
  world = F.trialWorld(track.checkpoints[1].lat, track.checkpoints[1].lon)
  c.trialWorld = world
  toStart(c, a, g, world, track)
  race(c, world, track)
  local done
  for _, e in ipairs(sent) do if e[1] == 'wwtcTrialDone' then done = e end end
  T.check(done ~= nil and done[2].track == 'c1', 'a run on the made track is sent like any other')
  T.eq(#done[2].splits, 3, 'with a split at each checkpoint')
  T.eq(done[2].review, nil, 'a prize run, not a review run')

  -- Player tracks: the server's list, a review run on one (its checkpoints fetched first) and stars after.
  local cps5 = line(4, 0.005, 44.1)
  c:multiplayerEvent('wwtcCommunity', { left = 1, perWeek = 2, tracks = {
    { id = 'c5', name = 'Sam Run', type = 'sprint', length = 1667, by = 'Sam', stars = 4.25, votes = 3,
      top = { { name = 'Ann', time = 70.5 }, { name = 'Bob', time = -3 } } },
    { id = 'c1', name = 'Admin Hill', type = 'sprint', length = 1667, by = 'You', yours = true, pick = true },
    { id = 'turini', name = 'Not a player track', length = 1000 }, 'junk' } })
  v = c:view().trials.community
  T.eq(#v.tracks, 2, 'only player tracks are listed')
  T.eq(v.tracks[1].by, 'Sam', 'who made it'); T.eq(v.tracks[1].stars, 4.3, 'its stars'); T.eq(v.tracks[1].votes, 3, 'and votes')
  T.eq(#v.tracks[1].top, 1, 'its best times, without impossible ones'); T.eq(v.tracks[1].km, 1.7, 'and its length')
  T.eq(v.tracks[2].pick, true, 'in the weekly pick'); T.eq(v.tracks[2].yours, true, 'and yours')
  T.eq(v.left, 1, 'one more to send this week')
  T.check(v.tracks[1].raceAllowed, 'it can be raced')
  T.eq(c:rateTrack('c5', 5), false, 'no stars before finishing a run on it')
  sent = {}
  T.eq(c:reviewTrack('c5'), true, 'Race on Player tracks')
  T.eq(sent[1][1], 'wwtcTrackGet', 'asks the server for its checkpoints'); T.eq(sent[1][2].id, 'c5', 'for that track')
  T.check(not c:view().trials.community.tracks[1].raceAllowed, 'and waits for them')
  c:multiplayerEvent('wwtcTrackDef', { id = 'c5', def = { id = 'c5', name = 'Sam Run', type = 'sprint', checkpoints = cps5 } })
  T.eq(c.trial.track, 'c5', 'then races it'); T.eq(c.trial.review, true, 'as a review run')
  track = trials.BY_ID.c5
  c.clock = c.clock + 0.1; c:tick(0.1)
  a.pose = { latitude = cps5[1].lat, longitude = cps5[1].lon }
  world:at(cps5[1], 0)
  F.advance(c, 3)
  T.eq(c.trial.stage, 'ready', 'at its start')
  T.eq(c:view().trials.run.review, true, 'the run says it is a review run')
  local before = c.profile.trials.records.c5
  sent = {}
  race(c, world, track)
  local go2, done2
  for _, e in ipairs(sent) do if e[1] == 'wwtcTrialGo' then go2 = e elseif e[1] == 'wwtcTrialDone' then done2 = e end end
  T.check(go2 and go2[2].review == true and go2[2].week == nil, 'GO says it is a review run')
  T.check(done2 and done2[2].review == true and done2[2].track == 'c5', 'and so does the time')
  T.eq(c.trial.result.review, true, 'the result is a review run')
  T.check(c.trial.result.note:find('no prize', 1, true) ~= nil, 'with no prize')
  T.eq(c.profile.trials.records.c5, before, 'and nothing kept in the save')
  c:multiplayerEvent('wwtcTrialResult', { track = 'c5', ok = true, place = 1, review = true })
  T.eq(c.trial.result.place, 1, 'its place on the review times')
  c:multiplayerEvent('wwtcCommunity', { left = 1, perWeek = 2, tracks = {
    { id = 'c5', name = 'Sam Run', type = 'sprint', length = 1667, by = 'Sam', canRate = true, best = 50 } } })
  sent = {}
  T.eq(c:rateTrack('c5', 9), false, 'stars go from 1 to 5')
  T.eq(c:rateTrack('c5', 4), true, 'four stars')
  T.eq(sent[1][1], 'wwtcTrackRate', 'sent to the server'); T.eq(sent[1][2].stars, 4, 'with the stars')
  T.eq(c:view().trials.community.tracks[1].rated, 4, 'and shown at once')
  T.eq(c:reviewTrack('nowhere'), false, 'a track not on Player tracks can\'t be raced for review')

  -- The admin card: only for admins, with what the server sent, and each change sent to it.
  local cardMsg = { perWeek = 3, tracks = {
    { id = 'pikes', name = 'Pikes Peak', type = 'sprint', length = 19000, nextWeek = true, now = true, on = true },
    { id = 'c5', name = 'Sam Run', type = 'sprint', length = 1667, by = 'Sam', made = true, stars = 4.5, votes = 2, raced = 3 },
    { id = 'bosch', name = 'Bosch Ring', type = 'circuit', length = 5000, nextWeek = true },
    { id = 'BAD id', name = 'x', length = 100 } },
    next = { week = 2972, tracks = { 'pikes', 'bosch', 'c5' }, auto = { 'pikes', 'bosch', 'turini' }, chosen = true } }
  c:multiplayerEvent('wwtcTrialAdmin', cardMsg)
  T.eq(c:view().trials.admin, nil, 'no admin card for players who are not admins')
  T.eq(c:trialPool('add', 'c5'), false, 'and no changes')
  session.admin = { targets = {} }
  local card = c:view().trials.admin
  T.eq(#card.tracks, 3, 'every track, without broken ones'); T.eq(card.pool, 2, 'two in the pick')
  T.eq(card.tracks[2].by, 'Sam', 'who made it'); T.eq(card.tracks[2].raced, 3, 'and how many raced it')
  T.eq(card.next.tracks[3].name, 'Sam Run', 'next week\'s tracks by name'); T.eq(card.next.chosen, true, 'picked by hand')
  T.eq(card.next.auto[3].name, trials.BY_ID.turini.name, 'and the random pick')
  sent = {}
  T.eq(c:trialPool('add', 'c5'), true, 'Put in')
  T.eq(sent[1][1], 'wwtcTrialAdminDo', 'sent to the server'); T.eq(sent[1][2].action, 'add', 'to add'); T.eq(sent[1][2].id, 'c5', 'c5')
  T.eq(c:view().trials.admin.sending, true, 'waiting for the answer')
  cardMsg.feedback = 'Sam Run is in the weekly prize pick from next week.'
  cardMsg.tracks[2].nextWeek = true
  c:multiplayerEvent('wwtcTrialAdmin', cardMsg)
  T.eq(c:view().trials.admin.feedback, cardMsg.feedback, 'the server\'s answer')
  T.eq(c:view().trials.admin.sending, nil, 'no longer waiting')
  sent = {}
  T.eq(c:trialPool('delete', 'pikes'), false, 'built-in tracks can\'t be deleted')
  T.eq(c:trialPool('delete', 'c5'), false, 'Delete asks first')
  T.eq(c:view().trials.admin.tracks[2].deleteArmed, true, 'and shows Confirm')
  T.eq(c:trialPool('delete', 'c5'), true, 'Confirm deletes'); T.eq(sent[1][2].action, 'delete', 'sent')
  T.eq(c:trialNext({ 'pikes', 'bosch' }), false, 'next week needs three tracks')
  T.eq(c:trialNext({ 'pikes', 'bosch', 'bosch' }), false, 'three different ones')
  T.eq(c:trialNext({ 'pikes', 'bosch', 'nowhere' }), false, 'on the card')
  T.eq(c:trialNext({ 'c5', 'pikes', 'bosch' }), true, 'Set next week')
  T.eq(sent[#sent][2].action, 'next', 'sent'); T.eq(table.concat(sent[#sent][2].tracks, ','), 'c5,pikes,bosch', 'with the tracks')
  T.eq(c:trialPool('auto'), true, 'Use the random pick'); T.eq(sent[#sent][2].action, 'auto', 'sent')
  T.eq(c:trialPool('nuke', 'c5'), false, 'nothing else')
end

T.done('time trials')
