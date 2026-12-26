-- efRocketFlight: flies MadMerick's EF-4 test rocket (docs/ROCKET.md). The game glue only: it reads the pilot's controls and
-- where the rocket is, hands them to lua/vehicle/earthFreightRocket/flight.lua and pushes every node alike, the way the
-- Waler and the Jahash are flown. It also shows the flame and the re-entry glow, plays the sounds, tells the pilot how high
-- and how fast it is, and writes to the log how the frame holds together on the way up. Its engines are off after spawning.
local M = {}
M.type = 'auxiliary'
M.defaultOrder = 60

local STEP = 1 / 2000            -- one physics step
local PRESSED = 0.02             -- metres a leg is pushed in by when it carries weight
local FEET, FLAMES = 4, 5
local REACH, FEEL_BELOW = 6000, 15000      -- metres the ground is felt for, and from how high above where it last stood
local REST = 0.08                -- a stick this near its middle is let go
local MARKS = { 100, 1000, 5000, 10000, 20000, 50000, 100000, 150000, 200000, 250000 }     -- heights noted in the log
local SOUNDS = {
  rumble = '/vehicles/ef_rocket/sounds/rumble.ogg', wind = '/vehicles/ef_jahash/sounds/wind.ogg',
  thump = '/vehicles/ef_jahash/sounds/gear_thump.ogg',
}

local flight, s
local nodes, cids, rest, weighed = nil, {}, {}, 0
local lastF, lastU, lastS
local ours, greeted, replay = false, false, false
local clock, askedAt, hudAt, warned = 0, nil, 0, false
local startZ, onGround, still, lastHeight = nil, false, 0, 0
local leverAxis
local loops, thump, standing = nil, nil, 1
local glowNow, flicker = 0, 0

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end
local function round(x, step) return math.floor(x / step + 0.5) * step end      -- online, every value that changes is sent
local function say(words, seconds) if gui and gui.message then gui.message('Rocket: ' .. words, seconds, 'efRocket') end end
local function shown(name) return tonumber(electrics.values[name]) or 0 end

local function addInput(name)
  input.state[name] = { val = 0, filter = 0, smootherKBD = newTemporalSmoothing(2.9, 2, 5, 0),
                        smootherPAD = newTemporalSmoothing(10, 10, nil, 0), minLimit = -1, maxLimit = 1 }
end

local function value(name)
  local x = clamp(tonumber(electrics.values[name .. '_input']) or 0, -1, 1)
  return math.abs(x) < REST and 0 or x
end

local function nodeList(dt)
  weighed = weighed + (dt or 0)
  if nodes and weighed < 1 then return nodes end
  weighed = 0
  if not nodes then
    nodes = {}
    for _, n in pairs(v.data.nodes) do
      nodes[#nodes + 1] = { cid = n.cid }
      if n.name then cids[n.name], rest[n.name] = n.cid, n.pos or (n.posX and { x = n.posX, y = n.posY, z = n.posZ }) end
    end
  end
  for _, n in ipairs(nodes) do n.mass = obj:getNodeMass(n.cid) end
  return nodes
end

-- How far below pos the ground is, or nil with nothing in reach.
local function groundBelow(pos)
  local ok, d = pcall(function() return obj:castRayStatic(pos, vec3(0, 0, -1), REACH) end)
  return ok and type(d) == 'number' and d < REACH and d or nil
end

-- How many legs carry weight.
local function legsDown(u)
  local base, down = obj:getNodePosition(cids.a0), 0
  for leg = 1, FEET do
    if (base - obj:getNodePosition(cids['s' .. leg])):dot(u) < rest.a0.z - rest['s' .. leg].z - PRESSED then down = down + 1 end
  end
  return down
end

-- Sounds and sights: on the pilot's own copy and on another player's alike, from the electrics values.
local function source(name, kind, node)
  local ok, id = pcall(function() return obj:createSFXSource2(SOUNDS[name], kind, '', cids[node], 0) end)
  if ok then return id end
  log('W', 'efRocketFlight', 'no ' .. name .. ' sound: ' .. tostring(id))
end

local function startSounds()
  if loops then return end
  nodeList()
  loops = {}
  for name, node in pairs({ rumble = 'a0', wind = 'a3' }) do
    local id = source(name, 'AudioDefaultLoop3D', node)
    if id then obj:setVolumePitchCT(id, 0, 1, 0, 0); obj:playSFX(id); loops[name] = id end
  end
end

local function show(dt)
  local e, power = electrics.values, shown('efr_power')
  -- The flame's length, trembling between two neighbours.
  flicker = flicker + dt
  local at = power * FLAMES + (flicker % 0.09 < 0.03 and -0.35 or 0)
  local length = power <= 0 and 0 or clamp(math.ceil(at), 1, FLAMES)
  for i = 1, FLAMES do e['efr_flame_' .. i] = i == length and 1 or 0 end
  if power > 0 or shown('efr_air') > 1 then startSounds() end
  if replay and loops then
    replay = false
    for _, id in pairs(loops) do obj:playSFX(id) end
  end
  if loops then
    if loops.rumble then obj:setVolumePitchCT(loops.rumble, power > 0 and 0.35 + 0.65 * power or 0, 0.8 + 0.3 * power, 0, 0) end
    if loops.wind then obj:setVolumePitchCT(loops.wind, clamp(shown('efr_air') / 12, 0, 1) * 0.8, 0.7 + clamp(shown('efr_air') / 60, 0, 1) * 0.6, 0, 0) end
  end
  local down = shown('efr_down')
  if standing == 0 and down > 0 then
    if thump == nil then nodeList(); thump = source('thump', 'AudioDefault3D', 'a0') or false end
    if thump then obj:setVolume(thump, clamp(down, 0.3, 1)); obj:playSFX(thump) end
  end
  standing = down
end

-- Smoke and dust, blown out from under it near the ground.
local function dust(height, power)
  if power <= 0 or height > 40 or not obj.addParticleByNodesRelative then return end
  for leg = 1, FEET do
    pcall(obj.addParticleByNodesRelative, obj, cids['s' .. leg], cids.a0, -12 * power, 43, 0, 1)
  end
end

-- How far the frame is out of shape (m): the length of the hull against how it was built.
local function strain()
  local worst = 0
  for _, pair in ipairs({ { 'a0', 'tip' }, { 'r0_0', 'r3_4' }, { 'r0_2', 'r3_6' } }) do
    local a, b = rest[pair[1]], rest[pair[2]]
    local built = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
    worst = math.max(worst, math.abs((obj:getNodePosition(cids[pair[1]]) - obj:getNodePosition(cids[pair[2]])):length() - built))
  end
  return worst
end

local function note(pos, height, speed, now, dt)
  for _, mark in ipairs(MARKS) do
    if (lastHeight < mark) ~= (height < mark) then
      log('I', 'efRocketFlight', string.format('%s %d m: z %.0f, %.0f m/s, %.0f%% fuel, out of shape by %.4f m, %.0f frames a second',
        height > lastHeight and 'up past' or 'down past', mark, pos.z, speed, now.fuel * 100, strain(), 1 / dt))
    end
  end
  lastHeight = height
end

local function far(m) return m < 1000 and string.format('%.0f m', m) or m < 10000 and string.format('%.1f km', m / 1000) or string.format('%.0f km', m / 1000) end

local function hud(height, now, dt)
  hudAt = hudAt + dt
  if hudAt < 0.25 or not gui or not gui.message or playerInfo and playerInfo.anyPlayerSeated == false then return end
  hudAt = 0
  local way = math.abs(now.climb) < 1 and 'holding' or string.format('%s %.0f km/h', now.climb > 0 and 'climbing' or 'falling', math.abs(now.climb) * 3.6)
  gui.message(string.format('%s up, %s. Engines %.0f%%. Fuel %.0f%%.%s', far(math.max(0, height)), way, now.power * 100, now.fuel * 100,
    now.belly and ' Belly first, braking on the air.' or now.returning and now.climb < 0 and ' Coming home by itself.' or ''), 1.5, 'efRocketHud')
end

-- Tells the career's dash which flight mode is on (EarthFreightFlightMode in app.js).
local toldMode, toldWait = nil, 0
local function tellMode(dt)
  if not guihooks or not guihooks.trigger or playerInfo and playerInfo.anyPlayerSeated == false then toldMode = nil; return end
  toldWait = toldWait + dt
  local mode = s.mode == 'assisted' and 'steady' or 'hands'
  if mode == toldMode and toldWait < 0.5 then return end
  toldMode, toldWait = mode, 0
  guihooks.trigger('EarthFreightFlightMode', { craft = 'Rocket', mode = mode })
end

local function fresh()
  nodes, cids, rest = nil, {}, {}
  lastF, askedAt, startZ, leverAxis = nil, nil, nil, nil
  onGround, still, lastHeight, glowNow, warned = false, 0, 0, 0, false
  for _, name in ipairs({ 'power', 'glow', 'air', 'down', 'flame_1', 'flame_2', 'flame_3', 'flame_4', 'flame_5' }) do electrics.values['efr_' .. name] = 0 end
  electrics.values.efr_down, standing = 1, 1
end

local function init()
  local ok, mod = pcall(require, 'earthFreightRocket/flight')
  if not ok or type(mod) ~= 'table' then log('E', 'efRocketFlight', 'could not load the flight maths: ' .. tostring(mod)); return end
  flight, s = mod, mod.new()
  for _, name in ipairs({ 'efr_climb', 'efr_pitch', 'efr_roll', 'efr_yaw' }) do addInput(name) end
  fresh()
end

-- A reset stands it up again with a full tank, its engines as they were.
local function reset()
  if not flight then return end
  local on, mode = s.on, s.mode
  s = flight.new()
  s.on, s.mode, replay = on, mode, true
  fresh()
end

-- Online, every player's game also has a copy of everyone else's, which BeamMP moves by itself.
local function isOurs()
  if v.mpVehicleType == 'R' then return false end
  if not ours then ours = not playerInfo or playerInfo.anyPlayerSeated == true end
  return ours
end

local function vec(t) return vec3(t.x, t.y, t.z) end

local function updateGFX(dt)
  if not flight or not dt or dt <= 0 or dt > 0.2 then return end
  clock = clock + dt
  if not isOurs() then return show(dt) end
  if not greeted then
    greeted = true
    say('press I to light the engines, then hold W to climb.', 12)
  end
  local pos, vel = obj:getPosition(), obj:getVelocity()
  local f, u = obj:getDirectionVector():normalized(), obj:getDirectionVectorUp():normalized()
  local side = f:cross(u)
  local w = vec3(0, 0, 0)        -- how fast it turns, from how its axes moved since the last frame
  if lastF then w = (lastF:cross(f) + lastU:cross(u) + lastS:cross(side)) * (0.5 / dt) end
  lastF, lastU, lastS = f, u, side

  local list, points = nodeList(dt), {}
  for i, n in ipairs(list) do points[i] = { pos = obj:getNodePosition(n.cid), mass = n.mass } end
  local total, mid, I = flight.massProperties(points)
  if not total or not cids.a0 or not cids.tip then return end

  -- The base's height above the ground: felt when near it, and measured from where it last stood when not.
  local base = pos + obj:getNodePosition(cids.a0)
  local feet = rest.a0.z * u.z
  local below = (not startZ or base.z - startZ < FEEL_BELOW) and groundBelow(base)
  startZ = startZ or base.z - (below or feet)
  local height = (below or base.z - startZ) - feet

  local legs = legsDown(u)
  local was = onGround
  onGround = legs >= 2 and vel:length() < 8
  -- Resting on something one-sided: with the pilot holding it down and nothing moving, it has landed.
  local up = value('efr_climb')
  still = up < 0 and legs >= 1 and vel:length() < 0.3 and still + dt or 0
  if still > 0.5 then onGround = true end
  if onGround then startZ = base.z - (below or feet) end
  if onGround ~= was then electrics.values.efr_down = onGround and round(clamp(-vel.z / 3, 0.1, 1), 0.05) or 0 end

  local F, T, now = flight.update(s, { up = up, forward = value('efr_pitch'), right = value('efr_roll'), yaw = value('efr_yaw'), lever = leverAxis },
    { vel = vel, w = w, f = f, u = u, total = total, I = I, z = pos.z, height = height, onGround = onGround }, dt)
  local push, alpha = flight.rigidPush(F, T, total, I)
  push, alpha = vec(push) * dt, vec(alpha) * dt
  local m = vec(mid)
  for i, n in ipairs(list) do
    obj:applyForceVector(n.cid, (push + alpha:cross(points[i].pos - m)) * (n.mass / STEP))
  end

  glowNow = glowNow + (now.glow - glowNow) * math.min(1, dt * 2)
  local e = electrics.values
  e.efr_power = s.on and s.fuel > 0 and round(math.max(now.power, 0.01), 0.01) or round(now.power, 0.01)
  e.efr_glow = glowNow > 1.5 and 2 or glowNow > 0.4 and 1 or 0
  e.efr_air = round(now.air, 1)
  if now.fuel < 0.12 and not warned and not onGround then warned = true; say('fuel is low. Let go of W and let it bring you down.', 8) end
  if now.fuel > 0.2 then warned = false end
  dust(height, now.power)
  hud(height, now, dt)
  note(pos, height, now.speed, now, dt)
  tellMode(dt)
  show(dt)
end

-- The keys and buttons ---------------------------------------------------------------------------------------------------
-- Lights or stops the engines. In the air, stopping them takes a second press within three seconds.
local function toggleEngines()
  if not flight or v.mpVehicleType == 'R' then return end
  if s.on then
    if not onGround and not (askedAt and clock - askedAt <= 3) then
      askedAt = clock
      return say('you are flying. Press again to stop the engines.', 3)
    end
    s.on = false
    return say('engines off. It refuels while it stands.', 4)
  end
  if s.fuel <= 0.01 then return say('the tank is empty.', 4) end
  s.on, replay = true, true
  say('engines lit. Hold W to climb, for as long as you dare. Let go and it comes home by itself. Hold S to set it down.', 10)
end

local function toggleMode()
  if not flight or v.mpVehicleType == 'R' then return end
  s.mode = s.mode == 'assisted' and 'simulation' or 'assisted'
  leverAxis = nil
  say(s.mode == 'assisted' and 'Assisted. Let go and it holds still, or comes home and stops above the ground.'
    or 'by hand. W and S move the throttle, the stick turns it, and nothing lands it but you.', 6)
end

M.init = init
M.reset = reset
M.updateGFX = updateGFX
M.toggleEngines = toggleEngines
M.toggleMode = toggleMode
M.setLever = function(place) leverAxis = clamp(tonumber(place) or 0, 0, 1) end      -- a joystick's throttle, when flying by hand

return M
