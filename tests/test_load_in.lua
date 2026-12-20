-- Loading in (MadMerick, 19 Dec: "its sort of a clunky load in"): the loading curtain over BeamNG.Earth's level as it
-- loads, and a returning player joining a server getting their own car straight away instead of the starter car first.
local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local Core = require('earthFreight/core')

-- A career saved in its own car, at Penrith: the save files, the car's model and the name it was saved with.
local function savedCareer()
  local c, io, a, g = F.controller()
  g.starter = { engine = 'burnside_engine_i6' }
  c:tick(0.1); c:vehicleSpawned(); c:tick(0.6); c:tick(0.6)
  T.check(c:manualSave(), 'a career saved in its car')
  return io, g.model
end

-- Online, a player who joined with no car gets the saved car put down, not the starter car, and keeps it on arriving.
do
  local io, model = savedCareer()
  local c, _, a, g = F.controller({ io = io })
  T.eq(c.mode, 'resume', 'loading a save')
  a.valid, a.reason = false, 'vehicle_required'
  -- The server is answering (spawnFirstCar only runs online, once the career is in).
  c.mp = { ready = function() return true end }
  c:spawnFirstCar({ reason = 'vehicle_required' }, Core.FIRST_CAR_SECONDS + 1)
  T.eq(#g.firsts, 1, 'one car put down')
  T.eq(g.firsts[1].model, model, 'the saved car, not the starter car')
  T.check(type(g.firsts[1].config) == 'table', 'with its saved parts')
  c.mp = nil
  -- The car is there, at the save.
  a.valid, a.reason = true, nil
  a.vehicle = { id = 1, model = model }
  c:tick(0.1)
  T.check(c:view().arrived, 'back at the save')
  T.eq(#g.spawns, 0, 'the saved car is not spawned a second time')
  c:tick(0.6); c:tick(0.6)
  T.eq(c.ownedParts and c.ownedParts.model, model, 'it is the player\'s car')
  T.eq(c.ourRespawn, nil, 'and the mod is not waiting for a spawn')
  T.check(c:manualSave(), 'saving works')
end

-- A new career online still gets the starter car.
do
  local c, _, a, g = F.controller()
  a.valid, a.reason = false, 'vehicle_required'
  c.mp = { ready = function() return true end }
  c:spawnFirstCar({ reason = 'vehicle_required' }, Core.FIRST_CAR_SECONDS + 1)
  T.eq(g.firsts[1].model, Core.STARTER_MODEL, 'the starter car')
  T.eq(g.firsts[1].config, Core.STARTER_CONFIG, 'in its starter config')
  T.eq(c.firstCarSaved, nil, 'not taken for a saved car')
end

-- The curtain: says what is happening, lifts once the car is in place and the game has stopped freezing.
do
  local c, _, a, g = F.controller()
  g.starter = { engine = 'burnside_engine_i6' }
  T.eq(c:view().loadIn, nil, 'no curtain unless a level is loading')
  c:startLoadIn(); c:mount(true)
  a.valid, a.reason = false, 'vehicle_required'
  c:tick(0.1)
  T.eq(c:view().loadIn.text, 'Bringing out your car', 'no car yet')
  a.valid, a.reason = true, nil
  c:tick(0.1)
  T.check(c:view().arrived, 'at the start')
  T.eq(c:view().loadIn.text, 'Bringing out your car', 'while the starter car spawns')
  c:vehicleSpawned(); c:tick(0.1); c:tick(0.1)
  T.eq(c:view().loadIn.text, 'Ready', 'ready')
  T.check(c:view().loadIn ~= nil, 'still up while the game may be freezing')
  F.advance(c, Core.LOAD_IN_CALM_SECONDS - 0.5)
  c:tick(Core.LOAD_IN_HITCH_SECONDS + 0.1)
  F.advance(c, Core.LOAD_IN_CALM_SECONDS - 0.5)
  T.check(c:view().loadIn ~= nil, 'a freeze starts the wait again')
  F.advance(c, 1)
  T.eq(c:view().loadIn, nil, 'lifted once calm')
  F.advance(c, 60)
  T.eq(c:view().loadIn, nil, 'and stays down')
end

-- It never waits forever, and Show the game lifts it straight away.
do
  local c, _, a = F.controller()
  c:startLoadIn(); c:mount(true)
  a.valid, a.reason = false, 'earth_starting'
  c:tick(0.1)
  T.eq(c:view().loadIn.text, 'Loading the world', 'Earth still loading')
  F.advance(c, Core.LOAD_IN_MAX_SECONDS - 1)
  T.check(c:view().loadIn ~= nil, 'up while Earth loads')
  F.advance(c, 2)
  T.eq(c:view().loadIn, nil, 'lifted after the longest wait')
  c:startLoadIn(); c:tick(0.1)
  T.check(c:skipLoadIn(), 'Show the game'); T.eq(c:view().loadIn, nil, 'lifted at once')
end

-- Online the HUD can come up long after the car is in place: the curtain waits for it, then still shows before lifting.
do
  local c, _, _, g = F.controller()
  g.starter = { engine = 'burnside_engine_i6' }
  c:startLoadIn()
  c:tick(0.1); c:vehicleSpawned()
  F.advance(c, 30)
  T.eq(c:view().loadIn.text, 'Ready', 'the car is in place')
  T.check(c:view().loadIn ~= nil, 'still waiting for the HUD to show it')
  c:mount(true)
  F.advance(c, Core.LOAD_IN_SHOW_SECONDS - 0.3)
  T.check(c:view().loadIn ~= nil, 'shown once the HUD is up')
  F.advance(c, 0.5)
  T.eq(c:view().loadIn, nil, 'then lifted soon: the world had already settled')
  -- A HUD that never comes (not on the layout): given up, so it can't pop up much later.
  c = F.controller()
  c:startLoadIn()
  F.advance(c, Core.LOAD_IN_HUD_SECONDS + 1)
  T.eq(c.loadIn, nil, 'given up without the HUD')
  c:mount(true); c:tick(0.1)
  T.eq(c:view().loadIn, nil, 'and a HUD added later shows no curtain')
end

-- A problem the HUD has to show (no BeamNG.Earth) is never hidden.
do
  local c, _, a = F.controller()
  c:startLoadIn()
  a.valid, a.reason = false, 'earth_missing'
  c:tick(0.1)
  T.eq(c:view().loadIn, nil, 'BeamNG.Earth missing: no curtain')
end

-- A server still sending the career says so; the level ending takes the curtain away.
do
  local c = F.controller()
  c:startLoadIn()
  c.loadStatus = 'mp_waiting'
  c:tick(0.1)
  T.eq(c:view().loadIn.text, 'Getting your career from the server', 'waiting for the server')
  c:endMission()
  T.eq(c:view().loadIn, nil, 'gone with the level')
end

T.done('load in')
