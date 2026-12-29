-- MadMerick's EF-5 Kelpie tug barge: its files agree, its hull is closed and floats, and the real controller opens the bow
-- in a pretend game, swinging the ramp's solid nodes to where its meshes go.
local dir = (arg[0]:match('^(.*)[/\\]') or '.')
local T = dofile(dir .. '/testlib.lua')
local json = require('json')
local mod = dir .. '/../mod/earth_freight/'
local BASE = mod .. 'vehicles/ef_kelpie/'
package.path = mod .. 'lua/vehicle/?.lua;' .. package.path
local bow = require('earthFreightKelpie/bow')

local function read(path) local f = assert(io.open(path, 'rb')); local s = f:read('*a'); f:close(); return s end
local function readJson(path) return json.decode((('\n' .. read(path)):gsub('\n//[^\n]*', ''))) end
local part = readJson(BASE .. 'ef_kelpie.jbeam').ef_kelpie

-- ===== The files ====================================================================================================
local NODES, at, mass, weight = {}, {}, 0, nil
for i = 2, #part.nodes do
  local r = part.nodes[i]
  if r[1] then
    local n = { cid = #NODES, name = r[1], x = r[2], y = r[3], z = r[4], mass = weight, posX = r[2], posY = r[3], posZ = r[4] }
    NODES[#NODES + 1], at[r[1]], mass = n, n, mass + weight
  elseif r.nodeWeight then
    weight = r.nodeWeight
  end
end
T.check(mass > 600000 and mass < 750000, 'about 670 tonnes (' .. mass .. ')')
-- Every node can carry its beams in one physics step (1/2000 s). With 40 kg nodes on thirty stiff beams the game blew the
-- boat apart on spawn (MadMerick's log, 27 Dec): those nodes summed 5.8 here for the springs and 2.3 for the damping.
do
  local spring, damp, beam, STEP = {}, {}, {}, 1 / 2000
  for i = 2, #part.beams do
    local r = part.beams[i]
    if r[1] and r[1] ~= 'id1:' then
      for k = 1, 2 do
        spring[r[k]] = (spring[r[k]] or 0) + (beam.beamSpring or 0)
        damp[r[k]] = (damp[r[k]] or 0) + (beam.beamDamp or 0)
      end
    elseif not r[1] then
      for key, x in pairs(r) do beam[key] = x end
    end
  end
  local worstS, worstD, whereS, whereD = 0, 0, '', ''
  for name, n in pairs(at) do
    local s, d = (spring[name] or 0) * STEP * STEP / n.mass, (damp[name] or 0) * STEP / n.mass
    if s > worstS then worstS, whereS = s, name end
    if d > worstD then worstD, whereD = d, name end
  end
  T.check(worstS < 1.5, string.format('the springs hold in a physics step (worst %.2f at %s)', worstS, whereS))
  T.check(worstD < 0.6, string.format('the damping holds in a physics step (worst %.2f at %s)', worstD, whereD))
end
for _, list in ipairs({ part.beams, part.triangles, part.refNodes }) do
  for i = 2, #list do if list[i][1] then for k = 1, 3 do if type(list[i][k]) == 'string' then T.check(at[list[i][k]], list[i][k] .. ' is a node') end end end end
end
local model, skins = read(BASE .. 'ef_kelpie.dae'), readJson(BASE .. 'main.materials.json')
for i = 2, #part.flexbodies do T.check(model:find('name="' .. part.flexbodies[i][1] .. '"', 1, true), part.flexbodies[i][1] .. ' is in the model') end
for name in model:gmatch('<material id="([%w_]+)%-material"') do T.check(skins[name], name .. ' has a material') end
for i = 2, #part.props do
  local p = part.props[i]
  T.check(model:find('name="' .. p[2] .. '"', 1, true), p[2] .. ' is in the model')
  local a, x, y = at[p[3]], at[p[4]], at[p[5]]
  T.check(x.x > a.x + 1 and math.abs(x.y - a.y) + math.abs(x.z - a.z) < 1e-6, p[2] .. ' goes by a node to its left')
  T.check(y.z > a.z + 1 and math.abs(y.x - a.x) + math.abs(y.y - a.y) < 1e-6, p[2] .. ' goes by a node above')
end
-- Walking inside (MadMerick, 29 Dec): the walker stands on collision triangles, so the stairs are ramps it can climb,
-- the doorways have no wall across them, and the stairwells are open.
do
  local tris = {}
  for _, r in ipairs(part.triangles) do
    if type(r) == 'table' and r[1] and r[1] ~= 'id1:' then tris[#tris + 1] = r end
  end
  local function has(a, b, c)
    for _, t in ipairs(tris) do
      local s = { [t[1]] = true, [t[2]] = true, [t[3]] = true }
      if s[a] and s[b] and s[c] then return true end
    end
  end
  for _, st in ipairs({ { 'stair one', 'is1l', 'ih1' }, { 'stair two', 'ik0', 'ij0' } }) do
    local foot, top = at[st[2]], at[st[3]]
    T.check(foot and top, st[1] .. ' has its nodes')
    local run = math.sqrt((top.x - foot.x) ^ 2 + (top.y - foot.y) ^ 2)
    local slope = math.deg(math.atan((top.z - foot.z) / run))
    T.check(slope > 20 and slope < 36, st[1] .. ' is a stair the walker can climb (' .. string.format('%.0f', slope) .. ' degrees)')
  end
  T.check(has('is1l', 'is1r', 'ih3') or has('is1l', 'ih3', 'ih1'), 'stair one is a ramp')
  T.check(has('ik0', 'ik1', 'ij1') or has('ik0', 'ij1', 'ij0'), 'stair two is a ramp')
  T.check(has('w0b', 'w1b', 'w3b'), 'the wheelhouse has a floor')
  -- A landing between stair one's top and stair two: stair two hung over the top of stair one, and the walker could
  -- not get off it (MadMerick, 29 Dec).
  T.check(at.ik0.y - at.ih1.y >= 1.1, 'a landing off stair one before stair two (' .. string.format('%.1f', at.ik0.y - at.ih1.y) .. ' m)')
  -- Nothing across a doorway: no triangle has a corner low in the doorway's span and one above it on the other side.
  local function across(x0, x1, y, wide)
    for _, t in ipairs(tris) do
      local a, b, c = at[t[1]], at[t[2]], at[t[3]]
      if a and b and c and math.abs(a.y - y) < 0.01 and math.abs(b.y - y) < 0.01 and math.abs(c.y - y) < 0.01 then
        local lo, hi = math.min(a.x, b.x, c.x), math.max(a.x, b.x, c.x)
        if lo < x0 + 0.01 and hi > x1 - 0.01 and math.min(a.z, b.z, c.z) < 3 then return true end
      end
    end
  end
  T.check(not across(-0.5, 0.5, 6.0), 'the casing\'s front doorway is open')
  T.check(not across(2.5, 3.4, 11.7), 'the wheelhouse\'s back doorway is open')
  -- The stairwells: no floor triangle over the middle of either.
  local function covered(x, y, z)
    for _, t in ipairs(tris) do
      local a, b, c = at[t[1]], at[t[2]], at[t[3]]
      if a and b and c and math.abs(a.z - z) < 0.01 and math.abs(b.z - z) < 0.01 and math.abs(c.z - z) < 0.01 then
        local d = (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
        local l1 = ((b.y - c.y) * (x - c.x) + (c.x - b.x) * (y - c.y)) / d
        local l2 = ((c.y - a.y) * (x - c.x) + (a.x - c.x) * (y - c.y)) / d
        if l1 >= 0 and l2 >= 0 and l1 + l2 <= 1 then return true end
      end
    end
  end
  T.check(not covered(0, 9.5, at.ih0.z), 'stair one\'s well is open')
  T.check(covered(3, 9.5, at.ih0.z), 'beside it, the crew house has its floor')
  T.check(not covered(0.4, 12.7, at.ij0.z), 'stair two\'s well is open')
  T.check(covered(3.0, 12.7, at.ij0.z), 'and there is roof to step off onto, by the back doorway')
end
-- The bridge screens show pictures, and every picture a material names is there.
local screens = 0
for name, m in pairs(skins) do
  for _, stage in ipairs(m.Stages or {}) do
    for _, key in ipairs({ 'baseColorMap', 'emissiveMap' }) do
      if stage[key] then
        screens = screens + 1
        T.check(io.open(BASE .. stage[key]:gsub('^/vehicles/ef_kelpie/', ''), 'rb'), name .. ' has its picture ' .. stage[key])
      end
    end
  end
end
T.check(screens >= 10, 'the bridge has its screens (' .. screens .. ')')
-- Every node is held in all three directions by its beams, so none can swing out of a flat face. The ramp's trio on four
-- beams in the ramp's own plane let piece two flop about (MadMerick, 27 Dec).
do
  local pull = {}
  for i = 2, #part.beams do
    local r = part.beams[i]
    if r[1] and r[1] ~= 'id1:' then
      local a, z = at[r[1]], at[r[2]]
      local d = { z.x - a.x, z.y - a.y, z.z - a.z }
      local l = math.sqrt(d[1] ^ 2 + d[2] ^ 2 + d[3] ^ 2)
      for _, name in ipairs({ r[1], r[2] }) do
        local m = pull[name] or { 0, 0, 0, 0, 0, 0, 0, 0, 0 }
        for p = 1, 3 do for q = 1, 3 do m[(p - 1) * 3 + q] = m[(p - 1) * 3 + q] + d[p] * d[q] / (l * l) end end
        pull[name] = m
      end
    end
  end
  local loose = {}
  for name in pairs(at) do
    local m = pull[name]
    local det = m and (m[1] * (m[5] * m[9] - m[6] * m[8]) - m[2] * (m[4] * m[9] - m[6] * m[7]) + m[3] * (m[4] * m[8] - m[5] * m[7])) or 0
    local tr = m and (m[1] + m[5] + m[9]) or 1
    if det / (tr / 3) ^ 3 < 0.02 then loose[#loose + 1] = name end
  end
  T.eq(#loose, 0, 'every node is held every way (' .. table.concat(loose, ' ') .. ')')
end
local actions = readJson(BASE .. 'input_actions_ef_kelpie.json')
for _, name in ipairs({ 'keyboard', 'xidevice' }) do
  for _, b in ipairs(readJson(BASE .. 'inputmaps/' .. name .. '.json').bindings) do T.check(actions[b.action], b.action .. ' is an action') end
end
local info = readJson(BASE .. 'info.json')
T.eq(info.Name, 'EF-5', 'it is the EF-5')
T.check(io.open(BASE .. info.default_pc .. '.pc') and io.open(BASE .. 'info_' .. info.default_pc .. '.json'), 'its default configuration is there')

-- ===== The hull floats ==============================================================================================
-- The pressure group's triangles: every edge shared by exactly two, all facing out, and what is under the waterline holds
-- the boat up with a little to spare for a truck.
local hull, group = {}, nil
for i = 2, #part.triangles do
  local r = part.triangles[i]
  if r[1] then if group == 'efk_hull' then hull[#hull + 1] = r end
  elseif r.dragCoef ~= nil and group == nil then
    T.check(r.dragCoef > 0, 'the water can hold the hull up')
  elseif r.pressureGroup ~= nil then
    group = r.pressureGroup
    -- No pressure of its own: the water floats it, as on the barges that do float. With pressurePSI 2 the hull caved in
    -- and the bow tore off in the sea (MadMerick, 27 Dec).
    T.check(r.pressurePSI == nil and r.pressurePa == nil, 'the hull is not pressurised')
  end
end
T.check(#hull > 300, 'a hull of triangles')
local edges = {}
for _, t in ipairs(hull) do
  for k = 1, 3 do
    local a, b = t[k], t[k % 3 + 1]
    local key = a < b and a .. '|' .. b or b .. '|' .. a
    edges[key] = (edges[key] or 0) + 1
  end
end
local open = 0
for _, n in pairs(edges) do if n ~= 2 then open = open + 1 end end
T.eq(open, 0, 'the hull is closed')
local volume, below = 0, 0
for _, t in ipairs(hull) do
  local p, q, r = at[t[1]], at[t[2]], at[t[3]]
  -- The signed volume under each triangle down to z = 0 (positive when the hull faces out), and the same cut at the waterline.
  volume = volume + (p.x * (q.y * r.z - q.z * r.y) - p.y * (q.x * r.z - q.z * r.x) + p.z * (q.x * r.y - q.y * r.x)) / 6
  local pts, cut = { p, q, r }, {}
  for k = 1, 3 do
    local a, b = pts[k], pts[k % 3 + 1]
    if a.z <= 0 then cut[#cut + 1] = a end
    if (a.z < 0) ~= (b.z < 0) then local s = a.z / (a.z - b.z); cut[#cut + 1] = { x = a.x + (b.x - a.x) * s, y = a.y + (b.y - a.y) * s, z = 0 } end
  end
  for k = 2, #cut - 1 do
    local a, b, c = cut[1], cut[k], cut[k + 1]
    below = below + (a.z + b.z + c.z) / 3 * ((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) / 2
  end
end
T.check(volume > 800, 'the hull faces out, with room inside (' .. math.floor(volume) .. ' m3)')
-- The game's water holds a hull up about 1.2 times as hard as real water: at 0.9 of its drawn displacement it rode 0.4 m
-- high. So it weighs a little more than the water under its drawn waterline, and sits on that line in the game.
T.check(mass > below * 1000 * 1.05 and mass < below * 1000 * 1.25, 'it weighs enough to sit on its waterline in the game\'s water')
-- Its weight sits over what floats it.
local my, mz = 0, 0
for _, n in ipairs(NODES) do my, mz = my + n.y * n.mass / mass, mz + n.z * n.mass / mass end
T.check(math.abs(my - (-0.76)) < 0.3 and mz < 0.2, 'its weight is low and over the middle of its hull')

-- ===== The bow, by the same sums as the model ==========================================================================
-- At 1 the ramp's two pieces lie in one line from the deck's edge out over the forefoot, ending near the stem.
local tip = bow.swing(2, at.r222, 1)
T.near(tip.y, -22.6, 0.3, 'the ramp reaches out past the forefoot')
T.check(tip.z < 0.8 and tip.z > 0.3, 'its end comes down low, to a quay or a beach')
local first, second = bow.swing(1, at.r120, 1), bow.swing(2, at.r200, 1)
T.near((second.z - first.z) / (first.y - second.y), -math.tan(math.rad(bow.RAMP1_OPEN)), 0.01, 'the two pieces are in one line, sloping down')
local props = bow.props(1)
T.near(props.efk_door, 108, 1e-9, 'the doors swing 108 degrees')
for i = 2, #part.props do T.check(part.props[i][1]:match('^efk_'), part.props[i][2] .. ' is turned by the Kelpie') end

-- ===== The pretend game =============================================================================================
local lengths, said, sounds = {}, {}, {}
local mt = {}; mt.__index = mt
function vec3(x, y, z) return setmetatable({ x = x, y = y, z = z }, mt) end
mt.__add = function(a, b) return vec3(a.x + b.x, a.y + b.y, a.z + b.z) end
mt.__sub = function(a, b) return vec3(a.x - b.x, a.y - b.y, a.z - b.z) end
mt.__mul = function(a, k) return vec3(a.x * k, a.y * k, a.z * k) end
function mt:cross(b) return vec3(self.y * b.z - self.z * b.y, self.z * b.x - self.x * b.z, self.x * b.y - self.y * b.x) end
function mt:dot(b) return self.x * b.x + self.y * b.y + self.z * b.z end
function mt:length() return math.sqrt(self:dot(self)) end
function mt:normalized() return self * (1 / math.max(1e-12, self:length())) end
local BEAMS = {}
for i = 2, #part.beams do
  local r = part.beams[i]
  if r[1] then BEAMS[#BEAMS + 1] = { cid = #BEAMS, id1 = at[r[1]].cid, id2 = at[r[2]].cid } end
end
local byCid = {}
for _, n in ipairs(NODES) do byCid[n.cid] = n end
local velocity, pushed, engine, forces, simTime = vec3(0, 0, 0), 0, {}, {}, 0
electrics = { values = {} }
v = { data = { nodes = byCid, beams = BEAMS } }
playerInfo = { anyPlayerSeated = true }
gui = { message = function(words) said[#said + 1] = words end }
log = function() end
obj = {
  getVelocity = function() return velocity end,
  getDirectionVector = function() return vec3(0, -1, 0) end, getDirectionVectorUp = function() return vec3(0, 0, 1) end,
  getNodePosition = function(_, cid) local n = byCid[cid]; return vec3(n.x, n.y, n.z) end,
  getNodeMass = function(_, cid) return byCid[cid].mass end,
  inWater = function(_, cid) return byCid[cid].z < 0 end,
  setBeamLength = function(_, cid, l) lengths[cid] = l end,
  applyForceVector = function(_, cid, f) pushed = pushed + 1; forces[cid] = f end,
  createSFXSource2 = function(_, path) T.check(io.open(mod .. path:gsub('^/', '')), path .. ' is in the mod'); sounds[#sounds + 1] = path; return path end,
  setVolumePitchCT = function() end, setVolume = function() end, playSFX = function() end,
  getPosition = function() return vec3(0, 0, 0) end,
  getSimTime = function() return simTime end,
  getId = function() return 77 end,
  queueGameEngineLua = function(_, code) engine[#engine + 1] = code end,
}
local c = dofile(BASE .. 'lua/controller/efKelpieDrive.lua')
c.init()
c.updateGFX(1 / 30)
T.check(pushed > 0, 'it drives in the water')
T.eq(electrics.values.efk_open, 0, 'the bow starts shut')
-- The throttle spools the jets up.
electrics.values.throttle_input = 1
for _ = 1, 60 * 5 do c.updateGFX(1 / 60) end
electrics.values.throttle_input = 0
T.check(electrics.values.efk_power > 0.9, 'the throttle opens the jets (' .. tostring(electrics.values.efk_power) .. ')')
-- Going along, the bow stays shut.
velocity = vec3(0, -10, 0)
c.updateGFX(1 / 60)
c.toggle()
c.updateGFX(1 / 60)
T.eq(electrics.values.efk_open, 0, 'it will not open at speed')
T.check(said[#said]:find('slow down'), 'and says why')
-- Slow, it opens all the way in its time, and every strut is set to where its ramp node goes.
velocity = vec3(0, 0, 0)
c.updateGFX(1 / 60)
c.toggle()
for _ = 1, 60 * (bow.SECONDS + 1) do c.updateGFX(1 / 60) end
T.eq(electrics.values.efk_open, 1, 'the bow opens')
local function toldBow(open)
  for i = #engine, 1, -1 do
    local m = engine[i]:match('kelpieBow%(77, (%a+)%)')
    if m then return m == tostring(open) end
  end
end
T.eq(toldBow(true), true, 'the hire is told the bow is open, so the sea goes calm for loading')
T.near(electrics.values.efk_door, 108, 1e-6, 'the doors are open')
T.near(electrics.values.efk_ramp1, bow.RAMP1_OPEN - bow.RAMP1_SHUT, 1e-6, 'piece one is down')
T.near(electrics.values.efk_ramp2, bow.RAMP2_OPEN - bow.RAMP2_SHUT, 1e-6, 'piece two is out')
local checked, worst = 0, 0
for _, b in ipairs(BEAMS) do
  local a, z = byCid[b.id1], byCid[b.id2]
  local piece = bow.piece(a.name)
  if piece and not bow.piece(z.name) then
    local p = bow.swing(piece, a, 1)
    local want = math.sqrt((p.x - z.x) ^ 2 + (p.y - z.y) ^ 2 + (p.z - z.z) ^ 2)
    worst = math.max(worst, math.abs((lengths[b.cid] or -1) - want))
    checked = checked + 1
  end
end
T.check(checked > 300, 'the ramp is held by its struts (' .. checked .. ')')
T.check(worst < 1e-9, 'every strut is set to the ramp open')
T.check(#sounds >= 2, 'it sounds')
-- The swell (swell.lua): where its surface is up a node is lifted more, where it is down less; without it, alike.
local function lifts()
  c.updateGFX(1 / 60)
  local hi, lo, nhi, nlo = 0, 0, 0, 0
  for cid, f in pairs(forces) do
    local n = byCid[cid]
    if n.y < -10 then hi, nhi = hi + f.z / n.mass, nhi + 1 elseif n.y > 10 then lo, nlo = lo + f.z / n.mass, nlo + 1 end
  end
  return hi / nhi - lo / nlo
end
local flat = lifts()
-- A long wave along the boat: its surface up at the bow (y -20), down at the stern (y +20).
c.swell({ { x = 0, y = -math.pi / 80, mag = 1 } })
local rolled = lifts()
T.check(rolled - flat > 0.5, 'on the swell the bow is lifted more than the stern (' .. rolled - flat .. ' m/s2 more)')
-- Rolling: half a wave period later the trough is at the bow; the sync moves it on the same way.
local rollingWave = { { x = 0, y = -math.pi / 80, mag = 1, speed = math.pi / 5 } }
c.swell(rollingWave, 0)
local at0 = lifts()
simTime = 5
T.check(lifts() - flat < -0.5, 'rolling, half a period on the stern is lifted more (' .. at0 - flat .. ' then the other way)')
simTime = 0
c.swell(rollingWave, 5)
T.check(lifts() - flat < -0.5, 'and the sync moves the Kelpie\'s clock the same way')
c.swell(nil)
T.check(math.abs(lifts() - flat) < 1e-6, 'taken off, it is flat water again')
-- The radar turns by itself.
local r0 = electrics.values.efk_radar
c.updateGFX(1 / 60)
T.check(electrics.values.efk_radar ~= r0, 'the radar turns')
-- It closes again, and a reset leaves it shut.
c.toggle()
for _ = 1, 60 * (bow.SECONDS + 1) do c.updateGFX(1 / 60) end
T.eq(electrics.values.efk_open, 0, 'the bow closes')
T.eq(toldBow(false), true, 'and that it is shut, so the swell comes back')
c.toggle(); for _ = 1, 60 do c.updateGFX(1 / 60) end
c.reset()
T.eq(electrics.values.efk_open, 0, 'a reset shuts it')
T.eq(electrics.values.efk_ramp1, 0, 'with the ramp up')
-- K: the autopilot takes the throttle as it is and keeps it with the driver's hands off; a firm touch gives it back.
electrics.values.throttle_input = 0.6
c.updateGFX(1 / 60)
c.hold()
electrics.values.throttle_input = 0
for _ = 1, 60 * 5 do c.updateGFX(1 / 60) end
T.eq(electrics.values.efk_hold, 1, 'the autopilot has the helm')
T.check(electrics.values.efk_power > 0.5, 'and keeps the throttle (' .. tostring(electrics.values.efk_power) .. ')')
electrics.values.steering_input = 0.6
c.updateGFX(1 / 60)
electrics.values.steering_input = 0
T.eq(electrics.values.efk_hold, 0, 'the stick takes the helm back')
-- Holding W while pressing K (MadMerick, 28 Dec: "i dont think autopilot K is working"): it stays on, and keeps going
-- after W is let go.
electrics.values.throttle_input = 1
for _ = 1, 60 do c.updateGFX(1 / 60) end
c.hold()
for _ = 1, 30 do c.updateGFX(1 / 60) end
T.eq(electrics.values.efk_hold, 1, 'W held through K: the autopilot stays on')
electrics.values.throttle_input = 0
for _ = 1, 60 * 3 do c.updateGFX(1 / 60) end
T.eq(electrics.values.efk_hold, 1, 'still on once W is let go')
T.check(electrics.values.efk_power > 0.5, 'and the jets keep going (' .. tostring(electrics.values.efk_power) .. ')')
electrics.values.throttle_input = 1
c.updateGFX(1 / 60)
electrics.values.throttle_input = 0
T.eq(electrics.values.efk_hold, 0, 'W pressed again takes the helm back')
-- U: out onto the deck, with the autopilot on, and nobody at the wheel it keeps going.
c.stepOut()
T.check(engine[#engine] and engine[#engine]:find('setWalkingMode%(true') and engine[#engine]:find('requestWalkingMode%(true'),
  'it asks the game to walk on deck, alone or in multiplayer')
local wx, wy, wz = engine[#engine]:match('vec3%(([%-%d%.]+), ([%-%d%.]+), ([%-%d%.]+)%)')
wx, wy, wz = tonumber(wx), tonumber(wy), tonumber(wz)
-- On the open deck ahead of the engine casing (inside it the walker fell through the hull), to port of a parked truck.
T.check(wy < 6 and wy > -10, 'ahead of the casing: y ' .. wy)
T.check(wx > 2 and wx < 4.5, 'to port of the truck, inside the bulwark: x ' .. wx)
T.check(wz > 1.5 and wz < 3, 'just above the deck: z ' .. wz)
-- The game sets a new walker down clear of every vehicle's box, under the hull: for a moment it is put back on the deck.
local before = #engine
for _ = 1, 60 do c.updateGFX(1 / 60) end
local back = engine[#engine]
T.check(#engine > before and back:find('getCurrentUnicycle', 1, true) and back:find('setPosRot', 1, true), 'the walker is put back on the deck')
T.check(back:find(string.format('%.3f, %.3f, %.3f', wx, wy, wz), 1, true) ~= nil, 'at the same spot')
for _ = 1, 60 * 3 do c.updateGFX(1 / 60) end
local settled = #engine
for _ = 1, 60 do c.updateGFX(1 / 60) end
T.eq(#engine, settled, 'and then left to walk')
playerInfo.anyPlayerSeated = false
electrics.values.steering_input = 1
c.updateGFX(1 / 60)
T.eq(electrics.values.efk_hold, 1, 'with nobody at the wheel the autopilot keeps the helm')
electrics.values.steering_input = 0
playerInfo.anyPlayerSeated = true
c.hold()
T.eq(electrics.values.efk_hold == 1 and 'still' or 'off', 'still', 'K hands it back on the next frame')
c.updateGFX(1 / 60)
T.eq(electrics.values.efk_hold, 0, 'K hands the helm back')
-- Another player's copy pushes nothing and opens nothing by itself, but follows the bow it is told.
v.mpVehicleType = 'R'
c = dofile(BASE .. 'lua/controller/efKelpieDrive.lua')
c.init()
pushed = 0
c.toggle()
electrics.values.efk_open = 0.65
for _ = 1, 30 do c.updateGFX(1 / 60) end
T.eq(pushed, 0, "another player's copy is not pushed here")
T.near(electrics.values.efk_ramp1, bow.props(0.65).efk_ramp1, 1e-9, 'it follows the bow it is told')

T.done('kelpie game')
