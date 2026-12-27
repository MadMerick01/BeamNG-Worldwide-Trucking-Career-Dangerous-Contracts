-- efHeliFlight: flies MadMerick's EF-2 Waler (milestone 1, docs/HELICOPTER.md). The game glue only: it reads the
-- pilot's controls and where the helicopter is, hands them to lua/vehicle/earthFreightHeli/flight.lua (which runs the
-- two rotors, the mixer and the assists) and pushes every node so the whole helicopter moves and turns as one, the
-- way the Hover Rhino is flown. It also turns the rotor blades, plays the sounds, burns the fuel and works the wheel brakes
-- and the front wheels' steering, and it feels for what the blades hit and how the body has bent (damage.lua). The engines are off after spawning; the Engines key starts them.
local M = {}
M.type = 'auxiliary'
M.defaultOrder = 60

local STEP = 1 / 2000   -- one physics step

local function load(name)
  local ok, mod = pcall(require, 'earthFreightHeli/' .. name)
  if ok and type(mod) == 'table' then return mod end
  ok, mod = pcall(dofile, 'lua/vehicle/earthFreightHeli/' .. name .. '.lua')
  if ok and type(mod) == 'table' then return mod end
  log('E', 'efHeliFlight', 'could not load earthFreightHeli/' .. name .. ': ' .. tostring(mod))
end

local flight, state, nodes, hubs, lastF, lastU, lastS
local gauges, dash     -- the engine gauges and warning lights (gauges.lua), and how warm they are
local ours = false
local weighed = 0   -- seconds since the nodes were last weighed
local sound, angle = nil, 0
local starter, cranking = 0, false     -- how loud the starter is, 0 to 1, and whether it was turning last frame
local throttle   -- a joystick throttle's place, 0 to 1, once it has moved
local replay = false   -- start the loops again on the next frame
local brakeKey = 0      -- the wheel brake key or axis, 0 to 1
local burnt, burnWait = 0, 0     -- litres used but not yet taken from the tank, and seconds since they last were
local sentBrake, sentPark, sentAt   -- what the wheels were last told, and seconds since
local askedAt           -- when stopping the engines in the air was last asked for
local clearance         -- metres from its lowest part down to the ground, nil when that is too far to feel
local clock, greeted, warned = 0, false, false
local loops   -- the playing sounds: name to sound id
local cids, torn = {}, {}     -- node name to its number, and the doors and ramp that have come off
local shown = {}        -- the damage last shown and heard
local knocks = {}       -- the sounds played once: name to sound id

-- The doors and the ramp come off when they hit something: break group to how their nodes' names start.
local LOOSE = { efp_door_l = 'dlp', efp_door_r = 'drp', efp_ramp = 'rmp' }
-- The damage everyone sees: electrics value to the sound of it happening and, for the rotors, the blades it takes.
local SHOWN = {
  efh_lost_f = { sound = 'blade_break', group = 'efp_blades_f' }, efh_lost_r = { sound = 'blade_break', group = 'efp_blades_r' },
  efh_glass_cab = { sound = 'glass_break' }, efh_glass_l = { sound = 'glass_break' }, efh_glass_r = { sound = 'glass_break' },
}
-- What each kind of damage adds to the vehicle's own damage number, which the career charges repairs by. Bent metal
-- counts by itself.
local COST = { hit = 1500, rotor = 10000, engine = 5000, glass = 100 }
local feel = 0          -- where in the arc a blade sweeps in a frame it is felt along, 0 to 1
local REAR_PHASE = 60   -- degrees the rear rotor's blades stand round from the front one's

local function vec(t) return vec3(t.x, t.y, t.z) end

local function addInput(name)
  input.state[name] = { val = 0, filter = 0, smootherKBD = newTemporalSmoothing(3, 3, 5, 0),
                        smootherPAD = newTemporalSmoothing(10, 10, nil, 0), minLimit = -1, maxLimit = 1 }
end

-- Every node and its mass. The masses are read again every second: a load in the cargo boxes makes their nodes heavier.
local function nodeList(dt)
  weighed = weighed + (dt or 0)
  if nodes and weighed >= 1 then
    weighed = 0
    for _, n in ipairs(nodes) do n.mass = obj:getNodeMass(n.cid) end
  end
  for group in pairs(LOOSE) do
    -- A part that has come off is no longer flown along.
    if not torn[group] and beamstate and beamstate.brokenBreakGroups and beamstate.brokenBreakGroups[group] then torn[group], nodes = true, nil end
  end
  if nodes then return nodes end
  nodes, hubs, weighed, cids = {}, {}, 0, {}
  for _, n in pairs(v.data.nodes) do
    local off = false
    for group, start in pairs(LOOSE) do
      if torn[group] and type(n.name) == 'string' and n.name:sub(1, #start) == start then off = true end
    end
    if not off then nodes[#nodes + 1] = { cid = n.cid, mass = obj:getNodeMass(n.cid) } end
    if n.name then cids[n.name] = n.cid end
    if n.name == 'hubf' then hubs.front = n.cid elseif n.name == 'hubr' then hubs.rear = n.cid end
  end
  return nodes
end

-- How far below pos the ground is, or nil with nothing within 40 m.
local function groundBelow(pos)
  local ok, d = pcall(function() return obj:castRayStatic(pos, vec3(0, 0, -1), 40) end)
  if not ok or type(d) ~= 'number' or d >= 40 then return nil end
  return d
end

-- Starts the loops, silent, on the front hub (the turbines and their starter on the rear one, where the engines are).
-- Once only: a reset keeps them.
local function startSounds()
  if loops or not sound then return end
  loops = {}
  nodeList()
  for _, name in ipairs({ 'rotor', 'rotor_slow', 'slap', 'turbine', 'starter' }) do
    local ok, err = pcall(function()
      local id = obj:createSFXSource2('/vehicles/ef_packhorse/sounds/' .. name .. '.ogg', 'AudioDefaultLoop3D', '',
                                      (name == 'turbine' or name == 'starter') and hubs.rear or hubs.front, 0)
      obj:setVolumePitchCT(id, 0, 1, 0, 0)
      obj:playSFX(id)
      loops[name] = id
    end)
    if not ok then log('W', 'efHeliFlight', 'no ' .. name .. ' sound: ' .. tostring(err)) end
  end
end

-- The game can stop a vehicle's looping sounds when the vehicle is reset, so they are started again after a reset and
-- whenever the rotors are switched on.
local function restartSounds()
  replay = false
  for _, id in pairs(loops or {}) do
    obj:setVolumePitchCT(id, 0, 1, 0, 0)
    obj:playSFX(id)
  end
end

-- A sound played once (something breaking, or the starter catching), made the first time it is needed and kept. It
-- comes from the front hub, or the rear one where the engines are.
local function knock(name, rear)
  if knocks[name] == nil then
    nodeList()
    local ok, id = pcall(function()
      return obj:createSFXSource2('/vehicles/ef_packhorse/sounds/' .. name .. '.ogg', 'AudioDefault3D', '', rear and hubs.rear or hubs.front, 0)
    end)
    if not ok then log('W', 'efHeliFlight', 'no ' .. name .. ' sound: ' .. tostring(id)) end
    knocks[name] = ok and id or false
  end
  if knocks[name] then obj:setVolume(knocks[name], 1); obj:playSFX(knocks[name]) end
end

-- What everyone sees and hears: the blades' angle, the blur discs and the sounds.
-- turbines = how fast the engines turn, 0 to 1.
local function showRotors(rpm, kw, turbines, dt)
  if not sound then return end
  angle = sound.turn(angle, rpm, dt)
  electrics.values.efh_rotor = angle
  local blades = 0
  for _, r in ipairs({ 'f', 'r' }) do
    local whole = (tonumber(electrics.values['efh_lost_' .. r]) or 0) == 0
    electrics.values['efh_blur_' .. r] = whole and rpm >= sound.BLUR_RPM and 1 or 0
    blades = blades + (whole and 0.5 or 0)
  end
  if replay then restartSounds() end
  -- The starter is heard in the very frame the engines are switched on, long before the turbines or the blades are.
  local starting = (tonumber(electrics.values.efh_starting) or 0) > 0
  if ours or starting or rpm > 0 or turbines > 0.01 then startSounds() end
  if starting and not cranking then knock('engine_start', true) end
  starter, cranking = sound.fadeStarter(starter, starting, dt), starting
  for name, level in pairs(loops and sound.levels(rpm, kw, turbines, blades, starter) or {}) do
    if loops[name] then obj:setVolumePitchCT(loops[name], level[1], level[2], 0, 0) end
  end
end

-- Rounded, because online every value that changes is sent to the other players.
local function round(x, step) return math.floor(x / step + 0.5) * step end

-- The dash's clock: the player's own time of day, in hours past noon or midnight. It stays at 12 if the game won't say.
local function timeOfDay()
  local ok, t = pcall(function() return os.date('*t') end)
  return ok and type(t) == 'table' and (t.hour % 12 + t.min / 60) or 0
end

-- The dash's needles: speed over the ground (km/h), height above sea level (m), climb (m/s), heading (degrees from
-- north), lean (degrees, right positive) and the nose (degrees, up positive, as far as the horizon shows). s points to
-- the helicopter's right.
local function showGauges(pos, vel, f, s)
  local e = electrics.values
  e.efh_aspd = math.min(300, round(math.sqrt(vel.x^2 + vel.y^2) * 3.6, 1))
  e.efh_alt = round(pos.z, 1)
  e.efh_vsi = math.max(-15, math.min(15, round(vel.z, 0.1)))
  e.efh_heading = round(math.deg(math.atan2(f.x, f.y)), 1) % 360
  e.efh_roll = round(-math.deg(math.asin(math.max(-1, math.min(1, s.z)))), 0.5)
  e.efh_nose = math.max(-15, math.min(15, round(math.deg(math.asin(math.max(-1, math.min(1, f.z)))), 0.5)))
  e.efh_clock = timeOfDay()
end

-- The engine gauges and the warning lights.
local function showEngines(readings, fuelled, dt)
  if not gauges then return end
  local e = electrics.values
  if not dash then
    dash = gauges.new()
    if state.engines.on and state.engines.n > 0.9 then dt = 1e3 end      -- a reset in flight: already warm
  end
  local function open(value, group) return torn[group] == true or (tonumber(e[value]) or 0) > 0.01 end
  local now = gauges.step(dash, {
    on = state.engines.on, n = state.engines.n, engines = state.engines.engines, health = state.engines.health,
    fuelled = fuelled, starting = readings.engines.starting, airborne = state.airborne, fuel = tonumber(e.efh_fuel),
    ramp = open('efh_ramp', 'efp_ramp'), doors = open('efh_door_l', 'efp_door_l') or open('efh_door_r', 'efp_door_r'),
  }, dt)
  for name, x in pairs(now) do e['efh_' .. name] = x end
end

-- Shows and sounds the damage in the electrics values, on the player's own and on another player's copy alike. The
-- cracked glass follows those values by itself (glowMap in the jbeam).
local function showDamage()
  for value, what in pairs(SHOWN) do
    local now = (tonumber(electrics.values[value]) or 0) > 0
    if now and not shown[value] then
      knock(what.sound)
      if what.group and beamstate and beamstate.breakBreakGroup then beamstate.breakBreakGroup(what.group) end
    end
    shown[value] = now
  end
end

local function clearDamage()
  torn, shown = {}, {}
  for value in pairs(SHOWN) do electrics.values[value] = 0 end
end

-- The pilots' cyclics, collectives and pedals follow the controls (props in make_packhorse_jbeam.py). The cyclic is drawn at
-- CYCLIC_PLACES places along its fore and aft lean, each rolling by itself: only the one nearest the stick's lean is seen.
local CYCLIC_PLACES = 9
local function held(x) return round(math.max(-1, math.min(1, x or 0)), 0.01) end
local function showControls()
  local forward = math.max(-1, math.min(1, tonumber(electrics.values.efh_cyc_f) or 0))
  local place = math.floor((forward + 1) / 2 * (CYCLIC_PLACES - 1) + 0.5)
  for k = 0, CYCLIC_PLACES - 1 do electrics.values['efh_cyclic_' .. k] = k == place and 1 or 0 end
end

-- Another player's Waler: BeamMP passes on their rotor speed. Until it does, one marked as theirs just turns.
local function showTheirs(dt)
  local rpm = tonumber(electrics.values.efh_rpm) or (v.mpVehicleType == 'R' and sound and sound.FULL_RPM) or 0
  local turbines = tonumber(electrics.values.efh_ng) or (sound and rpm / sound.FULL_RPM) or 0
  showRotors(rpm, tonumber(electrics.values.efh_power_kw) or 0, turbines, dt)
  showControls()
end

local function say(words, seconds) if gui and gui.message then gui.message(words, seconds, 'efHeli') end end

-- Tells the career's dash which flight mode is on (EarthFreightFlightMode in app.js): at once when it changes, and twice a
-- second for a dash that has only just opened.
local toldMode, toldWait = nil, 0
local function tellMode(mode, dt)
  if not guihooks or not guihooks.trigger or playerInfo and playerInfo.anyPlayerSeated == false then toldMode = nil; return end
  toldWait = toldWait + dt
  if mode == toldMode and toldWait < 0.5 then return end
  toldMode, toldWait = mode, 0
  guihooks.trigger('EarthFreightFlightMode', { craft = 'Waler', mode = mode })
end

-- The fuel tank, or nil when the game has none for us: then the engines run without fuel.
local function tank()
  if not energyStorage or not energyStorage.getStorage then return nil end
  local ok, t = pcall(energyStorage.getStorage, 'mainTank')
  return ok and type(t) == 'table' and type(t.remainingVolume) == 'number' and t or nil
end

-- Takes the fuel burnt (litres) out of the tank, a few times a second, shows what is left on the gauge and warns when it runs low.
local function burn(t, litres, dt)
  if not t then return end
  burnt, burnWait = burnt + litres, burnWait + dt
  if burnt > 0 and burnWait >= 0.25 and t.setRemainingVolume then
    t:setRemainingVolume(math.max(0, t.remainingVolume - burnt))
    burnt, burnWait = 0, 0
  end
  local share = t.remainingVolume / math.max(1, tonumber(t.capacity) or 3800)
  electrics.values.efh_fuel = math.floor(share * 200 + 0.5) / 200
  if share > (gauges and gauges.LOW_FUEL or 0.12) then warned = false
  elseif not warned and litres > 0 then
    warned = true
    say('Waler: fuel is low. Land and refuel soon.', 8)
  end
end

-- Tells the game's wheels to brake (0 to 1) and park. Both through its own inputs, so it treats them like any vehicle's,
-- and as the values the wheels read. Told again every second, as a reset clears them.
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

local function newState(from)
  local s = flight.new(from.rotor, from.mixer, from.assists, from.turbine, from.ground, from.damage)
  s.modules = from
  M.windSample, s.wind = from.air.new('efHeliFlight')
  return s
end

local function init()
  sound = load('sound')
  electrics.values.efh_rotor, electrics.values.efh_blur_f, electrics.values.efh_blur_r = 0, 0, 0
  clearDamage()
  flight = load('flight')
  gauges, dash = load('gauges'), nil
  electrics.values.efh_ng, electrics.values.efh_steer, electrics.values.efh_starting = 0, 0, 0
  local parts = {}
  for _, name in ipairs({ 'rotor', 'mixer', 'assists', 'turbine', 'ground', 'damage', 'air' }) do
    parts[name] = load(name)
    if not parts[name] then flight = nil end
  end
  if not flight then return end
  state = newState(parts)
  for _, name in ipairs({ 'efh_collective', 'efh_pitch', 'efh_roll', 'efh_yaw' }) do addInput(name) end
  nodes, lastF = nil, nil
end

local function reset()
  if flight then
    -- Running engines keep running through a reset, with the rotors at full speed.
    local on = state.engines.on
    state = newState(state.modules)
    if on then state.turbine.runUp(state.engines) end
  end
  clearDamage()
  dash = nil
  nodes, lastF, replay, sentBrake, askedAt, brakeKey = nil, nil, true, nil, nil, 0
end

-- Something of the helicopter's has just broken.
local function broke(what, which)
  if beamstate and beamstate.addDamage then beamstate.addDamage(COST[what]) end
  local side = which == 1 and 'front' or 'rear'
  if what == 'hit' then
    knock('blade_hit')
    say('Waler: the ' .. side .. ' rotor hit something. It lifts less now: land and get it repaired.', 6)
  elseif what == 'rotor' then
    electrics.values[which == 1 and 'efh_lost_f' or 'efh_lost_r'] = 1
    local r = state.damage.rotors
    if r[1] == 0 and r[2] == 0 then state.engines.on = false end        -- nothing left to turn
    say('Waler: the ' .. side .. ' rotor has lost its blades!', 8)
  elseif what == 'engine' then
    local e = state.damage.engines
    say(e[1] == 0 and e[2] == 0 and 'Waler: both engines have failed. Keep some forward speed and glide down.'
      or 'Waler: the ' .. (which == 1 and 'left' or 'right') .. ' engine has failed. The other one carries on: land soon.', 8)
  elseif what == 'glass' then
    electrics.values['efh_glass_' .. which] = 1
  end
end

-- Feels along each turning blade for the ground, trees and buildings, then looks at how the body has bent.
local function feelDamage(pos, vel, f, u, s, dt)
  local harm, d, n = state.modules.damage, state.damage, state.engines.n
  if n >= harm.TURNING then
    -- A blade sweeps an arc each frame, so it is felt along somewhere else in that arc each time and no gap is missed.
    feel = (feel + 0.618) % 1
    local back = feel * state.rotor.OMEGA * n * dt
    for i, hub in ipairs({ hubs.front, hubs.rear }) do
      local from, reach = pos + obj:getNodePosition(hub), 1
      for blade = 0, d.rotors[i] > 0 and 2 or -1 do
        local a = math.rad((i == 1 and angle or REAR_PHASE - angle) + blade * 120) - back
        local long = state.rotor.RADIUS
        local ok, far = pcall(function() return obj:castRayStatic(from, s * -math.cos(a) + f * -math.sin(a), long) end)
        if ok and type(far) == 'number' then reach = math.min(reach, far / long) end
      end
      local left = d.rotors[i]
      local struck = reach < 1 and harm.strike(d, i, reach, n)
      -- Touching again with blades that are as chipped as they get does no more harm.
      if struck and d.rotors[i] < left then broke(struck == 'lost' and 'rotor' or 'hit', i) end
    end
  end
  local bent = obj.getDissipatedEnergy and obj:getDissipatedEnergy() or 0
  for _, news in ipairs(harm.look(d, function(name) return cids[name] and obj:getNodePosition(cids[name]) end, vel, bent, dt)) do
    broke(news.what, news.which)
  end
end

local function value(name) return tonumber(electrics.values[name .. '_input']) or 0 end

-- Whether this copy is the player's to fly. Online, every player's game also has a copy of everyone else's Waler,
-- which BeamMP moves by itself: pushing those too would fight it. So it flies only once the player has sat in it, and
-- never one BeamMP marks as another player's.
local function isOurs()
  if v.mpVehicleType == 'R' then return false end
  if not ours then ours = not playerInfo or playerInfo.anyPlayerSeated == true end
  return ours
end

local function updateGFX(dt)
  if not flight or not dt or dt <= 0 or dt > 0.2 then return end
  clock = clock + dt
  if not isOurs() then
    if v.mpVehicleType ~= 'R' then brakes(0, true, dt) end      -- parked until someone sits in it
    showTheirs(dt)
    return showDamage()
  end
  if not greeted then
    greeted = true
    if not state.engines.on then say('Waler: press I to start the engines. They take about 20 seconds.', 10) end
  end
  local pos, vel = obj:getPosition(), obj:getVelocity()
  local f, u = obj:getDirectionVector():normalized(), obj:getDirectionVectorUp():normalized()
  local s = f:cross(u)
  -- How fast it turns, from how its axes moved since the last frame.
  local w = vec3(0, 0, 0)
  if lastF then w = (lastF:cross(f) + lastU:cross(u) + lastS:cross(s)) * (0.5 / dt) end
  lastF, lastU, lastS = f, u, s

  local list = nodeList(dt)
  local points, at, lowest = {}, {}, math.huge
  for i, n in ipairs(list) do
    local p = obj:getNodePosition(n.cid)
    at[i] = p
    points[i] = { pos = p, mass = n.mass }
    if p.z < lowest then lowest = p.z end
  end
  local total, mid, I = flight.massProperties(points)
  if not total or not hubs.front or not hubs.rear then return end
  if not state.damage then
    local rest = {}
    for _, n in pairs(v.data.nodes) do if n.name then rest[n.name] = n.pos or (n.posX and { x = n.posX, y = n.posY, z = n.posZ }) end end
    state.damage = state.modules.damage.new(function(name) return rest[name] end)
  end
  feelDamage(pos, vel, f, u, s, dt)
  local front, rear = obj:getNodePosition(hubs.front), obj:getNodePosition(hubs.rear)
  local below = groundBelow(pos)
  clearance = below and below + lowest
  local body = {
    vel = vel, wind = state.wind(dt, state.pilot.mode == 'assisted'), w = w, f = f, u = u, mid = mid, total = total, I = I, z = pos.z,
    hubs = { front = front, rear = rear },
    heights = { front = below and below + front.z, rear = below and below + rear.z },
    belly = below and below + lowest,
  }
  local stick = { forward = value('efh_pitch'), right = value('efh_roll'), pedal = value('efh_yaw'),
                  collective = value('efh_collective'), throttle = throttle, brake = brakeKey }
  local fuel = tank()
  stick.fuelled = not fuel or fuel.remainingVolume - burnt > 0.5
  local F, T, readings = flight.update(state, stick, body, dt)
  state.airborne = not readings.onGround
  local push, alpha = flight.rigidPush(F, T, total, I)
  push, alpha = vec(push) * dt, vec(alpha) * dt
  if state.pilot.mode == 'off' then
    for i, n in ipairs(list) do
      if n.cid == hubs.front then points[i].source = 'front'
      elseif n.cid == hubs.rear then points[i].source = 'rear' end
    end
    local dv, dw = flight.localLoads(points, mid, total, I,
      {front=readings.front.force, rear=readings.rear.force}, dt)
    push, alpha = push - vec(dv), alpha - vec(dw)
  end
  local m = vec(mid)
  for i, n in ipairs(list) do
    local impulse = (push + alpha:cross(at[i] - m)) * n.mass
    if points[i].kick then impulse = impulse + vec(points[i].kick) end
    obj:applyForceVector(n.cid, impulse * (1/STEP))
  end

  electrics.values.efh_rpm = readings.rpm
  electrics.values.efh_lever = readings.lever
  electrics.values.efh_power_kw = readings.power / 1000
  electrics.values.efh_assists = state.pilot.mode == 'assisted' and 1 or 0
  electrics.values.efh_ng = round(readings.engines.ng, 0.01)
  electrics.values.efh_starting = readings.engines.starting and 1 or 0
  electrics.values.efh_steer = round(readings.steer, 0.01)
  -- What the pilot's hands and feet are doing, for the cockpit's stick and pedals; the collective follows efh_lever.
  electrics.values.efh_cyc_f, electrics.values.efh_cyc_r, electrics.values.efh_ped = held(stick.forward), held(stick.right), held(stick.pedal)
  showControls()
  burn(fuel, readings.engines.flow * dt / state.turbine.FUEL_KG_PER_LITRE, dt)
  brakes(readings.wheels.brake, readings.wheels.park, dt)
  showDamage()
  showEngines(readings, stick.fuelled, dt)
  showRotors(readings.rpm, readings.power / 1000, readings.engines.ng, dt)
  showGauges(pos, vel, f, s)
  tellMode(state.pilot.mode == 'off' and 'simulation' or state.pilot.mode, dt)
end

-- Assists on and off (the Assists key).
local function toggleAssists()
  if not state or v.mpVehicleType == 'R' then return end
  state.pilot.mode = state.pilot.mode == 'assisted' and 'off' or 'assisted'
  state.assists.reset(state.pilot)
  say('Waler assists ' .. (state.pilot.mode == 'assisted' and 'on' or 'off. Simulation. Manual collective and full wind.'), 3)
end

local function toggleRealistic()
  if not state or v.mpVehicleType == 'R' then return end
  if state.pilot.mode == 'realistic' then return toggleAssists() end
  state.pilot.mode = 'realistic'
  state.assists.reset(state.pilot)
  say('Waler Realistic. Rate damping, manual collective and full wind.', 4)
end

-- A joystick's throttle as the collective lever, 0 to 1 (the collective lever axis).
local function setThrottle(place) throttle = math.max(0, math.min(1, tonumber(place) or 0)) end

-- The wheel brakes, 0 to 1 (the Wheel brakes key or axis).
local function setBrake(place) brakeKey = math.max(0, math.min(1, tonumber(place) or 0)) end

-- Starts or stops the engines (the Engines key). In the air, stopping them takes a second press within three seconds.
local function toggleEngines()
  if not state or v.mpVehicleType == 'R' then return end
  local e = state.engines
  if e.on then
    if state.airborne and not (askedAt and clock - askedAt <= 3) then
      askedAt = clock
      return say('Waler: you are flying. Press again to stop the engines.', 3)
    end
    askedAt = nil
    e.on = false
    return say('Waler engines stopping', 3)
  end
  local d = state.damage
  if d and d.rotors[1] == 0 and d.rotors[2] == 0 then return say('Waler: both rotors are gone. Repair it first.', 5) end
  if d and d.engines[1] == 0 and d.engines[2] == 0 then return say('Waler: both engines are wrecked. Repair it first.', 5) end
  local fuel = tank()
  if fuel and fuel.remainingVolume <= 0.5 then return say('Waler: the tank is empty. Refuel first.', 5) end
  e.on, replay = true, true
  say('Waler engines starting. Wait for the rotors to reach full speed.', 5)
end

-- The dash's caution lights that showStatus puts into words. The last three are always lit with the rotors stopped.
local CAUTIONS = {
  { 'fire1', 'left engine wrecked' }, { 'fire2', 'right engine wrecked' }, { 'fuel', 'fuel is low' }, { 'doors', 'a door is open' },
  { 'ramp', 'the ramp is down' }, { 'oil', 'oil pressure', true }, { 'rpm', 'rotor speed', true }, { 'hyd', 'hydraulics', true },
}
local MODE_NAMES = { assisted = 'Assisted', realistic = 'Realistic', off = 'Simulation' }

-- Reads the helicopter's state out in a short message (a click on the right centre screen).
local function showStatus()
  if not state or v.mpVehicleType == 'R' then return end
  local e, fuel = electrics.values, tank()
  local engines = not state.engines.on and 'off' or e.efh_starting == 1 and 'starting' or 'on'
  local words = { string.format('Waler: engines %s, rotors %.0f RPM.', engines, e.efh_rpm or 0) }
  if fuel then words[#words + 1] = string.format('Fuel %.0f L.', fuel.remainingVolume) end
  words[#words + 1] = MODE_NAMES[state.pilot.mode] .. ' flight.'
  if not state.airborne then
    words[#words + 1] = 'On the ground, ' .. ((e.parkingbrake or 0) > 0 and 'parked.' or 'brakes off.')
  else
    words[#words + 1] = clearance and string.format('%.0f m above the ground,', math.max(0, clearance)) or 'More than 40 m up,'
    local climb = e.efh_vsi or 0
    words[#words + 1] = math.abs(climb) < 0.3 and 'level.' or string.format('%s at %.1f m/s.', climb > 0 and 'climbing' or 'coming down', math.abs(climb))
  end
  local running, wrong = state.engines.on or state.airborne, {}
  for _, c in ipairs(CAUTIONS) do
    if e['efh_w_' .. c[1]] == 1 and (running or not c[3]) then wrong[#wrong + 1] = c[2] end
  end
  if #wrong > 0 then words[#words + 1] = 'Check: ' .. table.concat(wrong, ', ') .. '.' end
  say(table.concat(words, ' '), 8)
end

M.init = init
M.reset = reset
M.updateGFX = updateGFX
M.toggleRealistic = toggleRealistic
M.toggleAssists = toggleAssists
M.toggleEngines = toggleEngines
M.showStatus = showStatus
M.setBrake = setBrake
M.setThrottle = setThrottle

return M
