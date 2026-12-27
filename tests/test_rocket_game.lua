-- MadMerick's EF-4 test rocket in a pretend game: the real jbeam's weights, the real controller and flight maths, on four
-- sprung legs over flat ground. It lights its engines, hovers, leans, lands, goes to space and comes home. Its files agree.
local dir = (arg[0]:match('^(.*)[/\\]') or '.')
local T = dofile(dir .. '/testlib.lua')
local json = require('json')
local mod = dir .. '/../mod/earth_freight/'
local BASE = mod .. 'vehicles/ef_rocket/'
package.path = mod .. 'lua/vehicle/?.lua;' .. package.path

local function read(path) local f = assert(io.open(path, 'rb')); local s = f:read('*a'); f:close(); return s end
local function readJson(path) return json.decode((('\n' .. read(path)):gsub('\n//[^\n]*', ''))) end
local part = readJson(BASE .. 'ef_rocket.jbeam').ef_rocket

-- ===== The files ====================================================================================================
local NODES, at, mass = {}, {}, 0
for i = 2, #part.nodes do
  local r = part.nodes[i]
  if r[1] then
    local n = { cid = #NODES, name = r[1], x = r[2], y = r[3], z = r[4], mass = r[5].nodeWeight, posX = r[2], posY = r[3], posZ = r[4] }
    NODES[#NODES + 1], at[r[1]], mass = n, n, mass + n.mass
  end
end
T.check(mass > 28000 and mass < 32000, 'about thirty tonnes')
for _, list in ipairs({ part.beams, part.triangles, part.refNodes }) do
  for i = 2, #list do for _, name in ipairs(list[i]) do T.check(at[name], tostring(name) .. ' is a node') end end
end
local model, skins = read(BASE .. 'ef_rocket.dae'), readJson(BASE .. 'main.materials.json')
for i = 2, #part.flexbodies do T.check(model:find('name="' .. part.flexbodies[i][1] .. '"', 1, true), part.flexbodies[i][1] .. ' is in the model') end
for name in model:gmatch('<material id="([%w_]+)%-material"') do T.check(skins[name], name .. ' has a material') end
for name, glow in pairs(part.glowMap) do
  T.check(model:find(name .. '-material', 1, true), name .. ' is on the model')
  for _, state in ipairs({ 'on', 'off', 'on_intense' }) do T.check(not glow[state] or skins[glow[state]], name .. ' ' .. state) end
end
for i = 2, #part.props do
  local p = part.props[i]
  local a, x, y = at[p[3]], at[p[4]], at[p[5]]
  T.check(x.x > a.x + 1 and math.abs(x.y - a.y) + math.abs(x.z - a.z) < 1e-6, p[2] .. ' goes by a node to its left')
  T.check(y.z > a.z + 1 and math.abs(y.x - a.x) + math.abs(y.y - a.y) < 1e-6, p[2] .. ' stands up')
end
for i = 2, #part.props do T.check(part.props[i][2] == 'POINTLIGHT' or model:find('name="' .. part.props[i][2] .. '"', 1, true), part.props[i][2] .. ' is in the model') end
-- The overhead switches the pilots can click: each a box on nodes of its own, flipping a switch the cockpit knows.
local cockpit, clickable = require('earthFreightRocket/cockpit'), {}
for i = 2, #part.triggers do for j = 3, 5 do T.check(at[part.triggers[i][j]], part.triggers[i][1] .. ' stands on nodes') end end
for i = 2, #part.events do
  local id = part.events[i][4].onDown:match("flip%('(%w+)'%)")
  T.check(cockpit.byId[id], tostring(id) .. ' is a switch'); clickable[id] = true
end
for _, list in ipairs({ cockpit.CHECKS, cockpit.JOBS }) do for _, k in ipairs(list) do T.check(clickable[k.id] or k.hud, k.switch .. ' can be clicked') end end
local actions = readJson(BASE .. 'input_actions_ef_rocket.json')
for _, name in ipairs({ 'keyboard', 'xidevice', '0405044f', '1002346e' }) do
  local used = {}
  for _, b in ipairs(readJson(BASE .. 'inputmaps/' .. name .. '.json').bindings) do
    T.check(actions[b.action], b.action .. ' is an action'); T.check(not used[b.control], b.control .. ' is used once'); used[b.control] = true
  end
end

local PROPS = {}
-- The game slides a prop down along +y and back along +z, so only y = -1 takes a leg straight up into its pod.
for i = 2, #part.props do
  local p = part.props[i]
  if p[2]:find('^efr_leg') then T.check(p[8].x == 0 and p[8].y == -1 and p[8].z == 0, p[2] .. ' slides straight up') end
end
for i = 2, #part.props do PROPS[i - 2] = { mesh = part.props[i][2], func = part.props[i][1] } end

-- ===== The pretend game =============================================================================================
local mt = {}; mt.__index = mt
function vec3(x, y, z) return setmetatable({ x = x, y = y, z = z }, mt) end
mt.__add = function(a, b) return vec3(a.x + b.x, a.y + b.y, a.z + b.z) end
mt.__sub = function(a, b) return vec3(a.x - b.x, a.y - b.y, a.z - b.z) end
mt.__mul = function(a, k) return vec3(a.x * k, a.y * k, a.z * k) end
function mt:cross(b) return vec3(self.y * b.z - self.z * b.y, self.z * b.x - self.x * b.z, self.x * b.y - self.y * b.x) end
function mt:dot(b) return self.x * b.x + self.y * b.y + self.z * b.z end
function mt:length() return math.sqrt(self:dot(self)) end
function mt:normalized() return self * (1 / math.max(1e-12, self:length())) end

local mid = vec3(0, 0, 0)
for _, n in ipairs(NODES) do mid = mid + vec3(n.x, n.y, n.z) * (n.mass / mass) end
local round, long = 0, 0                  -- inertia about its sides and about its length
for _, n in ipairs(NODES) do round = round + n.mass * ((n.x ^ 2 + n.y ^ 2) / 2 + (n.z - mid.z) ^ 2); long = long + n.mass * (n.x ^ 2 + n.y ^ 2) end
local flight = require('earthFreightRocket/flight')

local function game(remote)
  local g = { said = {}, sounds = {}, played = {}, loops = {}, logged = {}, modes = {}, pushes = 0, hardest = 0, spin = 0, top = 0 }
  local X, Y, Z = vec3(1, 0, 0), vec3(0, 1, 0), vec3(0, 0, 1)
  local pos, vel, w = vec3(0, 0, mid.z), vec3(0, 0, 0), vec3(0, 0, 0)
  local legs, dv, turn = { 0, 0, 0, 0 }, vec3(0, 0, 0), vec3(0, 0, 0)
  local function arm(n) local x, y, z = n.x - mid.x, n.y - mid.y, n.z - mid.z; return X * x + Y * y + Z * z end
  local ref, place = at.a1, function(n)
    local leg = n.name:match('^[sf](%d)')
    return arm(n) + Z * (leg and legs[tonumber(leg)] or 0)
  end
  electrics = { values = {} }
  input = { state = {} }
  for _, p in pairs(PROPS) do p.hidden = false end
  v = { data = { nodes = NODES, props = PROPS }, mpVehicleType = remote and 'R' or nil }
  playerInfo = { anyPlayerSeated = true }
  newTemporalSmoothing = function() return {} end
  log = function(_, _, words) g.logged[#g.logged + 1] = words end
  gui = { message = function(words, _, kind) g.said[kind] = words end }
  guihooks = { trigger = function(name, told)
    -- The pilot's sounds go to the HUD, which plays them flat.
    if name == 'EarthFreightRocketLoops' then
      T.check(not remote, 'only the pilot\'s own loops'); g.hudLoops = told
      if pos.z > 50000 then g.humHigh = math.max(g.humHigh or 0, told.hum) end
      g.rumbleMost = math.max(g.rumbleMost or 0, told.rumble)
      if told.plasma then g.plasmaMost = math.max(g.plasmaMost or 0, told.plasma) end
      return
    end
    if name == 'EarthFreightRocketSound' then
      T.check(io.open(mod .. told.path:gsub('^/', '')), told.path); T.check(not remote, 'only the pilot\'s own')
      g.sounds[#g.sounds + 1] = told.path; g.played[told.path] = (g.played[told.path] or 0) + 1
      return
    end
    g.modes[told.mode] = told.craft; g.told = told
  end }
  obj = {
    getPosition = function() return pos + arm(ref) end, getVelocity = function() return vel end,
    getDirectionVector = function() return Y * -1 end, getDirectionVectorUp = function() return Z end,
    getNodePosition = function(_, cid) return place(NODES[cid + 1]) - arm(ref) end, getNodeMass = function(_, cid) return NODES[cid + 1].mass end,
    castRayStatic = function(_, from, way, max) T.check(way.z == -1, 'down'); return from.z > 0 and from.z < max and from.z or max end,
    createSFXSource2 = function(_, path) T.check(io.open(mod .. path:gsub('^/', '')), path); g.sounds[#g.sounds + 1] = path; return path end,
    setVolumePitchCT = function(_, id, volume, pitch) g.loops[id] = { volume, pitch }; if id:find('plasma', 1, true) then g.plasmaMost = math.max(g.plasmaMost or 0, volume) end end, setVolume = function() end, playSFX = function(_, id) g.played[id] = (g.played[id] or 0) + 1 end,
    addParticleByNodesRelative = function(_, a, b) T.check(a and b, 'two nodes'); g.smoke = true end,
    addParticleByNodes = function(_, a, b) T.check(a and b, 'two nodes'); g.trail = pos.z end,
    applyForceVector = function(_, cid, f)
      local n = NODES[cid + 1]
      g.pushes, dv, turn = g.pushes + 1, dv + f * (1 / 2000 / mass), turn + arm(n):cross(f * (1 / 2000))
    end,
  }
  local c = dofile(BASE .. 'lua/controller/efRocketFlight.lua')
  c.init()
  function g.key(name, x) electrics.values['efr_' .. name .. '_input'] = x end
  function g.run(seconds, dt, stop)
    dt = dt or 1 / 50
    for _ = 1, math.floor(seconds / dt) do
      dv, turn = vec3(0, 0, 0), vec3(0, 0, 0)
      c.updateGFX(dt)
      vel = vel + dv
      local along = turn:dot(Z)
      w = w + Z * (along / long) + (turn - Z * along) * (1 / round)
      for _ = 1, 40 do
        local h, F, M = dt / 40, vec3(0, 0, -flight.gravity(pos.z) * mass), vec3(0, 0, 0)
        for j = 1, 4 do
          local foot = arm(at['f' .. j .. '0']); foot = vec3(foot.x, foot.y, foot.z)
          local deep, v_ = -(pos.z + foot.z), vel + w:cross(foot)
          legs[j] = math.max(0, deep)
          if deep > 0 then
            local N = math.max(0, 1.1e6 * deep - 9e4 * v_.z)
            local f = vec3(-v_.x, -v_.y, 0) * math.min(4e4, N / math.max(0.05, math.sqrt(v_.x ^ 2 + v_.y ^ 2))) + vec3(0, 0, N)
            F, M = F + f, M + foot:cross(f)
          end
        end
        if g.lastLegs == 0 and legs[1] + legs[2] + legs[3] + legs[4] > 0 then g.hit = -vel.z end
        g.lastLegs = legs[1] + legs[2] + legs[3] + legs[4]
        vel = vel + F * (h / mass)
        along = M:dot(Z)
        w = w + Z * (along / long * h) + (M - Z * along) * (h / round)
        pos = pos + vel * h
        Y = (Y + w:cross(Y) * h):normalized(); Z = (Z + w:cross(Z) * h); Z = (Z - Y * Z:dot(Y)):normalized(); X = Y:cross(Z)
      end
      g.pos, g.vel, g.up, g.front, g.w = pos, vel, Z, Y * -1, w
      g.top = math.max(g.top, pos.z)
      if g.watch then g.watch() end
      T.check(pos.z == pos.z and w:length() < 3, 'it stays sane')
      if stop and stop() then return true end
    end
  end
  -- BeamNG.Earth's teleport: set down straight and still, up metres above the ground, and reset.
  function g.teleport(up)
    pos, vel, w = vec3(0, 0, mid.z + up), vec3(0, 0, 0), vec3(0, 0, 0)
    X, Y, Z = vec3(1, 0, 0), vec3(0, 1, 0), vec3(0, 0, 1)
    c.reset()
  end
  -- The pre-flight checks, W for the countdown, and lift-off ten seconds later.
  function g.launch()
    for _, id in ipairs({ 'batt1', 'busa', 'cabin', 'dest', 'arm' }) do c.flip(id) end
    g.key('climb', 1); g.run(0.2); g.key('climb', 0); g.run(11)
  end
  g.c, g.height = c, function() return pos.z - mid.z end
  return g
end
-- Which flame is drawn, 0 for none. There is never more than one.
-- How many legs can be seen.
local function legsSeen()
  local n = 0
  for _, p in pairs(PROPS) do if p.mesh:find('^efr_leg') and not p.hidden then n = n + 1 end end
  return n
end
local function lit()
  local on = 0
  for _, p in pairs(PROPS) do if p.mesh:find('^efr_flame') and not p.hidden then T.check(on == 0, 'one flame at a time'); on = tonumber(p.mesh:match('%d')) end end
  return on
end
local e = function(name) return electrics.values['efr_' .. name] end

-- The dash, watched the whole time: every dial and light must move, and stay on its scale.
local seen, scale = {}, {}
for i = 2, #part.props do if part.props[i][2]:find('needle') then scale[part.props[i][1]] = part.props[i][12] end end
for i = 0, 6 do scale[next(part.glowMap['efr_lamp' .. i].simpleFunction)] = 1 end
local function dash()
  for name, per in pairs(scale) do
    local x = electrics.values[name]
    if x then
      T.check(x == x and (x * per) >= -136 and (x * per) <= 361, name .. ' is on its dial: ' .. x)
      local s = seen[name] or { x, x }; seen[name] = s; s[1], s[2] = math.min(s[1], x), math.max(s[2], x)
    end
  end
end

-- ===== Flying it ====================================================================================================
local g = game(); g.watch = dash
-- First Assisted as it flies without the pilot's steps (kept for when flying by hand comes back): held on the stick.
g.c.handFlying = true; g.c.reset()
g.key('climb', 1); g.run(4)
T.check(math.abs(g.height()) < 0.1 and g.up.z > 0.9999 and e('power') == 0 and e('down') > 0, 'it stands with its engines off')
g.key('climb', 0); g.c.toggleEngines(); g.run(2)
T.check(math.abs(e('leg_1')) < 0.2 and legsSeen() == 4, 'its legs are out'); T.check(math.abs(g.height()) < 0.1 and e('power') == 0.01 and lit() == 1, 'it idles on its legs')
T.eq(g.modes.steady, 'Rocket', 'the dash knows'); T.check(g.said.efRocketHud:find('Fuel 100%%'), 'and the pilot: ' .. g.said.efRocketHud)
g.key('climb', 1); g.run(6); g.key('climb', 0)
T.check(e('down') == 0 and g.smoke and #g.sounds >= 2, 'it leaves the ground with smoke and noise')
g.run(25); local z = g.height(); g.run(10)
T.check(z > 15 and z < 200 and math.abs(g.height() - z) < 0.5 and g.vel:length() < 0.2, 'it hovers: ' .. z)
g.key('pitch', 1); g.run(6); T.check(g.vel.y < -8 and math.abs(g.vel.x) < 1 and g.up.y < -0.2, 'the stick forward goes forward')
g.key('pitch', 0); g.key('roll', 1); g.run(6); T.check(g.vel.x < -4, 'right'); g.key('roll', 0); g.run(35)
T.check(g.vel:length() < 0.5, 'and it stops')
g.key('climb', -1); T.check(g.run(120, nil, function() return e('down') > 0 end), 'it lands'); g.run(3)
T.check(g.hit < 1.8 and math.abs(g.height()) < 0.1 and g.up.z > 0.999, 'softly: ' .. g.hit)
g.key('climb', 0); g.run(3); T.check(math.abs(g.height()) < 0.1 and g.vel:length() < 0.02, 'and stays there')
g.c.toggleEngines(); g.run(25); T.check(e('power') == 0 and lit() == 0 and g.said.efRocketHud:find('Fuel 100%%'), 'full again')

-- The pilot's steps: to space, at a slow machine's 25 frames a second, and home, W giving the go for each step two seconds
-- after it is asked, and the stick held over the whole way, which does nothing.
g.c.handFlying = false; g.c.reset(); g.run(1)
g.played, g.plasmaMost = {}, 0
local function heard(name) for _, path in ipairs(g.sounds) do if path:find('/' .. name .. '.ogg', 1, true) then return true end end end
T.check(g.told.steps and g.told.steps.askId == 'ignite' and g.told.steps.ask:find('Pre-flight checks', 1, true) and g.told.steps.key == '', 'the HUD asks for the pre-flight checks')
T.eq(#g.told.steps.list, 7, 'and lists the seven steps'); T.eq(#g.told.steps.checks, 5, 'and the five checks, the landing site among them')
T.check(g.told.steps.checks[1].now and g.told.steps.checks[1].switch == 'BATT 1', 'BATT 1 first')
g.key('climb', 1); g.run(0.2); g.key('climb', 0); g.run(1)
T.check(g.said.efRocket:find('pre-flight checks first', 1, true) and g.said.efRocket:find('BATT 1', 1, true), 'W before the checks says what to do: ' .. g.said.efRocket)
T.eq(lit(), 0, 'and lights nothing')
g.c.flip('arm'); T.check(g.said.efRocket:find('First: Switch on BATT 1', 1, true), 'out of turn it says which comes first')
g.c.flip('fans'); T.check(g.said.efRocket:find('nothing to do', 1, true), 'a coast switch does nothing on the pad')
for i, id in ipairs({ 'batt1', 'busa', 'cabin', 'dest', 'arm' }) do
  if id == 'dest' then T.check(g.told.steps.checks[i].now, 'after the cabin, the landing site: the HUD shows its map') end
  g.c.flip(id); g.run(0.5)
  T.check(g.told.steps.checks[i].done and heard(({ 'power', 'computer', 'cabin', 'computer', 'pumps' })[i]), id .. ' is done, with its sound')
end
T.check(heard('switch') and g.hudLoops.hum > 0.1, 'the switches click and leave a quiet hum')
T.check(g.said.efRocket:find('All checks done', 1, true) and g.told.steps.ask:find('Press W to start', 1, true) and g.told.steps.key == 'W', 'then W for the countdown')
g.c.flip('busa'); T.check(g.said.efRocket:find('on already', 1, true), 'a check done stays done')
-- The countdown, held with S and started again.
g.key('climb', 1); g.run(0.2); g.key('climb', 0); g.run(3)
T.check(g.told.steps.askId == 'countdown' and g.told.steps.count == 7 and heard('tick'), 'the countdown runs: ' .. tostring(g.told.steps.count))
g.key('climb', -1); g.run(0.2); g.key('climb', 0); g.run(1)
T.check(g.told.steps.askId == 'ignite' and lit() == 0 and g.said.efRocket:find('countdown held', 1, true), 'S holds it')
local asked, gave, flamesSeen, notes, askedFor = 0, {}, {}, {}, nil
local jobs, jobFor = {}, 0
local function pilot(dt)
  local st = g.told and g.told.steps
  -- The coast jobs: the first one done after three seconds, the others left alone.
  if st and st.job then
    if not jobs[st.job.id] then jobs[#jobs + 1] = st.job.id; jobs[st.job.id] = { said = g.said.efRocket }; jobFor = 0 end
    jobFor = jobFor + dt
    if #jobs == 1 and jobFor > 3 then g.c.flip(st.job.id); jobs[st.job.id].done = g.said.efRocket end
    T.check(gave.cutoff and not gave.reentry, 'jobs come in the coast')
  end
  if g.said.efRocket and g.said.efRocket:find('mission control sorted it out', 1, true) then notes.missed = true end
  if st and st.count then notes.counted = math.min(notes.counted or 99, st.count) end
  if st and st.askId and st.askId == askedFor then asked = asked + dt else asked = 0 end
  askedFor = st and st.askId
  g.key('climb', asked > 2 and 1 or 0)
  for _, step in ipairs(st and st.list or {}) do if step.done and not gave[step.id] then gave[step.id] = step.done end end
  if st and st.nextIn and st.eta and st.to == 'the launch pad' and gave.cutoff and not gave.reentry and st.eta > st.nextIn + 200 then notes.timed = true end
  if gave.cutoff and not gave.reentry and g.height() > 250000 then notes.facing = math.min(notes.facing or 1, -g.front.z); notes.spin = math.max(notes.spin or 0, g.w:length()) end
  if g.vel.z > 0 and g.trail then notes.trail = math.max(notes.trail or 0, g.trail) end
end
g.key('pitch', 1); g.key('yaw', 1)
local home = g.pos
local hot, belly, burnt = 0, false, {}
T.check(g.run(1200, 1 / 25, function()
  pilot(1 / 25); flamesSeen[lit()] = true; hot = math.max(hot, e('glow')); belly = belly or math.abs(g.up.z) < 0.1
  if g.height() > 80 and g.vel.z > 0 then T.eq(legsSeen(), 0, 'its legs are out of sight') end
  if g.height() < 1500 and g.top > 2e5 then burnt[lit()] = true end
  return gave.touchdown and e('down') > 0 and e('w_engines') == 0
end), 'it flies the whole way and lands')
g.key('pitch', 0); g.key('yaw', 0); g.key('climb', 0); g.run(0.5)
local function away() return math.sqrt((g.pos.x - home.x) ^ 2 + (g.pos.y - home.y) ^ 2) end
print(('steps: top %.0f km, landed %.1f m from where it left at %.1f m/s'):format(g.top / 1000, away(), g.hit))
for _, name in ipairs({ 'ignite', 'liftoff', 'boost', 'cutoff', 'reentry', 'burn', 'touchdown' }) do T.eq(gave[name], 'you', 'the pilot gave the go for ' .. name) end
T.check(g.top > 3.6e5 and g.top < 3.92e5 and belly and hot == 2, 'space, and back through the air belly first and glowing')
T.check(flamesSeen[7] or flamesSeen[9], 'a wide flame up high'); T.check(flamesSeen[5] and flamesSeen[6] or flamesSeen[8], 'and it spread on the way')
T.check(notes.trail > 20000 and notes.trail < 31000, 'its smoke stops in thin air: ' .. tostring(notes.trail)); T.check(burnt[4] or burnt[5], 'lit to land')
T.check(away() < 60, 'back where it took off, the stick never steering it')
T.check(g.hit < 1.8 and g.up.z > 0.999 and legsSeen() == 4, 'softly, on its legs')
T.check(g.said.efRocket:find('Engines off', 1, true) and g.told.steps.askId == 'ignite', 'the engines stop and W lights them again: ' .. g.said.efRocket .. ' ' .. tostring(g.told.steps.askId))
T.check(notes.facing > 0.98 and notes.spin < 0.02, ('coasting high up, the window faces the Earth (%.3f), held still (%.4f rad/s)'):format(notes.facing, notes.spin))
T.check(notes.timed, 'between steps the HUD says what comes next, when, and when it lands')
T.eq(notes.counted, 1, 'the countdown went down to one')
T.eq(#jobs, 3, 'three small jobs in the coast')
T.check(jobs[jobs[1]].said:find('Click', 1, true) and jobs[jobs[1]].done and not jobs[jobs[1]].done:find('Click', 1, true), 'each says which switch to click, and doing it says so')
T.check(notes.missed, 'one left alone is sorted out from the ground')
T.check(heard('chime'), 'a chime as a job comes up')
-- Mission control on the radio: a call for each thing the rocket did, from the greeting to touchdown.
local radio = {}
for _, path in ipairs(g.sounds) do local id = path:match('/radio/(%w+)%.ogg$'); if id then radio[#radio + 1] = id; radio[id] = true end end
print('radio: ' .. table.concat(radio, ' '))
T.check(radio.arm or radio.ten, 'mission control calls the last check, or the countdown after it')
for _, id in ipairs({ 'batt1', 'hold', 'ignite', 'liftoff', 'lean', 'boost', 'cutoff', 'belly',
  'top', 'fixed', 'missed', 'reentry', 'glow', 'cooled', 'burn', 'hover', 'touchdown', 'nine', 'four' }) do T.check(radio[id], 'mission control calls ' .. id) end
-- The flight's big moments, each as often as it happens.
local function plays(name) return g.played['/vehicles/ef_rocket/sounds/' .. name .. '.ogg'] or 0 end
print(('moments: ignition %d, clamps %d, boom %d, spooldown %d, creak %d, legs %d, vent %d, plasma loudest %.2f'):format(plays('ignition'),
  plays('clamps'), plays('boom'), plays('spooldown'), plays('creak'), plays('legs'), plays('vent'), g.plasmaMost or 0))
T.eq(plays('ignition'), 2, 'the engines light with a bang at lift-off and once more for the landing burn')
T.eq(plays('clamps'), 1, 'the hold-downs let go at lift-off'); T.eq(plays('boom'), 1, 'one sonic boom on the way up')
T.eq(plays('spooldown'), 1, 'the engines wind down at cut-off'); T.eq(plays('legs'), 1, 'the legs come out before landing')
T.check(plays('creak') >= 5, 'the frame creaks now and then in space'); T.check(g.plasmaMost > 0.8, 'and re-entry roars')
T.eq(g.humHigh, 0, 'the cockpit hum has faded out high up')
T.check(g.rumbleMost > 0.9 and g.loops['/vehicles/ef_rocket/sounds/rumble.ogg'][1] == 0, 'the pilot hears the engines through the HUD, the 3D rumble kept quiet')
T.check(g.told.steps.checks and not g.told.steps.checks[1].done and g.told.steps.key == '', 'down, every switch is off again for the next flight')
local marks = 0
for _, words in ipairs(g.logged) do if words:find('past') then marks = marks + 1; T.check(words:find('out of shape by 0.0', 1, true), words) end end
T.check(seen.efr_km[2] > 250 and seen.efr_kmh[2] > 6000 and seen.efr_heat[2] > 1000 and seen.efr_g[2] > 5, 'the dials saw space and the fall')
T.check(marks >= 24, 'every height is in the log, up and down: ' .. marks)
-- A pilot who leaves the steps in the air alone: they go by themselves. The arrow keys still do nothing.
asked = 0; g.top = 0
g.launch()
local auto = {}
T.check(g.run(1200, 1 / 25, function()
  for _, step in ipairs(g.told.steps and g.told.steps.list or {}) do if step.done then auto[step.id] = step.done end end
  if g.told.steps and g.told.steps.askId == 'touchdown' then g.key('climb', 1) end
  return auto.touchdown and e('down') > 0 and e('w_engines') == 0
end), 'it flies the whole way with only W for touchdown')
g.key('climb', 0)
for _, name in ipairs({ 'boost', 'cutoff', 'reentry', 'burn' }) do T.eq(auto[name], 'auto', name .. ' went by itself') end
T.check(away() < 60 and g.hit < 1.8, 'and lands back home all the same')
g.c.toggleEngines(); g.run(1)

-- Flying by hand is switched off for now: N only says so.
g.c.toggleMode(); g.run(1); T.check(not g.modes.hands and g.said.efRocket:find('Assisted only', 1, true), 'N stays in Assisted')
-- By hand (its code kept for later), engines cut in the air, a reset, and someone else's copy.
g.c.handFlying = true; g.c.reset(); g.c.toggleEngines()
g.c.toggleMode(); g.run(1); T.eq(g.modes.hands, 'Rocket', 'by hand')
T.eq(e('w_hand'), 1, 'its light'); g.c.setLever(0.5); g.run(4); T.check(g.height() > 20 and math.abs(e('power') - 0.5) < 0.02, 'the throttle axis')
g.key('yaw', 1); g.run(2); g.key('yaw', 0)
-- Falling by hand with the engines cut: the guide says so, then Assisted takes over with an alarm and stops it.
g.run(12); g.c.toggleEngines(); g.run(0.5); g.c.toggleEngines()
local told = {}
T.check(g.run(120, nil, function() if g.told.guide then told[g.told.guide.state] = g.told.guide.todo end return e('w_assist') == 1 end), 'Assisted takes over'); print('taken over at', g.height(), g.vel.z)
T.check(told.good and told.soon and told.now and told.now:find('BRAKE'), 'after the guide has counted down')
T.check(g.said.efRocket:find('TOO FAST TO LAND', 1, true) and g.sounds[#g.sounds]:find('alarm'), 'with words and an alarm'); g.run(0.5)
T.check(g.told.saved and g.told.mode == 'steady' and not g.told.guide, 'the HUD says so'); g.run(40)
T.check(g.vel:length() < 1 and g.height() > 5 and not g.told.saved, 'and it waits, safe: ' .. g.height())
g.c.toggleMode(); g.c.setLever(0.6); g.run(4)
g.c.toggleEngines(); g.run(0.5); T.check(e('power') > 0.4, 'one press asks'); g.c.toggleEngines(); g.run(3); T.eq(e('power'), 0, 'two presses stop them')
g.c.reset(); g.run(0.1); T.check(e('power') == 0 and e('down') ~= nil, 'reset')
-- A landing site: lighting the engines says where the Arc goes, by hand X switches Boost, and clearing it is quiet.
g.c.toggleBoost(); T.check(g.said.efRocket:find('Boost on', 1, true), 'X switches Boost by hand')
g.c.toggleBoost(); g.c.toggleMode(); g.c.setSite(30000, 0, true, 1200, 'Bondi'); g.c.toggleEngines()
T.check(g.said.efRocket:find('Arc flies you to Bondi', 1, true), 'the Arc is ready: ' .. g.said.efRocket)
g.c.toggleBoost(); T.check(g.said.efRocket:find('by itself', 1, true), 'Assisted keeps Boost to itself')
g.c.handFlying = false
g.c.setSite(nil); g.c.toggleEngines(); g.run(0.5)
-- Teleported out of a flight, by Back to my car or Earth's map: it stands there with its engines off, ready for the next.
for _, up in ipairs({ 0.02, 1, 3 }) do
  g = game(); g.run(1)
  g.launch()
  g.run(15); T.check(g.height() > 1000 and lit() > 0, 'on its way up')
  g.teleport(up); g.run(6)
  T.check(math.abs(g.height()) < 0.1 and g.vel:length() < 0.05 and lit() == 0, 'it stands: ' .. g.height()); T.eq(g.told.steps.askId, 'ignite', 'and W lights it again')
end
-- A reset high up leaves them lit, so it still comes home.
g.launch(); g.teleport(5000); g.run(1); T.check(e('w_engines') == 1, 'still lit up high')
T.check(plays('vent') >= 1, 'the tanks vent after touchdown')
g = game(true); g.run(4); electrics.values.efr_power = 0.8; g.run(1); T.eq(plays('ignition'), 1, 'another player hears it light'); T.check(g.loops['/vehicles/ef_rocket/sounds/rumble.ogg'][1] > 0.5, 'and its engines, in 3D'); T.eq(g.pushes, 0, 'another player\'s copy is not pushed'); T.check(lit() == 4 or lit() == 5, 'but it burns'); electrics.values.efr_legs_away = 1; g.run(1); T.eq(legsSeen(), 0, 'and puts its legs away')
for name in pairs(scale) do T.check(seen[name] and (seen[name][2] > seen[name][1] or name == 'efr_w_fuel'), name .. ' moves') end
T.done('test_rocket_game')
