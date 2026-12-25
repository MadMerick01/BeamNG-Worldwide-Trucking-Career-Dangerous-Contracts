-- efPlaneFlight: flies MadMerick's EF-3 Jahash (docs/PLANE.md). The game glue only: it reads the pilot's controls and where
-- the aircraft is, hands them to lua/vehicle/earthFreightPlane (the wing, tail and propeller, the engine, the assists and
-- the wheels) and pushes every node so the whole aircraft moves and turns as one, the way the Waler is flown. It also moves
-- the surfaces and the hatch, spins the propeller, plays the sounds, burns the fuel and works the brakes and the nose
-- wheel. The engine is off after spawning; the Engine key starts it.
local M = {}
M.type = 'auxiliary'
M.defaultOrder = 60

local STEP = 1 / 2000            -- one physics step
local FLAP_SECONDS = 4           -- the flaps from up to full
local SURFACE_RATE = 2.4         -- full travels a second for the other surfaces: about 60 degrees a second
local HATCH_SECONDS = 4
local LEVER_RATE = 0.6           -- how fast the power keys move the lever
local LEVER_REST = 0.08          -- a sprung stick this near its middle leaves the lever alone
local OUT = 0.033                -- a main leg hanging this much (m) further than when parked empty is off the ground
local NOTCHES = { 0, 0.5, 1 }
-- Where the frame is measured from: a node near the middle, and its place in the model (aft and up).
local MIDDLE = 'c1fc'

local function load(name, folder)
  local ok, mod = pcall(require, (folder or 'earthFreightPlane') .. '/' .. name)
  if ok and type(mod) == 'table' then return mod end
  log('E', 'efPlaneFlight', 'could not load ' .. name .. ': ' .. tostring(mod))
end

local parts                      -- the maths files, by name
local fly, engine, pilot         -- the air, the engine and the assists, as they stand
local nodes, cids, rest, weighed = nil, {}, {}, 0
local lastF, lastU, lastS
local ours, replay = false, false
local lever, notch, flap, brakeKey, steer = 0, 1, 0, 0, 0
local surfaces = { elevator = 0, aileron = 0, rudder = 0 }
local controls = {}
local hatchTo
local reversing = false
local angle, starter, cranking = 0, 0, false
local loops, knocks, levels = nil, {}, {}
local hatchSeen, hatchStill = 0, 1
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
      nodes[#nodes + 1] = { cid = n.cid }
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

-- Whether a main wheel carries weight: how far its leg hangs below the cabin roof, against how it stands when parked.
local function onWheel(side, u)
  local foot, roof = 'g' .. side .. '_p', 'c2r' .. side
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
    local id = source(name, 'AudioDefaultLoop3D', name == 'hatch_motor' and 't0fc' or name == 'stall' and 'c0rc' or 'hub')
    if id then obj:setVolumePitchCT(id, 0, 1, 0, 0); obj:playSFX(id); loops[name] = id end
  end
end

local function knock(name, node)
  if knocks[name] == nil then knocks[name] = source(name, 'AudioDefault3D', node) or false end
  if knocks[name] then obj:setVolume(knocks[name], 0.8); obj:playSFX(knocks[name]) end
end

-- What everyone sees and hears, on the pilot's own copy and on another player's alike: it all follows electrics values.
local function show(dt)
  local sound = parts.sound
  local rpm, ng, share = shown('efj_rpm'), shown('efj_ng'), shown('efj_power')
  angle = sound.turn(angle, rpm, dt)
  electrics.values.efj_prop = angle
  electrics.values.efj_blur = rpm >= sound.BLUR_RPM and 1 or 0
  local starting = shown('efj_starting') > 0
  local hatch = shown('efj_hatch')
  if starting or ng > 0.01 or hatch ~= hatchSeen then startSounds() end
  if starting and not cranking then knock('engine_start', 'hub') end
  starter, cranking = sound.fadeStarter(starter, starting, dt), starting
  if hatch ~= hatchSeen then
    if hatchSeen <= 0 or hatch <= 0 or hatch >= 1 then knock('hatch_latch', 't0fc') end
    hatchStill = 0
  else hatchStill = hatchStill + dt end
  hatchSeen = hatch
  if not loops then return end
  if replay then
    replay = false
    for _, id in pairs(loops) do obj:playSFX(id) end
  end
  -- Online the hatch moves in steps, so its motor runs on a moment between them.
  sound.levels(levels, rpm, share, ng, starter, shown('efj_stall') > 0, hatchStill < 0.25 and hatch > 0 and hatch < 1)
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

local function fresh()
  fly, pilot = parts.flight.new(), parts.assists.new()
  nodes, lastF, askedAt, sentBrake, hatchTo = nil, nil, nil, nil, nil
  brakeKey, steer, reversing = 0, 0, false
  surfaces.elevator, surfaces.aileron, surfaces.rudder = 0, 0, 0
end

local function init()
  parts = {}
  for _, name in ipairs({ 'flight', 'engine', 'ground', 'assists', 'body', 'sound' }) do
    parts[name] = load(name)
    if not parts[name] then parts = nil; return end
  end
  parts.maths = load('flight', 'earthFreightHeli')
  if not parts.maths then parts = nil; return end
  engine = parts.engine.new()
  fresh()
  lever, notch, flap = 0, 1, 0
  for _, name in ipairs({ 'efj_pitch', 'efj_roll', 'efj_yaw', 'efj_lever' }) do addInput(name) end
  for _, name in ipairs({ 'prop', 'blur', 'flap', 'aileron', 'elevator', 'rudder', 'hatch', 'steer', 'rpm', 'ng', 'power', 'starting', 'stall' }) do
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
  for i, n in ipairs(list) do points[i] = { pos = obj:getNodePosition(n.cid), mass = n.mass } end
  local total, mid, I = maths.massProperties(points)
  if not total or not cids[MIDDLE] or not cids.hub then return end
  local m = vec(mid)
  local from = m - obj:getNodePosition(cids[MIDDLE])
  local weight = { mass = total, aft = rest[MIDDLE].y - from:dot(f), height = rest[MIDDLE].z + from:dot(u) }

  local left, right = onWheel('l', u), onWheel('r', u)
  local onGround = left or right
  airborne = not onGround
  local below = groundBelow(pos)
  local height = below and math.max(0, below + (m.z - weight.height * u.z))      -- of the wheels
  local speed = vel:length()
  local along, across, down = vel:dot(f), vel:dot(s), -vel:dot(u)

  -- The power lever: the keys nudge it, a joystick sets it.
  local key = value('efj_lever')
  if math.abs(key) < LEVER_REST then key = 0 end
  if key ~= 0 then lever = clamp(lever + key * LEVER_RATE * dt, 0, 1) end
  local brake, park, wantSteer, back = parts.ground.controls(
    { yaw = value('efj_yaw'), brake = brakeKey, lever = lever, back = -key },
    { onGround = onGround, speed = along, running = engine.lit, assisted = pilot.on })
  -- The blades stay in reverse until the power has died away, or letting go would throw it forward.
  reversing = back > 0 or reversing and onGround and lever < parts.ground.OPEN and engine.share > 0.08
  steer = parts.ground.steer(steer, wantSteer, dt)

  local rho = parts.body.density(pos.z)
  local fuel = tank()
  local run = parts.engine.step(engine, math.max(lever, back * 0.7), rho / 1.225, not fuel or fuel.remainingVolume - burnt > 0.3, dt)

  local moving = speed > 3
  local a = { speed = speed, alpha = moving and math.atan2(down, along) or 0, beta = moving and math.atan2(across, math.max(1, along)) or 0,
              bank = math.atan2(-s.z, u.z), nose = math.asin(clamp(f.z, -1, 1)), climb = moving and math.asin(clamp(vel.z / speed, -1, 1)) or 0,
              p = w:dot(f), q = w:dot(s), r = -w:dot(u), onGround = onGround, height = height }
  local ele, ail, rud = parts.assists.step(pilot, value('efj_pitch'), value('efj_roll'), value('efj_yaw'), a, dt)
  local most = SURFACE_RATE * dt
  surfaces.elevator = towards(surfaces.elevator, ele, most)
  surfaces.aileron = towards(surfaces.aileron, ail, most)
  surfaces.rudder = towards(surfaces.rudder, rud, most)
  flap = towards(flap, NOTCHES[notch], dt / FLAP_SECONDS)

  local c = controls
  c.power, c.elevator, c.aileron, c.rudder, c.flap = run.power, surfaces.elevator, surfaces.aileron, surfaces.rudder, flap
  c.feather, c.reverse, c.leftGround, c.rightGround = not run.running, reversing, left, right
  local push, spin = parts.body.push(fly, weight, { vel = vel, w = w, f = f, u = u, I = I, rho = rho, agl = height and height + 2.86 }, c, dt, maths.solve3)
  push, spin = vec(push), vec(spin)
  for i, n in ipairs(list) do
    obj:applyForceVector(n.cid, (push + spin:cross(points[i].pos - m)) * (n.mass / STEP))
  end

  moveHatch(dt)
  local e = electrics.values
  e.efj_elevator, e.efj_aileron, e.efj_rudder = round(surfaces.elevator, 0.01), round(surfaces.aileron, 0.01), round(surfaces.rudder, 0.01)
  e.efj_flap, e.efj_steer = round(flap, 0.01), round(steer, 0.01)
  e.efj_rpm, e.efj_ng, e.efj_power = round(run.rpm, 5), round(run.ng, 0.01), round(run.power / parts.engine.MAX_POWER, 0.01)
  e.efj_starting = run.starting and 1 or 0
  e.efj_stall = airborne and speed > 15 and a.alpha > parts.sound.WAILS and 1 or 0
  burn(fuel, run.flow * dt / parts.engine.FUEL_KG_PER_LITRE, dt)
  brakes(brake, park, dt)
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
  local fuel = tank()
  if fuel and fuel.remainingVolume <= 0.3 then return say('the tank is empty. Refuel first.', 5) end
  engine.on, replay, lever = true, true, 0
  say('engine starting. Then hold W for power, and pull back with Down at about 110 km/h.', 8)
end

local function toggleAssists()
  if not parts then return end
  parts.assists.toggle(pilot, value('efj_pitch'))
  say('assists ' .. (pilot.on and 'on. Let go of the stick and it flies level.' or 'off. The stick moves the surfaces.'), 4)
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
M.toggleAssists = toggleAssists
M.toggleHatch = toggleHatch
M.moveFlaps = moveFlaps
M.moveTrim = moveTrim
M.setLever = function(place) lever = clamp(tonumber(place) or 0, 0, 1) end      -- a joystick's throttle
M.setBrake = function(place) brakeKey = clamp(tonumber(place) or 0, 0, 1) end

return M
