-- efPlaneFlight: flies MadMerick's EF-3 Jahash (docs/PLANE.md). The game glue only: it reads the pilot's controls and where
-- the aircraft is, hands them to lua/vehicle/earthFreightPlane (the wing, tail and propeller, the engine, the assists and
-- the wheels) and pushes every node so the whole aircraft moves and turns as one, the way the Waler is flown. It also moves
-- the surfaces and the hatch, feels for what it hits and tears off what has bent too far (damage.lua), spins the propeller,
-- plays the sounds, burns the fuel and works the brakes and the nose wheel. The engine is off after spawning; the Engine key starts it.
local M = {}
M.type = 'auxiliary'
M.defaultOrder = 60

local STEP = 1 / 2000            -- one physics step
local FLAP_SECONDS = 4           -- the flaps from up to full
local SURFACE_RATE = 2.4         -- full travels a second for the other surfaces: about 60 degrees a second
local HATCH_SECONDS = 4
local LEVER_RATE = 0.6           -- how fast the power keys move the lever
local LEVER_BACK = 0.2           -- how far behind idle the lever goes in reverse, as a share of its travel
local LEVER_REST = 0.08          -- a sprung stick this near its middle leaves the lever alone
local SLIP_MOST = 20             -- degrees the slip ball can roll, as in jahash_gauges.py
local OUT = 0.033                -- a main leg hanging this much (m) further than when parked empty is off the ground
local NOTCHES = { 0, 0.5, 1 }
local YOKE_PLACES = 13           -- the places each yoke can stand in along its travel, as YOKE_PLACES in jahash_layout.py
-- Where the frame is measured from: a node near the middle, and its place in the model (aft and up).
local MIDDLE = 'c1fc'

local function load(name, folder)
  local ok, mod = pcall(require, (folder or 'earthFreightPlane') .. '/' .. name)
  if ok and type(mod) == 'table' then return mod end
  log('E', 'efPlaneFlight', 'could not load ' .. name .. ': ' .. tostring(mod))
end

-- What can tear off: what damage.lua calls it to how its nodes' names start. Its joint in the jbeam, a break group, is efj_
-- and that name.
local LOOSE = { tip_l = { 'wl2', 'wl3' }, tip_r = { 'wr2', 'wr3' }, wing_l = { 'wl' }, wing_r = { 'wr' }, tail = { 'e' } }
-- The damage everyone sees and hears: electrics value to its sound and the break group it takes.
local SHOWN = { efj_lost_prop = { 'blade_break', 'efj_blades' }, efj_lost_glass = { 'glass_break' } }
for name in pairs(LOOSE) do SHOWN['efj_lost_' .. name] = { 'blade_break', 'efj_' .. name } end
-- What each adds to the vehicle's own damage number, which the career charges by. Bent metal counts by itself. A lost
-- wing or tail is a crash (heli.lua, CRASH_DAMAGE); a dead engine or propeller alone is not, as it can still glide.
local COST = { hit = 1500, knock = 1500, prop = 8000, engine = 8000, glass = 100, tip_l = 6000, tip_r = 6000, wing_l = 20000, wing_r = 20000, tail = 15000 }
local SAID = { tip_l = 'the left wing tip has torn off!', tip_r = 'the right wing tip has torn off!', wing_l = 'the left wing has torn off!',
               wing_r = 'the right wing has torn off!', tail = 'the tail has torn off!' }
local GRAZE = 0.9                -- on its wheels, the ground touching a blade beyond this share of its length does nothing
local PROP_RADIUS, WING_FROM, WING_END = 1.35, 2.2, 7.2     -- a wing is felt along from its first nodes to its tip
local INSIDE = { stall = true, wind = true, flap_motor = true }      -- these sounds come from over the cockpit, the rest from the nose or the hatch
local LEAK = 2                   -- litres a second from a torn wing, until its half of the fuel has gone
local parts                      -- the maths files, by name
local fly, engine, pilot         -- the air, the engine and the assists, as they stand
local nodes, cids, rest, weighed = nil, {}, {}, 0
local lastF, lastU, lastS, lastVel
local ours, replay = false, false
local lever, notch, flap, brakeKey, steer = 0, 1, 0, 0, 0
local surfaces = { elevator = 0, aileron = 0, rudder = 0 }
local controls = {}
local hatchTo
local reversing = false
local angle, starter, cranking = 0, 0, false
local falling, powerSeen = 0, 0   -- how fast the power is falling (sound.lua), and the power last frame
local loops, knocks, levels = nil, {}, {}
local WHEELS = { 'l', 'r', 'n' }
local touch, landed, aloft = {}, {}, {}     -- how the wheels came down (ground.lua), and what was last heard of it and for how long they flew
local hatchSeen, hatchStill, flapSeen, flapStill = 0, 1, 0, 1
local dash, slip = nil, 0         -- how warm the engine's gauges are, and where the slip ball hangs (degrees)
local harm, shownNow, feel, leakTo = nil, {}, 0, nil       -- damage.lua's table, the damage last shown, and where a leak ends
local burnt, burnWait, warned = 0, 0, false
local sentBrake, sentPark, sentAt
local clock, askedAt, greeted, airborne = 0, nil, false, false

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end
local function towards(now, want, most) return now + clamp(want - now, -most, most) end
local function vec(t) return vec3(t.x, t.y, t.z) end
-- Rounded, because online every value that changes is sent to the other players.
local function round(x, step) return math.floor(x / step + 0.5) * step end
local function say(words, seconds) if gui and gui.message then gui.message('Jahash: ' .. words, seconds, 'efPlane') end end
local function shown(name) return tonumber(electrics.values[name]) or 0 end

local function addInput(name)
  input.state[name] = { val = 0, filter = 0, smootherKBD = newTemporalSmoothing(2.9, 2, 5, 0),
                        smootherPAD = newTemporalSmoothing(10, 10, nil, 0), minLimit = -1, maxLimit = 1 }
end

-- Every node and its mass. The masses are read again every second: fuel burns off and boxes are filled.
local function nodeList(dt)
  weighed = weighed + (dt or 0)
  if nodes and weighed < 1 then return nodes end
  weighed = 0
  if not nodes then
    nodes, cids, rest = {}, {}, {}
    for _, n in pairs(v.data.nodes) do
      local off = false          -- what has torn off is left behind
      for name in pairs(harm and harm.torn or {}) do
        for _, start in ipairs(LOOSE[name]) do if type(n.name) == 'string' and n.name:sub(1, #start) == start then off = true end end
      end
      if not off then
        local side, station = (type(n.name)=='string' and n.name or ''):match('^w([lr])([0-3])[fr][tb]$')
        local source = station and tonumber(station) + (side == 'l' and 1 or 5)
        nodes[#nodes + 1] = { cid = n.cid, source = source }
      end
      if n.name then cids[n.name], rest[n.name] = n.cid, n.pos or (n.posX and { x = n.posX, y = n.posY, z = n.posZ }) end
    end
  end
  for _, n in ipairs(nodes) do n.mass = obj:getNodeMass(n.cid) end
  return nodes
end

-- How far below pos the ground is, or nil with nothing within 40 m.
local function groundBelow(pos)
  local ok, d = pcall(function() return obj:castRayStatic(pos, vec3(0, 0, -1), 40) end)
  if not ok or type(d) ~= 'number' or d >= 40 then return nil end
  return d
end

-- Whether a wheel carries weight: how far its leg hangs below the cabin roof, against how it stands when parked.
local function onWheel(side, u)
  local foot, roof = 'g' .. side .. '_p', side == 'n' and 'c0rc' or 'c2r' .. side
  local hang = (obj:getNodePosition(cids[roof]) - obj:getNodePosition(cids[foot])):dot(u)
  return hang - (rest[roof].z - rest[foot].z) < OUT
end

-- Sounds -------------------------------------------------------------------------------------------------------------
local function source(name, kind, node)
  nodeList()
  local ok, id = pcall(function() return obj:createSFXSource2(parts.sound.PATHS[name], kind, '', cids[node], 0) end)
  if ok then return id end
  log('W', 'efPlaneFlight', 'no ' .. name .. ' sound: ' .. tostring(id))
end

-- Starts the loops, silent. Once only: a reset keeps them, but the game can stop them, so they are played again after one.
local function startSounds()
  if loops then return end
  loops = {}
  for _, name in ipairs(parts.sound.LOOPS) do
    local id = source(name, 'AudioDefaultLoop3D', name == 'hatch_motor' and 't0fc' or INSIDE[name] and 'c0rc' or 'hub')
    if id then obj:setVolumePitchCT(id, 0, 1, 0, 0); obj:playSFX(id); loops[name] = id end
  end
end

local function knock(name, node, volume)
  if knocks[name] == nil then knocks[name] = source(name, 'AudioDefault3D', node) or false end
  if knocks[name] then obj:setVolume(knocks[name], volume or 0.8); obj:playSFX(knocks[name]) end
end

-- Shows and sounds the damage in the electrics values, on the pilot's own copy and on another player's alike. The cracked
-- glass follows its value by itself (glowMap in the jbeam).
local function showDamage()
  for value, what in pairs(SHOWN) do
    local now = shown(value) > 0
    if now and not shownNow[value] then
      knock(what[1], 'hub')
      if what[2] and beamstate and beamstate.breakBreakGroup then beamstate.breakBreakGroup(what[2]) end
    end
    shownNow[value] = now
  end
end

local function clearDamage()
  harm, shownNow, leakTo = nil, {}, nil
  for value in pairs(SHOWN) do electrics.values[value] = 0 end
end

-- What everyone sees and hears, on the pilot's own copy and on another player's alike: it all follows electrics values.
local function show(dt)
  local sound = parts.sound
  local rpm, ng, share = shown('efj_rpm'), shown('efj_ng'), shown('efj_power')
  angle = sound.turn(angle, rpm, dt)
  electrics.values.efj_prop = angle
  local blur = rpm >= sound.BLUR_RPM and shown('efj_lost_prop') == 0
  electrics.values.efj_blur = blur and 1 or 0
  -- The disc thickens and its yellow tip ring brightens as the blades bite harder.
  electrics.values.efj_blur_mid = blur and share >= sound.BLUR_MID and 1 or 0
  electrics.values.efj_blur_full = blur and share >= sound.BLUR_FULL and 1 or 0
  falling, powerSeen = sound.falling(falling, powerSeen, share, dt), share
  -- The yokes slide with the elevator: only the place nearest it is seen, and it turns with the ailerons by itself.
  local place = math.floor((clamp(shown('efj_elevator'), -1, 1) + 1) / 2 * (YOKE_PLACES - 1) + 0.5)
  for k = 0, YOKE_PLACES - 1 do electrics.values['efj_yoke_' .. k] = k == place and 1 or 0 end
  showDamage()
  local starting = shown('efj_starting') > 0
  local hatch = shown('efj_hatch')
  local flaps, speed = shown('efj_flap'), shown('efj_aspd')
  if starting or ng > 0.01 or hatch ~= hatchSeen or flaps ~= flapSeen or speed > 40 then startSounds() end
  if starting and not cranking then knock('engine_start', 'hub') end
  starter, cranking = sound.fadeStarter(starter, starting, dt), starting
  if hatch ~= hatchSeen then
    if hatchSeen <= 0 or hatch <= 0 or hatch >= 1 then knock('hatch_latch', 't0fc') end
    hatchStill = 0
  else hatchStill = hatchStill + dt end
  hatchSeen = hatch
  -- A wheel coming down. The first look only notes how it stands: nothing is heard on spawning.
  for _, wheel in ipairs(WHEELS) do
    local down = shown('efj_down_' .. wheel)
    if landed[wheel] == 0 and down > 0 then
      local chirp, thump, creak = sound.landing(down, shown('efj_rolling'), aloft[wheel] or 0)
      if wheel == 'n' then thump, creak = thump * 0.6, 0 end
      if chirp > 0 then knock('tyre_chirp', MIDDLE, chirp) end
      knock('gear_thump', MIDDLE, thump)
      if creak > 0 then knock('gear_creak', MIDDLE, creak) end
    end
    landed[wheel], aloft[wheel] = down, down == 0 and (aloft[wheel] or 0) + dt or 0
  end
  flapSeen, flapStill = flaps, flaps ~= flapSeen and 0 or flapStill + dt
  if not loops then return end
  if replay then
    replay = false
    for _, id in pairs(loops) do obj:playSFX(id) end
  end
  -- Online the hatch and the flaps move in steps, so their motors run on a moment between them.
  sound.levels(levels, rpm, share, ng, starter, shown('efj_stall') > 0, hatchStill < 0.25 and hatch > 0 and hatch < 1, falling)
  sound.rolling(levels, shown('efj_rolling'))
  sound.air(levels, speed, math.abs(shown('efj_slip')), flapStill < 0.25)
  for name, level in pairs(levels) do if loops[name] then obj:setVolumePitchCT(loops[name], level[1], level[2], 0, 0) end end
end

-- Fuel and brakes ------------------------------------------------------------------------------------------------------
-- The fuel tank, or nil when the game has none for us: then the engine runs without fuel.
local function tank()
  if not energyStorage or not energyStorage.getStorage then return nil end
  local ok, t = pcall(energyStorage.getStorage, 'mainTank')
  return ok and type(t) == 'table' and type(t.remainingVolume) == 'number' and t or nil
end

local function burn(t, litres, dt)
  if not t then return end
  if leakTo and t.remainingVolume - burnt > leakTo then litres = litres + LEAK * dt end
  burnt, burnWait = burnt + litres, burnWait + dt
  if burnt > 0 and burnWait >= 0.25 and t.setRemainingVolume then
    t:setRemainingVolume(math.max(0, t.remainingVolume - burnt))
    burnt, burnWait = 0, 0
  end
  local share = t.remainingVolume / math.max(1, tonumber(t.capacity) or 460)
  if share > 0.12 then warned = false
  elseif not warned and litres > 0 then
    warned = true
    say('fuel is low. Land and refuel soon.', 8)
  end
end

-- Tells the game's wheels to brake (0 to 1) and park, through its own inputs and as the values the wheels read. Told again
-- every second, as a reset clears them.
local function brakes(brake, park, dt)
  park = park and 1 or 0
  sentAt = (sentAt or 1) + dt
  electrics.values.brake, electrics.values.parkingbrake = brake, park
  if brake == sentBrake and park == sentPark and sentAt < 1 then return end
  sentBrake, sentPark, sentAt = brake, park, 0
  if input.event then
    local direct = FILTER_DIRECT or 2
    pcall(input.event, 'brake', brake, direct); pcall(input.event, 'parkingbrake', park, direct)
  end
end

-- Whether this copy is the player's to fly. Online, every player's game also has a copy of everyone else's, which BeamMP
-- moves by itself: pushing those too would fight it.
local function isOurs()
  if v.mpVehicleType == 'R' then return false end
  if not ours then ours = not playerInfo or playerInfo.anyPlayerSeated == true end
  return ours
end

local wind
local function fresh()
  M.windSample, wind = parts.air.new('efPlaneFlight')
  fly, pilot = parts.flight.new(), parts.assists.new()
  nodes, lastF, askedAt, sentBrake, hatchTo = nil, nil, nil, nil, nil
  brakeKey, steer, reversing = 0, 0, false
  touch, landed, aloft = {}, {}, {}
  surfaces.elevator, surfaces.aileron, surfaces.rudder = 0, 0, 0
  dash, slip, lastVel = nil, 0, nil
  falling, powerSeen = 0, 0
  clearDamage()
end

local function init()
  parts = {}
  for _, name in ipairs({ 'flight', 'engine', 'ground', 'assists', 'body', 'sound', 'damage', 'gauges' }) do
    parts[name] = load(name)
    if not parts[name] then parts = nil; return end
  end
  parts.air = load('air', 'earthFreightHeli')
  if not parts.air then parts = nil; return end
  parts.maths = load('flight', 'earthFreightHeli')
  if not parts.maths then parts = nil; return end
  engine = parts.engine.new()
  fresh()
  lever, notch, flap = 0, 1, 0
  for _, name in ipairs({ 'efj_pitch', 'efj_roll', 'efj_yaw', 'efj_lever' }) do addInput(name) end
  for _, name in ipairs({ 'prop', 'blur', 'blur_mid', 'blur_full', 'lever', 'flap_lever', 'flap', 'aileron', 'elevator', 'rudder', 'hatch', 'steer', 'rpm', 'ng', 'power', 'starting', 'stall' }) do
    electrics.values['efj_' .. name] = 0
  end
end

-- A reset puts the aircraft back as it was, with the engine idling if it was running.
local function reset()
  if not parts then return end
  local on = engine.on
  engine = parts.engine.new()
  if on then parts.engine.runUp(engine) end
  fresh()
  lever, replay = 0, true
  electrics.values.efj_hatch, hatchSeen = 0, 0
end

local function value(name) return clamp(tonumber(electrics.values[name .. '_input']) or 0, -1, 1) end

local function moveHatch(dt)
  if not hatchTo then return end
  local at = towards(shown('efj_hatch'), hatchTo, dt / HATCH_SECONDS)
  electrics.values.efj_hatch = at
  if at == hatchTo then hatchTo = nil end
end

-- Something has just broken.
local function broke(what)
  if beamstate and beamstate.addDamage then beamstate.addDamage(COST[what]) end
  if what == 'engine' then
    engine.on = false
    return say('the engine has failed. Lower the nose, keep above 120 km/h and glide down.', 8)
  elseif what == 'hit' then
    knock('blade_hit', 'hub')
    return say('the propeller hit something. It pulls less now: land and get it repaired.', 6)
  elseif what == 'knock' then
    knock('blade_hit', 'hub')
    return say('a wing hit something. It lifts less now: land and get it repaired.', 6)
  end
  electrics.values['efj_lost_' .. what] = 1
  if what == 'prop' then
    engine.on = false
    say('the propeller is smashed!', 8)
  elseif LOOSE[what] then
    nodes = nil
    if what:sub(1, 4) == 'wing' then
      local t = tank()
      leakTo = t and (leakTo and 0 or t.remainingVolume / 2) or nil
    end
    say(SAID[what], 8)
  end
end

-- Feels along the wings and the turning propeller for what they meet, then looks at how the aircraft has bent. Only the
-- ground and fixed things can be felt; other vehicles bend the metal instead.
local function feelDamage(vel, f, u, s, dt)
  local D, where = parts.damage, obj:getPosition()
  local function at(name) return cids[name] and obj:getNodePosition(cids[name]) end
  local function ray(from, way, long)
    local ok, far = pcall(function() return obj:castRayStatic(from, way, long) end)
    return ok and type(far) == 'number' and far < long and far or nil
  end
  local n = engine.rpm / parts.engine.RPM
  if harm.rotors[1] > 0 and n >= 0.15 then
    feel = (feel + 0.618) % 1    -- somewhere else in the turn each frame, so no gap is missed
    local reach
    for blade = 0, 2 do
      local a = (feel + blade / 3) * 2 * math.pi
      local way = s * math.cos(a) + u * math.sin(a)
      local far = ray(where + at('hub'), way, PROP_RADIUS)
      if far and not airborne and way.z < -0.3 and far > GRAZE * PROP_RADIUS then far = nil end
      if far then reach = math.min(reach or 1, far / PROP_RADIUS) end
    end
    local left = harm.rotors[1]
    local struck = reach and D.strike(harm, reach, n)
    -- Touching again with blades that are as chipped as they get does no more harm.
    if struck and harm.rotors[1] < left then broke(struck == 'lost' and 'prop' or 'hit') end
  end
  local speed = vel:length()
  if speed >= D.KNOCK_SLOW then
    for _, side in ipairs({ 'l', 'r' }) do
      if not harm.torn['wing_' .. side] then
        local root, tip = at('w' .. side .. '0ft'), at('w' .. side .. (harm.torn['tip_' .. side] and '1' or '3') .. 'ft')
        local way = (tip - root):normalized()
        local long = harm.torn['tip_' .. side] and D.TIP_FROM - WING_FROM or WING_END - WING_FROM
        local far = ray(where + root, way, long)
        local what, torn = nil, nil
        if far then what, torn = D.knock(harm, side, WING_FROM + far, speed) end
        if what then broke(torn and what or 'knock') end
      end
    end
  end
  local bent = obj.getDissipatedEnergy and obj:getDissipatedEnergy() or 0
  for _, what in ipairs(D.look(harm, at, vel, bent, dt)) do broke(what) end
end

-- The dash's needles and warning lights (jahash_gauges.py lists them). vel = velocity now, was = a frame ago.
local function showDash(pos, vel, was, a, fuel, park, dt)
  local e = electrics.values
  if not dash then
    dash = parts.gauges.new()
    if engine.lit then dt = 1e3 end                    -- a reset with the engine running: already warm
  end
  e.efj_aspd = math.min(400, round(a.speed * 3.6, 1))
  e.efj_alt = round(pos.z, 1)
  e.efj_vsi = clamp(round(vel.z, 0.1), -15, 15)
  local f = obj:getDirectionVector()
  e.efj_heading = round(math.deg(math.atan2(f.x, f.y)), 1) % 360
  e.efj_roll, e.efj_nose = round(math.deg(a.bank), 0.5), clamp(round(math.deg(a.nose), 0.5), -15, 15)
  -- The ball hangs where a weight on a string would: gravity less what the aircraft itself is doing.
  if was and dt < 1 then
    local u = obj:getDirectionVectorUp():normalized()
    local s = f:normalized():cross(u)
    local pull = (was - vel) * (1 / dt) - vec3(0, 0, 9.81)
    local hangs = clamp(math.deg(math.atan2(pull:dot(s), math.max(1, -pull:dot(u)))), -SLIP_MOST, SLIP_MOST)
    slip = slip + (hangs - slip) * (1 - math.exp(-dt / 0.35))
  end
  e.efj_slip = round(slip, 0.5)
  local left = fuel and math.max(0, fuel.remainingVolume - burnt) / math.max(1, tonumber(fuel.capacity) or 460) or nil
  e.efj_fuel = left and round(left, 0.005) or 1
  local ok, t = pcall(function() return os.date('*t') end)
  e.efj_clock = ok and type(t) == 'table' and round(t.hour % 12 + t.min / 60, 0.001) or 0
  local now = parts.gauges.step(dash, {
    engine = engine, propeller = engine.rpm / parts.engine.RPM, health = harm.health.engine, airborne = airborne, fuel = left,
    fuelled = not fuel or fuel.remainingVolume - burnt > 0.3, hatch = shown('efj_hatch') > 0.01, brake = park,
  }, dt)
  for name, x in pairs(now) do e['efj_' .. name] = x end
end

-- Tells the career's dash which flight mode is on and where the power lever is (EarthFreightFlightMode in app.js): at once
-- when the mode changes, ten times a second while the lever or the engine's power moves, and twice a second for a dash that
-- has only just opened. power = the lever in percent, negative in reverse; engine = the power the engine makes, in percent.
local toldMode, toldWait, toldPower, toldEngine = nil, 0, nil, nil
local function tellMode(mode, power, engine, dt)
  if not guihooks or not guihooks.trigger or playerInfo and playerInfo.anyPlayerSeated == false then toldMode = nil; return end
  toldWait = toldWait + dt
  local moved = power ~= toldPower or engine ~= toldEngine
  if mode == toldMode and toldWait < (moved and 0.1 or 0.5) then return end
  toldMode, toldWait, toldPower, toldEngine = mode, 0, power, engine
  guihooks.trigger('EarthFreightFlightMode', { craft = 'Jahash', mode = mode, power = power, engine = engine })
end

local sparLoads = {}
local function updateGFX(dt)
  if not parts or not dt or dt <= 0 or dt > 0.2 then return end
  clock = clock + dt
  if not isOurs() then
    if v.mpVehicleType ~= 'R' then brakes(0, true, dt) end      -- parked until someone sits in it
    return show(dt)
  end
  if not greeted then
    greeted = true
    if not engine.on then say('press I to start the engine. It takes about 12 seconds.', 10) end
  end
  local maths = parts.maths
  local pos, vel = obj:getPosition(), obj:getVelocity()
  local f, u = obj:getDirectionVector():normalized(), obj:getDirectionVectorUp():normalized()
  local s = f:cross(u)
  -- How fast it turns, from how its axes moved since the last frame.
  local w = vec3(0, 0, 0)
  if lastF then w = (lastF:cross(f) + lastU:cross(u) + lastS:cross(s)) * (0.5 / dt) end
  lastF, lastU, lastS = f, u, s

  local list = nodeList(dt)
  local points = {}
  for i, n in ipairs(list) do points[i] = { pos = obj:getNodePosition(n.cid), mass = n.mass, source = n.source } end
  local total, mid, I = maths.massProperties(points)
  if not total or not cids[MIDDLE] or not cids.hub then return end
  if not harm then harm = parts.damage.new(function(name) return rest[name] end) end
  feelDamage(vel, f, u, s, dt)
  if not nodes then lastF = nil; return show(dt) end       -- something tore off: weigh what is left next frame
  local m = vec(mid)
  local from = m - obj:getNodePosition(cids[MIDDLE])
  local weight = { mass = total, aft = rest[MIDDLE].y - from:dot(f), height = rest[MIDDLE].z + from:dot(u) }

  local left, right = onWheel('l', u), onWheel('r', u)
  local onGround = left or right
  airborne = not onGround
  local down = parts.ground.touch(touch, { l = left, r = right, n = onWheel('n', u) }, -vel.z, dt)
  for wheel, hard in pairs(down) do electrics.values['efj_down_' .. wheel] = round(hard, 0.05) end
  electrics.values.efj_rolling = (onGround or down.n > 0) and round(vel:length() * 3.6, 2) or 0
  local below = groundBelow(pos)
  local height = below and math.max(0, below + (m.z - weight.height * u.z))      -- of the wheels
  local airVel = vel - vec(wind(dt, pilot.on))
  local speed = airVel:length()
  local along, across, down = airVel:dot(f), airVel:dot(s), -airVel:dot(u)

  -- The power lever: the keys nudge it, a joystick sets it.
  local key = value('efj_lever')
  if math.abs(key) < LEVER_REST then key = 0 end
  if key ~= 0 then lever = clamp(lever + key * LEVER_RATE * dt, 0, 1) end
  local brake, park, wantSteer, back = parts.ground.controls(
    { yaw = value('efj_yaw'), brake = brakeKey, lever = lever, back = -key },
    { onGround = onGround, speed = vel:dot(f), running = engine.lit, assisted = pilot.on })
  -- The blades stay in reverse until the power has died away, or letting go would throw it forward.
  reversing = back > 0 or reversing and onGround and lever < parts.ground.OPEN and engine.share > 0.08
  steer = parts.ground.steer(steer, wantSteer, dt)

  local rho = parts.body.density(pos.z)
  local fuel = tank()
  local run = parts.engine.step(engine, math.max(lever, back * 0.7), rho / 1.225, not fuel or fuel.remainingVolume - burnt > 0.3, dt)
  local power = run.power * harm.health.engine

  local moving = speed > 3
  local a = { speed = speed, alpha = moving and math.atan2(down, along) or 0, beta = moving and math.atan2(across, math.max(1, along)) or 0,
              bank = math.atan2(-s.z, u.z), nose = math.asin(clamp(f.z, -1, 1)), climb = moving and math.asin(clamp(airVel.z / speed, -1, 1)) or 0,
              p = w:dot(f), q = w:dot(s), r = -w:dot(u), onGround = onGround, height = height }
  local ele, ail, rud = parts.assists.step(pilot, value('efj_pitch'), value('efj_roll'), value('efj_yaw'), a, dt)
  local most = SURFACE_RATE * dt
  surfaces.elevator = towards(surfaces.elevator, ele, most)
  surfaces.aileron = towards(surfaces.aileron, ail, most)
  surfaces.rudder = towards(surfaces.rudder, rud, most)
  flap = towards(flap, NOTCHES[notch], dt / FLAP_SECONDS)

  local c = controls
  parts.damage.fly(harm, c)
  c.power, c.elevator, c.aileron, c.rudder, c.flap = power, surfaces.elevator, surfaces.aileron, surfaces.rudder, flap
  c.feather, c.reverse, c.leftGround, c.rightGround = not run.running, reversing, left, right
  c.loads = nil
  c.simulation = not pilot.on and not pilot.realistic
  if c.simulation then
    for i=1,8 do sparLoads[i] = 0 end
    c.loads = sparLoads
  end
  local push, spin = parts.body.push(fly, weight, { vel = airVel, w = w, f = f, u = u, I = I, rho = rho, agl = height and height + 2.86 }, c, dt, maths.solve3)
  push, spin = vec(push), vec(spin)
  if c.loads then
    -- Four nodes per station. Detached nodes are absent from the active list.
    for i=1,8 do sparLoads[i] = u * (sparLoads[i] / (4*dt)) end
    local dv, dw = maths.localLoads(points, mid, total, I, sparLoads, dt)
    push, spin = push - vec(dv), spin - vec(dw)
  end
  -- A chipped propeller shakes the whole aircraft from its hub, not the hub alone: that would bend the nose.
  local sideways, upwards = parts.damage.shake(harm, run.rpm / parts.engine.RPM, parts.engine.RPM * math.pi / 30, dt)
  if sideways ~= 0 or upwards ~= 0 then
    local jolt = (s * sideways + u * upwards) * dt
    local turn = maths.solve3(I, (obj:getNodePosition(cids.hub) - m):cross(jolt))
    push = push + jolt * (1 / total)
    if turn then spin = spin + vec(turn) end
  end
  for i, n in ipairs(list) do
    local impulse = (push + spin:cross(points[i].pos - m)) * n.mass
    if points[i].kick then impulse = impulse + vec(points[i].kick) end
    obj:applyForceVector(n.cid, impulse * (1/STEP))
  end

  moveHatch(dt)
  local e = electrics.values
  e.efj_elevator, e.efj_aileron, e.efj_rudder = round(surfaces.elevator, 0.01), round(surfaces.aileron, 0.01), round(surfaces.rudder, 0.01)
  e.efj_flap, e.efj_steer = round(flap, 0.01), round(steer, 0.01)
  e.efj_flap_lever = NOTCHES[notch]        -- the lever goes to the notch at once; the flaps follow
  e.efj_rpm, e.efj_ng, e.efj_power = round(run.rpm, 5), round(run.ng, 0.01), round(power / parts.engine.MAX_POWER, 0.01)
  e.efj_starting = run.starting and 1 or 0
  -- The power lever in the cockpit: idle to full, and back behind idle in reverse.
  e.efj_lever = back > 0 and -round(back * LEVER_BACK, 0.01) or round(lever, 0.01)
  e.efj_stall = airborne and speed > 15 and a.alpha > parts.sound.WAILS and 1 or 0
  burn(fuel, run.flow * dt / parts.engine.FUEL_KG_PER_LITRE, dt)
  brakes(brake, park, dt)
  showDash(pos, vel, lastVel, a, fuel, park, dt)
  lastVel = vel
  tellMode(pilot.on and 'assisted' or pilot.realistic and 'realistic' or 'simulation',
           math.floor(e.efj_lever * 100 + 0.5), run.running and math.floor(engine.share * 100 + 0.5) or nil, dt)
  show(dt)
end

-- The keys and buttons ---------------------------------------------------------------------------------------------------
-- Starts or stops the engine. In the air, stopping it takes a second press within three seconds.
local function toggleEngine()
  if not parts then return end
  if engine.on then
    if airborne and not (askedAt and clock - askedAt <= 3) then
      askedAt = clock
      return say('you are flying. Press again to stop the engine.', 3)
    end
    engine.on = false
    return say('engine stopping.', 3)
  end
  if harm and harm.rotors[1] == 0 then return say('the propeller is smashed. Repair it first.', 5) end
  if harm and harm.health.engine == 0 then return say('the engine is wrecked. Repair it first.', 5) end
  local fuel = tank()
  if fuel and fuel.remainingVolume <= 0.3 then return say('the tank is empty. Refuel first.', 5) end
  engine.on, replay, lever = true, true, 0
  say('engine starting. Then hold W for power, and pull back with Down at about 110 km/h.', 8)
end

local function toggleAssists()
  if not parts or v.mpVehicleType == 'R' then return end
  pilot.realistic = false
  parts.assists.toggle(pilot, value('efj_pitch'))
  say('assists ' .. (pilot.on and 'on. Let go of the stick and it flies level.' or 'off. Simulation. Manual trim and full wind.'), 4)
end

local function toggleRealistic()
  if not parts or v.mpVehicleType == 'R' then return end
  if pilot.realistic then return toggleAssists() end
  if pilot.on then parts.assists.toggle(pilot, value('efj_pitch')) end
  pilot.realistic = true
  say('Realistic. Rate damping, manual trim and full wind.', 4)
end

-- Moves the flaps a notch down (1) or up (-1).
local function moveFlaps(way)
  notch = clamp(notch + way, 1, #NOTCHES)
  say('flaps ' .. ({ 'up', 'half', 'full' })[notch], 2)
end

-- Trims the elevator with assists off. With them on it trims itself.
local function moveTrim(way)
  if not parts then return end
  if pilot.on then return say('it trims itself while assists are on.', 3) end
  pilot.trim = clamp(pilot.trim + way * 0.02, -0.6, 0.6)
  say(string.format('trim %+d', math.floor(pilot.trim * 100 + 0.5)), 2)
end

local function toggleHatch()
  local at = hatchTo or shown('efj_hatch')
  hatchTo = at > 0.5 and 0 or 1
end

M.init = init
M.reset = reset
M.updateGFX = updateGFX
M.toggleEngine = toggleEngine
M.toggleRealistic = toggleRealistic
M.toggleAssists = toggleAssists
M.toggleHatch = toggleHatch
M.moveFlaps = moveFlaps
M.moveTrim = moveTrim
M.setLever = function(place) lever = clamp(tonumber(place) or 0, 0, 1) end      -- a joystick's throttle
M.setBrake = function(place) brakeKey = clamp(tonumber(place) or 0, 0, 1) end

return M
