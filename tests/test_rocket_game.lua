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
local actions = readJson(BASE .. 'input_actions_ef_rocket.json')
for _, name in ipairs({ 'keyboard', 'xidevice', '0405044f', '1002346e' }) do
  local used = {}
  for _, b in ipairs(readJson(BASE .. 'inputmaps/' .. name .. '.json').bindings) do
    T.check(actions[b.action], b.action .. ' is an action'); T.check(not used[b.control], b.control .. ' is used once'); used[b.control] = true
  end
end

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
  local g = { said = {}, sounds = {}, loops = {}, logged = {}, modes = {}, pushes = 0, hardest = 0, spin = 0, top = 0 }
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
  v = { data = { nodes = NODES }, mpVehicleType = remote and 'R' or nil }
  playerInfo = { anyPlayerSeated = true }
  newTemporalSmoothing = function() return {} end
  log = function(_, _, words) g.logged[#g.logged + 1] = words end
  gui = { message = function(words, _, kind) g.said[kind] = words end }
  guihooks = { trigger = function(_, told) g.modes[told.mode] = told.craft end }
  obj = {
    getPosition = function() return pos + arm(ref) end, getVelocity = function() return vel end,
    getDirectionVector = function() return Y * -1 end, getDirectionVectorUp = function() return Z end,
    getNodePosition = function(_, cid) return place(NODES[cid + 1]) - arm(ref) end, getNodeMass = function(_, cid) return NODES[cid + 1].mass end,
    castRayStatic = function(_, from, way, max) T.check(way.z == -1, 'down'); return from.z > 0 and from.z < max and from.z or max end,
    createSFXSource2 = function(_, path) T.check(io.open(mod .. path:gsub('^/', '')), path); g.sounds[#g.sounds + 1] = path; return path end,
    setVolumePitchCT = function(_, id, volume, pitch) g.loops[id] = { volume, pitch } end, setVolume = function() end, playSFX = function() end,
    addParticleByNodesRelative = function() g.smoke = true end,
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
      T.check(pos.z == pos.z and w:length() < 3, 'it stays sane')
      if stop and stop() then return true end
    end
  end
  g.c, g.height = c, function() return pos.z - mid.z end
  return g
end
local e = function(name) return electrics.values['efr_' .. name] end

-- ===== Flying it ====================================================================================================
local g = game()
g.key('climb', 1); g.run(4)
T.check(math.abs(g.height()) < 0.1 and g.up.z > 0.9999 and e('power') == 0 and e('down') > 0, 'it stands with its engines off')
g.key('climb', 0); g.c.toggleEngines(); g.run(2)
T.check(math.abs(g.height()) < 0.1 and e('power') == 0.01 and e('flame_1') == 1, 'it idles on its legs')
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
g.c.toggleEngines(); g.run(25); T.check(e('power') == 0 and e('flame_1') == 0 and g.said.efRocketHud:find('Fuel 100%%'), 'full again')

-- To space, at a slow machine's 25 frames a second, and home without a touch.
g.c.toggleEngines(); g.key('climb', 1)
g.run(300, 1 / 25, function() return g.height() > 100000 end); g.key('climb', 0)
local hot, belly = 0, false
g.run(1500, 1 / 25, function() hot = math.max(hot, e('glow')); belly = belly or math.abs(g.up.z) < 0.1; return g.top > 2e5 and math.abs(g.height() - flight.HOVER) < 1 and g.vel:length() < 0.5 end)
print(('top %.0f km, then %.1f m up and %.0f m from where it left'):format(g.top / 1000, g.height(), math.sqrt(g.pos.x ^ 2 + g.pos.y ^ 2)))
T.check(g.top > 2.4e5 and g.top < 2.7e5 and belly and hot == 2, 'space, and back through the air belly first and glowing')
T.check(math.abs(g.height() - flight.HOVER) < 2 and g.up.z > 0.99, 'waiting above the ground')
g.key('climb', -1); g.run(60, nil, function() return e('down') > 0 end); g.key('climb', 0); g.run(4)
T.check(g.hit < 1.8 and math.abs(g.height()) < 0.1 and g.up.z > 0.999, 'and down')
local marks = 0
for _, words in ipairs(g.logged) do if words:find('past') then marks = marks + 1; T.check(words:find('out of shape by 0.0', 1, true), words) end end
T.check(marks >= 20, 'every height is in the log, up and down: ' .. marks)

-- By hand, engines cut in the air, a reset, and someone else's copy.
g.c.toggleMode(); g.run(1); T.eq(g.modes.hands, 'Rocket', 'by hand')
g.c.setLever(0.5); g.run(4); T.check(g.height() > 20 and math.abs(e('power') - 0.5) < 0.02, 'the throttle axis')
g.c.toggleEngines(); g.run(0.5); T.check(e('power') > 0.4, 'one press asks'); g.c.toggleEngines(); g.run(3); T.eq(e('power'), 0, 'two presses stop them')
g.c.reset(); g.run(0.1); T.check(e('power') == 0 and e('down') ~= nil, 'reset')
g = game(true); electrics.values.efr_power = 0.8; g.run(1); T.eq(g.pushes, 0, 'another player\'s copy is not pushed'); T.eq(e('flame_4') + e('flame_5'), 1, 'but it burns')
T.done('test_rocket_game')
