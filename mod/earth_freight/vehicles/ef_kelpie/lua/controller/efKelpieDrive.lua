-- efKelpieDrive: drives MadMerick's EF-5 Kelpie tug barge (docs/KELPIE.md) and opens its bow. The game glue only: it
-- reads the driver's throttle, brake and steering, finds how much of the hull is in the water, hands them to
-- lua/vehicle/earthFreightKelpie/drive.lua and pushes every node alike, the way the aircraft are flown. The game floats the
-- hull by itself. The bow (earthFreightKelpie/bow.lua): O swings the doors out and lays the ramp down, or folds it back up.
-- Its place is one electrics value, efk_open, which turns the doors' and ramp's meshes and sets the length of the struts
-- that hold the ramp's solid nodes, so a truck can drive up it. Another player's copy follows that value too.
local M = {}
M.type = 'auxiliary'
M.defaultOrder = 60

local drive = require('earthFreightKelpie/drive')
local bow = require('earthFreightKelpie/bow')

local STEP = 1 / 2000            -- one physics step
local OPEN_BELOW = 3             -- m/s: the bow opens only this slowly
local RADAR_TURN = 144           -- degrees a second the radar scanner turns (24 rpm)
local PLACE_FOR, PLACE_EVERY = 2.5, 0.2   -- seconds: how long, and how often, U puts the walker back on the deck
local BOTTOM = { k = true, bl = true, br = true }   -- the hull nodes whose wetting says how much it floats
local SOUNDS = {
  engine = '/vehicles/ef_kelpie/sounds/diesel.ogg', motor = '/vehicles/ef_packhorse/sounds/ramp_motor.ogg',
  latch = '/vehicles/ef_packhorse/sounds/ramp_latch.ogg',
}

local s, nodes, bottom, struts, cids = nil, nil, {}, {}, {}
local moving, set, weighed = nil, nil, 0
local lastF, lastU, lastS, ours, greeted
local sounds, lastOpen, quiet = {}, 0, 0
local radar = 0
local waves = nil                -- the swell the hire has put on the sea (swell.lua), or nil for flat water
local told = false               -- whether the hire has been told the bow is open
local waveSync = 0               -- added to the sim time to match the water shader's clock (the hire card's slider)
local placing = nil              -- U: { left, next } while the walker is being put on the deck
local held = nil                 -- the autopilot: { throttle, brake, course, free } while it has the helm
local DECK_SPOT = { y = 2.5, out = 0.65, up = 1.0 }  -- U puts you here: open deck ahead of the engine casing, to port
local KEYS = 'W ahead, S slow and astern, A and D steer, O bow ramp, K autopilot, U walk the deck, C cameras.'

local function say(words, seconds) if gui and gui.message then gui.message('Kelpie: ' .. words, seconds or 5, 'efKelpie') end end
local function value(name) return tonumber(electrics.values[name]) or 0 end
local function vec(t) return vec3(t.x, t.y, t.z) end
local function spot(n) return n.pos or { x = n.posX, y = n.posY, z = n.posZ } end
local function role(name) return type(name) == 'string' and name:match('^h%d+(%a+)$') or nil end

-- Ours to sail, not another player's copy. It keeps sailing with nobody at the wheel, on the autopilot.
local function isOurs() return v.mpVehicleType ~= 'R' end
local function seated() return not playerInfo or playerInfo.anyPlayerSeated == true end

local function nodeList(dt)
  weighed = weighed + (dt or 0)
  if nodes and weighed < 1 then return nodes end
  weighed = 0
  if not nodes then
    nodes, bottom = {}, {}
    for _, n in pairs(v.data.nodes) do
      nodes[#nodes + 1] = { cid = n.cid }
      if n.name then cids[n.name] = n.cid end
      if BOTTOM[role(n.name)] then bottom[#bottom + 1] = n.cid end
    end
  end
  for _, n in ipairs(nodes) do n.mass = obj:getNodeMass(n.cid) end
  return nodes
end

-- The struts: every beam from a ramp node (r1.., r2..) to a node that stays put, with both ends where they were built.
local function findStruts()
  struts = {}
  for _, b in pairs(v.data.beams or {}) do
    local one, two = v.data.nodes[b.id1], v.data.nodes[b.id2]
    if one and two then
      local p1, p2 = bow.piece(one.name), bow.piece(two.name)
      if p2 and not p1 then one, two, p1 = two, one, p2 end
      if p1 and not bow.piece(two.name) then
        struts[#struts + 1] = { cid = b.cid, piece = p1, swings = spot(one), fixed = spot(two) }
      end
    end
  end
end

-- The meshes and the solid nodes to where the bow is now.
local function place(open)
  for name, x in pairs(bow.props(open)) do electrics.values[name] = x end
  if set == open then return end
  set = open
  for _, b in ipairs(struts) do
    local p = bow.swing(b.piece, b.swings, open)
    local x, y, z = p.x - b.fixed.x, p.y - b.fixed.y, p.z - b.fixed.z
    obj:setBeamLength(b.cid, math.sqrt(x * x + y * y + z * z))
  end
end

local function source(name, loop)
  if sounds[name] == nil then
    local ok, id = pcall(function()
      return obj:createSFXSource2(SOUNDS[name], loop and 'AudioDefaultLoop3D' or 'AudioDefault3D', '', cids.h16dc or 0, 0)
    end)
    sounds[name] = ok and id or false
    if sounds[name] and loop then obj:setVolumePitchCT(id, 0, 1, 0, 0); obj:playSFX(id) end
  end
  return sounds[name]
end

local function hear(open, power, speed, dt)
  if open ~= lastOpen then
    if lastOpen <= 0 or open <= 0 or open >= 1 then
      local id = source('latch')
      if id then obj:setVolume(id, 0.8); obj:playSFX(id) end
    end
    quiet = 0
  else
    quiet = quiet + dt
  end
  lastOpen = open
  local motor = source('motor', true)
  if motor then obj:setVolumePitchCT(motor, quiet < 0.25 and open > 0 and open < 1 and 0.7 or 0, 0.8, 0, 0) end
  local engine = source('engine', true)
  if engine then
    local load = math.abs(power)
    -- The diesels (tools/make_kelpie_sounds.py): a slow idle rumble, rising to about 1150 rpm flat out.
    obj:setVolumePitchCT(engine, 0.45 + 0.5 * load, 0.8 + 0.5 * load + 0.15 * math.min(1, math.abs(speed) / drive.TOP), 0, 0)
  end
end

local function init()
  s, nodes, cids, ours, greeted = drive.new(), nil, {}, nil, false
  lastF, moving, set = nil, nil, nil
  electrics.values.efk_open = 0
  nodeList()
  findStruts()
  place(0)
end

-- A reset puts every node back where it was built, so the struts go back to their shut lengths too.
local function reset()
  set, held = nil, nil
  place(0)
  init()
end

-- Opens a shut or closing bow, and closes an open or opening one. Not another player's.
local function toggle()
  if not s or v.mpVehicleType == 'R' then return end
  local open = value('efk_open')
  local to = moving or (open >= 0.5 and 1 or 0)
  if to == 0 and math.abs(s.speed or 0) > OPEN_BELOW then
    say(string.format('slow down below %.0f km/h to open the bow.', OPEN_BELOW * 3.6), 4)
    return
  end
  moving = 1 - to
  say(moving == 1 and 'opening the bow doors and lowering the ramp.' or 'raising the ramp and closing the bow.', 4)
end

-- The autopilot: K takes the throttle and course as they are and holds them; K again, or the stick, gives them back.
local function hold()
  if not s or v.mpVehicleType == 'R' then return end
  if held then
    held = nil
    say('autopilot off: the helm is yours.', 3)
    return
  end
  -- What the jets are doing now, so letting go of W after K keeps it going. The stick takes the helm back only once
  -- it has been let go: holding W while pressing K doesn't switch it straight off again.
  local power = s.power or 0
  held = { throttle = math.max(value('throttle_input'), power > 0.02 and power or 0),
    brake = power < -0.02 and math.min(1, -power / drive.REVERSE_SHARE) or 0,
    course = drive.course(obj:getDirectionVector():normalized()), free = false }
  say(string.format('autopilot on: holding %03d degrees at this throttle. K or the stick takes it back.',
    math.floor(math.deg(held.course) % 360 + 0.5)), 5)
end

-- The deck's centre and port edge nodes at the station nearest DECK_SPOT.y, where they were built.
local function deckNodes()
  local best, centre, edge
  for _, n in pairs(v.data.nodes) do
    local station = type(n.name) == 'string' and n.name:match('^h(%d+)dc$')
    if station and cids['h' .. station .. 'dl'] then
      local d = math.abs(spot(n).y - DECK_SPOT.y)
      if not best or d < best then best, centre, edge = d, n.cid, cids['h' .. station .. 'dl'] end
    end
  end
  return centre, edge
end

-- Where U puts the walker, in the world: the open deck ahead of the engine casing, beside where a truck parks.
local function deckSpot()
  local centre, edge = deckNodes()
  if not centre then return nil end
  local a, b = obj:getNodePosition(centre), obj:getNodePosition(edge)
  return obj:getPosition() + a + (b - a) * DECK_SPOT.out + obj:getDirectionVectorUp():normalized() * DECK_SPOT.up
end

-- The game puts a new walker somewhere clear of every vehicle's box (spawn.safeTeleport), and the Kelpie's box holds its
-- whole deck: it came out under the hull (MadMerick, 29 Dec). So for a moment after U, the walker is put straight back
-- on the deck wherever the game left it.
local function placeWalker(dt)
  if not placing then return end
  placing.left, placing.next = placing.left - dt, placing.next - dt
  if placing.left <= 0 then placing = nil return end
  if placing.next > 0 then return end
  placing.next = PLACE_EVERY
  local p = deckSpot()
  if not p then return end
  obj:queueGameEngineLua(string.format('local u = gameplay_walk and gameplay_walk.getCurrentUnicycle and gameplay_walk.getCurrentUnicycle(0) '
    .. 'if u then local p = vec3(%.3f, %.3f, %.3f) if (u:getPosition() - p):length() > 1.5 then u:setPosRot(p.x, p.y, p.z, 0, 0, 0, 1) end end',
    p.x, p.y, p.z))
end

-- U: step out onto the deck and walk about, with the autopilot holding the course. The game's walking takes over; get
-- back to the wheel with Take the Kelpie's wheel on the hire tab, or the game's own get-in key once it is slow.
local function stepOut()
  if not s or v.mpVehicleType == 'R' or not seated() then return end
  if not held then hold() end
  local p = deckSpot()
  if not p then return end
  placing = { left = PLACE_FOR, next = PLACE_EVERY }
  obj:queueGameEngineLua(string.format('local p = vec3(%.3f, %.3f, %.3f) '
    .. 'if multiplayer_vehicleSync and multiplayer_vehicleSync.requestWalkingMode then multiplayer_vehicleSync.requestWalkingMode(true, p, nil, true) '
    .. 'elseif gameplay_walk then gameplay_walk.setWalkingMode(true, p, nil, true) end', p.x, p.y, p.z))
  say('on deck. The autopilot has the helm; mind your footing at speed.', 5)
end

local function updateGFX(dt)
  if not s or not dt or dt <= 0 or dt > 0.2 then return end
  -- The bow: ours moves it; another player's copy follows the value it brings in.
  if moving and isOurs() then
    local open = value('efk_open')
    open = moving > open and math.min(moving, open + dt / bow.SECONDS) or math.max(moving, open - dt / bow.SECONDS)
    electrics.values.efk_open = open
    if open == moving then moving = nil end
  end
  local open = value('efk_open')
  place(open)
  -- The sea goes calm while the bow is open, for loading (the hire's swell.lua): tell it when it starts to open and
  -- when it is shut again.
  local loading = open > 0 or moving == 1
  if isOurs() and loading ~= told then
    told = loading
    obj:queueGameEngineLua(string.format('if earthFreight_core and earthFreight_core.kelpieBow then earthFreight_core.kelpieBow(%d, %s) end',
      obj:getId(), tostring(loading)))
  end
  -- The radar scanner turns (its mesh's prop in ef_kelpie.jbeam).
  radar = (radar + dt * RADAR_TURN) % 360
  electrics.values.efk_radar = radar
  placeWalker(dt)

  local list = nodeList(dt)
  local f, u = obj:getDirectionVector():normalized(), obj:getDirectionVectorUp():normalized()
  local side = f:cross(u)
  local w = vec3(0, 0, 0)
  if lastF then w = (lastF:cross(f) + lastU:cross(u) + lastS:cross(side)) * (0.5 / dt) end
  lastF, lastU, lastS = f, u, side
  if not isOurs() then return hear(open, value('efk_power'), value('efk_speed'), dt) end
  -- The keys, each time someone takes the wheel.
  local sitting = seated()
  if sitting and not greeted then say(KEYS, 12) end
  greeted = sitting

  local wet = 0
  for _, cid in ipairs(bottom) do if obj:inWater(cid) then wet = wet + 1 end end
  wet = #bottom > 0 and wet / #bottom or 0
  local points = {}
  for i, n in ipairs(list) do points[i] = { pos = obj:getNodePosition(n.cid), mass = n.mass } end
  local total, mid, I = drive.massProperties(points)
  if not total then return end
  local stick = { throttle = value('throttle_input'), brake = value('brake_input'), steer = value('steering_input') }
  if held and not held.free and not drive.letsGo(stick) then held.free = true end
  if held and held.free and seated() and drive.letsGo(stick) then
    held = nil
    say('autopilot off: the helm is yours.', 3)
  end
  if held then stick = drive.holdStick(held, f, w) end
  electrics.values.efk_hold = held and 1 or 0
  local vel = obj:getVelocity()
  local here = waves and obj:getPosition() + vec(mid)
  local sea = here and drive.sea(waves, here.x, here.y, (obj.getSimTime and obj:getSimTime() or 0) + waveSync, f, vel)
  local body = { vel = vel, w = w, f = f, u = u, total = total, I = I, wet = wet, open = open, sea = sea }
  local F, T, now = drive.update(s, stick, body, dt)
  s.speed = now.speed
  local push, alpha = drive.rigidPush(F, T, total, I)
  push, alpha = vec(push) * dt, vec(alpha) * dt
  local m = vec(mid)
  local base = waves and wet > 0 and obj:getPosition()
  local lift = drive.SWELL_STIFF * 9.81 * wet * dt
  local t = base and ((obj.getSimTime and obj:getSimTime() or 0) + waveSync)
  for i, n in ipairs(list) do
    local a = push + alpha:cross(points[i].pos - m)
    if base then
      local p = base + points[i].pos
      a = a + vec3(0, 0, lift * drive.swellHeight(waves, p.x, p.y, t))
    end
    obj:applyForceVector(n.cid, a * (n.mass / STEP))
  end
  local e = electrics.values
  e.efk_power = math.floor(now.power * 100 + 0.5) / 100
  e.efk_speed = math.floor(now.speed * 10 + 0.5) / 10
  e.efk_kmh = math.floor(math.abs(now.speed) * 3.6 + 0.5)
  e.efk_wet = math.floor(wet * 100 + 0.5) / 100
  hear(open, now.power, now.speed, dt)
end

M.init = init
M.reset = reset
M.updateGFX = updateGFX
M.toggle = toggle
M.hold = hold
M.stepOut = stepOut
-- The hire's swell.lua tells it the waves on the sea, or nil when they are taken off.
M.swell = function(list, sync)
  waves = type(list) == 'table' and #list > 0 and list or nil
  waveSync = tonumber(sync) or 0
end

return M
