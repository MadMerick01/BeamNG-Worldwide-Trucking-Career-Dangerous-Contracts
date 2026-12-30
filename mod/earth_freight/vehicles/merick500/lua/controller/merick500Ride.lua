-- merick500Ride: rides MadMerick's Merick 500 dirt bike. Written from scratch for this bike.
--
-- On the ground the rider picks a lean from the steering and turns the bars to reach it: steer into a lean that is too
-- far over, away from one that isn't far enough, plus the steady turn the lean needs at this speed.
-- The visible rider follows the physical hips and chest, and moves the way the article on body position describes: standing on
-- straights, bumps and jumps, sitting into tight corners and at low speed, forwards on the gas and up hills, back on the
-- brakes and down hills, and over the outside peg in a turn. The lean stick (mx_fore and mx_side) adds to that, or takes
-- over: push it and the rider's body goes that way, in the air too. On the ground it also rides the bike: forward is
-- the gas, back the brake, and a side steers that way (leanPedals). Each ram that holds the body over the bike gets its
-- own length (make_jbeam.py's LINKS), so the weight really moves and the bike feels it.
-- Riding help (the jbeam's $mx_help, Shift+N in game): 0 Realistic has no invisible pushes beyond a foot down when
-- nearly stopped; 1 Assisted helps hold the lean and lets the rider pitch the bike in the air; 2 Arcade does more of both.
-- In a real crash (the bike on its side, or past vertical) the rider lets go and the engine stops. Ctrl+R puts it back.
local M = {}
M.type = 'auxiliary'
M.defaultOrder = 60

local STEP = 1 / 2000                -- one physics step: a force pushes for this long
local G = 9.81
local WHEELBASE, RAKE = 1.5, math.rad(28)
local STEER_LOCK = math.rad(32)      -- mx_steer 1 turns the bars this far (make_jbeam.py's STEER_DEG)
local AIR_GAP = 0.08                 -- metres below a tyre before that wheel counts as off the ground
local PITCH_ARM, ROLL_ARM = 0.98, 0.81      -- metres: head tube to fender, head tube to cradle
local CRASH_LEAN, CRASH_PITCH, CRASH_TIME = math.rad(72), math.rad(80), 0.35

local cfg = { maxLean = math.rad(46), steerSign = 1, links = {}, pose = {}, frame = {}, move = {} }
local HELP = {                       -- stability: how hard the lean is held; air: how much the rider can pitch and roll
  [0] = { name = 'Realistic', stability = 0, foot = 0.6, air = 0, airRoll = 0 },
  [1] = { name = 'Assisted', stability = 0.6, foot = 0.6, air = 0.45, airRoll = 0.6 },
  [2] = { name = 'Arcade', stability = 1.0, foot = 0.8, air = 0.9, airRoll = 1.0 },
}
local help = 1
local stand, fore, sideNow = 1, 0, 0            -- where the rider's body is now: the jbeam builds them standing
local ids = {}                       -- node ids by name
local mass = 0
local lastLean, lastPitch, leanRate, pitchRate = 0, 0, 0, 0
local steerNow = 0
local LANDING = 0.4
local airTime, downTime, crashFor = 0, LANDING, 0
local crashed, toldAir = false, false

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end
local function value(name) return tonumber(electrics.values[name]) or 0 end
local function toward(x, target, rate, dt) return x + clamp(target - x, -rate * dt, rate * dt) end

-- Read only the local driver's view. Poll at most 30 times per second, with
-- a timeout for camera switches, vehicle changes or unavailable camera APIs.
local gazeAge, pollAge, yaw, nod = 1, 1, 0, 0
local gazeYaw, gazePitch = 0, 0
local readView = [[
  local bike = be:getPlayerVehicle(0)
  if not bike or bike:getID() ~= %d or not core_camera or not core_camera.getActiveCamName then return end
  local mode = core_camera.getActiveCamName(0)
  if mode ~= 'driver' or not getCameraForward then return end
  local look, f, up = getCameraForward(), bike:getDirectionVector(), bike:getDirectionVectorUp()
  if not look then return end
  local right = f:cross(up):normalized()
  local angle = math.atan2(look:dot(right), look:dot(f))
  local elevation = math.asin(math.max(-1, math.min(1, look:dot(up))))
  bike:queueLuaCommand(string.format("local c=controller.getController('merick500Ride'); if c and c.setGaze then c.setGaze(%%.6f,%%.6f) end", angle, elevation))
]]

local function setGaze(horizontal, vertical)
  if crashed then return end
  gazeAge = 0
  gazeYaw = clamp(horizontal, -math.rad(55), math.rad(55))
  gazePitch = clamp(vertical, -math.rad(18), math.rad(16))
end

local function helmetPose(dt, turn)
  gazeAge, pollAge = gazeAge + dt, pollAge + dt
  if not crashed and pollAge >= 1/30 and obj.queueGameEngineLua and cfg.bikeId then
    pollAge = 0
    obj:queueGameEngineLua(string.format(readView, cfg.bikeId))
  end
  local tracking = gazeAge < .15 and not crashed
  local target = tracking and gazeYaw or math.rad(28)*turn
  local blend = 1 - math.exp(-dt / (tracking and .065 or .16))
  yaw = toward(yaw, yaw + (target-yaw)*blend, 4, dt)
  nod = nod + ((tracking and gazePitch or 0)-nod)*blend
  local c, s, cp, sp = math.cos(yaw), math.sin(yaw), math.cos(nod), math.sin(nod)
  for _, link in ipairs(cfg.helmetLinks) do
    -- In bike space forward is -Y. Pitch first, then yaw around local up.
    local p, a = link.offset, link.anchor
    local y = cp*p[2] + sp*p[3]
    local dx = c*p[1] + s*y - a[1]
    local dy = c*y - s*p[1] - a[2]
    local dz = cp*p[3] - sp*p[2] - a[3]
    electrics.values[link.e] = clamp((math.sqrt(dx*dx+dy*dy+dz*dz)/link.rest-1)/.65, -1, 1)
  end
end

local function resetHelmet()
  gazeAge, pollAge, yaw, nod = 1, 0, 0, 0
  helmetPose(0, 0)
end

-- The lean stick: read like the game's own steering, smoothed for keys and joysticks alike.
local function addInput(name)
  if not (input and input.state) then return end
  input.state[name] = { val = 0, filter = 0, smootherKBD = newTemporalSmoothing(4, 4, 6, 0),
                        smootherPAD = newTemporalSmoothing(12, 12, nil, 0), minLimit = -1, maxLimit = 1 }
end

-- Lean to ride (MadMerick, 30 Dec): on the ground, leaning forward is also the gas, leaning back the brake, and
-- leaning to a side steers that way. The game's own gas and brake still work: whichever asks for more wins. Riding
-- through the game's input keeps the gearbox, clutch and ignition doing what they always do.
local own = { throttle = 0, brake = 0 }          -- what the player's own gas and brake ask for
local sent = { throttle = 0, brake = 0 }         -- what was last passed on
local filterOf = { throttle = 0, brake = 0 }
local passOn = nil

local function hookPedals()
  if not (input and input.event) or passOn then return end
  passOn = input.event
  input.event = function(kind, val, filter, ...)
    if own[kind] ~= nil then
      own[kind], filterOf[kind] = tonumber(val) or 0, filter or filterOf[kind]
      local mixed = math.max(own[kind], sent[kind .. 'Lean'] or 0)
      sent[kind] = mixed
      return passOn(kind, mixed, filter, ...)
    end
    return passOn(kind, val, filter, ...)
  end
end

local function leanPedals(gas, brake)
  if not passOn then return end
  for kind, lean in pairs({ throttle = gas, brake = brake }) do
    sent[kind .. 'Lean'] = lean
    local mixed = math.max(own[kind], lean)
    if math.abs(mixed - sent[kind]) > 0.002 then
      sent[kind] = mixed
      passOn(kind, mixed, filterOf[kind])
    end
  end
end

local function vec(t) return vec3(t[1] or 0, t[2] or 0, t[3] or 0) end

-- Where a rider node goes, in the bike's own frame (make_jbeam.py's pose()). side +1 is right over.
local function poseOf(name)
  local m, p = cfg.move, cfg.pose[name]
  if not p then return nil end
  local hip = name ~= 'rt'
  local fwd = (hip and m.hipFwd or m.chestFwd) * fore + m.standFwd * stand
  local over = (hip and m.hipSide or m.chestSide) * sideNow
  local drop = hip and 0 or 0.06 * math.max(fore, 0)
  return vec3(p[1] - over, p[2] - fwd, p[3] + m.standUp * stand - drop)
end

-- Sets every ram to hold the body where it should be now.
local function placeRider()
  local at = {}
  for _, l in ipairs(cfg.links) do
    at[l.node] = at[l.node] or poseOf(l.node)
    local f = cfg.frame[l.frame]
    if at[l.node] and f then
      local ratio = (at[l.node] - vec(f)):length() / l.rest
      electrics.values[l.e] = clamp((ratio - 1) / l.k, -1, 1)
    end
  end
end

local function setHelp(level, tell)
  help = clamp(math.floor((tonumber(level) or 1) + 0.5), 0, 2)
  electrics.values.mx_help = help
  if tell then say('riding help: ' .. HELP[help].name .. '.', 3) end
end
local function say(words, seconds) if gui and gui.message then gui.message('Merick 500: ' .. words, seconds or 4, 'merick500') end end

local function world(name)
  local id = ids[name]
  return id and (obj:getPosition() + obj:getNodePosition(id)) or nil
end

-- Metres from a point straight down to the ground, or a big number with nothing in reach.
local function below(pos)
  if not pos then return 99 end
  local ok, d = pcall(function() return obj:castRayStatic(pos, vec3(0, 0, -1), 3) end)
  return (ok and type(d) == 'number' and d < 3) and d or 99
end

local function onGround(axleL, axleR, radius)
  local a, b = world(axleL), world(axleR)
  if not (a and b) then return true end
  return below((a + b) * 0.5) < radius + AIR_GAP
end

-- Pushes node a with force and node b with -force for one frame's worth: a turn with no shove.
local function twist(a, b, force, dt)
  local ia, ib = ids[a], ids[b]
  if not (ia and ib) then return end
  local f = force * (dt / STEP)
  obj:applyForceVector(ia, f)
  obj:applyForceVector(ib, -f)
end

local function crash(why)
  if crashed then return end
  crashed = true
  if beamstate and beamstate.breakBreakGroup then beamstate.breakBreakGroup('mx_rider') end
  pcall(function() controller.mainController.setEngineIgnition(false) end)
  electrics.values.mx_crashed = 1
  say('crashed (' .. why .. '). Press Ctrl+R to get back on.', 6)
end

local function init(jbeamData)
  jbeamData = jbeamData or {}
  cfg.maxLean = math.rad(tonumber(jbeamData.maxLeanDeg) or 46)
  cfg.steerSign = tonumber(jbeamData.steerSign) or 1
  cfg.bikeId = objectId or (obj.getId and obj:getId())
  cfg.helmetLinks = jbeamData.helmetLinks or {}
  cfg.links = jbeamData.links or {}
  cfg.pose, cfg.frame, cfg.move = jbeamData.pose or {}, jbeamData.frame or {}, jbeamData.move or {}
  for _, k in ipairs({ 'standUp', 'standFwd', 'hipFwd', 'chestFwd', 'hipSide', 'chestSide' }) do
    cfg.move[k] = tonumber(cfg.move[k]) or 0
  end
  setHelp(jbeamData.help or 1)
  addInput('mx_fore'); addInput('mx_side')
  hookPedals()
  ids, mass = {}, 0
  for _, n in pairs(v.data.nodes) do
    if n.name then ids[n.name] = n.cid end
    mass = mass + (n.nodeWeight or 0)
  end
  stand, fore, sideNow = 1, 0, 0                -- as built: standing, so nothing jumps at spawn
  electrics.values.mx_steer, electrics.values.mx_crashed, electrics.values.mx_air = 0, 0, 0
  electrics.values.mx_rfore, electrics.values.mx_rside, electrics.values.mx_rstand = 0, 0, 1
  placeRider()
  resetHelmet()
end

local function reset()
  lastLean, lastPitch, leanRate, pitchRate = 0, 0, 0, 0
  steerNow, airTime, downTime, crashFor = 0, 0, LANDING, 0
  crashed, toldAir = false, false
  stand, fore, sideNow = 1, 0, 0
  leanPedals(0, 0)
  electrics.values.mx_steer, electrics.values.mx_crashed, electrics.values.mx_air = 0, 0, 0
  electrics.values.mx_rfore, electrics.values.mx_rside, electrics.values.mx_rstand = 0, 0, 1
  placeRider()
  resetHelmet()
end

local function updateGFX(dt)
  if dt <= 0 or dt > 0.2 then return end
  local f, u = obj:getDirectionVector():normalized(), obj:getDirectionVectorUp():normalized()
  local up = vec3(0, 0, 1)
  local side = f:cross(up)                                     -- level, to the bike's right
  if side:length() < 0.05 then side = f:cross(u) end
  side = side:normalized()
  local lean = math.atan2(u:dot(side), u:dot(up))              -- + leans right
  local pitch = math.asin(clamp(f.z, -1, 1))                   -- + nose up
  local k = 1 - math.exp(-dt / 0.05)
  leanRate = leanRate + ((lean - lastLean) / dt - leanRate) * k
  pitchRate = pitchRate + ((pitch - lastPitch) / dt - pitchRate) * k
  lastLean, lastPitch = lean, pitch
  local speed = obj:getVelocity():dot(f)
  local v = math.abs(speed)

  local pFore, pSide = clamp(value('mx_fore_input'), -1, 1), clamp(value('mx_side_input'), -1, 1)
  local h = HELP[help]
  local front = onGround('axl', 'axr', 0.347)
  local rear = onGround('arl', 'arr', 0.339)
  local flying = not front and not rear
  -- Lean to ride: on the ground the lean is also the gas, the brake and the steering. In the air it only moves the
  -- rider, so leaning back to lift the front doesn't also brake.
  local leaning = not flying and not crashed
  leanPedals(leaning and math.max(pFore, 0) or 0, leaning and math.max(-pFore, 0) or 0)
  local steer = clamp(value('steering_input') * cfg.steerSign + (leaning and pSide or 0), -1, 1)
  local throttle, brake = clamp(value('throttle_input'), 0, 1), clamp(value('brake_input'), 0, 1)
  -- Only arm recovery after sustained flight. A short bounce pauses the
  -- current recovery instead of restarting it or treating spawn as a jump.
  if flying then
    airTime = airTime + dt
    if airTime >= .15 then downTime = 0 end
  else
    airTime = 0
    downTime = math.min(LANDING, downTime + dt)
  end
  local t = downTime / LANDING
  local recovery = t*t*(3-2*t)

  -- Crashes: lying on its side, or flipped past vertical, for a moment with a wheel on the ground.
  if not crashed then
    local over = not flying and (math.abs(lean) > CRASH_LEAN or math.abs(pitch) > CRASH_PITCH)
    crashFor = over and crashFor + dt or 0
    if crashFor > CRASH_TIME then crash(math.abs(pitch) > CRASH_PITCH and 'flipped' or 'down on its side') end
  end
  if crashed then
    helmetPose(dt, 0)
    steerNow = steerNow * (1 - k)
    electrics.values.mx_steer = steerNow
    return
  end

  local wantLean, wantSteer = 0, 0
  local autoStand, autoFore, autoSide = 0, 0, 0
  if flying then
    -- In the air: bars straight, standing. The stick moves the rider; in Assisted and Arcade that pitches and rolls the
    -- bike more than the body alone could, as a rider's legs and arms do. Arcade lets W and S pitch it too.
    -- Flex slightly on descent (about 4 cm). Ramp assistance in after liftoff.
    autoStand = airTime >= .15 and obj:getVelocity().z < -1 and .82 or 1
    local airBlend = clamp(airTime / .15, 0, 1)
    local cmd = -pFore + (help == 2 and (throttle - brake) or 0)    -- + lifts the nose
    local reach = mass * airBlend                                    -- newton-metres per unit, about one g at a metre
    local pitchTorque = h.air * reach * (6 * cmd - 1.5 * clamp(pitchRate, -4, 4))
    local rollTorque = h.airRoll * reach * (-4 * lean - 1.2 * clamp(leanRate, -4, 4) + 3 * pSide)
    if pitchTorque ~= 0 then
      twist('ht', 'sbl', u * (pitchTorque / (2 * PITCH_ARM)), dt)   -- head tube up, fender down
      twist('ht', 'sbr', u * (pitchTorque / (2 * PITCH_ARM)), dt)
    end
    if rollTorque ~= 0 then
      twist('ht', 'cal', side * (rollTorque / (2 * ROLL_ARM)), dt)  -- head tube sideways, cradle the other way
      twist('ht', 'car', side * (rollTorque / (2 * ROLL_ARM)), dt)
    end
    if not toldAir and airTime > 0.6 then
      toldAir = true
      say('in the air: the lean stick (Numpad 8 and 2) pitches the bike, the gas lifts the front, the rear brake drops it.', 4)
    end
  else
    toldAir = false
    local ride = clamp((v - 1.5) / 6, 0, 1)                    -- 0 nearly stopped, 1 from about 27 km/h
    wantLean = steer * cfg.maxLean * ride                     -- steer already holds the rider's sideways lean
    if v < 2.5 then
      wantSteer = steer * 0.8 * STEER_LOCK                      -- walking pace: just turn the bars
    else
      local turn = WHEELBASE * G * math.tan(wantLean) / (v * v) / math.cos(RAKE)
      wantSteer = turn + (2.6 * (lean - wantLean) + 0.55 * leanRate) / v
      wantSteer = clamp(wantSteer, -0.45 * STEER_LOCK, 0.45 * STEER_LOCK)
    end
    -- Centre the bars as the front lifts. Keep some steering authority
    -- through first contact and restore the rest over the landing window.
    if not front then wantSteer = wantSteer * .35 end
    wantSteer = wantSteer * (.3 + .7 * recovery)
    if speed < -0.5 then wantSteer = -wantSteer * 0.5 end       -- rolling backwards
    -- The helper: a foot down when nearly stopped; in Assisted and Arcade it also helps hold the lean at speed.
    local share = math.max(h.foot * (1 - clamp((v - 0.5) / 2.5, 0, 1)), h.stability * (1 - 0.75 * ride))
    local hold = mass * G * 0.9                                 -- newton-metres per radian, what gravity tips it with
    local torque = -share * (.5 + .5 * recovery) * (2.5 * hold * (lean - wantLean) + 0.35 * hold * leanRate)    -- + tips it right
    twist('ht', 'cal', side * (torque / (2 * ROLL_ARM)), dt)
    twist('ht', 'car', side * (torque / (2 * ROLL_ARM)), dt)
    -- Where the rider puts themselves: stand above walking pace, sit into a tight corner or when slow.
    autoStand = (v > 4 and math.abs(steer) < 0.45) and 1 or 0
    if downTime < LANDING then autoStand = .82 + .18 * recovery end                    -- just landed: legs soak it up
    -- A 1987 bike is ridden a touch back. Forwards on the gas, up hills and into corners; back on the brakes, downhill.
    autoFore = -0.15 + 0.5 * throttle - 0.7 * brake + clamp(pitch * 2.5, -0.6, 0.6) + 0.3 * math.abs(steer)
    autoFore = autoFore * (.3 + .7 * recovery)
    autoSide = -clamp(lean / cfg.maxLean, -1, 1) * 0.45 * ride  -- body over the outside peg, more upright than the bike
  end

  -- The stick adds to what the rider does by themselves, and takes over as it's pushed further.
  local wantFore = clamp(autoFore * (1 - 0.7 * math.abs(pFore)) + pFore, -1, 1)
  local wantSide = clamp(autoSide * (1 - 0.7 * math.abs(pSide)) + pSide, -1, 1)
  -- Look into the intended turn even when the bars countersteer.
  helmetPose(dt, flying and 0 or steer)
  stand = toward(stand, autoStand, 2.5, dt)
  fore = toward(fore, wantFore, 4, dt)
  sideNow = toward(sideNow, wantSide, 4, dt)
  placeRider()
  electrics.values.mx_rfore, electrics.values.mx_rside, electrics.values.mx_rstand = fore, sideNow, stand

  steerNow = steerNow + (clamp(wantSteer / STEER_LOCK, -1, 1) - steerNow) * clamp(dt * 25, 0, 1)
  electrics.values.mx_steer = steerNow
  electrics.values.mx_air = flying and 1 or 0
end

local function cycleHelp() setHelp((help + 1) % 3, true) end

M.setGaze = setGaze
M.init = init
M.cycleHelp = cycleHelp
M.setHelp = setHelp
M.reset = reset
M.updateGFX = updateGFX
return M
