-- efRocketFlight: flies MadMerick's EF-4 test rocket (docs/ROCKET.md). The game glue only: it reads the pilot's controls and
-- where the rocket is, hands them to lua/vehicle/earthFreightRocket/flight.lua and pushes every node alike, the way the
-- Waler and the Jahash are flown. It also shows the flame and the re-entry glow, plays the sounds, tells the pilot how high
-- and how fast it is, and writes to the log how the frame holds together on the way up. Its engines are off after spawning.
local M = {}
M.type = 'auxiliary'
M.defaultOrder = 60
-- Flying by hand is switched off for now (MadMerick, 27 Dec): it flies in Assisted only. Its code stays, for when it comes back.
M.handFlying = false

local STEP = 1 / 2000            -- one physics step
local PRESSED = 0.02             -- metres a leg is pushed in by when it carries weight
local FEET = 4
local THIN, SPACE = 12, 40        -- km up where the flame starts to spread, and where it is as wide as in space
-- The legs are out of sight above LEGS_AWAY metres. Only their looks go: it always lands on the legs as they were built.
local LEGS_AWAY = 60
local REACH, FEEL_BELOW = 6000, 15000      -- metres the ground is felt for, and from how high above where it last stood
local REST = 0.08                -- a stick this near its middle is let go
local MARKS = { 100, 1000, 5000, 10000, 20000, 50000, 100000, 150000, 200000, 250000, 300000, 350000 }     -- heights noted in the log
local SOUNDS = {
  rumble = '/vehicles/ef_rocket/sounds/rumble.ogg', wind = '/vehicles/ef_jahash/sounds/wind.ogg',
  thump = '/vehicles/ef_jahash/sounds/gear_thump.ogg', alarm = '/vehicles/ef_rocket/sounds/alarm.ogg',
}
-- The cockpit's switches (earthFreightRocket/cockpit.lua): a click for each, the pre-flight checks' start-up sounds, the hum
-- they leave, the countdown's beeps, the coast jobs' chime and what their switches do. tools/make_rocket_sounds.py makes them.
-- And the flight's big moments, heard by other players too: ignition, the hold-downs letting go, the sonic boom, the engines
-- cutting, the frame creaking in space, the re-entry roar, the legs coming out and the tanks venting after touchdown.
for _, name in ipairs({ 'switch', 'power', 'computer', 'cabin', 'pumps', 'hum', 'tick', 'chime', 'fans', 'radio', 'puffs',
  'ignition', 'clamps', 'boom', 'spooldown', 'creak', 'plasma', 'legs', 'vent' }) do
  SOUNDS[name] = '/vehicles/ef_rocket/sounds/' .. name .. '.ogg'
end
-- Mission control's calls on the radio (earthFreightRocket/radio.lua), one file each, made by tools/make_rocket_radio.py.
local RADIO_VOLUME = 1
-- While mission control talks, the engines, the wind and the re-entry roar drop to DUCK of their loudness, so every word
-- carries (MadMerick, 27 Dec: "great but way too quiet").
local DUCK, ducked = 0.45, 1
local HUM = { batt1 = 0.15, busa = 0.22, cabin = 0.3, dest = 0.3, arm = 0.38 }   -- how loud the hum is once each check is done

local flight, s
local cockpit, cp                -- the switches, and the state of this rocket's
local shots, hum = {}, nil       -- one-shot sounds by name, and the hum's loop
local radio, rd                  -- mission control's calls, and this rocket's queue of them
local nodes, cids, rest, weighed = nil, {}, {}, 0
local lastF, lastU, lastS
local ours, greeted, replay = false, false, false
local clock, askedAt, hudAt, warned = 0, nil, 0, false
local startZ, onGround, still, lastHeight = nil, false, 0, 0
local leverAxis
local loops, thump, standing = nil, nil, 1
local watch, alarm, savedAt = {}, nil, nil       -- the rescue: its look ahead, its sound, and when it last took over
local SAVED_SECONDS = 8
local glowNow, flicker = 0, 0
local burning, flameList, legList = 0, nil, nil  -- the flame shown now, and the props that are switched
local heat, gNow = 15, 1          -- the belly's heat (degrees C) and the G-force, as the dials show them
-- The landing site for the Arc, from the career (earthFreight/rocketSite.lua): its name, its height above the ground as the game
-- last measured it and when, and the Arc's phase last told to the pilot.
local siteName, above, aboveAt, toldPhase = nil, nil, nil, nil
local SITE_FRESH = 2              -- seconds a height from the career is good for
-- The pilot's steps (flight.STEPS): what each is called, what the pilot is asked, and what it says once done. W gives the go.
local STEP_WORDS = {
  ignite = { 'Ignition', 'Press W to light the engines.', 'engines lit.' },
  liftoff = { 'Lift-off', 'Press W to lift off.', 'lift-off!' },
  boost = { 'Boost', 'Press W for Boost.', 'Boost on: the engines push half as hard again.' },
  cutoff = { 'Engine cut-off', 'Press W to cut the engines and coast.', 'engines off. It turns belly first, your window facing the Earth, and coasts over the top, about 370 km up. Nothing to do now: enjoy the view.' },
  reentry = { 'Re-entry', 'Press W to begin re-entry.', 're-entry. The heat tiles under your window take the heat, so the glow outside the glass is normal.' },
  burn = { 'Landing burn', 'Press W to stand up on the engines and brake.', 'standing up on the engines and braking for the landing.' },
  touchdown = { 'Touchdown', 'Press W to set it down.', 'setting it down.' },
}
local justReset = false
local countdown, switchNews      -- set further down, with the switches
local lastUp, toldAsk, toldPassed, quietAt = 0, nil, {}, -10

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end
local function round(x, step) return math.floor(x / step + 0.5) * step end      -- online, every value that changes is sent
local function say(words, seconds) if gui and gui.message then gui.message('Rocket: ' .. words, seconds, 'efRocket') end end
-- Asks for one of mission control's calls on the radio, by its id in radio.lua. Only on the pilot's own rocket.
local function call(id) if rd then radio.call(rd, id) end end
-- A countdown number on the radio: it goes at once (radio.now). Set further down, with the switches.
local countNow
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

-- Puts the legs away or gets them out, and has each show how far the ground pushes it up.
local function showLegs(height, u)
  electrics.values.efr_legs_away = height > LEGS_AWAY and 1 or 0
  local base = obj:getNodePosition(cids.a0)
  for leg = 1, FEET do
    local pushed = rest.a0.z - rest['s' .. leg].z - (base - obj:getNodePosition(cids['s' .. leg])):dot(u)
    electrics.values['efr_leg_' .. leg] = round(clamp(pushed, -0.2, 0.6), 0.01)
  end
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
  for name, node in pairs({ rumble = 'a0', wind = 'a3', plasma = 'a3' }) do
    local id = source(name, 'AudioDefaultLoop3D', node)
    if id then obj:setVolumePitchCT(id, 0, 1, 0, 0); obj:playSFX(id); loops[name] = id end
  end
end

-- The pilot's own sounds go to the career HUD, which plays them flat, not placed in the world (EarthFreightRocketSound in
-- app.js): high up the game's 3D sound loses them (MadMerick, 27 Dec: "in space the audio seems to get lost"). Another
-- player's copy, and a game without the HUD's hooks, keep the 3D sound. Returns true when the HUD was told.
local function toHud(name, volume)
  if v.mpVehicleType == 'R' or not (guihooks and guihooks.trigger) then return false end
  guihooks.trigger('EarthFreightRocketSound', { path = SOUNDS[name], volume = volume or 1 })
  return true
end

-- The loops (rumble, wind, re-entry roar) for the pilot: their loudness and pitch sent to the HUD ten times a second, or at
-- once when one starts or stops. The HUD stops them if it hears nothing for a moment. True when the HUD has them.
local loopsSent, loopsWait, humLevel = {}, 0, 0      -- humLevel: the cockpit hum's loudness (setHum)
-- The hum is quiet (HUM_SHARE of its level) and fades out over HUM_FADE seconds once the rocket leaves the ground (MadMerick,
-- 28 Dec: "the constant noise ... its actually annoying").
local HUM_SHARE, HUM_FADE, humFade = 0.35, 3, 1
local function loopsToHud(level, dt)
  if v.mpVehicleType == 'R' or not (guihooks and guihooks.trigger) then return false end
  loopsWait = loopsWait + dt
  local told, changed = {}, loopsWait >= 0.1
  for name, l in pairs(level) do
    local vol, pitch = math.floor(l[1] * 100 + 0.5) / 100, math.floor(l[2] * 100 + 0.5) / 100
    if (vol > 0) ~= ((loopsSent[name] or 0) > 0) then changed = true end
    told[name], told[name .. 'Pitch'], loopsSent[name] = vol, pitch, vol
  end
  if changed then loopsWait = 0; guihooks.trigger('EarthFreightRocketLoops', told) end
  return true
end

-- The flight's big moments, once each, from the electrics values (so on another player's copy too). moment: what was last
-- seen of them.
local moments, moment = {}, {}
local SPEED_OF_SOUND = 1235       -- km/h, low down
local function bang(name, volume)
  if toHud(name, volume) then return end
  if moments[name] == nil then nodeList(); moments[name] = source(name, 'AudioDefault3D', name == 'creak' and 'a3' or 'a0') or false end
  if moments[name] then obj:setVolume(moments[name], volume or 1); obj:playSFX(moments[name]) end
end
local function hearMoments(dt, power, down)
  local m, e = moment, electrics.values
  local km, kmh, away = shown('efr_km'), shown('efr_kmh'), shown('efr_legs_away')
  m.off = power < 0.02 and (m.off or 99) + dt or 0
  -- Ignition, and the landing burn's relight: the engines lighting after a rest. Coming in to land they may stop and
  -- light again on the way down (landing): that is all one burn, heard once.
  local falling = down == 0 and km < 5 and (e.efr_vsi or 0) < 0
  if down > 0 then m.landing = false end
  if power > 0.25 and (m.lastOff or 0) >= 3 and not m.landing then bang('ignition', 1); m.landing = falling end
  if power > 0.25 then m.lit = true end
  -- The engines cutting: in space they wind down, and after touchdown the tanks vent as well.
  if power < 0.02 and m.lit and not (m.landing and down == 0) then
    m.lit = false; bang('spooldown', 0.9)
    if down > 0 then bang('vent', 0.8) end
  end
  m.lastOff = m.off > 0 and m.off or m.lastOff
  if power > 0.25 then m.lastOff = 0 end
  -- Lift-off: the hold-downs letting go as it leaves the pad.
  if m.down and m.down > 0 and down == 0 and power > 0.25 and km < 0.5 and not m.cleared then m.cleared = true; bang('clamps', 0.9) end
  if power < 0.02 then m.cleared = false end
  -- The sonic boom, once on each climb through the speed of sound in the lower air.
  if kmh >= SPEED_OF_SOUND and (m.kmh or 0) < SPEED_OF_SOUND and km < 25 and (e.efr_vsi or 0) > 0 and not m.boomed then m.boomed = true; bang('boom', 1) end
  if kmh < 800 then m.boomed = false end
  -- The legs coming back out before landing.
  if m.away == 1 and away == 0 then bang('legs', 0.8) end
  -- Coasting in space, the frame creaks now and then as it cools.
  if shown('efr_w_space') > 0.5 and power < 0.02 then
    m.creakIn = (m.creakIn or 12) - dt
    if m.creakIn <= 0 then m.creakIn = 15 + math.random() * 25; bang('creak', 0.5) end
  else m.creakIn = nil end
  m.down, m.kmh, m.away = down, kmh, away
end

-- Which flame to show (FLAMES in tools/blender/rocket_materials.py): five lengths low down, two that spread where the air
-- is thin and two pale ones in space.
local function flameFor(power, km)
  if km < THIN then return clamp(math.ceil(power * 5), 1, 5) end
  return (km < SPACE and 6 or 8) + (power > 0.6 and 1 or 0)
end

-- The flames' and the legs' own entries among the vehicle's props. The game draws those that are not hidden.
local function switchedProps()
  if not flameList then
    flameList, legList = {}, {}
    for _, prop in pairs(v.data.props or {}) do
      local n = type(prop) == 'table' and type(prop.mesh) == 'string' and prop.mesh:match('^efr_flame_(%d)$')
      if n then flameList[#flameList + 1] = prop; prop.flame = tonumber(n) end
      if type(prop) == 'table' and type(prop.mesh) == 'string' and prop.mesh:find('^efr_leg_') then legList[#legList + 1] = prop end
    end
  end
  return flameList, legList
end

local function show(dt)
  local e, power = electrics.values, shown('efr_power')
  -- Its flame, never quite still: thirty times a second it turns a little and its length trembles.
  flicker = flicker + dt
  if flicker >= 1 / 30 then
    flicker = 0
    e.efr_flicker = math.random(0, 5) * 60 + math.random(-6, 6)
    -- On Boost the flame is as long as the push it makes.
    burning = flameFor(math.max(power, shown('efr_thrust')) - (math.random() < 0.3 and 0.12 or 0), shown('efr_km'))
  end
  if power <= 0 then burning = 0 end
  local flames, legs = switchedProps()
  for _, prop in pairs(flames) do prop.hidden = prop.flame ~= burning end
  for _, prop in pairs(legs) do prop.hidden = shown('efr_legs_away') > 0.5 end
  if power > 0 or shown('efr_air') > 1 then startSounds() end
  if replay and loops then
    replay = false
    for _, id in pairs(loops) do obj:playSFX(id) end
  end
  ducked = ducked + (((rd and rd.left > 0.2) and DUCK or 1) - ducked) * math.min(1, dt * 6)
  local flying = shown('efr_down') == 0 and (power > 0.02 or shown('efr_km') > 0.05)
  humFade = clamp(humFade + (flying and -1 or 1) * dt / HUM_FADE, 0, 1)
  -- The re-entry roar grows with the belly's heat.
  local hot = clamp((shown('efr_heat') - 300) / 1000, 0, 1)
  local air = shown('efr_air')
  local level = {
    rumble = { (power > 0 and 0.35 + 0.65 * power or 0) * ducked, 0.8 + 0.3 * power },
    wind = { clamp(air / 12, 0, 1) * 0.8 * ducked, 0.7 + clamp(air / 60, 0, 1) * 0.6 },
    plasma = { hot * 0.9 * ducked, 0.8 + 0.4 * hot },
    hum = { humLevel * HUM_SHARE * humFade, 0.9 + 0.3 * humLevel },
  }
  -- The pilot hears them through the HUD, as the 3D sound goes quiet very high up (MadMerick, 27 Dec: "250km height").
  local flat = loopsToHud(level, dt)
  if loops then
    for name, id in pairs(loops) do obj:setVolumePitchCT(id, flat and 0 or level[name][1], level[name][2], 0, 0) end
  end
  if hum then obj:setVolumePitchCT(hum, flat and 0 or level.hum[1], level.hum[2], 0, 0) end
  local down = shown('efr_down')
  hearMoments(dt, power, down)
  if standing == 0 and down > 0 then
    if thump == nil then nodeList(); thump = source('thump', 'AudioDefault3D', 'a0') or false end
    if thump then obj:setVolume(thump, clamp(down, 0.3, 1)); obj:playSFX(thump) end
  end
  standing = down
end

-- Near the ground, fire and rolling smoke blown out from under it. Higher, a trail of smoke left hanging in the air until
-- the air is too thin to hold any. The numbers are the game's own kinds of particle.
local BLAST_BELOW, TRAIL_BELOW = 70, 30000
local puff = 0
local function smoke(height, z, power, dt)
  if power <= 0.02 or z > TRAIL_BELOW or not obj.addParticleByNodesRelative then return end
  puff = puff + dt * (20 + 40 * power)
  if puff < 1 then return end
  puff = 0
  pcall(function()
    local from = cids['r0_' .. math.random(0, 7)]
    if height < BLAST_BELOW then
      local near = 1 - height / BLAST_BELOW
      for leg = 1, FEET do
        obj:addParticleByNodesRelative(cids['s' .. leg], cids.a0, -(8 + 26 * power) * near, math.random() < 0.5 and 52 or 43, 0, 1)
      end
      obj:addParticleByNodesRelative(from, cids.r1_0, -30 * power, 29, 0, 1)
    end
    obj:addParticleByNodes(from, cids.a1, -20, 81, 0.01, 1)
  end)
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

local function far(m) return m < 1000 and string.format('%.0f m', m) or m < 100000 and string.format('%.1f km', m / 1000) or string.format('%.0f km', m / 1000) end
local function way(climb) return math.abs(climb) < 1 and 'holding' or string.format('%s %.0f km/h', climb > 0 and 'climbing' or 'falling', math.abs(climb) * 3.6) end

-- The landing guide in words, for flying by hand: what to do, how it stands, and how fast it may fall.
local arcWords
local function guide(height, climb, u)
  if s.mode == 'assisted' or onGround then return nil end
  local g = flight.guide(height, climb, u.z)
  if not g then return nil end
  local todo = g.state == 'now' and 'BRAKE NOW' or g.state == 'soon' and string.format('Brake in %.0f s', math.ceil(g.seconds)) or 'Safe speed'
  if g.lying and (g.state ~= 'good' or height < 3000) then todo = g.state == 'now' and 'STAND IT UP AND BRAKE' or 'Stand it up' end
  return { state = g.lying and g.state == 'good' and height < 3000 and 'soon' or g.state, todo = todo, most = string.format('up to %.0f km/h is safe here', g.safe * 3.6) }
end

-- Assisted takes over from the pilot when nothing else can stop it in time.
local function rescue(body, dt)
  if s.mode == 'assisted' or not flight.mustSave(watch, s, body, dt) then return end
  s.mode, s.on, leverAxis, savedAt = 'assisted', true, nil, clock
  if alarm == nil then alarm = source('alarm', 'AudioDefault3D', 'a3') or false end
  if alarm then obj:setVolume(alarm, 1); obj:playSFX(alarm) end
  say('TOO FAST TO LAND. Assisted has taken over to save you. Press N to fly by hand again.', SAVED_SECONDS)
  log('I', 'efRocketFlight', string.format('Assisted took over %.0f m up, falling at %.0f m/s', body.height, -body.vel.z))
end

-- What the Arc is doing, in words, or nil without one.
arcWords = function(now)
  local togo = flight.siteDistance(s)
  if not now.arc or not togo then return nil end
  local to = siteName and (' to ' .. siteName) or ''
  local left = togo >= 1000 and string.format(', %s%s to go', far(togo), to) or ''
  if now.arc == 'climb' then return 'Arc: climbing' .. (now.boosting and ' on Boost' or '') .. left end
  if now.arc == 'coast' then return 'Arc: coasting over the top' .. left end
  if now.waiting then return 'Arc: waiting ' .. far(flight.ARC_WAIT) .. ' up while the ground at the landing site loads' .. left end
  return 'Arc: coming down on the landing site' .. left
end

local function hud(height, now, u, dt)
  hudAt = hudAt + dt
  if hudAt < 0.25 or not gui or not gui.message or playerInfo and playerInfo.anyPlayerSeated == false then return end
  hudAt = 0
  local help = guide(height, now.climb, u)
  local arc = arcWords(now)
  gui.message(string.format('%s up, %s. Engines %.0f%%%s. Fuel %.0f%%.%s%s', far(math.max(0, height)), way(now.climb), now.power * 100,
    now.boosting and ' on Boost' or '', now.fuel * 100,
    arc and ' ' .. arc .. '.' or now.belly and ' Belly first, braking on the air.' or now.returning and now.climb < 0 and ' Coming home by itself.' or '',
    help and ' ' .. help.todo .. '.' or ''), 1.5, 'efRocketHud')
end

-- The steps for the dash: each one's name and whether it is done (by you or by itself), the one asked for now with its seconds
-- left, and the seconds to the next one and to landing.
local function stepsView(now)
  local list = {}
  for _, name in ipairs(flight.STEPS) do
    list[#list + 1] = { id = name, name = STEP_WORDS[name][1], done = now.passed and now.passed[name] or nil }
  end
  local out = { list = list, askId = now.ask, ask = now.ask and STEP_WORDS[now.ask][2] or nil, key = 'W', left = now.askLeft and math.ceil(now.askLeft) or nil,
    nextIn = now.nextIn and math.floor(now.nextIn) or nil, eta = now.eta and math.floor(now.eta) or nil,
    to = s.home and 'the launch pad' or siteName }
  -- The cockpit's switches: on the pad the checks and the countdown take the place of Ignition's W, and in the coast a job.
  local view = cockpit.view(cp)
  out.job = view.job
  if view.count then
    out.askId, out.ask, out.key, out.left, out.count = 'countdown', 'Countdown to lift-off. Press S to hold it.', '', view.count, view.count
  elseif now.ask == 'ignite' then
    out.checks = view.checks
    out.ask = view.ready and 'Checks done. Press W to start the ' .. cockpit.COUNT .. '-second countdown.'
      or 'Pre-flight checks: click each switch below in turn, here or on the panel above the windscreen.'
    if not view.ready then out.key = '' end
  end
  return out
end

-- Tells the career's dash which flight mode is on, and how high it is (EarthFreightFlightMode in app.js).
local toldMode, toldWait = nil, 0
local function tellMode(height, climb, u, now, dt)
  if not guihooks or not guihooks.trigger or playerInfo and playerInfo.anyPlayerSeated == false then toldMode = nil; return end
  toldWait = toldWait + dt
  local mode = s.mode ~= 'assisted' and 'hands' or now.arc and 'arc' or 'steady'
  if mode == toldMode and toldWait < 0.2 then return end
  toldMode, toldWait = mode, 0
  guihooks.trigger('EarthFreightFlightMode', { craft = 'Rocket', mode = mode, height = far(math.max(0, height)), way = way(climb),
    guide = guide(height, climb, u), saved = savedAt and clock - savedAt < SAVED_SECONDS and s.mode == 'assisted' or nil,
    arc = arcWords(now), boost = now.boosting or (s.boost and s.mode ~= 'assisted') or nil, steps = s.steps and stepsView(now) or nil })
end

-- Tells the pilot, once, each step asked for and each step done, and writes them to the log.
local function stepNews(now, height)
  if not s.steps then return end
  for _, name in ipairs(flight.STEPS) do
    local by = now.passed and now.passed[name]
    if by and not toldPassed[name] then
      toldPassed[name] = by
      log('I', 'efRocketFlight', string.format('step %s by %s, %.0f m up', name, by, height))
      local words = STEP_WORDS[name][3]
      if name == 'liftoff' then
        words = words .. (s.home and ' Up to space and back down to this spot.' or ' The Arc flies you to ' .. (siteName or 'the landing site') .. '.')
          .. ' Sit back: it asks for W at each new step.'
      end
      if by == 'auto' then words = words .. ' (It did this by itself.)' end
      if name ~= 'ignite' and name ~= 'touchdown' then call(name) end
      if by == 'auto' then call('missed') end
      if not (name == 'ignite' and cp.count) then say(words, name == 'cutoff' and 10 or 7) end
    elseif not by then toldPassed[name] = nil end
  end
  if now.ask ~= toldAsk then
    toldAsk = now.ask
    if now.ask and now.ask ~= 'ignite' and now.ask ~= 'touchdown' and not cp.count then
      say(STEP_WORDS[now.ask][2] .. (now.askLeft and string.format(' If you don\'t, it does it by itself in %.0f s.', now.askLeft) or ''), 6)
    end
  end
  if now.landed and not toldPassed.landed then
    toldPassed.landed = true
    call('touchdown')
    say('down. Engines off and every switch safe, and it refuels while it stands. For another flight, do the pre-flight checks again.', 8)
  end
  if not now.landed then toldPassed.landed = nil end
end

-- Tells the pilot, once, as the Arc moves on, and writes it to the log.
local function arcNews(now, height)
  local phase = now.arc and (now.waiting and 'wait' or now.arc) or s.arcDone and 'done' or s.arcMissed and 'missed' or nil
  if phase == toldPhase then return end
  toldPhase = phase
  if phase then log('I', 'efRocketFlight', string.format('Arc %s %.0f m up, %.0f m from the site, %.0f%% fuel', phase, height, flight.siteDistance(s) or -1, s.fuel * 100)) end
  if phase == 'coast' and not s.steps then say('engines off. Coasting over the top to the landing site.', 6)
  elseif phase == 'wait' then call('wait'); say('waiting ' .. far(flight.ARC_WAIT) .. ' up until the ground at the landing site has loaded.', 8)
  elseif phase == 'done' then call('hover'); say('over the landing site' .. (siteName and (' at ' .. siteName) or '') .. (s.steps and '. Press W to set it down.' or '. Hold S to set it down.'), 10)
  elseif phase == 'missed' then say('too far from the landing site to reach it now, so it is landing here.' .. (s.steps and ' Press W to set it down.' or ' Hold S to set it down.'), 10) end
end

-- The cockpit's switches --------------------------------------------------------------------------------------------------
-- A sound from the cockpit, once.
local function play(name, volume)
  if toHud(name, volume) then return end
  if shots[name] == nil then nodeList(); shots[name] = source(name, 'AudioDefault3D', 'a3') or false end
  if shots[name] then obj:setVolume(shots[name], volume or 1); obj:playSFX(shots[name]) end
end

countNow = function(id)
  local now = rd and radio.now(rd, id)
  if now then play('radio_' .. now, RADIO_VOLUME) end
end

-- The hum the checks leave behind them, louder with each one: 0 is quiet.
local function setHum(level)
  humLevel = level
  if v.mpVehicleType ~= 'R' and guihooks and guihooks.trigger then return end      -- the HUD plays it (show)
  if level > 0 and hum == nil then
    nodeList(); hum = source('hum', 'AudioDefaultLoop3D', 'a3') or false
    if hum then obj:setVolumePitchCT(hum, 0, 1, 0, 0); obj:playSFX(hum) end
  end
  if hum then obj:setVolumePitchCT(hum, level, 0.9 + 0.3 * level, 0, 0) end
end

-- W on the pad: the countdown, once the checks are done.
countdown = function()
  if not cp.count and (s.ask ~= 'ignite' or not onGround) then return say('not ready to launch yet: it lights its engines on the ground, after the checks.', 5) end
  local started = cockpit.startCount(cp)
  if started == 'counting' then return say('the countdown is running. Press S to hold it.', 4) end
  if started == 'checks' then
    local nxt = cockpit.nextCheck(cp)
    return say('pre-flight checks first. ' .. nxt.ask .. (nxt.hud and '' or ' Click it on the HUD, or on the panel above the windscreen.'), 8)
  end
  play('tick'); countNow('ten')
  say(string.format('countdown started: lift-off in %d seconds. Press S to hold it.', cockpit.COUNT), 3)
end

-- A switch clicked, in the cockpit or on the HUD, by its id in cockpit.lua.
local function flip(id)
  if not flight or not cp or v.mpVehicleType == 'R' then return end
  if not s.steps then return say('the switches only work on the pilot\'s steps.', 4) end
  local did, item = cockpit.flip(cp, tostring(id), not s.on and onGround)
  if not did then return end
  play('switch')
  if did == 'check' then
    play(item.sound); setHum(HUM[item.id] or 0.3); call(item.id)
    local nxt = cockpit.nextCheck(cp)
    say(item.done .. (nxt and ' Next: ' .. nxt.ask or ' All checks done. Press W to start the countdown.'), 8)
  elseif did == 'first' then say('not yet. First: ' .. item.ask, 6)
  elseif did == 'job' then play(item.sound); call('fixed'); say(item.done, 8)
  elseif did == 'already' then say(item.switch .. ' is on already.', 4)
  elseif cp.job then say('not that one. ' .. cp.job.ask, 6)
  else say(item.switch .. ': nothing to do with it right now.', 4) end
end

-- The countdown and the coast jobs as time goes by: beeps, the engines lighting, lift-off, a job's light coming on.
switchNews = function(now, dt)
  if not s.steps then return end
  local coast = now.arc == 'coast' and not now.ask
  for _, ev in ipairs(cockpit.update(cp, dt, { coast = coast, nextIn = now.nextIn, landed = now.landed })) do
    local what = ev[1]
    if what == 'tick' then
      play('tick', ev[2] <= 3 and 1 or 0.7)
      if radio.COUNT[ev[2]] then countNow(radio.COUNT[ev[2]]) end
      if ev[2] > cockpit.IGNITE_AT then say(string.format('%d...', ev[2]), 1.5) end
    elseif what == 'ignite' then flight.press(s); call('ignite'); say('ignition! ' .. cockpit.IGNITE_AT .. '...', 2)
    elseif what == 'liftoff' then flight.press(s)
    elseif what == 'job' then
      play('chime'); call(ev[2].id)
      say(ev[2].light .. '. ' .. ev[2].ask .. ' Click ' .. ev[2].switch .. ' on the HUD, or on the panel above the windscreen.', 10)
      log('I', 'efRocketFlight', 'coast job ' .. ev[2].id)
    elseif what == 'missed' then
      call('missed')
      say(ev[2].light .. ': no answer, so mission control sorted it out from the ground.', 7)
    elseif what == 'safed' then setHum(0) end
  end
end

-- The dash's needles and lights (tools/blender/rocket_gauges.py lists them). push = the engines' and the air's, N for each kg.
local function showDash(pos, height, f, u, push, now, dt)
  local e = electrics.values
  e.efr_km = clamp(round(math.max(0, pos.z) / 1000, pos.z < 20000 and 0.1 or 0.5), 0, 400)
  e.efr_low = clamp(round(height, 1), 0, 1000)
  e.efr_kmh = math.min(10000, round(now.speed * 3.6, 10))
  e.efr_vsi = clamp(round(now.climb, 0.2), -50, 50)
  e.efr_lean = round(math.deg(math.acos(clamp(u.z, -1, 1))), 1)
  -- Which way its front points, while it is upright enough to have one: lying on its belly, where its nose points.
  local to = math.abs(f.z) < 0.7 and f or u
  e.efr_heading = round(math.deg(math.atan2(to.x, to.y)), 1) % 360
  e.efr_fuel = round(now.fuel, 0.005)
  -- The belly sheds its heat as light, so its heat goes by the fourth root of the wind's power.
  local hot = math.max(15, (0.01 * now.flux / 5.67e-8) ^ 0.25 - 273)
  heat = heat + (hot - heat) * math.min(1, dt / (hot > heat and 1.5 or 8))
  e.efr_heat = clamp(round(heat, 5), 0, 2000)
  gNow = gNow + ((onGround and 1 or push / 9.81) - gNow) * math.min(1, dt * 5)
  e.efr_g = clamp(round(gNow, 0.1), 0, 16)
  e.efr_w_engines = s.on and s.fuel > 0 and 1 or 0
  e.efr_w_space = pos.z >= 100000 and 1 or 0
  e.efr_w_belly = now.belly and 1 or 0
  e.efr_w_heat = e.efr_glow > 0 and 1 or 0
  e.efr_w_fuel = now.fuel < 0.12 and 1 or 0
  e.efr_w_assist = s.mode == 'assisted' and 1 or 0
  e.efr_w_hand = s.mode ~= 'assisted' and 1 or 0
end

local function fresh()
  nodes, cids, rest = nil, {}, {}
  lastF, askedAt, startZ, leverAxis = nil, nil, nil, nil
  onGround, still, lastHeight, glowNow, warned = false, 0, 0, 0, false
  watch, savedAt = {}, nil
  heat, gNow = 15, 1
  for leg = 1, FEET do electrics.values['efr_leg_' .. leg] = 0 end
  for _, name in ipairs({ 'power', 'thrust', 'glow', 'air', 'down', 'flicker', 'legs_away' }) do electrics.values['efr_' .. name] = 0 end
  above, aboveAt, toldPhase = nil, nil, nil
  lastUp, toldAsk, toldPassed = 0, nil, {}
  electrics.values.efr_down, standing = 1, 1
end

local function init()
  local ok, mod = pcall(require, 'earthFreightRocket/flight')
  if not ok or type(mod) ~= 'table' then log('E', 'efRocketFlight', 'could not load the flight maths: ' .. tostring(mod)); return end
  flight, s = mod, mod.new()
  s.steps = not M.handFlying
  cockpit = require('earthFreightRocket/cockpit')
  cp = cockpit.new()
  radio = require('earthFreightRocket/radio')
  rd = radio.new()
  for id in pairs(radio.LINES) do SOUNDS['radio_' .. id] = '/vehicles/ef_rocket/sounds/radio/' .. id .. '.ogg' end
  for _, name in ipairs({ 'efr_climb', 'efr_pitch', 'efr_roll', 'efr_yaw' }) do addInput(name) end
  fresh()
end

-- A reset stands it up again with a full tank, its engines as they were. Flying by the pilot's steps, one that puts it down by the
-- ground (a teleport) stops them: lit, it would lift to a hover that no step brings down.
local SET_DOWN = 10               -- metres up at most to count as put down
local function reset()
  if not flight then return end
  local on, mode, site = s.on, s.mode, s.site
  s = flight.new()
  s.on, s.mode, s.site, replay = on, mode, site, true
  s.steps = not M.handFlying
  if cp then cp.count, cp.lit = nil, nil end       -- a countdown doesn't carry on through a reset
  if hum then obj:playSFX(hum) end
  fresh()
  justReset = true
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
    if s.steps then call('hired') end
    say(s.steps and 'first the pre-flight checks: click the switches on the HUD, or on the panel above the windscreen, top to bottom. Then press W to start the countdown. After lift-off W gives the go for each step of the flight.'
      or 'press I to light the engines, then hold W to climb.', 14)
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
  -- Flying to a landing site the ground is not where it took off: the career's measure, moved on by the climb since, until
  -- the ground is felt.
  if not below and above and aboveAt and clock - aboveAt < SITE_FRESH and s.site then
    startZ = base.z - (above + vel.z * (clock - aboveAt)) - feet
  end
  local height = (below or base.z - startZ) - feet

  if justReset then
    justReset = false
    -- Put down by the ground, every switch is off again, ready for the next flight's checks.
    if s.steps and below and height < SET_DOWN then s.on = false; cp = cockpit.new(); setHum(0) end
  end
  local legs = legsDown(u)
  local was = onGround
  onGround = legs >= 2 and vel:length() < 8
  -- Resting on something one-sided: with the pilot holding it down and nothing moving, it has landed.
  local up = value('efr_climb')
  -- W pressed: on the pad it starts the countdown once the checks are done, and after that it is the go for the step asked
  -- for now. S on the pad holds the countdown.
  if s.steps and up > 0.5 and lastUp <= 0.5 then
    if s.ask == 'ignite' or cp.count then countdown()
    elseif not flight.press(s) and not onGround and clock - quietAt > 6 then
      quietAt = clock
      say((cp.job and 'not W this time: ' .. cp.job.ask or 'nothing to do right now: the Arc is flying. It asks for W at the next step.'), 5)
    end
  end
  if s.steps and up < -0.5 and lastUp >= -0.5 and cockpit.hold(cp) then
    play('switch'); call('hold'); say('countdown held. Press W to start it again from ' .. cockpit.COUNT .. '.', 6)
  end
  lastUp = up
  still = (up < 0 or s.landingGo) and legs >= 1 and vel:length() < 0.3 and still + dt or 0
  if still > 0.5 then onGround = true end
  if onGround then startZ = base.z - (below or feet) end
  if onGround ~= was then electrics.values.efr_down = onGround and round(clamp(-vel.z / 3, 0.1, 1), 0.05) or 0 end

  local body = { vel = vel, w = w, f = f, u = u, total = total, I = I, z = pos.z, height = height, onGround = onGround }
  flight.drift(s, vel, dt)
  rescue(body, dt)
  local F, T, now = flight.update(s, { up = up, forward = value('efr_pitch'), right = value('efr_roll'), yaw = value('efr_yaw'), lever = leverAxis }, body, dt)
  local push, alpha = flight.rigidPush(F, T, total, I)
  push, alpha = vec(push) * dt, vec(alpha) * dt
  local m = vec(mid)
  for i, n in ipairs(list) do
    obj:applyForceVector(n.cid, (push + alpha:cross(points[i].pos - m)) * (n.mass / STEP))
  end

  glowNow = glowNow + (now.glow - glowNow) * math.min(1, dt * 2)
  local e = electrics.values
  e.efr_power = s.on and s.fuel > 0 and round(math.max(now.power, 0.01), 0.01) or round(now.power, 0.01)
  e.efr_thrust = round(now.power * (now.boosting and flight.BOOST or 1), 0.01)
  e.efr_glow = glowNow > 1.5 and 2 or glowNow > 0.4 and 1 or 0
  e.efr_air = round(now.air, 1)
  if now.fuel < 0.12 and not warned and not onGround then warned = true; say(s.steps and 'fuel is low.' or 'fuel is low. Let go of W and let it bring you down.', 8) end
  if now.fuel > 0.2 then warned = false end
  showDash(pos, height, f, u, math.sqrt(F.x * F.x + F.y * F.y + F.z * F.z) / total, now, dt)
  showLegs(height, u)
  smoke(height, pos.z, now.power, dt)
  hud(height, now, u, dt)
  note(pos, height, now.speed, now, dt)
  tellMode(height, now.climb, u, now, dt)
  arcNews(now, height)
  switchNews(now, dt)
  stepNews(now, height)
  if s.steps then
    radio.watch(rd, now, height, dt)
    local id = radio.update(rd, dt)
    if id then play('radio_' .. id, RADIO_VOLUME) end
  end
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
  if s.steps then return countdown() end        -- on the pilot's steps, the engines light at the end of the countdown
  s.on, replay = true, true
  if s.site and s.mode == 'assisted' then
    return say('engines lit. Hold W to lift off and the Arc flies you to ' .. (siteName or 'the landing site') .. '.', 10)
  end
  say('engines lit. Hold W to climb, for as long as you dare. Let go and it comes home by itself. Hold S to set it down.', 10)
end

local function toggleMode()
  if not flight or v.mpVehicleType == 'R' then return end
  if not M.handFlying then return say('this test version flies in Assisted only.', 4) end
  s.mode = s.mode == 'assisted' and 'simulation' or 'assisted'
  leverAxis = nil
  if s.arc then
    return say(s.mode == 'assisted' and 'Assisted. The Arc carries on to the landing site.'
      or 'by hand. The Arc waits: press N again and it carries on to the landing site. X switches Boost.', 6)
  end
  say(s.mode == 'assisted' and 'Assisted. Let go and it holds still, or comes home and stops above the ground.'
    or 'by hand. W and S move the throttle and the stick turns it. Below 2 km, W and S set how fast you come down. X switches Boost.', 6)
end

-- Boost: the engines push half as hard again and burn fuel as much faster. By hand it is the pilot's; Assisted and the Arc use it
-- by themselves.
local function toggleBoost()
  if not flight or v.mpVehicleType == 'R' then return end
  if s.mode == 'assisted' then s.boost = false; return say('Assisted uses Boost by itself when it needs it.', 5) end
  s.boost = not s.boost
  say(s.boost and 'Boost on: half as much push again, and fuel goes half as fast again.' or 'Boost off.', 4)
end

-- The landing site, from the career every quarter of a second: east and north of the rocket (m), whether the ground there has
-- loaded, the rocket's own height above the ground as the game measures it (or nil), and the site's name. No east clears it.
local function setSite(east, north, ready, high, name)
  if not flight then return end
  east, north = tonumber(east), tonumber(north)
  if not east or not north then flight.setSite(s, nil); siteName, above, aboveAt = nil, nil, nil; return end
  flight.setSite(s, east, north, ready)
  siteName = type(name) == 'string' and name ~= '' and name or nil
  above, aboveAt = tonumber(high), tonumber(high) and clock or nil
end

M.init = init
M.reset = reset
M.updateGFX = updateGFX
M.toggleEngines = toggleEngines
M.toggleMode = toggleMode
M.toggleBoost = toggleBoost
M.setSite = setSite
M.flip = flip
M.setLever = function(place) leverAxis = clamp(tonumber(place) or 0, 0, 1) end      -- a joystick's throttle, when flying by hand

return M
