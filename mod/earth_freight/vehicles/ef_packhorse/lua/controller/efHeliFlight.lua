-- efHeliFlight: flies MadMerick's EF-2 Packhorse (milestone 1, docs/HELICOPTER.md). The game glue only: it reads the
-- pilot's controls and where the helicopter is, hands them to lua/vehicle/earthFreightHeli/flight.lua (which runs the
-- two rotors, the mixer and the assists) and pushes every node so the whole helicopter moves and turns as one, the
-- way the Hover Rhino is flown. It also turns the rotor blades, plays the sounds, burns the fuel and works the wheel brakes
-- and the front wheels' steering. The engines are off after spawning; the Engines key starts them.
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
local ours = false
local weighed = 0   -- seconds since the nodes were last weighed
local sound, angle = nil, 0
local throttle   -- a joystick throttle's place, 0 to 1, once it has moved
local replay = false   -- start the loops again on the next frame
local brakeKey = 0      -- the wheel brake key or axis, 0 to 1
local burnt, burnWait = 0, 0     -- litres used but not yet taken from the tank, and seconds since they last were
local sentBrake, sentPark, sentAt   -- what the wheels were last told, and seconds since
local askedAt           -- when stopping the engines in the air was last asked for
local clock, greeted, warned = 0, false, false
local loops   -- the playing sounds: name to sound id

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
  if nodes then return nodes end
  nodes, hubs, weighed = {}, {}, 0
  for _, n in pairs(v.data.nodes) do
    nodes[#nodes + 1] = { cid = n.cid, mass = obj:getNodeMass(n.cid) }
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

-- Starts the four loops, silent, on the front hub (the turbines on the rear one, where the engines are). Once only: a
-- reset keeps them.
local function startSounds()
  if loops or not sound then return end
  loops = {}
  nodeList()
  for _, name in ipairs({ 'rotor', 'rotor_slow', 'slap', 'turbine' }) do
    local ok, err = pcall(function()
      local id = obj:createSFXSource2('/vehicles/ef_packhorse/sounds/' .. name .. '.ogg', 'AudioDefaultLoop3D', '',
                                      name == 'turbine' and hubs.rear or hubs.front, 0)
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

-- What everyone sees and hears: the blades' angle, the blur discs and the sounds.
-- turbines = how fast the engines turn, 0 to 1.
local function showRotors(rpm, kw, turbines, dt)
  if not sound then return end
  angle = sound.turn(angle, rpm, dt)
  electrics.values.efh_rotor = angle
  electrics.values.efh_blur = rpm >= sound.BLUR_RPM and 1 or 0
  if replay then restartSounds() end
  if rpm > 0 or turbines > 0.01 then startSounds() end
  for name, level in pairs(loops and sound.levels(rpm, kw, turbines) or {}) do
    if loops[name] then obj:setVolumePitchCT(loops[name], level[1], level[2], 0, 0) end
  end
end

-- Rounded, because online every value that changes is sent to the other players.
local function round(x, step) return math.floor(x / step + 0.5) * step end

-- The dash's needles: speed (km/h), height above sea level (m), climb (m/s), heading (degrees from north) and lean
-- (degrees, right positive). s points to the helicopter's right.
local function showGauges(pos, vel, f, s)
  local e = electrics.values
  e.efh_aspd = math.min(300, round(vel:length() * 3.6, 1))
  e.efh_alt = round(pos.z, 1)
  e.efh_vsi = math.max(-15, math.min(15, round(vel.z, 0.1)))
  e.efh_heading = round(math.deg(math.atan2(f.x, f.y)), 1) % 360
  e.efh_roll = round(-math.deg(math.asin(math.max(-1, math.min(1, s.z)))), 0.5)
end

-- Another player's Packhorse: BeamMP passes on their rotor speed. Until it does, one marked as theirs just turns.
local function showTheirs(dt)
  local rpm = tonumber(electrics.values.efh_rpm) or (v.mpVehicleType == 'R' and sound and sound.FULL_RPM) or 0
  local turbines = tonumber(electrics.values.efh_ng) or (sound and rpm / sound.FULL_RPM) or 0
  showRotors(rpm, tonumber(electrics.values.efh_power_kw) or 0, turbines, dt)
end

local function say(words, seconds) if gui and gui.message then gui.message(words, seconds, 'efHeli') end end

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
  if share > 0.12 then warned = false
  elseif not warned and litres > 0 then
    warned = true
    say('Packhorse: fuel is low. Land and refuel soon.', 8)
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
  local s = flight.new(from.rotor, from.mixer, from.assists, from.turbine, from.ground)
  s.modules = from
  return s
end

local function init()
  sound = load('sound')
  electrics.values.efh_rotor, electrics.values.efh_blur = 0, 0
  flight = load('flight')
  electrics.values.efh_ng, electrics.values.efh_steer = 0, 0
  local parts = {}
  for _, name in ipairs({ 'rotor', 'mixer', 'assists', 'turbine', 'ground' }) do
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
  nodes, lastF, replay, sentBrake, askedAt, brakeKey = nil, nil, true, nil, nil, 0
end

local function value(name) return tonumber(electrics.values[name .. '_input']) or 0 end

-- Whether this copy is the player's to fly. Online, every player's game also has a copy of everyone else's Packhorse,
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
    return showTheirs(dt)
  end
  if not greeted then
    greeted = true
    if not state.engines.on then say('Packhorse: press I to start the engines. They take about 20 seconds.', 10) end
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
  local front, rear = obj:getNodePosition(hubs.front), obj:getNodePosition(hubs.rear)
  local below = groundBelow(pos)
  local body = {
    vel = vel, w = w, f = f, u = u, mid = mid, total = total, I = I, z = pos.z,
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
  local m = vec(mid)
  for i, n in ipairs(list) do
    obj:applyForceVector(n.cid, (push + alpha:cross(at[i] - m)) * (n.mass / STEP))
  end

  electrics.values.efh_rpm = readings.rpm
  electrics.values.efh_lever = readings.lever
  electrics.values.efh_power_kw = readings.power / 1000
  electrics.values.efh_assists = state.pilot.mode == 'assisted' and 1 or 0
  electrics.values.efh_ng = round(readings.engines.ng, 0.01)
  electrics.values.efh_steer = round(readings.steer, 0.01)
  burn(fuel, readings.engines.flow * dt / state.turbine.FUEL_KG_PER_LITRE, dt)
  brakes(readings.wheels.brake, readings.wheels.park, dt)
  showRotors(readings.rpm, readings.power / 1000, readings.engines.ng, dt)
  showGauges(pos, vel, f, s)
end

-- Assists on and off (the Assists key).
local function toggleAssists()
  if not state then return end
  state.pilot.mode = state.pilot.mode == 'assisted' and 'off' or 'assisted'
  state.assists.reset(state.pilot)
  say('Packhorse assists ' .. (state.pilot.mode == 'assisted' and 'on' or 'off'), 3)
end

-- A joystick's throttle as the collective lever, 0 to 1 (the collective lever axis).
local function setThrottle(place) throttle = math.max(0, math.min(1, tonumber(place) or 0)) end

-- The wheel brakes, 0 to 1 (the Wheel brakes key or axis).
local function setBrake(place) brakeKey = math.max(0, math.min(1, tonumber(place) or 0)) end

-- Starts or stops the engines (the Engines key). In the air, stopping them takes a second press within three seconds.
local function toggleEngines()
  if not state then return end
  local e = state.engines
  if e.on then
    if state.airborne and not (askedAt and clock - askedAt <= 3) then
      askedAt = clock
      return say('Packhorse: you are flying. Press again to stop the engines.', 3)
    end
    e.on = false
    return say('Packhorse engines stopping', 3)
  end
  local fuel = tank()
  if fuel and fuel.remainingVolume <= 0.5 then return say('Packhorse: the tank is empty. Refuel first.', 5) end
  e.on, replay = true, true
  say('Packhorse engines starting. Wait for the rotors to reach full speed.', 5)
end

M.init = init
M.reset = reset
M.updateGFX = updateGFX
M.toggleAssists = toggleAssists
M.toggleEngines = toggleEngines
M.setBrake = setBrake
M.setThrottle = setThrottle

return M
