-- MadMerick's EF-3 Jahash in a pretend game: the real jbeam's weights, the real controller and the real flight maths, on
-- sprung wheels over a flat runway. It starts the engine, taxis, takes off, flies, stalls and lands.
local dir = (arg[0]:match('^(.*)[/\\]') or '.')
local T = dofile(dir .. '/testlib.lua')
local json = require('json')
local mod = dir .. '/../mod/earth_freight/'
package.path = mod .. 'lua/vehicle/?.lua;' .. package.path
local rad, deg = math.rad, math.deg
local G = 9.81

local function read(name) local f = assert(io.open(mod .. name, 'rb')); local s = f:read('*a'); f:close(); return s end
local function readJson(name) return json.decode((('\n' .. read(name)):gsub('\n//[^\n]*', ''))) end
local BASE = 'vehicles/ef_jahash/'
local part = readJson(BASE .. 'ef_jahash.jbeam').ef_jahash

-- ===== The jbeam ====================================================================================================
local NODES, at, groupOf = {}, {}, {}
do
  local group = ''
  for i = 2, #part.nodes do
    local r = part.nodes[i]
    if r[1] then
      local n = { id = r[1], x = r[2], y = r[3], z = r[4], mass = r[5].nodeWeight, fuel = r[5].engineGroup == 'fuel' }
      NODES[#NODES + 1], at[r[1]], groupOf[r[1]] = n, n, group
    elseif r.group then group = r.group end
  end
  -- The game makes the wheels' own nodes, so their weight stands in for them on the axles.
  local tyre
  for i = 2, #part.pressureWheels do
    local w = part.pressureWheels[i]
    if w[1] then
      for k = 4, 5 do NODES[#NODES + 1] = { x = at[w[k]].x, y = at[w[k]].y, z = at[w[k]].z, mass = tyre.numRays * (tyre.hubNodeWeight + tyre.nodeWeight) } end
      T.near(at[w[4]].z, tyre.radius, 1e-6, w[1] .. ' touches the ground'); T.eq(w[8], at[w[4]].x < 0 and 1 or -1, w[1] .. ' rolls the right way')
      T.check(at[w[7]], w[1] .. ' brakes against a real node')
      T.eq(tyre.brakeTorque > 0, w[1] ~= 'NW', w[1] .. ': only the main wheels brake')
    else tyre = w end
  end
end

-- Weight, balance (aft, height) and inertia (pitch, roll, yaw) with this much on board.
local function weigh(fuel, boxes)
  local list, tanks = {}, 0
  for _, n in ipairs(NODES) do if n.fuel then tanks = tanks + 1 end end
  for i, n in ipairs(NODES) do list[i] = { x = n.x, y = n.y, z = n.z, mass = n.mass + (n.fuel and fuel / tanks or 0), id = n.id } end
  if boxes > 0 then
    for _, y in ipairs({ -0.434, 0.216, 0.866 }) do
      for _, c in ipairs({ { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }) do
        for _, z in ipairs({ 0.99, 1.49 }) do list[#list + 1] = { x = 0.3 * c[1], y = y + 0.3 * c[2], z = z, mass = boxes / 24 } end
      end
    end
  end
  local m, x, y, z = 0, 0, 0, 0
  for _, n in ipairs(list) do m, x, y, z = m + n.mass, x + n.x * n.mass, y + n.y * n.mass, z + n.z * n.mass end
  x, y, z = x / m, y / m, z / m
  local pitch, roll, yaw = 0, 0, 0
  for _, n in ipairs(list) do
    local a, b, c = n.x - x, n.y - y, n.z - z
    pitch, roll, yaw = pitch + n.mass * (b * b + c * c), roll + n.mass * (a * a + c * c), yaw + n.mass * (a * a + b * b)
  end
  return list, m, { x = x, y = y, z = z }, { pitch, roll, yaw }
end
do
  local balance = require('earthFreightPlane/balance')
  local _, m, c, I = weigh(0, 0)
  local plan = balance.load(0, 0)
  T.near(m, plan.mass, 1, 'the aircraft and its pilot weigh 1,490 kg'); T.near(c.x, 0, 0.001, 'even side to side')
  T.near(c.y, plan.aft, 0.01, 'balanced where the flight maths expects'); T.near(c.z, plan.height, 0.06, 'and as high')
  for _, l in ipairs({ { 390, 0 }, { 390, 920 }, { 110, 1200 }, { 10, 1200 } }) do
    local _, mass, mid, i = weigh(l[1], l[2])
    local chord = (mid.y + 0.535) / 1.9
    T.check(chord > 0.23 and chord < 0.38, ('%d kg fuel and %d kg freight: balance at %.1f%% of the chord'):format(l[1], l[2], chord * 100))
    print(('%4.0f kg, %.1f%% chord, inertia pitch %.0f roll %.0f yaw %.0f'):format(mass, chord * 100, i[1], i[2], i[3]))
  end
  local _, _, _, full = weigh(390, 920)
  T.near(full[1], 10900, 1500, 'pitch inertia'); T.near(full[2], 9300, 930, 'roll inertia'); T.near(full[3], 17500, 1750, 'yaw inertia')
  T.check(I[1] > 0, 'inertia')

  -- Every beam joins real nodes, and every node of the frame is held along, across and up, or its skin would wobble.
  local hold = {}
  for i = 2, #part.beams do
    local r = part.beams[i]
    if r[1] then
      local a, b = at[r[1]], at[r[2]]
      T.check(a and b, 'beam ' .. r[1] .. '-' .. r[2])
      local x, y, z = b.x - a.x, b.y - a.y, b.z - a.z
      local l = math.sqrt(x * x + y * y + z * z); x, y, z = x / l, y / l, z / l
      for _, n in ipairs({ r[1], r[2] }) do
        local h = hold[n] or { 0, 0, 0, 0, 0, 0 }; hold[n] = h
        h[1], h[2], h[3], h[4], h[5], h[6] = h[1] + x * x, h[2] + y * y, h[3] + z * z, h[4] + x * y, h[5] + x * z, h[6] + y * z
      end
    end
  end
  for id, h in pairs(hold) do
    local det = h[1] * (h[2] * h[3] - h[6] ^ 2) - h[4] * (h[4] * h[3] - h[6] * h[5]) + h[5] * (h[4] * h[6] - h[2] * h[5])
    if groupOf[id]:find('^efj_[ftw]') then T.check(det > 0.03, id .. ' is held in every direction (' .. det .. ')') end
  end
  for i = 2, #part.triangles do
    local t = part.triangles[i]
    if t[1] then T.check(at[t[1]] and at[t[2]] and at[t[3]], 'triangle ' .. i) elseif not t.breakGroup then T.check(t.dragCoef == 0 and t.liftCoef == 0, 'the jbeam makes no air forces') end
  end
  for _, id in ipairs(part.refNodes[2]) do T.check(at[id], 'refNode ' .. id) end
  for i = 6, #part.camerasInternal do for k = 6, 11 do T.check(at[part.camerasInternal[i][k]], 'camera node') end end
end

-- ===== The model, its materials and its controls =======================================================================
do
  local dae, looks = read(BASE .. 'ef_jahash.dae'), readJson(BASE .. 'main.materials.json')
  local shown, groups = {}, {}
  for _, g in pairs(groupOf) do groups[g] = true end
  for i = 2, #part.pressureWheels do local w = part.pressureWheels[i]; if w[1] then groups[w[2]], groups[w[3]] = true, true end end
  for i = 2, #part.flexbodies do
    shown[part.flexbodies[i][1]] = true
    for _, g in ipairs(part.flexbodies[i][2]) do T.check(groups[g], part.flexbodies[i][1] .. ' hangs on ' .. g) end
  end
  for i = 2, #part.props do
    shown[part.props[i][2]] = true
    for k = 3, 5 do T.check(at[part.props[i][k]], part.props[i][2] .. ' goes by real nodes') end
  end
  local count = 0
  for mesh in pairs(shown) do count = count + 1; T.check(dae:find('<node id="' .. mesh .. '"', 1, true), mesh .. ' is in the model') end
  local made = 0
  for mesh in dae:gmatch('<node id="([%w_]+)"') do made = made + 1; T.check(shown[mesh], mesh .. ' is used') end
  T.eq(made, count, 'nothing is left over')
  for name in dae:gmatch('<material id="([%w_]+)%-material"') do T.check(looks[name], name .. ' is in the materials') end
  for name, glow in pairs(part.glowMap) do T.check(looks[name] and looks[glow.on] and dae:find(name, 1, true), name .. ' is swapped for a real one') end
  -- Each place the controller shows a yoke in has a yoke in the model, and there are no others.
  for k = 0, 13 do
    local glow = part.glowMap['efj_yoke' .. k .. '_metal']
    T.eq(glow ~= nil and glow.simpleFunction['efj_yoke_' .. k] ~= nil, k < 13, 'yoke place ' .. k)
  end

  local source = read(BASE .. 'lua/controller/efPlaneFlight.lua')
  local actions, keys, orders = readJson(BASE .. 'input_actions_ef_jahash.json'), readJson(BASE .. 'inputmaps/keyboard.json'), {}
  -- The game writes the number where VALUE stands and runs the line: it must work, and mirror, either side of the middle.
  for _, folder in ipairs({ 'ef_jahash', 'ef_packhorse' }) do
    for name, act in pairs(readJson('vehicles/' .. folder .. '/input_actions_' .. folder .. '.json')) do
      local at = {}
      for i, x in ipairs(act.isCentered and { 0.5, 0, -0.5 } or act.onChange and { 0, 0.5 } or {}) do
        local line = act.onChange:gsub('VALUE', ('%f'):format(x)):gsub('FILTERTYPE', '2')
        local run = loadstring(line)
        T.check(run, name .. ' at ' .. x .. ' is a line that runs: ' .. line)
        if run then
          setfenv(run, { input = { event = function(_, v) at[i] = v end }, controller = { getController = function() end } })
          run()
        end
      end
      if act.isCentered then T.near(math.abs((at[1] or 0) - (at[3] or 0)), 1, 1e-6, name .. ' moves both ways') end
    end
  end
  for name, a in pairs(actions) do
    T.check(a.order > 0 and a.order < 1 and not orders[a.order], name .. ' has a place of its own, before the game\'s'); orders[a.order] = true
    local call = (a.onChange or a.onDown):match('c%.(%w+)%(')
    if call then T.check(source:find('M.' .. call .. ' =', 1, true), name .. ' calls ' .. call) end
  end
  local used = {}
  for _, file in ipairs({ keys, readJson(BASE .. 'inputmaps/xidevice.json'),
                              readJson(BASE .. 'inputmaps/1002346e.json'), readJson(BASE .. 'inputmaps/0405044f.json') }) do
    used = {}
    for _, b in ipairs(file.bindings) do T.check(actions[b.action], b.action .. ' is real'); T.check(not used[b.control], b.control .. ' does one thing'); used[b.control] = true end
  end
end

-- ===== The freight =====================================================================================================
do
  local cargo = dofile(mod .. 'lua/ge/extensions/earthFreight/cargo.lua')
  local load = readJson(BASE .. 'ef_jahash_load.jbeam').ef_jahash_load_3L
  T.eq(load.slotType, part.slots[2][1], 'the boxes go in the freight bay')
  local parts, names, last = { 'ef_jahash', 'ef_jahash_load_3L' }, { ef_jahash_load_3L = load.information.name, ef_jahash = part.information.name }, nil
  for i = 2, #load.slots2 do
    local s = load.slots2[i]
    parts[#parts + 1] = s[4]
    local move = s[6].nodeMove
    T.near(move.z, 0.98, 0.02, s[1] .. ' stands on the deck'); T.eq(move.x, 0, 'in the middle')
    T.check(math.abs(move.x) + 0.3 < 0.8 and move.y - 0.3 > -0.79 and move.y + 0.3 < 2.67, s[1] .. ' is inside the bay, clear of the bulkhead')
    if last then T.check(move.y - last >= 0.62, 'the boxes do not touch') end
    last = move.y
  end
  local space = cargo.capacity({ parts = parts, names = names })
  T.eq(space.kg, 1200, 'three L boxes: 1,200 kg'); T.eq(space.slots, 48, 'and 48 slots')
  for i = 2, #load.beams do local b = load.beams[i]; if b[1] then T.check(at[b[2]] and b[1]:find('^box_[BCD]_%d+$'), 'strap ' .. b[1]) end end
  T.eq(readJson(BASE .. 'freight.pc').parts.ef_jahash_load, 'ef_jahash_load_3L', 'the freight version has them')
  T.eq(readJson(BASE .. 'empty.pc').parts.ef_jahash_load, '', 'and the empty one does not')
end

-- ===== The pretend game ================================================================================================
local mt = {}
mt.__index = mt
function vec3(x, y, z) return setmetatable({ x = x, y = y, z = z }, mt) end
mt.__add = function(a, b) return vec3(a.x + b.x, a.y + b.y, a.z + b.z) end
mt.__sub = function(a, b) return vec3(a.x - b.x, a.y - b.y, a.z - b.z) end
mt.__mul = function(a, k) return vec3(a.x * k, a.y * k, a.z * k) end
function mt:cross(b) return vec3(self.y * b.z - self.z * b.y, self.z * b.x - self.x * b.z, self.x * b.y - self.y * b.x) end
function mt:dot(b) return self.x * b.x + self.y * b.y + self.z * b.z end
function mt:length() return math.sqrt(self:dot(self)) end
function mt:normalized() return self * (1 / self:length()) end
function newTemporalSmoothing() return {} end
function log(_, _, m) T.check(false, 'logged: ' .. m) end

-- An aircraft standing on its wheels on a flat runway at height 0. o = { fuel (kg), boxes (kg), seated, remote, fps }.
local function start(o)
  o = o or {}
  local list, mass, mid, I = weigh(o.fuel or 200, o.boxes or 0)
  local g = { mass = mass, moved = {}, broken = {}, played = {}, loud = {}, modes = {}, cost = 0, energy = 0, said = {}, told = {}, volume = {}, pushes = 0, impulse = 0, time = 0 }
  local dt = 1 / (o.fps or 60)
  -- Its axes in the world: left, back, up. pos = the centre of mass.
  local X, Y, Z = vec3(1, 0, 0), vec3(0, 1, 0), vec3(0, 0, 1)
  local pos, vel, w = vec3(0, 0, mid.z), vec3(0, 0, 0), vec3(0, 0, 0)
  local rows = {}
  for i, n in ipairs(list) do rows[i] = { x = n.x - mid.x, y = n.y - mid.y, z = n.z - mid.z, mass = n.mass, id = n.id } end
  local function spot(a) return X * a.x + Y * a.y + Z * a.z end
  local legs = {}
  for k, l in pairs({ n = { 90000, 7000, 10000, 0.275 }, l = { 110000, 9000, 13000, 0.472 }, r = { 110000, 9000, 13000, 0.472 } }) do
    local p = at['g' .. k .. '_p']
    legs[k] = { k = l[1], c = l[2], d = l[3], x = 0, foot = { x = p.x - mid.x, y = p.y - mid.y, z = p.z - l[4] - mid.z } }
  end
  local empty = 1490 * G
  local share = (1.25 + 0.02) / 4.86
  legs.n.wound, legs.l.wound = empty * share, empty * (1 - share) / 2; legs.r.wound = legs.l.wound

  v = { data = { nodes = {} }, mpVehicleType = o.remote and 'R' or nil }
  for i, n in ipairs(list) do v.data.nodes[i - 1] = { cid = i - 1, name = n.id, pos = { x = n.x, y = n.y, z = n.z } } end
  electrics, playerInfo = { values = {} }, { anyPlayerSeated = o.seated ~= false }
  input = { state = {}, event = function(name, x) g.told[name] = x end }
  beamstate = { brokenBreakGroups = {}, addDamage = function(d) g.cost = g.cost + d end, breakBreakGroup = function(b) g.broken[#g.broken + 1] = b end }
  guihooks = { trigger = function(name, x) T.eq(name, 'EarthFreightFlightMode', 'only the flight mode is told'); g.modes[#g.modes + 1] = x end }
  gui = { message = function(m) g.said[#g.said + 1] = m end }
  g.tank = { capacity = 460, remainingVolume = (o.fuel or 200) / 0.85, setRemainingVolume = function(t, x) t.remainingVolume = x end }
  energyStorage = { getStorage = function(name) return name == 'mainTank' and g.tank or nil end }
  local ref = { x = at.c1fc.x - mid.x, y = at.c1fc.y - mid.y, z = at.c1fc.z - mid.z }
  local dv, dw = vec3(0, 0, 0), vec3(0, 0, 0)
  local sources = {}
  obj = {
    getPosition = function() return pos + spot(ref) end, getVelocity = function() return vel end,
    getDirectionVector = function() return Y * -1 end, getDirectionVectorUp = function() return Z end,
    getNodeMass = function(_, cid) return rows[cid + 1].mass end,
    getNodePosition = function(_, cid)
      local n = rows[cid + 1]
      local leg = n.id and n.id:match('^g(%a)_')
      local by = n.id and g.moved[n.id] or { x = 0, y = 0, z = 0 }
      return spot({ x = n.x + by.x, y = n.y + by.y, z = n.z + by.z + (leg and legs[leg].x or 0) }) - spot(ref)
    end,
    getDissipatedEnergy = function() return g.energy end,
    castRayStatic = function(_, from, way, max)
      if g.wall then local d = g.wall(from, way); if d then return math.min(max, d) end end
      return way.z < -1e-6 and math.min(max, math.max(0, from.z) / -way.z) or max
    end,
    setVolume = function(_, id, x) g.loud[id] = x end, playSFX = function(_, id) g.played[id] = (g.played[id] or 0) + 1 end,
    createSFXSource2 = function(_, path, _, _, node)
      T.check(io.open(mod .. path:sub(2), 'rb'), path .. ' is there'); T.check(node, path .. ' has a place')
      local name = path:match('([%w_]+)%.ogg$'); T.check(not sources[name], name .. ' is made once'); sources[name] = true; return name
    end,
    setVolumePitchCT = function(_, id, volume) g.volume[id] = volume end,
    applyForceVector = function(_, cid, f)
      g.pushes = g.pushes + 1
      local r = spot(rows[cid + 1])
      dv = dv + f * (1 / 2000 / mass)
      dw = dw + r:cross(f) * (1 / 2000)
    end,
  }
  local c = dofile(mod .. BASE .. 'lua/controller/efPlaneFlight.lua')
  c.init()
  g.c, g.pos, g.vel = c, pos, vel
  function g.jolt(by, energy) vel, g.energy = vel + by, g.energy + energy end
  local function turned(M) return X * (M:dot(X) / I[1]) + Y * (M:dot(Y) / I[2]) + Z * (M:dot(Z) / I[3]) end
  function g.step(keys)
    for _, name in ipairs({ 'pitch', 'roll', 'yaw', 'lever' }) do electrics.values['efj_' .. name .. '_input'] = keys and keys[name] or 0 end
    dv, dw, g.pushes = vec3(0, 0, 0), vec3(0, 0, 0), 0
    c.updateGFX(dt)
    vel, w = vel + dv, w + turned(dw)
    g.push = dv:length()
    local flying = pos.z - mid.z > 4
    local steps = math.ceil(dt * (flying and 100 or 500))
    local h = dt / steps
    for _ = 1, steps do
      local F, M = vec3(0, 0, -mass * G), vec3(0, 0, 0)
      if flying then for _, leg in pairs(legs) do leg.x = -leg.wound / leg.k end end
      for k, leg in pairs(flying and {} or legs) do
        local r = spot(leg.foot)
        local low = pos.z + r.z
        local u = vel + w:cross(r)
        if low < leg.wound / leg.k then
          leg.x = -low
          local N = math.max(0, leg.wound - leg.k * low - (u.z < 0 and leg.c or leg.d) * u.z)
          if low < -0.2 then N = N - 1.6e6 * (low + 0.2) end
          local a = k == 'n' and rad(-35) * electrics.values.efj_steer or 0
          local ahead = (Y * -math.cos(a) + X * math.sin(a))
          ahead = vec3(ahead.x, ahead.y, 0):normalized()
          local side = vec3(-ahead.y, ahead.x, 0)
          local roll, slip = u:dot(ahead), u:dot(side)
          local brake = 0
          if k ~= 'n' then brake = math.max((electrics.values.brake or 0) * 2900, (electrics.values.parkingbrake or 0) * 4500) / 0.472 end
          local along = math.min(N * 0.9, 0.025 * N + brake)
          local f = vec3(0, 0, N) + ahead * -math.max(-along, math.min(along, roll * 20000)) + side * -math.max(-N * 0.8, math.min(N * 0.8, slip * 20000))
          F, M = F + f, M + r:cross(f)
        else leg.x = -leg.wound / leg.k end
      end
      vel, w = vel + F * (h / mass), w + turned(M) * h
      pos = pos + vel * h
      X, Y, Z = X + w:cross(X) * h, Y + w:cross(Y) * h, Z + w:cross(Z) * h
      Z = Z:normalized(); Y = (Y - Z * Y:dot(Z)):normalized(); X = Y:cross(Z)
    end
    g.time = g.time + dt
    g.pos, g.vel = pos, vel
    g.speed, g.height, g.climb = vel:length() * 3.6, pos.z - mid.z, vel.z
    g.nose, g.bank = deg(math.asin(-Y.z)), deg(math.atan2(X.z, Z.z))
    g.track = deg(math.atan2(-Y.x, -Y.y)) -- 180 as it starts, facing minus y
  end
  function g.run(seconds, keys)
    for _ = 1, math.floor(seconds / dt + 0.5) do
      local now = keys
      if type(keys) == 'function' then now = keys() end
      g.step(now)
    end
  end
  function g.place(height, kmh)
    pos, vel, w = vec3(0, 0, mid.z + height), vec3(0, -kmh / 3.6, 0), vec3(0, 0, 0)
    X, Y, Z = vec3(1, 0, 0), vec3(0, 1, 0), vec3(0, 0, 1)
  end
  function g.show(what) print(('%-28s %5.1f s  %4.0f km/h  %6.1f m  climb %5.1f  nose %5.1f  bank %5.1f  power %.2f'):format(what, g.time, g.speed, g.height, g.climb, g.nose, g.bank, electrics.values.efj_power)) end
  g.run(1)
  return g
end

-- Running, on the runway.
local function running(o) local g = start(o); g.c.toggleEngine(); g.run(14); return g end
-- In the air at a height and speed, with the lever set.
local function flying(o, height, kmh, lever)
  local g = running(o); g.c.setLever(lever); g.run(4, { yaw = 0 }); g.place(height, kmh); return g
end

do
  local g = start()
  T.check(g.said[1]:find('press I'), 'it says how to start'); T.eq(g.told.parkingbrake, 1, 'parked'); T.near(g.push, 0, 1e-4, 'and nothing pushes it')
  g.run(20); T.near(g.pos.y, 0, 0.01, 'it stays where it is'); T.near(g.height, 0, 0.05, 'standing as drawn')
  g.c.toggleEngine(); g.step(); T.eq(electrics.values.efj_starting, 1, 'the starter turns at once'); T.check(g.volume.starter > 0.4, 'and is heard')
  g.run(14); T.eq(electrics.values.efj_starting, 0, 'it has lit'); T.near(electrics.values.efj_rpm, 1100, 20, 'and idles')
  T.eq(electrics.values.efj_blur, 1, 'the propeller is a blur'); T.check(g.volume.prop > 0.1 and g.volume.starter == 0, 'and is heard')
  T.near(g.pos.y, 0, 0.1, 'the parking brake holds it')
  -- Taxi: a little power rolls it, the pedals turn it, the power key held down at idle backs it up.
  g.c.setLever(0.12); g.run(8); T.check(g.speed > 8, 'a little power rolls it (' .. g.speed .. ' km/h)')
  local lean, before = 0, g.track; g.run(5, function() lean = math.max(lean, math.abs(g.bank)); return { yaw = 1 } end)
  T.check(lean < 6, 'full pedal at ' .. g.speed .. ' km/h does not tip it over (' .. lean .. ')'); T.check((g.track - before + 540) % 360 - 180 > 15, 'right pedal turns right')
  local before = electrics.values.efj_power; g.run(5, { lever = 0.05 }); T.near(electrics.values.efj_power, before, 0.01, 'a sprung power stick near its middle changes nothing')
  g.c.setLever(0); g.c.setBrake(1); g.run(6); T.check(g.speed < 0.5, 'the brakes stop it'); T.eq(g.told.parkingbrake, 1, 'and it parks'); g.c.setBrake(0)
  local x = g.pos; g.run(8, { lever = -1 }); T.check((g.pos - x):length() > 3 and g.speed < 13, 'and it reverses, no faster than a jog (' .. (g.pos - x):length() .. ' m)')
  g.show('backing up'); g.run(8); g.show('and stopping'); T.check(g.speed < 0.6 and math.abs(g.bank) < 2, 'then stops, still upright')
end

-- Take-off, a climb, a level turn and level flight with the keys, empty and with three full boxes, fast and slow frames.
for _, o in ipairs({ { fuel = 200 }, { fuel = 110, boxes = 1200 }, { fuel = 110, boxes = 1200, fps = 25 } }) do
  local name = ('%d kg in the boxes, %d fps'):format(o.boxes or 0, o.fps or 60)
  local g = running(o)
  g.c.moveFlaps(1); g.run(3)
  local from = g.pos
  local lift, high = nil, 0
  for _ = 1, 40 * (o.fps or 60) do
    g.step({ lever = 1, pitch = g.speed > 110 and 0.6 or 0 })
    if g.height < 0.4 then high = math.max(high, g.nose) end
    if g.height > 1 then lift = g; break end
  end
  T.check(high < 13.5, name .. ': without striking the tail (' .. high .. ')')
  T.check(lift, name .. ': it takes off'); g.show('off the ground')
  local run = (g.pos - from):length()
  print(name, 'take-off run', run)
  T.check(run < (o.boxes and 420 or 260), name .. ': in ' .. math.floor(run) .. ' m'); T.check(math.abs(g.pos.x - from.x) < 12, 'nearly straight (' .. g.pos.x - from.x .. ' m)')
  g.run(4, { pitch = 0.6 }); g.c.moveFlaps(-1); g.run(20, { pitch = 0.45 }); g.show('climbing')
  T.check(g.climb > (o.boxes and 4 or 5), name .. ': it climbs at ' .. g.climb .. ' m/s'); T.check(math.abs(g.bank) < 4, 'wings level')
  g.c.setLever(0.7); g.run(25); g.show('hands off')
  T.check(math.abs(g.climb) < 0.6 and math.abs(g.bank) < 3, name .. ': hands off, it flies level')
  T.check(g.speed > 200 and g.speed < 290, 'at ' .. g.speed .. ' km/h')
  local h, track = g.height, g.track
  g.run(8, { roll = 0.6 }); g.show('turning right'); T.near(g.bank, 30, 4, name .. ': it banks as asked')
  g.run(5); T.check(math.abs(g.bank) < 4, 'and rolls level again'); T.check((g.track - track + 540) % 360 - 180 > 20, 'to a new heading')
  T.check(math.abs(g.height - h) < 25, 'without losing height (' .. g.height - h .. ' m)')
  -- A stick held hard over settles: nothing rings.
  g.run(4, { roll = 1 }); local least, most = 99, -99
  g.run(3, function() least, most = math.min(least, g.bank), math.max(most, g.bank); return { roll = 1 } end)
  T.check(most - least < 5, name .. ': steady in a steep turn (' .. most - least .. ')'); g.run(5)
end

-- Power off and the stick held back: the assists keep the wing below its stall, and it comes down under control.
do
  local g = flying({ fuel = 200 }, 600, 180, 0)
  local worst = 0
  g.run(40, function() worst = math.max(worst, math.abs(g.bank)); return { pitch = 1 } end); g.show('gliding, stick back')
  T.check(worst < 12, 'it stays upright (' .. worst .. ')'); T.check(g.speed > 75 and g.climb > -7, 'mushing, not falling')
  -- Assists off it stalls, sounds the horn, and flies again when the stick goes forward.
  g = flying({ fuel = 200 }, 900, 170, 0.1); g.c.toggleAssists(); T.check(g.said[#g.said]:find('off'), 'assists off')
  local horn, high = 0, 0
  g.run(14, function() horn = math.max(horn, g.volume.stall or 0); return { pitch = 1 } end); g.show('stalled')
  T.check(horn > 0, 'the horn sounds')
  g.run(3, { pitch = -0.4 }); g.c.setLever(1); g.c.toggleAssists(); g.run(10); g.show('recovered')
  T.check(math.abs(g.bank) < 8 and g.climb > -3 and g.height > 100, 'and it recovers')
end

-- Land it: full flap, a slope down at the runway, the nose raised near the ground, then the brakes and reverse.
for _, boxes in ipairs({ 0, 1200 }) do
  local g = flying({ fuel = 110, boxes = boxes }, 80, 150, 0.35)
  g.c.moveFlaps(1); g.c.moveFlaps(1); g.run(0.5)
  T.eq(electrics.values.efj_down_l + electrics.values.efj_down_r + electrics.values.efj_down_n, 0, 'flying, no wheel is down')
  T.eq(electrics.values.efj_rolling, 0, 'nor rolling'); g.played = {}
  local slow = boxes > 0 and 135 or 115
  local hard, down = 0, nil
  for _ = 1, 90 * 60 do
    local flare = g.height < 4
    local want = flare and -0.5 or -3
    g.c.setLever(flare and 0 or math.max(0, math.min(1, 0.3 + (slow - g.speed) * 0.03)))
    local sink = g.climb
    g.step({ pitch = deg(want / (g.speed / 3.6)) / 14 })
    if g.height < 0.03 then hard, down = -sink, g.pos; break end
  end
  g.show('touchdown'); T.check(down, 'it lands'); T.check(hard < 2.5, 'at ' .. hard .. ' m/s'); T.check(math.abs(g.bank) < 4, 'wings level')
  g.run(0.1); T.check((g.played.tyre_chirp or 0) >= 1 and g.played.gear_thump >= 1, 'the wheels are heard touching down'); T.check(g.loud.gear_thump < 1, 'not as loud as can be')
  T.eq(g.played.gear_creak, nil, 'and a good landing makes nothing groan'); T.check(g.volume.wheels > 0.3, 'then they rumble')
  g.c.setLever(0); g.c.setBrake(1); g.run(2); g.c.setBrake(0); g.run(12, function() return { lever = g.speed > 15 and -1 or 0 } end); g.c.setBrake(1); g.run(5)
  local roll = (g.pos - down):length(); g.show('stopped')
  T.check(g.speed < 1 and roll < 450, boxes .. ' kg: stopped in ' .. math.floor(roll) .. ' m'); T.check(g.height > -0.12 and math.abs(g.nose) < 3, 'on its wheels')
  T.check(g.played.gear_thump <= 6, 'with a skip or two at most (' .. g.played.gear_thump .. ')'); T.eq(g.volume.wheels, 0, 'silent when stopped')
end

-- How hard it comes down is heard, and nothing is on spawning.
do
  local g = start(); g.run(2); T.eq(g.played.gear_thump, nil, 'standing there from the start is no landing')
  g = flying({ fuel = 200 }, 30, 130, 0); g.run(1); g.place(1.6, 120); g.played = {}
  g.run(0.35); g.jolt(vec3(0, 0, -2.5), 0); g.run(1.5)
  T.check((g.played.gear_thump or 0) >= 1 and (g.played.gear_creak or 0) >= 1, 'a heavy landing makes the legs groan'); T.check(electrics.values.efj_down_l > 0.45, 'and is marked as hard (' .. electrics.values.efj_down_l .. ')')
  g.c.reset(); g.played = {}; g.place(0, 0); g.run(1); T.eq(g.played.gear_thump, nil, 'a reset is no landing')
  -- Another player's plane tells the same through its electrics values.
  local r = start({ remote = true }); electrics.values.efj_aspd = 120; electrics.values.efj_down_l = 0; r.run(1)
  electrics.values.efj_rolling, electrics.values.efj_down_l = 110, 0.5; r.run(0.1)
  T.eq(r.played.tyre_chirp, 1, "another player's landing is heard"); T.check(r.volume.wheels > 0.3, 'and its wheels'); T.eq(#r.modes, 0, 'but its flight mode is not told')
end

-- The dash is told the flight mode at once, and again and again.
do
  local g = start()
  T.eq(g.modes[#g.modes].mode, 'assisted', 'it starts in Assisted'); T.eq(g.modes[#g.modes].craft, 'Jahash', 'and says which aircraft')
  local n = #g.modes; g.run(2); T.near(#g.modes - n, 4, 1, 'twice a second')
  g.c.toggleRealistic(); g.step(); T.eq(g.modes[#g.modes].mode, 'realistic', 'Realistic is told at once')
  g.c.toggleAssists(); g.step(); T.eq(g.modes[#g.modes].mode, 'assisted', 'N goes back to Assisted')
  g.c.toggleAssists(); g.step(); T.eq(g.modes[#g.modes].mode, 'simulation', 'and on to Simulation')
  g.c.toggleRealistic(); g.step(); T.eq(g.modes[#g.modes].mode, 'realistic', 'Shift+N goes from there to Realistic')
  playerInfo.anyPlayerSeated = false; n = #g.modes; g.run(1); T.eq(#g.modes, n, 'with nobody in it, it says nothing')
end

-- The throttle is seen, heard and told: the lever, the blur, the full-power roar, the idle whup and the wind-down.
do
  local g = running({ fuel = 200 })
  T.eq(electrics.values.efj_lever, 0, 'the lever stands at idle'); T.eq(g.modes[#g.modes].power, 0, 'and the dash is told so')
  T.eq(electrics.values.efj_blur_mid + electrics.values.efj_blur_full, 0, 'idling, the blur is thin')
  local idle = { flat = g.volume.prop_flat, roar = g.volume.prop_power }
  T.check(idle.flat > 0.2 and idle.roar < 0.02, 'idling, it whups and does not roar')
  g.c.setBrake(1); g.c.setLever(1); g.step()
  T.eq(electrics.values.efj_lever, 1, 'the lever goes to full'); T.eq(g.modes[#g.modes].power, 100, 'and the dash is told at once')
  T.check(g.modes[#g.modes].engine < 50, 'while the engine is still catching up')
  local n = #g.modes; g.run(1); T.near(#g.modes - n, 10, 2, 'ten times a second while the power moves')
  g.run(5)
  T.eq(electrics.values.efj_blur_full, 1, 'at full power the blur is at its thickest')
  T.check(g.volume.prop_power > 0.7 and g.volume.prop_flat < 0.02, 'it roars and the whup has gone (' .. g.volume.prop_power .. ')')
  T.eq(g.volume.spool_down, 0, 'nothing winds down while the power holds')
  g.c.setLever(0); g.run(0.5)
  T.check(g.volume.spool_down > 0.2, 'pulling back, it winds down audibly (' .. g.volume.spool_down .. ')')
  g.run(8)
  T.check(g.volume.spool_down < 0.02 and g.volume.prop_flat > 0.2, 'and back at idle it whups again')
  g.c.setBrake(0); g.run(2, { lever = -1 }); T.check(electrics.values.efj_lever < 0, 'in reverse the lever goes behind idle')
end

-- The yokes follow the elevator and the ailerons, and the flap lever goes to the notch at once.
do
  local g = running({ fuel = 200 })
  local function shownPlace()
    local at, count = nil, 0
    for k = 0, 12 do if electrics.values['efj_yoke_' .. k] == 1 then at, count = k, count + 1 end end
    T.eq(count, 1, 'one yoke place is seen at a time'); return at
  end
  T.eq(shownPlace(), 6, 'hands off on the ground, the yoke stands in the middle')
  g.c.toggleAssists(); g.run(1, { pitch = 1, roll = 1 })
  T.check(shownPlace() >= 11, 'pulled back, it slides back (' .. shownPlace() .. ')'); T.check(electrics.values.efj_aileron > 0.8, 'and turns with the ailerons')
  g.run(1, { pitch = -1 }); T.check(shownPlace() <= 1, 'pushed, it slides forward')
  g.c.moveFlaps(1); g.step(); T.eq(electrics.values.efj_flap_lever, 0.5, 'the flap lever goes to half at once')
  T.check(electrics.values.efj_flap < 0.1, 'while the flaps follow')
  g.c.moveFlaps(1); g.step(); T.eq(electrics.values.efj_flap_lever, 1, 'and to full')
  g.c.moveFlaps(-1); g.c.moveFlaps(-1); g.step(); T.eq(electrics.values.efj_flap_lever, 0, 'and back up')
end

-- The rest of the glue.
do
  local g = flying({ fuel = 200 }, 300, 200, 0.6)
  g.run(2); T.eq(g.told.parkingbrake, 0, 'flying, the wheels are free')
  g.c.toggleEngine(); T.check(g.said[#g.said]:find('Press again') and electrics.values.efj_ng > 0.5, 'one press in the air only asks')
  g.c.toggleEngine(); g.run(15); T.eq(electrics.values.efj_rpm, 0, 'two stop it'); g.show('engine out')
  T.check(g.climb > -6 and math.abs(g.bank) < 5, 'and it glides')
  g = running({ fuel = 200 }); local had = g.tank.remainingVolume; g.c.setLever(0); g.run(60); T.check(g.tank.remainingVolume < had and g.tank.remainingVolume > had - 1, 'it sips fuel at idle')
  g.tank.remainingVolume = 30; g.run(1); T.check(g.said[#g.said]:find('fuel is low'), 'it warns when fuel is low')
  g.tank.remainingVolume = 0; g.run(8); T.eq(electrics.values.efj_power, 0, 'an empty tank stops it'); g.c.toggleEngine(); g.c.toggleEngine(); T.check(g.said[#g.said]:find('empty'), 'and it says so')
  g.c.toggleHatch(); g.run(2); T.near(electrics.values.efj_hatch, 0.5, 0.05, 'the hatch opens'); T.check(g.volume.ramp_motor > 0, 'with its motor')
  g.run(3); T.eq(electrics.values.efj_hatch, 1, 'all the way'); T.eq(g.volume.ramp_motor, 0, 'then the motor stops'); g.c.toggleHatch(); g.run(5); T.eq(electrics.values.efj_hatch, 0, 'and shuts')
  g.c.moveFlaps(-1); g.c.moveFlaps(1); g.c.moveFlaps(1); g.c.moveFlaps(1); g.run(5); T.eq(electrics.values.efj_flap, 1, 'three notches of flap')
  energyStorage = nil; T.check(pcall(g.step), 'no tank at all is no trouble')
  g = flying({ fuel = 200 }, 300, 200, 0.6); g.c.reset(); g.step(); T.check(electrics.values.efj_rpm > 1000, 'a reset leaves the engine running')
  -- Another player's copy is never pushed, but it is seen and heard. Nor is one nobody has sat in.
  g = start({ remote = true }); T.eq(g.pushes, 0, 'another player\'s is never pushed')
  electrics.values.efj_rpm, electrics.values.efj_ng, electrics.values.efj_power = 2000, 1, 0.8; g.run(1)
  T.check(electrics.values.efj_blur == 1 and electrics.values.efj_blur_full == 1 and g.volume.prop_power > 0.5, 'but its propeller is seen and heard')
  g = start({ seated = false }); T.eq(g.pushes, 0, 'nor one the player never sat in'); T.eq(g.told.parkingbrake, 1, 'parked')
end
-- ===== Damage ============================================================================================================
do
  -- The joints in the jbeam: each group joins its piece to the rest and nothing else, so breaking it frees the whole piece.
  local groupBeams, now, pieces = {}, '', { efj_tip_l = true, efj_tip_r = true, efj_wing_l = true, efj_wing_r = true, efj_tail = true }
  for i = 2, #part.beams do
    local r = part.beams[i]
    if r[1] then
      local a, b = groupOf[r[1]], groupOf[r[2]]
      if now ~= '' then groupBeams[now] = (groupBeams[now] or 0) + 1; T.check((a == now) ~= (b == now), r[1] .. '-' .. r[2] .. ' joins ' .. now)
      else T.check(a == b or not (pieces[a] or pieces[b]), r[1] .. '-' .. r[2] .. ' would hold a torn piece on') end
    elseif r.breakGroup then now = r.breakGroup end
  end
  for name in pairs(pieces) do T.check((groupBeams[name] or 0) >= 8, name .. ' is joined on') end
  T.eq(now, '', 'the legs and mounts are in no group')
  now = ''
  for i = 2, #part.triangles do
    local r = part.triangles[i]
    if r[1] then
      local mixed = groupOf[r[1]] ~= groupOf[r[2]] or groupOf[r[2]] ~= groupOf[r[3]]
      T.check(not mixed or now ~= '', 'triangle ' .. i .. ' goes with the joint it spans')
    elseif r.breakGroup then now = r.breakGroup end
  end
  -- What turns goes by nodes of its own piece, square on: one to the left, one straight above or behind.
  for i = 2, #part.props do
    local p = part.props[i]
    local o, l, u = at[p[3]], at[p[4]], at[p[5]]
    T.check(l.x > o.x, p[2] .. ': the second node is to the left'); T.near(l.z, o.z, 1e-6, p[2] .. ': and level'); T.near(l.y, o.y, 1e-6, p[2] .. ': and not ahead')
    T.near(u.x, o.x, 1e-6, p[2] .. ': the third is not to a side')
    local own = p[2]:find('^efj_flap') and 'efj_wing_' .. p[2]:sub(-1) or p[2]:find('aileron') and 'efj_tip_' .. p[2]:sub(-1) or (p[2]:find('rudder') or p[2]:find('elevator')) and 'efj_tail' or 'efj_frame'
    for k = 3, 5 do T.eq(groupOf[p[k]], own, p[2] .. ' leaves with its piece') end
    if p[2] == 'efj_prop' then T.eq(p[13] and p[13].breakGroup, 'efj_blades', 'the propeller can be taken away') end
  end
end

local D = require('earthFreightPlane/damage')
local function up(o)             -- level at 200 m and 160 km/h
  local g = running(o); g.place(200, 160); g.c.setLever(0.45); g.run(1); return g
end
local function shift(g, names, x, y, z) for _, n in ipairs(names) do g.moved[n] = { x = x, y = y, z = z } end end
local function lost(name) return electrics.values['efj_lost_' .. name] end
do
  local g = up(); g.run(20)
  T.eq(g.cost, 0, 'a clean flight costs nothing'); T.eq(#g.broken, 0, 'and nothing comes off')
  local whole = g.pushes

  -- A pole through the outer left wing: once it lifts less, again and the tip tears off. It still flies.
  local function pole(out, side) return function(_, way) if math.abs(way.x) > 0.9 and (way.x > 0) == (side == 'l') then return out - 2.2 end end end
  g.wall = pole(6, 'l'); g.step(); g.wall = nil; g.run(1)
  T.eq(lost('tip_l'), 0, 'one knock leaves the tip on'); T.check(g.cost > 0 and g.said[#g.said]:find('wing hit something'), 'but it costs, and says so')
  T.check(math.abs(g.bank) < 15, 'the assists hold it (' .. g.bank .. ')')
  g.wall = pole(6, 'l'); g.step(); g.wall = nil; g.run(1); g.wall = pole(6, 'l'); g.step(); g.wall = nil; g.step()
  T.eq(lost('tip_l'), 1, 'more tear it off'); T.eq(table.concat(g.broken, ','), 'efj_tip_l', 'only the tip, once')
  g.step(); T.eq(g.pushes, whole - 8, 'what fell off is not flown along')
  g.run(12, function() return { roll = math.max(-1, math.min(1, -g.bank / 15)) } end)
  T.check(math.abs(g.bank) < 20 and g.height > 100, 'holding the stick over, it still flies without a tip (bank ' .. g.bank .. ', ' .. g.height .. ' m)')
  local fuel = g.tank.remainingVolume; g.run(5); T.check(fuel - g.tank.remainingVolume < 1, 'and loses no fuel')
  g.c.reset(); g.step(); T.eq(lost('tip_l'), 0, 'a reset mends it'); g.step(); T.eq(g.pushes, whole, 'all of it')

  -- A wing that is bent right back goes, with its tip, and rolls it over. Its half of the fuel leaks away.
  g = up(); fuel = g.tank.remainingVolume
  shift(g, { 'wr1ft', 'wr1rb' }, 0, 0.3, 0); shift(g, { 'wr3ft', 'wr3rb' }, 0, 0.5, 0); g.step(); g.step(); T.eq(lost('wing_r'), 0, 'bent, it stays on')
  T.eq(#g.said > 0 and g.cost, 0, 'and its bent metal is counted by the game')
  shift(g, { 'wr1ft', 'wr1rb' }, 0, 0.7, 0); g.step(); T.eq(lost('wing_r'), 1, 'bent further, it tears off')
  T.eq(table.concat(g.broken, ','), 'efj_wing_r', 'at the root'); g.run(1.5); T.check(g.bank < -60 or g.bank > 60, 'and it rolls over (' .. g.bank .. ')')
  T.eq(g.pushes, whole - 16, 'without that wing'); T.check(fuel - g.tank.remainingVolume > 2, 'leaking fuel')
  -- The tail.
  g = up(); shift(g, { 'elm', 'erm' }, 0, 0.6, 0); g.step(); g.run(2)
  T.eq(lost('tail'), 1, 'the tail comes off'); T.check(math.abs(g.nose) > 20, 'and nothing holds the nose any more (' .. g.nose .. ')')
end
do
  -- The propeller. A touch chips it and it shakes; driving on into something smashes it.
  local clean = up(); clean.run(20)
  local g = up(); local was = 0
  local function ahead(d) return function(_, way) if math.abs(way.x) < 0.9 and way.z > -0.99 then return d end end end
  g.wall = ahead(1.25); g.step(); g.wall = nil; g.step()
  T.eq(lost('prop'), 0, 'a touch leaves it on'); T.check(g.said[#g.said]:find('propeller hit something') and g.cost > 0, 'and says so')
  g.run(20); T.check(g.speed < clean.speed - 3 and g.height > 100, 'it pulls less but flies on (' .. g.speed .. ' km/h at ' .. g.height .. ' m)')
  g.wall = ahead(0.4); g.run(1); g.wall = nil
  T.eq(lost('prop'), 1, 'a hard strike smashes it'); T.eq(electrics.values.efj_blur, 0, 'the blur goes too'); T.eq(table.concat(g.broken, ','), 'efj_blades', 'and the blades, once')
  g.run(3); T.eq(electrics.values.efj_power, 0, 'the engine stops'); g.c.toggleEngine(); T.check(g.said[#g.said]:find('smashed'), 'and will not start')
  g.c.reset(); g.step(); g.c.toggleEngine(); T.check(g.said[#g.said]:find('starting'), 'until it is repaired')
  -- Rolling over bumps, the ground brushing the tips does nothing. In the air, or deeper in, it still chips the blades,
  -- and touching on and on with chipped blades does no more harm.
  local function bump(d) return function(_, way) if math.abs(way.x) < 0.9 and way.z < -0.3 then return d end end end
  g = start(); g.c.toggleEngine(); g.run(15); T.check(electrics.values.efj_blur > 0, 'the propeller turns on the ground')
  g.wall = bump(1.25); g.run(20); T.eq(g.cost, 0, 'the ground brushing the tips on its wheels costs nothing')
  g.wall = bump(1.1); g.run(20); T.check(g.cost > 0 and g.cost <= 6000, 'deeper in it chips them, but only so far (' .. g.cost .. ')')
  T.eq(lost('prop'), 0, 'and they stay on')
  -- A crash: metal bends and the speed changes at once. Being moved by the game changes only the speed.
  g = up(); g.jolt(vec3(0, 40, 0), 0); g.step(); g.jolt(vec3(0, -40, 0), 0); g.run(0.5); T.eq(g.cost, 0, 'being moved breaks nothing')
  g.jolt(vec3(0, 0, -7), 15000); g.step(); T.eq(lost('glass'), 1, 'a 7 m/s crash cracks the glass'); T.eq(electrics.values.efj_power > 0, true, 'the engine runs on')
  g.run(0.5); g.jolt(vec3(0, 25, 0), 90000); g.run(3); T.check(g.said[#g.said]:find('engine has failed'), 'a very hard one stops the engine'); T.eq(electrics.values.efj_power, 0, 'for good')
  g.c.toggleEngine(); T.check(g.said[#g.said]:find('wrecked'), 'until it is repaired')
  -- A crushed nose takes power first.
  g = up(); g.run(2); was = electrics.values.efj_power; shift(g, D.ENGINE_NODES, 0, 0.3, 0); g.run(2)
  T.check(electrics.values.efj_power < was * 0.75 and electrics.values.efj_power > 0, 'a crushed nose loses power')
  -- Another player's copy shows what arrives and breaks nothing by itself.
  g = start({ remote = true }); electrics.values.efj_lost_wing_l = 1; g.step(); g.step()
  T.eq(table.concat(g.broken, ','), 'efj_wing_l', 'their lost wing is seen here, once'); T.eq(g.cost, 0, 'their repair is theirs')
end

-- ===== The dash =========================================================================================================
do
  -- Every needle and warning light follows something the controller really works out.
  local g = up(); g.run(20)
  local needles = 0
  local e = setmetatable({}, { __index = function(_, k) return electrics.values[k] end, __newindex = function(_, k, x) electrics.values[k] = x end })
  for i = 2, #part.props do
    local p = part.props[i]
    if p[2]:find('^efj_needle_') then needles = needles + 1; T.eq(type(e[p[1]]), 'number', p[2] .. ' shows ' .. p[1]) end
  end
  T.eq(needles, 22, 'all the needles, the horizon and the slip ball')
  for name, m in pairs(part.glowMap) do
    if name:find('^efj_warning_') then T.eq(type(e[next(m.simpleFunction)]), 'number', name .. ' follows ' .. next(m.simpleFunction)) end
  end
  T.near(e.efj_aspd, g.speed, 1.5, 'speed'); T.near(e.efj_alt, g.height, 4, 'height'); T.near(e.efj_roll, g.bank, 1, 'lean'); T.near(e.efj_nose, g.nose, 1, 'nose')
  T.check(e.efj_egt > 500 and e.efj_egt < 800 and e.efj_oil_p > 4 and e.efj_volts == 28, 'the engine is in the green')
  T.near(e.efj_slip, 0, 1.5, 'the ball is in the middle')
  T.check(e.efj_w_engine + e.efj_w_oil + e.efj_w_fuel + e.efj_w_hatch + e.efj_w_brake + e.efj_stall == 0, 'and no light is on')
  -- A foot on the right pedal pushes the nose right: it slips left and the ball rolls left.
  g.run(2, function() return { yaw = 0.8 } end); T.check(e.efj_slip < -2, 'too much right pedal sends the ball left (' .. e.efj_slip .. ')')
  g = up(); g.run(1.5, function() return { roll = 0.8 } end); T.check(e.efj_roll > 15 and g.bank > 15, 'the horizon leans right in a right turn'); local h = e.efj_heading
  g.run(5, function() return { roll = 0.8 } end); T.check((e.efj_heading - h) % 360 > 5 and (e.efj_heading - h) % 360 < 180, 'and the heading grows')
  -- The wind and the flaps' motor.
  T.check(g.volume.wind > 0.1, 'the wind is heard'); T.eq(g.volume.flap_motor, 0, 'the flap motor is quiet')
  g.c.moveFlaps(1); g.run(1); T.check(g.volume.flap_motor > 0, 'until the flaps move'); g.run(4); T.eq(g.volume.flap_motor, 0, 'and stops with them')
  -- Parked and cold, then starting.
  g = start(); g.run(1)
  T.eq(e.efj_w_brake, 1, 'parked: the brake light is on'); T.eq(e.efj_w_oil, 0, 'but nothing warns of a cold engine'); T.near(e.efj_volts, 24.5, 0.6, 'the battery')
  T.eq(e.efj_aspd, 0, 'no speed'); T.near(e.efj_slip, 0, 1, 'and the ball rests in the middle')
  g.c.toggleEngine(); g.run(3); T.check(e.efj_volts < 22 and e.efj_w_oil == 1, 'the starter drags the volts down and there is no oil pressure yet')
  g.run(15); T.check(e.efj_volts == 28 and e.efj_w_oil == 0 and e.efj_egt > 300, 'then it runs')
  g.c.toggleHatch(); g.run(1); T.eq(e.efj_w_hatch, 1, 'the hatch light')
  -- A wrecked engine, and a low tank.
  g = up(); g.run(0.5); g.jolt(vec3(0, 25, 0), 90000); g.run(2); T.eq(e.efj_w_engine, 1, 'the engine light')
  g = up({ fuel = 25 }); g.run(1); T.eq(e.efj_w_fuel, 1, 'the fuel light'); T.check(e.efj_fuel < 0.12, 'and the needle')
  local r = start({ remote = true }); e.efj_aspd = 250; r.run(1); T.check(r.volume.wind > 0.2, "another player's plane is heard rushing past"); e.efj_aspd = 0
end

do
  local g = start()
  g.c.toggleRealistic()
  T.check(g.said[#g.said]:find('Realistic'), 'rate damping selected')
  for i=1,120 do g.c.windSample(0,10,0); g.step() end
  T.near(electrics.values.efj_aspd, 36, 5, 'full headwind on the apron')
  g.c.toggleRealistic()
  for i=1,120 do g.c.windSample(0,10,0); g.step() end
  T.near(electrics.values.efj_aspd, 18, 2, 'half wind in Assisted')
  T.eq(g.told.parkingbrake,1,'headwind does not release parking brake')
end

T.done('test_plane_game')
