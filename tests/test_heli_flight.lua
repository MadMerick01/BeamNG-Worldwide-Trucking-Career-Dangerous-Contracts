-- MadMerick's EF-2 Waler (milestone 1): the rotor model, the mixer, the assists and the flight maths, then a small
-- flight simulator that flies the same code the game runs (earthFreightHeli/flight.update) with the real jbeam's node
-- masses, to check it hovers, holds still, flies forward, climbs, turns and takes off.
local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local json = require('json')
local dir = (arg[0]:match('^(.*)[/\\]') or '.')
local heli = dir .. '/../mod/earth_freight/lua/vehicle/earthFreightHeli/'
local rotor = dofile(heli .. 'rotor.lua')
local mixer = dofile(heli .. 'mixer.lua')
local assists = dofile(heli .. 'assists.lua')
local flight = dofile(heli .. 'flight.lua')
local turbine = dofile(heli .. 'turbine.lua')
local ground = dofile(heli .. 'ground.lua')
local gauges = dofile(heli .. 'gauges.lua')
local V = flight.vec
local rad, deg = math.rad, math.deg

local G = 9.81
local HOVER_N = 18000 * G / 2          -- each rotor's share at the 18 t maximum take-off mass

-- ===== The rotor ==================================================================================================
do
  local theta = rotor.collectiveFor(HOVER_N, 0, 0, nil, rotor.RHO0)
  T.near(deg(theta), 12.6, 0.3, 'about 12.6 degrees of collective holds 18 t in a hover')
  local out = rotor.step(theta, 0, 0, nil, rotor.RHO0)
  T.near(out.thrust, HOVER_N, HOVER_N * 0.01, 'and the rotor gives that thrust back')
  T.near(out.power / 1e6, 1.66, 0.1, 'for about 1.66 MW a rotor')
  T.check(not out.vrs and not out.stalled, 'a hover is neither vortex ring nor stalled')
  -- Ground effect: more thrust for the same collective low down, none two radii up.
  local low = rotor.step(theta, 0, 0, 4, rotor.RHO0).thrust
  T.check(low > out.thrust * 1.1, 'ground effect at 4 m (' .. low / out.thrust .. ')')
  T.near(rotor.step(theta, 0, 0, 20, rotor.RHO0).thrust, out.thrust, 1, 'no ground effect at 20 m')
  -- Translational lift: flying along, the same collective lifts more.
  T.check(rotor.step(theta, 0, 15, nil, rotor.RHO0).thrust > out.thrust * 1.1, 'translational lift at 15 m/s')
  -- Climbing costs thrust; sinking into its own wake is vortex ring state.
  T.check(rotor.step(theta, 5, 0, nil, rotor.RHO0).thrust < out.thrust, 'climbing at 5 m/s lifts less')
  T.check(rotor.step(theta, -8, 0, nil, rotor.RHO0).vrs, 'sinking at 8 m/s is vortex ring state')
  T.check(not rotor.step(theta, -8, 20, nil, rotor.RHO0).vrs, 'but not when flying along')
  -- Thin air lifts less; a stopped rotor lifts nothing.
  T.check(rotor.density(3000) < rotor.RHO0 * 0.75, 'air at 3000 m is thinner')
  T.eq(rotor.step(theta, 0, 0, nil, rotor.RHO0, 0).thrust, 0, 'a stopped rotor lifts nothing')
end

-- ===== The mixer ==================================================================================================
do
  T.near(deg(mixer.pitchOf(0)), mixer.PITCH_MIN, 1e-9, 'lever down is the least pitch')
  T.near(deg(mixer.pitchOf(1)), mixer.PITCH_MAX, 1e-9, 'lever up is the most')
  T.near(mixer.leverOf(mixer.pitchOf(0.37)), 0.37, 1e-9, 'leverOf undoes pitchOf')
  local f, r = mixer.mix(0.5, 1, 0, 0, 0)
  T.check(r.theta > f.theta, 'cyclic forward moves thrust to the rear rotor (nose down)')
  f, r = mixer.mix(0.5, 0, 1, 0, 0)
  T.check(f.right > 0 and r.right > 0, 'cyclic right tilts both discs right')
  f, r = mixer.mix(0.5, 0, 0, 1, 0)
  T.check(f.right > 0 and r.right < 0, 'pedal right swings the front right and the rear left')
  f, r = mixer.mix(0.5, 0, 0, 0, 40)
  T.check(r.theta > f.theta and f.forward > 0, 'in cruise the rear gets more collective and both discs tip forward')
end

-- ===== The assists ================================================================================================
do
  local s = assists.new()
  local level = { pitch = 0, roll = 0, pitchRate = 0, rollRate = 0, yawRate = 0, climb = 0, onGround = false }
  local cf, cr, pedal, lever = assists.step(s, {}, level, 0.6, 0.02)
  T.near(cf, 0, 1e-9, 'level and still: no cyclic'); T.near(cr, 0, 1e-9, 'no roll')
  T.near(pedal, 0, 1e-9, 'no pedal'); T.near(lever, 0.6, 1e-9, 'and the collective that holds the weight')
  cf = assists.step(s, {}, { pitch = rad(10), roll = 0, pitchRate = 0, rollRate = 0, yawRate = 0, climb = 0 }, 0.6, 0.02)
  T.check(cf > 0, 'nose up with the stick centred: cyclic forward levels it')
  local _, _, _, up = assists.step(assists.new(), { collective = 1 }, level, 0.6, 0.02)
  T.check(up > 0.6, 'collective up asks for more lever to climb')
  T.eq(assists.wantClimb(1), assists.CLIMB, 'full collective is the full climb rate')
  T.eq(assists.wantClimb(-1), -assists.SINK, 'full down is the full sink rate')
  local ground = { pitch = 0, roll = 0, pitchRate = 0, rollRate = 0, yawRate = 0, climb = 0, onGround = true }
  local gf, _, _, gl = assists.step(assists.new(), { forward = 1 }, ground, 0.6, 0.02)
  T.eq(gf, assists.GROUND_CYCLIC, 'on the ground the cyclic is limited'); T.eq(gl, assists.GROUND_LEVER, 'and the lever stays down')
  local off = assists.new(); off.mode = 'off'
  local of, orr, op = assists.step(off, { forward = 0.4, right = -0.3, pedal = 0.2 }, level, 0.6, 0.02)
  T.check(of == 0.4 and orr == -0.3 and op == 0.2, 'assists off: the controls go straight through')
end

-- ===== Flight maths ===============================================================================================
do
  local f, u = V.v(0, -1, 0), V.v(0, 0, 1)          -- nose along minus Y, as BeamNG
  local a = flight.attitude(f, u, V.v(0, 0, 0))
  T.near(a.pitch, 0, 1e-9, 'level'); T.near(a.roll, 0, 1e-9, 'wings level')
  local nose = V.unit(V.v(0, -1, 0.2))
  T.check(flight.attitude(nose, V.unit(V.cross(V.cross(nose, u), nose)), V.v(0, 0, 0)).pitch > 0, 'nose up is positive pitch')
  T.check(flight.attitude(f, u, V.v(0, 0, -1)).yawRate > 0, 'turning clockwise seen from above is yaw right')
  -- The disc: tilt forward pushes forward, the thrust tips back from the oncoming air.
  local n = flight.hubAir(V.v(0, 0, 0), V.v(0, 0, 0), V.v(0, 0, 0), f, u, rad(5), 0)
  T.check(n.y < 0, 'a disc tilted forward pushes forward')
  local _, vc, side = flight.hubAir(V.v(0, -10, 2), V.v(0, 0, 0), V.v(0, 0, 0), f, u, 0, 0)
  T.near(vc, 2, 1e-9, 'climbing at 2 m/s'); T.near(side, 10, 1e-9, 'at 10 m/s along')
  T.check(flight.drag(V.v(0, -50, 0), f, u, 1.225).y > 0, 'the air slows it')
end

-- ===== The jbeam's masses =========================================================================================
local function readJbeam()
  local file = assert(io.open(dir .. '/../mod/earth_freight/vehicles/ef_packhorse/ef_packhorse.jbeam'))
  local data = json.decode(file:read('*a')); file:close()
  local part = data.ef_packhorse
  local nodes, weight = {}, 0
  for _, row in ipairs(part.nodes) do
    if row.nodeWeight then weight = row.nodeWeight end
    if type(row[1]) == 'string' and row[1] ~= 'id' then
      nodes[#nodes + 1] = { id = row[1], local_ = V.v(row[2], row[3], row[4]), mass = weight }
    end
  end
  -- The game makes the wheels' own nodes, so they stand in for them here: their weight on the axles, and where the tyres touch.
  local w = part.pressureWheels[2]
  for i = 3, #part.pressureWheels do
    for _, end_ in ipairs({ 4, 5 }) do
      for _, n in ipairs(nodes) do
        if n.id == part.pressureWheels[i][end_] then
          nodes[#nodes + 1] = { local_ = V.v(n.local_.x, n.local_.y, n.local_.z - w.radius), mass = w.numRays * (w.hubNodeWeight + w.nodeWeight) }
          break
        end
      end
    end
  end
  return part, nodes
end
local part, NODES = readJbeam()
do
  local points = {}
  for i, n in ipairs(NODES) do points[i] = { pos = n.local_, mass = n.mass } end
  local total, mid = flight.massProperties(points)
  T.near(total, 9500, 1, 'the empty helicopter weighs 9.5 t')
  T.near(mid.x, 0, 0.01, 'centred side to side')
  T.check(mid.y > -4.3 + 4 and mid.y < 7.2 - 4, 'centre of mass between the rotors (' .. mid.y .. ')')
  local names = {}
  for _, n in ipairs(NODES) do if n.id then names[n.id] = true end end
  -- Every body node must be held along, across and up: one held only by beams in a single plane is loose, and the skin
  -- it carries wobbles like jelly. The determinant of the summed beam directions is 0 for a loose one.
  do
    local at, hold, on, frame = {}, {}, nil, {}
    for i = 2, #part.nodes do
      local r = part.nodes[i]
      if r[1] then at[r[1]] = r; if on == 'efp_frame' then frame[r[1]] = true end elseif r.group then on = r.group end
    end
    for i = 2, #part.beams do
      local r = part.beams[i]
      local a, b = at[r[1]], at[r[2]]
      if a and b then
        local x, y, z = b[2] - a[2], b[3] - a[3], b[4] - a[4]
        local l = math.sqrt(x * x + y * y + z * z); x, y, z = x / l, y / l, z / l
        for _, n in ipairs({ r[1], r[2] }) do
          local h = hold[n] or { 0, 0, 0, 0, 0, 0 }; hold[n] = h
          h[1], h[2], h[3], h[4], h[5], h[6] = h[1] + x * x, h[2] + y * y, h[3] + z * z, h[4] + x * y, h[5] + x * z, h[6] + y * z
        end
      end
    end
    for n in pairs(frame) do
      local h = hold[n]
      local det = h[1] * (h[2] * h[3] - h[6] ^ 2) - h[4] * (h[4] * h[3] - h[6] * h[5]) + h[5] * (h[4] * h[6] - h[2] * h[5])
      T.check(det > 0.05, n .. ' is held in every direction (' .. det .. ')')
    end
  end
  T.check(names.hubf and names.hubr, 'the jbeam has both hub nodes the flight script looks for')
  for _, ref in ipairs(part.refNodes[2]) do T.check(names[ref], 'refNode ' .. ref .. ' exists') end
  -- Every mesh the jbeam shows is in the model, and every material in the model is in the game's list.
  local function readAll(name) local f = assert(io.open(dir .. '/../mod/earth_freight/vehicles/ef_packhorse/' .. name)); local s = f:read('*a'); f:close(); return s end
  local dae, materials = readAll('ef_packhorse.dae'), json.decode(readAll('main.materials.json'))
  for i = 2, #part.flexbodies do
    T.check(dae:find('<node id="' .. part.flexbodies[i][1] .. '"', 1, true) ~= nil, part.flexbodies[i][1] .. ' is in the model')
  end
  -- The body's meshes follow every node of their group, so nothing that swings may be in it, or opening it stretches them.
  local group, groupOf = '', {}
  for _, n in ipairs(part.nodes) do
    if n.group then group = n.group elseif type(n[2]) == 'number' then groupOf[n[1]] = group end
  end
  local held = {}
  for i = 2, #part.flexbodies do for _, g in ipairs(part.flexbodies[i][2]) do held[g] = true end end
  local swinging = 0
  for id, g in pairs(groupOf) do
    if id:find('^dlp') or id:find('^drp') or id:find('^rmp') then
      swinging = swinging + 1; T.check(not held[g], id .. ' does not pull on the body')
    end
  end
  T.eq(swinging, 24, 'every swinging node checked'); T.check(held[groupOf.s3fc], 'and the body hangs on the frame')
  -- Each wheel leg has its own nodes, which its wheels follow, a wound-up spring and a stop, and no stiff beam to the body
  -- that would hold it still: its arms are level, so it can only slide up and down.
  local at, spring, stop = {}, {}, {}
  for _, n in ipairs(NODES) do if n.id then at[n.id] = n.local_ end end
  local set = {}
  for _, b in ipairs(part.beams) do
    if b[1] == nil then for k, x in pairs(b) do set[k] = x end
    elseif at[b[1]] and at[b[2]] then
      local leg, other = b[1]:match('^g(%a%a)_'), b[2]:match('^g(%a%a)_')
      if leg and not other then
        if set.beamType == '|BOUNDED' then
          spring[leg] = (spring[leg] or 0) + 1
          T.check(set.beamPrecompression > 1 and set.beamDampRebound > set.beamDamp, leg .. ' is wound up and slower to spring back')
        elseif set.beamType == '|SUPPORT' then
          stop[leg] = (stop[leg] or 0) + 1; T.check(set.beamPrecompression < 1, leg .. ' has travel before its stop')
        else
          T.near(at[b[1]].z, at[b[2]].z, 1e-6, b[1] .. '-' .. b[2] .. ' is level')
        end
      end
    end
  end
  for _, leg in ipairs({ 'fl', 'fr', 'rl', 'rr' }) do
    T.eq(spring[leg], 2, leg .. ' has its springs'); T.eq(stop[leg], 2, leg .. ' has its stops')
    T.eq(groupOf['g' .. leg .. '_ao'], 'efp_axle_' .. leg, leg .. ' is a group of its own')
    T.check(dae:find('<node id="efp_wheels_' .. leg .. '"', 1, true) ~= nil, leg .. ' has wheels')
  end
  -- The wheels: one on each axle, that rolls and brakes; the front two steer on a ram each and the back two are held straight.
  local wheel, rolling = part.pressureWheels[2], {}
  for i = 3, #part.pressureWheels do
    local w = part.pressureWheels[i]
    T.check(at[w[4]] and at[w[5]] and at[w[7]], w[1] .. ' is on real nodes')
    T.near(at[w[4]].z, wheel.radius, 1e-6, w[1] .. ' touches the ground')
    T.check(math.abs(at[w[4]].x) > math.abs(at[w[5]].x), w[1] .. ' starts from its outer end')
    T.eq(w[8], at[w[4]].x < 0 and 1 or -1, w[1] .. ' rolls the way the game\'s own do'); rolling[w[2]], rolling[w[3]] = true, true
  end
  T.eq(#part.pressureWheels, 6, 'four wheels'); T.check(wheel.brakeTorque > 0 and wheel.parkingTorque > 0, 'with brakes')
  for i = 2, #part.flexbodies do
    local mesh, groups = part.flexbodies[i][1], part.flexbodies[i][2]
    if mesh:find('^efp_rim_') or mesh:find('^efp_tyre_') then for _, g in ipairs(groups) do T.check(rolling[g], mesh .. ' rolls') end end
  end
  T.eq(#part.hydros, 4, 'two steering rams')
  for i = 3, 4 do
    local ram, o = part.hydros[i], part.hydros[2]
    local a, f = at[ram[1]], at[ram[2]]
    local mid = V.v((a.x > 0 and 1 or -1) * 1.3, a.y, a.z)
    local function length(steer)       -- the axle turned to the right by steer degrees (clockwise from above)
      local t, x, y = rad(-steer), a.x - mid.x, a.y - mid.y
      return V.len(V.sub(V.v(mid.x + x * math.cos(t) - y * math.sin(t), mid.y + x * math.sin(t) + y * math.cos(t), a.z), f))
    end
    for _, way in ipairs({ 1, -1 }) do
      local put = way * ram[3].inputFactor
      T.near(length(way * ground.STEER_DEG) / length(0), put > 0 and o.outLimit or o.inLimit, 1e-3, ram[1] .. ' steers ' .. way)
    end
    T.eq(o.inputSource, 'efh_steer', 'by the pedals')
  end
  -- The fuel tank: the game's own kind, burning diesel, its weight on real nodes near the middle.
  T.eq(part.energyStorage[2][2], 'mainTank', 'a fuel tank'); T.eq(part.mainTank.energyType, 'diesel', 'of diesel, which the pumps sell')
  T.eq(part.mainTank.fuelCapacity, require('earthFreight/carYard').AIRCRAFT[1].tank, 'as big as the yard says')
  local wet = 0
  for _, n in ipairs(part.nodes) do if type(n[5]) == 'table' and n[5].engineGroup == 'fuel' then wet = wet + 1 end end
  T.eq(wet, 4, 'on four nodes')
  -- The detail that goes with distance is all in the model, and none of it is the outside skin.
  local detail, shown = require('earthFreight/packhorseDetail'), {}
  for i = 2, #part.flexbodies do shown[part.flexbodies[i][1]] = true end
  for i = 2, #part.props do shown[part.props[i][2]] = true end
  local inside, hides = 0, {}
  for _, list in ipairs({ detail.INSIDE, detail.FINE }) do
    for _, mesh in ipairs(detail.meshes(list)) do T.check(shown[mesh], mesh .. ' is a real mesh'); hides[mesh] = true end
  end
  for mesh in pairs(shown) do if mesh:find('^efp_needle_') then T.check(hides[mesh], mesh .. ' goes too') end end
  -- Every needle and every warning light follows something the dash really works out.
  local real = { aspd = 1, rpm = 1, alt = 1, vsi = 1, heading = 1, roll = 1, nose = 1, clock = 1, power_kw = 1, lever = 1, fuel = 1 }
  for name in pairs(gauges.step(gauges.new(), { engines = turbine.new().engines, n = 0 }, 0.1)) do real[name] = 1 end
  for i = 2, #part.props do
    local value, mesh = part.props[i][1], part.props[i][2]
    if mesh:find('^efp_needle_') then T.check(real[value:sub(5)], mesh .. ' shows ' .. value) end
  end
  -- Each pilot's cyclic has a place for each one the controller shows, turned with the roll and swapped in by its own value.
  for _, side in ipairs({ 'l', 'r' }) do
    for k = 0, 8 do
      local found
      for i = 2, #part.props do if part.props[i][2] == 'efp_cyclic_' .. side .. k then found = part.props[i] end end
      T.check(found and found[1] == 'efh_cyc_r' and dae:find('<node id="efp_cyclic_' .. side .. k .. '"', 1, true), side .. ' cyclic place ' .. k)
      T.check(part.glowMap['efp_cyclic' .. k .. '_dark'].simpleFunction['efh_cyclic_' .. k], 'and is shown by efh_cyclic_' .. k)
    end
  end
  local lights, looks = 0, json.decode(readAll('main.materials.json'))
  for name, glow in pairs(part.glowMap) do
    T.check(looks[name] and looks[glow.on], name .. ' is a real material, and so is its lit one')
    if name:find('^efp_warning_') then
      lights = lights + 1
      T.check(real[next(glow.simpleFunction):sub(5)], name .. ' is lit by something'); T.eq(looks[name].Stages[1].diffuseColor[4], 0, 'and unseen when dark')
    end
  end
  T.eq(lights, 11, 'every warning light but SLING, as there is no hook')
  T.check(not hides.efp_body and not hides.efp_cab and not hides.efp_tyre_fl, 'the outside stays')
  -- The cockpit camera is the game's own driver camera, held by real nodes.
  local cam = part.camerasInternal[#part.camerasInternal]
  T.eq(part.camerasInternal[1][1], 'type', 'cameras say their type'); T.eq(cam[1], 'driver', 'the pilot has a driver camera')
  T.eq(cam[12].isInside, true, 'inside the cockpit')
  for i = 6, 11 do T.check(at[cam[i]], 'the camera hangs on ' .. tostring(cam[i])) end
  -- The hold: each slot takes its own XL box, which the career counts as one, and the freight version has all three.
  local cargo = require('earthFreight/cargo')
  local boxes, freight = json.decode(readAll('ef_packhorse_cargo.jbeam')), json.decode(readAll('freight.pc'))
  T.eq(#part.slots, 4, 'three slots in the hold')
  local lastEnd = -math.huge
  for i = 2, #part.slots do
    local slot = part.slots[i][1]
    local box = boxes[freight.parts[slot]]
    T.check(box and box.slotType == slot, slot .. ' takes its box'); T.eq(part.slots[i][2], '', 'and starts empty')
    -- The box is the game's own mesh, as on a truck, so it is not in our model; only its straps are.
    T.eq(box.flexbodies[2][1], 'cargo_load_box_xl', slot .. " is drawn with the game's box")
    T.check(dae:find('<node id="' .. box.flexbodies[3][1] .. '"', 1, true) ~= nil, slot .. "'s straps are in the model")
    local low, high, sum = math.huge, -math.huge, 0
    for _, n in ipairs(box.nodes) do if type(n[2]) == 'number' then low, high, sum = math.min(low, n[3]), math.max(high, n[3]), sum + n[3] end end
    T.near(box.flexbodies[2][4].pos.y, sum / 8, 0.001, slot .. "'s box is drawn where its nodes are")
    T.near(high - low, 1.18, 0.001, slot .. "'s nodes are the size of the game's box")
    T.check(low >= lastEnd, slot .. ' is clear of the box in front'); lastEnd = high
    local own = {}
    for _, n in ipairs(box.nodes) do if type(n[2]) == 'number' then own[n[1]] = true; T.check(not at[n[1]], n[1] .. ' is a new node') end end
    for _, b in ipairs(box.beams) do if b[1] and b[1] ~= 'id1:' then T.check(own[b[1]] and (own[b[2]] or at[b[2]]), b[1] .. '-' .. b[2] .. ' joins real nodes') end end
  end
  local space = cargo.capacity({ parts = freight.parts })
  T.eq(space.slots, 384, 'three XL boxes'); T.eq(space.kg, 7500, 'carrying 7.5 t'); T.eq(space.boot, false, 'not a boot')
  local fixed = {}
  for i = 2, #part.flexbodies do fixed[part.flexbodies[i][1]] = true end
  for i = 2, #part.props do
    local p = part.props[i]
    T.check(dae:find('<node id="' .. p[2] .. '"', 1, true) ~= nil, p[2] .. ' is in the model')
    T.check(not fixed[p[2]], p[2] .. ' is not also fixed to the frame')
    T.check(names[p[3]] and names[p[4]] and names[p[5]], p[2] .. ' hangs on real nodes')
  end
  -- Every latch is on real nodes and does something.
  local events, linked = {}, {}
  for i = 2, #part.events do events[part.events[i][1]] = part.events[i][4].onDown end
  for i = 2, #part.triggerEventLinks do linked[part.triggerEventLinks[i][1]] = events[part.triggerEventLinks[i][3]] end
  T.eq(#part.triggers, 12, 'eight latches and three cockpit controls')
  for i = 2, #part.triggers do
    local t = part.triggers[i]
    T.check(names[t[3]] and names[t[4]] and names[t[5]], t[1] .. ' is on real nodes')
    local control = ({engines='toggleEngines', assists='toggleAssists', systems='showStatus'})[t[1]]
    T.check(linked[t[1]] and linked[t[1]]:find(control and ('c%.' .. control .. '%(%)') or "toggle%('%w+'%)"), t[1] .. ' does its job')
  end
  for name in dae:gmatch('<material id="[^"]*" name="([^"]*)"') do T.check(materials[name] ~= nil, 'material ' .. name .. ' is listed') end
  -- Every picture a material wears is there, and named so the game knows what it is for.
  for name, m in pairs(materials) do
    for _, key in ipairs({ 'baseColorMap', 'normalMap', 'roughnessMap' }) do
      local path = m.Stages[1][key]
      if path then
        local f = io.open(dir .. '/../mod/earth_freight' .. path, 'rb')
        T.check(f, name .. ' has its picture ' .. path); if f then f:close() end
        T.check(path:find(({ baseColorMap = '.color.png', normalMap = '.normal.png', roughnessMap = '.data.png' })[key], 1, true), path .. ' is named for ' .. key)
      end
    end
  end
  local beamed = 0
  for _, b in ipairs(part.beams) do
    if type(b[1]) == 'string' and b[1] ~= 'id1:' then
      T.check(names[b[1]] and names[b[2]], 'beam ' .. b[1] .. '-' .. b[2] .. ' joins real nodes'); beamed = beamed + 1
    end
  end
  T.check(beamed > 100, 'the frame is braced')
end

-- ===== A small flight simulator ===================================================================================
-- A rigid body made of the jbeam's nodes, pushed by flight.update and the game's gravity, with flat ground at z = 0.
local function newSim(height, scale)
  local points, total, com = {}, 0, V.v(0, 0, 0)
  for _, n in ipairs(NODES) do total = total + n.mass * (scale or 1); com = V.add(com, V.mul(n.local_, n.mass * (scale or 1))) end
  com = V.mul(com, 1 / total)
  local lowest = math.huge
  for _, n in ipairs(NODES) do lowest = math.min(lowest, n.local_.z) end
  local sim = { P = V.v(0, 0, com.z - lowest + height), vel = V.v(0, 0, 0), w = V.v(0, 0, 0), f = V.v(0, -1, 0),
                u = V.v(0, 0, 1), com = com, scale = scale or 1, restZ = com.z - lowest, t = 0 }
  sim.state = flight.new(rotor, mixer, assists, turbine, ground)
  return sim
end

-- A node's offset from the centre of mass, in the world.
local function offset(sim, l)
  local d = V.sub(l, sim.com)
  local r = V.cross(sim.f, sim.u)
  return V.add(V.add(V.mul(sim.f, -d.y), V.mul(sim.u, d.z)), V.mul(r, -d.x))
end

local function frame(sim, input, dt)
  local points, at, belly = {}, {}, math.huge
  for i, n in ipairs(NODES) do
    at[i] = offset(sim, n.local_)
    points[i] = { pos = at[i], mass = n.mass * sim.scale }
    belly = math.min(belly, sim.P.z + at[i].z)
    if n.id == 'hubf' then sim.hubf = at[i] elseif n.id == 'hubr' then sim.hubr = at[i] end
  end
  local total, mid, I = flight.massProperties(points)
  local body = { vel = sim.vel, w = sim.w, f = sim.f, u = sim.u, mid = mid, total = total, I = I, z = sim.P.z,
                 hubs = { front = sim.hubf, rear = sim.hubr },
                 heights = { front = sim.P.z + sim.hubf.z, rear = sim.P.z + sim.hubr.z }, belly = belly }
  local F, Tq, readings = flight.update(sim.state, input, body, dt)
  local acc = V.add(V.mul(F, 1 / total), V.v(0, 0, -G))
  local alpha = flight.solve3(I, V.sub(Tq, V.cross(sim.w, flight.imul(I, sim.w)))) or V.v(0, 0, 0)
  sim.vel = V.add(sim.vel, V.mul(acc, dt))
  sim.w = V.add(sim.w, V.mul(alpha, dt))
  sim.P = V.add(sim.P, V.mul(sim.vel, dt))
  sim.f = V.unit(V.add(sim.f, V.mul(V.cross(sim.w, sim.f), dt)))
  sim.u = V.add(sim.u, V.mul(V.cross(sim.w, sim.u), dt))
  sim.u = V.unit(V.sub(sim.u, V.mul(sim.f, V.dot(sim.f, sim.u))))
  -- The ground: it sits on its wheels, level, and does not slide.
  if sim.P.z < sim.restZ then
    sim.P.z, sim.vel = sim.restZ, V.v(0, 0, math.max(0, sim.vel.z))
    sim.w, sim.f, sim.u = V.v(0, 0, 0), V.unit(V.v(sim.f.x, sim.f.y, 0)), V.v(0, 0, 1)
  end
  sim.t = sim.t + dt
  return readings
end

local function fly(sim, input, seconds)
  local dt, readings = 1 / 60, nil
  for _ = 1, math.floor(seconds * 60 + 0.5) do readings = frame(sim, input, dt) end
  return readings
end

local function attitude(sim) return flight.attitude(sim.f, sim.u, sim.w) end

-- Hovering hands off, high up, rotors at speed: it stays put and level.
do
  local sim = newSim(60)
  turbine.runUp(sim.state.engines)
  local z0 = sim.P.z
  local r = fly(sim, {}, 20)
  local a = attitude(sim)
  T.check(math.abs(sim.P.z - z0) < 1.5, 'hands off it holds its height (' .. sim.P.z - z0 .. ' m)')
  T.check(math.abs(deg(a.pitch)) < 3 and math.abs(deg(a.roll)) < 3, 'and stays level (' .. deg(a.pitch) .. ', ' .. deg(a.roll) .. ')')
  T.check(V.len(V.v(sim.vel.x, sim.vel.y, 0)) < 1, 'and does not drift (' .. V.len(sim.vel) .. ' m/s)')
  T.check(r.lever > 0.2 and r.lever < 0.9, 'with the collective part way up (' .. r.lever .. ')')
  T.check(r.power / 1e6 < 4.6, 'within the two engines (' .. r.power / 1e6 .. ' MW)')

  -- Stick forward: it leans forward and flies along, keeping its height near enough.
  fly(sim, { forward = 1 }, 15)
  local forwardSpeed = V.dot(sim.vel, V.unit(V.v(sim.f.x, sim.f.y, 0)))
  T.check(forwardSpeed > 15, 'full forward stick flies it forward (' .. forwardSpeed .. ' m/s)')
  T.check(deg(attitude(sim).pitch) < -10, 'nose down (' .. deg(attitude(sim).pitch) .. ')')
  T.check(math.abs(sim.P.z - z0) < 15, 'without falling out of the sky (' .. sim.P.z - z0 .. ' m)')
  -- Let go: it levels off and slows.
  fly(sim, { forward = -0.5 }, 10)
  fly(sim, {}, 15)
  T.check(math.abs(deg(attitude(sim).pitch)) < 5, 'let go and it levels (' .. deg(attitude(sim).pitch) .. ')')
end

-- Collective up climbs, down sinks, at about the rates the assists ask for.
do
  local sim = newSim(60); turbine.runUp(sim.state.engines)
  fly(sim, {}, 3)
  fly(sim, { collective = 1 }, 8)
  T.check(sim.vel.z > assists.CLIMB * 0.6, 'full collective climbs (' .. sim.vel.z .. ' m/s)')
  fly(sim, { collective = -0.5 }, 8)
  T.check(sim.vel.z < -1.5, 'half down sinks (' .. sim.vel.z .. ' m/s)')
end

-- Pedal right turns the nose right on the spot, holding height.
do
  local sim = newSim(60); turbine.runUp(sim.state.engines)
  local z0 = sim.P.z
  fly(sim, { pedal = 1 }, 6)
  local rate = deg(attitude(sim).yawRate)
  T.check(rate > 12, 'full right pedal turns right (' .. rate .. ' deg/s)')
  T.check(math.abs(sim.P.z - z0) < 3, 'holding height (' .. sim.P.z - z0 .. ' m)')
  fly(sim, {}, 6)
  T.check(math.abs(deg(attitude(sim).yawRate)) < 3, 'let go and it stops turning')
end

-- Fully loaded to 18 t it still hovers.
do
  local sim = newSim(60, 18000 / 9500); turbine.runUp(sim.state.engines)
  local z0 = sim.P.z
  local r = fly(sim, {}, 15)
  T.check(math.abs(sim.P.z - z0) < 2, 'at 18 t it holds its height (' .. sim.P.z - z0 .. ' m)')
  T.check(r.lever < 1, 'with collective to spare (' .. r.lever .. ')')
end

-- Taking off: it sits while the rotors spin up, then lifts when the collective goes up.
do
  local sim = newSim(0)
  local z0 = sim.P.z
  local r = fly(sim, {}, 16)
  T.eq(r.spool, 0, 'the engines are off until started')
  fly(sim, { collective = 1 }, 2); T.eq(sim.state.pilot.lever <= assists.GROUND_LEVER, true, 'and the lever stays down')
  sim.state.engines.on = true
  r = fly(sim, { collective = 1 }, 10); T.check(r.spool > 0 and r.spool < 0.5, 'the rotors start to turn'); T.check(sim.P.z - z0 < 0.05, 'and cannot lift it yet')
  r = fly(sim, {}, 11)
  T.near(r.spool, 1, 0.01, 'at full speed in about 20 seconds'); T.near(r.rpm, 240, 2, 'at 240 rpm')
  T.check(sim.P.z - z0 < 0.05, 'and it sits on the ground until asked')
  fly(sim, { collective = 1 }, 6)
  T.check(sim.P.z - z0 > 10, 'collective up lifts it off (' .. sim.P.z - z0 .. ' m)')
  fly(sim, {}, 10)
  T.check(math.abs(sim.vel.z) < 1, 'let go and it holds a hover (' .. sim.vel.z .. ' m/s)')
end

-- The governor holds the rotors through a hard pull, fuel is burnt by the work done, and too much weight is too much.
do
  for _, kg in ipairs({ 9500, 18000 }) do
    local sim = newSim(60, kg / 9500); turbine.runUp(sim.state.engines); fly(sim, {}, 6)
    local low = 2
    for _ = 1, 8 * 60 do low = math.min(low, frame(sim, { collective = 1 }, 1 / 60).spool) end
    T.check(low > 0.9, kg .. ' kg: a hard pull keeps the rotors turning (' .. low .. ')')
    T.check(sim.vel.z > 4, 'and climbs (' .. sim.vel.z .. ' m/s)')
  end
  local sim = newSim(60, 18000 / 9500); turbine.runUp(sim.state.engines)
  local r = fly(sim, {}, 8)
  T.near(r.engines.flow * 3600, 1130, 120, 'a hover at 18 t burns about 1.1 t of fuel an hour'); T.eq(r.engines.lit, 2, 'on both engines')
  -- Out of fuel: the engines stop. Flying along, the air keeps the rotors turning and it comes down hard, not like a stone.
  sim = newSim(120); turbine.runUp(sim.state.engines); fly(sim, { forward = 0.6 }, 12)
  local touch
  for _ = 1, 40 * 60 do
    local v, high = sim.vel.z, sim.P.z - sim.restZ
    r = frame(sim, { forward = high < 16 and -0.5 or 0.6, fuelled = false }, 1 / 60)
    if sim.P.z <= sim.restZ + 0.01 then touch = v; break end
  end
  T.eq(r.engines.lit, 0, 'an empty tank stops the engines'); T.check(touch and touch > -12, 'and it glides down (' .. tostring(touch) .. ' m/s)')
  r = fly(sim, { fuelled = false }, 60); T.eq(r.spool, 0, 'then the rotors stop')
end

-- On its wheels: the stick taxis it, letting go brakes and parks it, and the pedals steer.
do
  local on = { onGround = true, ready = true, assisted = true, speed = 0 }
  local function at(input, speed, change)
    local s = {}
    for k, x in pairs(on) do s[k] = x end
    for k, x in pairs(change or {}) do s[k] = x end
    s.speed = speed
    return ground.controls(input, s)
  end
  T.eq(at({}, 0).park, true, 'stopped, it is parked'); T.eq(at({}, 5).brake, ground.LET_GO_BRAKE, 'let go, it brakes')
  T.eq(at({ forward = 1 }, 0).taxi, 1, 'forward taxis'); T.eq(at({ forward = 1 }, 0).park, false, 'with the brakes off')
  T.eq(at({ forward = 1 }, 9).taxi, 0, 'up to its taxi speed'); T.eq(at({ forward = -1 }, 5).brake, 1, 'back brakes')
  T.eq(at({ forward = -1 }, 0).taxi, -1, 'then backs up'); T.eq(at({ pedal = 1 }, 0).steer, 1, 'the pedals steer')
  T.check(at({ pedal = 1 }, 20).steer < 0.2, 'gently at speed'); T.eq(at({ brake = 1 }, 5).brake, 1, 'the brake key brakes')
  T.eq(at({ forward = 1 }, 0, { ready = false }).park, true, 'parked with the engines off')
  T.eq(at({ forward = 1 }, 0, { ready = false }).taxi, 0, 'and going nowhere')
  T.eq(at({}, 5, { assisted = false }).brake, 0, 'assists off: only the key brakes')
  local air = at({ pedal = 1 }, 5, { onGround = false }); T.eq(air.steer, 0, 'in the air the wheels are straight'); T.eq(air.park, false, 'and free')
  T.near(ground.steer(0, 1, 0.1), 0.1 * ground.STEER_RATE, 1e-9, 'the wheels turn over a moment')
  -- The rotors pull it along without lifting it.
  local sim = newSim(0); turbine.runUp(sim.state.engines); fly(sim, {}, 1)
  local total = 0
  for _, n in ipairs(NODES) do total = total + n.mass end
  local r, pull = nil, 0
  local real = flight.update
  flight.update = function(...) local F, Tq, x = real(...); pull = F; return F, Tq, x end
  r = fly(sim, { forward = 1 }, 1)
  T.check(-pull.y / total > 0.3, 'it pulls forward (' .. -pull.y / total .. ' m/s2)'); T.check(pull.z < total * G * 0.8, 'with the weight still on its wheels')
  fly(sim, { forward = -1 }, 1); T.check(pull.y / total > 0.3, 'and back'); flight.update = real
end

-- ===== The engine gauges and warning lights =========================================================================
do
  local e, g = turbine.new(), gauges.new()
  local out, most
  local function run(seconds, more)
    most = { egt = 0, volts = 99 }
    for _ = 1, seconds * 60 do
      local r = turbine.step(e, 1, not (more and more.dry), 1 / 60)
      local now = { on = e.on, n = e.n, engines = e.engines, health = e.health, fuelled = not (more and more.dry), starting = r.starting, fuel = 0.5 }
      for k, x in pairs(more or {}) do now[k] = x end
      out = gauges.step(g, now, 1 / 60)
      most.egt, most.volts = math.max(most.egt, out.egt1), math.min(most.volts, out.volts)
    end
  end
  local function red() return out.w_fire1 + out.w_fire2 + out.w_rpm + out.w_oil + out.w_fuel + out.w_hyd + out.w_ramp + out.w_doors end
  run(2); T.eq(out.oil_p1, 0, 'parked: no oil pressure'); T.eq(out.egt1, 15, 'cold'); T.eq(red(), 0, 'and no warnings'); T.eq(out.w_batt, 1, 'the battery is up')
  e.on = true; run(2)
  T.check(out.w_oil == 1 and out.w_hyd == 1 and out.w_rpm == 1, 'starting: oil, hydraulics and rotor speed are low')
  T.check(out.volts < 22 and out.w_batt == 0, 'the starter pulls the battery down'); T.eq(out.w_gen1, 0, 'no generator yet')
  T.check(out.ng1 > out.ng2, 'the left engine goes first')
  run(28); T.check(most.egt > 550 and most.egt < 750, 'the exhaust is hottest while it lights (' .. most.egt .. ')'); T.eq(red(), 0, 'running: every warning is out')
  T.check(out.w_gen1 == 1 and out.w_gen2 == 1 and out.volts == 28, 'both generators are up')
  T.check(out.oil_p1 >= 4 and out.oil_p1 <= 8 and out.hyd == 205 and out.egt1 < 500, 'and the needles are in the green')
  local idle = out.egt1; e.load = 3.3e6
  for _ = 1, 300 do run(1 / 60); e.load = 3.3e6 end
  T.check(out.egt1 > idle + 100 and out.egt1 < 750, 'lifting 18 t makes them hotter, still in the green (' .. out.egt1 .. ')')
  run(1, { fuel = 0.1, ramp = true }); T.check(out.w_fuel == 1 and out.w_ramp == 1 and out.w_doors == 0, 'low fuel and an open ramp are shown')
  e.health = { 1, 0 }; e.load = 1e6; run(8)
  T.check(out.w_fire2 == 1 and out.w_fire1 == 0 and out.w_gen2 == 0 and out.w_gen1 == 1, 'the right engine wrecked: only its lights change')
  T.check(out.oil_p2 < 2 and out.oil_p1 > 4 and out.w_oil == 1 and out.egt2 < out.egt1, 'and only its needles drop'); T.eq(out.volts, 28, 'one generator is enough')
  e.health = nil; run(20, { dry = true, airborne = true }); T.check(out.w_rpm == 1 and out.w_gen1 == 0, 'an empty tank: the generators go and the rotor slows')
end

-- ===== The game glue (efHeliFlight.lua) in a stand-in for the game's vehicle Lua ====================================
-- It flies the player's own Waler, and never pushes a copy of another player's online.
do
  local mt = {}
  mt.__index = mt
  function vec3(x, y, z) return setmetatable({ x = x, y = y, z = z }, mt) end
  mt.__add = function(a, b) return vec3(a.x + b.x, a.y + b.y, a.z + b.z) end
  mt.__sub = function(a, b) return vec3(a.x - b.x, a.y - b.y, a.z - b.z) end
  mt.__mul = function(a, k) return vec3(a.x * k, a.y * k, a.z * k) end
  function mt:cross(b) local c = V.cross(self, b); return vec3(c.x, c.y, c.z) end
  function mt:length() return math.sqrt(self.x ^ 2 + self.y ^ 2 + self.z ^ 2) end
  function mt:normalized() local c = V.unit(self); return vec3(c.x, c.y, c.z) end
  for _, name in ipairs({ 'rotor', 'mixer', 'assists', 'flight', 'sound', 'turbine', 'ground', 'damage', 'gauges', 'air' }) do
    package.loaded['earthFreightHeli/' .. name] = dofile(heli .. name .. '.lua')
  end
  function newTemporalSmoothing() return {} end
  function log(_, _, m) T.check(false, 'logged: ' .. m) end
  local heard, played, made, plays, heavier, told, words, tank, height, wall, broken, cost, energy, moved, speed
  local function start(seated, remote)
    played = {}
    heard, made, plays, wall, broken, cost, energy, moved, speed = {}, 0, 0, nil, {}, 0, 0, {}, vec3(0, 0, 0)
    beamstate = { brokenBreakGroups = {}, addDamage = function(d) cost = cost + d end,
                  breakBreakGroup = function(g) beamstate.brokenBreakGroups[g] = true; broken[#broken + 1] = g end }
    local lift, pushes = 0, 0
    v = { data = { nodes = {} }, mpVehicleType = remote and 'R' or nil }
    for i, n in ipairs(NODES) do v.data.nodes[i - 1] = { cid = i - 1, name = n.id, pos = n.local_ } end
    told, words, height = {}, {}, nil
    input = { state = {}, event = function(name, x) told[name] = x end }
    electrics, playerInfo = { values = {} }, { anyPlayerSeated = seated }
    gui = { message = function(m) words[#words + 1] = m end }
    tank = { capacity = 3800, remainingVolume = 1900, setRemainingVolume = function(t, x) t.remainingVolume = x end }
    energyStorage = { getStorage = function(name) return name == 'mainTank' and tank or nil end }
    obj = {
      getPosition = function() return vec3(0, 0, 50) end, getVelocity = function() return speed end, getDissipatedEnergy = function() return energy end,
      getDirectionVector = function() return vec3(0, -1, 0) end, getDirectionVectorUp = function() return vec3(0, 0, 1) end,
      getNodeMass = function(_, cid) return NODES[cid + 1].mass * (heavier or 1) end,
      getNodePosition = function(_, cid) local l, m = NODES[cid + 1].local_, moved[NODES[cid + 1].id] or 0; return vec3(l.x, l.y, l.z + m) end,
      castRayStatic = function(_, from, way, max) if way.z == 0 then return wall and wall(from, way, max) or max end return height or max end,
      setVolume = function() end,
      createSFXSource2 = function(_, path, _, _, node)
        made = made + 1
        local name = path:match('^/vehicles/ef_packhorse/sounds/([%w_]+)%.ogg$')
        local f = io.open(dir .. '/../mod/earth_freight' .. path, 'rb')
        T.check(f, 'the sound file is there: ' .. path); if f then f:close() end
        T.check(node, 'played from a hub'); return name
      end,
      setVolumePitchCT = function(_, id, volume, pitch) heard[id] = { volume, pitch } end, playSFX = function(_, id) plays = plays + 1; played[id] = (played[id] or 0) + 1 end,
      applyForceVector = function(_, _, f) lift, pushes = lift + f.z, pushes + 1 end,
    }
    local c = dofile(dir .. '/../mod/earth_freight/vehicles/ef_packhorse/lua/controller/efHeliFlight.lua')
    c.init()
    return c, function() lift, pushes = 0, 0; c.updateGFX(1 / 60); return lift, pushes end
  end
  local c, step = start(true)
  T.check(input.state.efh_collective and input.state.efh_yaw, 'its controls are registered')
  local lift, pushes = step()
  T.eq(heard.starter[1] + heard.turbine[1], 0, 'silent until the engines are switched on')
  T.near(lift, 0, 1, 'the engines are off to begin with'); T.check(words[1]:find('press I'), 'and it says how to start them')
  local mode
  guihooks = { trigger = function(name, told) if name == 'EarthFreightFlightMode' and told.craft == 'Waler' then mode = told.mode end end }
  c.toggleRealistic()
  step()
  T.eq(electrics.values.efh_assists,0,'manual collective with rate damping'); T.eq(mode, 'realistic', 'and the dash is told')
  c.toggleRealistic()
  step(); T.eq(mode, 'assisted', 'as it is of Assisted')
  c.toggleAssists(); step(); T.eq(mode, 'simulation', 'and of Simulation'); c.toggleAssists(); step()
  T.eq(electrics.values.efh_assists,1,'return to Assisted')
  local function read() c.showStatus(); return words[#words] end
  height = 0; step()
  T.check(read():find('engines off, rotors 0 RPM. Fuel 1900 L. Assisted flight. On the ground', 1, true), 'a click on the screen reads it out: ' .. read())
  T.check(not read():find('Check'), 'with nothing wrong while parked')
  electrics.values.efh_w_ramp = 1; T.check(read():find('Check: the ramp is down.', 1, true), 'and what needs checking'); electrics.values.efh_w_ramp = 0
  height = 20; step(); T.check(read():find('Assisted flight. %d+ m above the ground, level. Check: oil pressure'), 'its height in the air, and that the rotors have stopped: ' .. read()); height = nil; step()
  c.toggleRealistic(); T.check(read():find('Realistic flight', 1, true), 'and the flight mode'); c.toggleRealistic()
  local said = #words
  v.mpVehicleType = 'R'; c.showStatus(); c.toggleEngines(); T.eq(#words, said, "another player's copy does neither"); v.mpVehicleType = nil
  local loops = plays
  c.toggleEngines(); step()
  T.check(heard.starter[1] >= 0.5, 'the starter is loud in the very next frame'); T.eq(played.engine_start, 1, 'with a clunk')
  T.eq(plays, loops * 2 + 1, 'the loops are started again')
  local least = 1
  for _ = 1, 15 * 60 do step(); least = math.min(least, heard.starter[1] + heard.turbine[1] + heard.rotor_slow[1] + heard.rotor[1]) end
  T.check(least > 0.25, 'and there is never a silence while they start (' .. least .. ')')
  T.eq(heard.starter[1], 0, 'the starter has let go'); T.eq(played.engine_start, 1, 'one clunk')
  for _ = 1, 10 * 60 do lift, pushes = step() end
  T.eq(pushes, #NODES, 'every node is pushed')
  T.near(lift / 2000 * 60 / (9500 * G), 1, 0.1, 'held still at full rpm, the push over a frame matches the weight')
  T.near(electrics.values.efh_rpm, 240, 0.5, 'at 240 rpm')
  print('hover power kW', electrics.values.efh_power_kw)
  -- The cockpit's stick and pedals follow the pilot's hands and feet, and one cyclic place is seen at a time.
  local function shownPlace()
    local at, count = nil, 0
    for k = 0, 8 do if electrics.values['efh_cyclic_' .. k] == 1 then at, count = k, count + 1 end end
    T.eq(count, 1, 'one cyclic place is seen at a time'); return at
  end
  T.eq(shownPlace(), 4, 'hands off, the cyclic stands in the middle')
  electrics.values.efh_pitch_input, electrics.values.efh_roll_input, electrics.values.efh_yaw_input = 1, -0.5, 0.25; step()
  T.eq(shownPlace(), 8, 'pushed forward, the forward place shows'); T.eq(electrics.values.efh_cyc_r, -0.5, 'and it leans left')
  T.eq(electrics.values.efh_ped, 0.25, 'the pedals follow the feet')
  electrics.values.efh_pitch_input = -1; step(); T.eq(shownPlace(), 0, 'pulled back, the back place shows')
  electrics.values.efh_pitch_input, electrics.values.efh_roll_input, electrics.values.efh_yaw_input = 0, 0, 0; step()
  local before = electrics.values.efh_rotor; step()
  T.near((electrics.values.efh_rotor - before) % 360, 24, 0.1, 'the blades turn 24 degrees a frame at 240 rpm')
  T.eq(electrics.values.efh_blur_f + electrics.values.efh_blur_r, 2, 'the blur discs show')
  T.eq(electrics.values.efh_alt, 50, 'the altimeter'); T.eq(electrics.values.efh_heading, 180, 'facing south')
  T.eq(electrics.values.efh_nose, 0, 'nose level'); T.check(electrics.values.efh_clock >= 0 and electrics.values.efh_clock < 12, 'the clock tells the time')
  T.check(electrics.values.efh_w_gen1 == 1 and electrics.values.efh_w_rpm == 0 and electrics.values.efh_volts == 28, 'the warning lights and gauges follow the engines')
  electrics.values.efh_door_l = 0.5; step(); T.eq(electrics.values.efh_w_doors, 1, 'an open door is shown'); electrics.values.efh_door_l = 0; step(); T.eq(electrics.values.efh_w_doors, 0, 'and a shut one is not')
  T.eq(electrics.values.efh_roll, 0, 'level'); T.eq(electrics.values.efh_aspd, 0, 'and not moving')
  T.eq(made, 6, 'five loops and the clunk, made once')
  T.check(heard.rotor[1] > 0.7 and heard.turbine[1] > 0.3, 'the rotors and engines are heard')
  T.near(heard.rotor[2], 1, 0.01, 'at their natural pitch')
  -- A load on board: the nodes are weighed again within a second, so it is held up too.
  heavier = 1.5; for _ = 1, 3 * 60 do lift = step() end
  T.near(lift / 2000 * 60 / (1.5 * 9500 * G), 1, 0.1, 'a load is carried as well'); heavier = nil
  for _ = 1, 3 * 60 do step() end
  T.check(tank.remainingVolume < 1900 and tank.remainingVolume > 1880, 'fuel is burnt (' .. tank.remainingVolume .. ' L left)')
  T.near(electrics.values.efh_fuel, 0.5, 0.01, 'and the gauge shows it')
  tank.remainingVolume = 300; step(); T.check(words[#words]:find('fuel is low'), 'it warns when fuel is low')
  local said = #words; step(); T.eq(#words, said, 'once'); tank.remainingVolume = 1900; step()
  T.eq(told.parkingbrake, 0, 'flying, the wheels are free')
  c.toggleEngines(); lift = step(); T.check(lift > 0 and words[#words]:find('Press again'), 'in the air one press only asks')
  c.toggleEngines(); for _ = 1, 60 * 60 do lift = step() end
  T.near(lift, 0, 1, 'engines off: no lift')
  T.eq(electrics.values.efh_blur_f + electrics.values.efh_blur_r, 0, 'no blur when stopped'); T.near(heard.rotor[1] + heard.slap[1] + heard.rotor_slow[1], 0, 1e-6, 'and no rotor sound')
  before = electrics.values.efh_rotor; step(); T.eq(electrics.values.efh_rotor, before, 'the blades stand still')
  c.toggleAssists(); lift = step(); T.near(lift, 0, 1, 'still none'); T.eq(electrics.values.efh_assists, 0, 'assists off')
  local n = plays; c.reset(); step(); T.eq(made, 6, 'a reset makes no new sounds')
  T.eq(plays, n + 5, 'but starts them all again'); step(); T.eq(plays, n + 5, 'once')
  c.toggleEngines(); step(); T.eq(plays, n + 11, 'and again when the engines start, with the clunk')
  for _ = 1, 25 * 60 do step() end
  c.reset(); step(); T.near(electrics.values.efh_rpm, 240, 5, 'a reset in flight leaves them running'); T.check(electrics.values.efh_oil_t1 > 40, 'and warm')
  -- On the ground: parked, then braked by the key, and stopped by an empty tank.
  height = 0.05; step(); T.eq(told.parkingbrake, 1, 'on the ground it is parked'); T.eq(electrics.values.parkingbrake, 1, 'both ways')
  c.setBrake(1); step(); T.eq(told.brake, 1, 'the brake key brakes'); c.setBrake(0); step(); T.eq(told.brake, 0, 'and lets go')
  tank.remainingVolume = 0; for _ = 1, 60 do step() end
  T.check(electrics.values.efh_ng < 0.6, 'an empty tank stops the engines')
  c.toggleEngines(); c.toggleEngines(); T.check(words[#words]:find('tank is empty'), 'and they will not start without fuel')
  energyStorage = nil; T.check(pcall(step), 'no tank at all is no trouble')
  c.reset(); step(); T.eq(electrics.values.efh_assists, 1, 'a reset turns them back on')
  c, step = start(true, true); T.eq(select(2, step()), 0, 'another player\'s copy is never pushed')
  T.check(electrics.values.efh_rotor > 0 and made == 5, 'but its blades turn and it is heard')
  electrics.values.efh_starting = 1; step(); T.check(heard.starter[1] >= 0.5 and played.engine_start == 1, 'their starter is heard too'); electrics.values.efh_starting = 0
  electrics.values.efh_rpm = 0; before = electrics.values.efh_rotor; step()
  T.eq(electrics.values.efh_rotor, before, 'and they stop when its own player stops them')
  c, step = start(false); T.eq(select(2, step()), 0, 'nor one the player never sat in')
  T.eq(electrics.values.efh_rotor, 0, 'its blades stand still'); T.eq(told.parkingbrake, 1, 'parked'); T.eq(made, 0, 'and it is silent')
  playerInfo.anyPlayerSeated = true; step(); playerInfo.anyPlayerSeated = false
  T.eq(select(2, step()), #NODES, 'once flown, it stays up when the player looks at another vehicle')

  -- Damage. A tip touching a cliff ahead chips the front rotor; flying on into it takes the blades.
  local function flying()
    c, step = start(true); c.toggleEngines()
    for _ = 1, 25 * 60 do step() end
  end
  local function cliff(metres)       -- a wall this far ahead of the front hub (forward is -y)
    return function(from, way, max)
      if way.y >= -1e-6 then return max end
      return math.min(max, math.max(0, from.y - -4.3 + metres) / -way.y)
    end
  end
  flying(); T.eq(cost, 0, 'nothing breaks in a clean flight'); T.eq(#broken, 0, 'and the blades stay on')
  local whole = step()
  wall = cliff(7.9); for _ = 1, 10 do step() end; wall = nil
  T.eq(electrics.values.efh_lost_f, 0, 'a touch leaves the rotor on'); T.check(cost > 0, 'but it costs')
  T.check(words[#words]:find('front rotor hit something'), 'and says so')
  wall = cliff(4); for _ = 1, 90 do step() end; wall = nil
  T.eq(electrics.values.efh_lost_f, 1, 'a hard strike takes the blades'); T.eq(electrics.values.efh_lost_r, 0, 'only the front ones')
  T.eq(table.concat(broken, ','), 'efp_blades_f', 'the mesh goes, once'); T.eq(electrics.values.efh_blur_f, 0, 'with its blur'); T.eq(electrics.values.efh_blur_r, 1, 'the rear one spins on')
  T.check(step() < whole * 0.85, 'and it no longer holds itself up')
  beamstate.brokenBreakGroups = {}; c.reset(); step(); T.eq(electrics.values.efh_lost_f, 0, 'a reset repairs it')
  for _ = 1, 60 do lift = step() end; T.near(lift / 2000 * 60 / (9500 * G), 1, 0.1, 'and it flies again')
  -- A crash: metal bends and the speed changes at once. Being moved by the game changes only the speed.
  flying(); speed = vec3(0, 40, 0); step(); T.eq(cost, 0, 'being moved breaks nothing'); speed = vec3(0, 0, 0); for _ = 1, 30 do step() end
  T.eq(cost, 0, 'nor does stopping')
  speed = vec3(0, 0, -6); energy = 15000; step()
  T.eq(electrics.values.efh_aspd, 0, "vertical descent does not register as forward speed")
  c.showStatus(); T.check(words[#words]:find('coming down at 6.0 m/s', 1, true), 'the readout says it is coming down: ' .. words[#words])
  T.eq(electrics.values.efh_glass_cab + electrics.values.efh_glass_l + electrics.values.efh_glass_r, 3, 'a 6 m/s crash smashes the glass')
  T.eq(electrics.values.efh_lost_f, 0, 'the rotors stay on')
  for _ = 1, 30 do step() end
  speed = vec3(0, 0, -30); energy = 90000; for _ = 1, 30 do step() end
  T.check(words[#words]:find('both engines have failed'), 'a very hard one stops both engines')
  T.check(electrics.values.efh_ng < 0.8, 'they run down'); c.toggleEngines(); c.toggleEngines(); c.toggleEngines(); T.check(words[#words]:find('wrecked'), 'and will not start again')
  -- A torn-off ramp is left behind: it is not flown along.
  flying(); beamstate.brokenBreakGroups.efp_ramp = true
  T.eq(select(2, step()), #NODES - 12, 'a torn-off ramp is not pushed'); beamstate.brokenBreakGroups = {}; c.reset(); T.eq(select(2, step()), #NODES, 'a reset brings it back')
  -- Another player's copy shows and sounds what arrives.
  c, step = start(true, true); step(); local quiet = plays
  electrics.values.efh_lost_r = 1; step(); T.eq(table.concat(broken, ','), 'efp_blades_r', 'their broken rotor is seen here'); T.eq(plays, quiet + 1, 'and heard')
  electrics.values.efh_glass_l = 1; step(); step(); T.eq(plays, quiet + 2, 'their glass too, once'); T.eq(cost, 0, 'their repair is theirs')
end

-- ===== A joystick's throttle as the collective lever ================================================================
do
  T.eq(assists.throttleStick(0.5), 0, 'the middle holds'); T.eq(assists.throttleStick(0.53), 0, 'and so does close to it')
  T.eq(assists.throttleStick(1), 1, 'full up'); T.eq(assists.throttleStick(0), -1, 'full down')
  local air = { pitch = 0, roll = 0, pitchRate = 0, rollRate = 0, yawRate = 0, climb = 0, onGround = false }
  local function lever(input, mode, from, seconds)
    local s = assists.new(); s.mode, s.lever = mode, from
    local out
    for _ = 1, seconds * 60 do local _, _, _, l = assists.step(s, input, air, 0.5, 1 / 60); out = l end
    return out
  end
  T.near(lever({ throttle = 0.5 }, 'assisted', 0.5, 1), 0.5, 1e-6, 'assists on, middle: holds')
  T.check(lever({ throttle = 1 }, 'assisted', 0.5, 1) > 0.6, 'up: climbs'); T.check(lever({ throttle = 0 }, 'assisted', 0.5, 1) < 0.4, 'down: descends')
  T.near(lever({ throttle = 0.8 }, 'off', 0.1, 1), 0.8, 1e-6, 'assists off: the lever goes where the throttle is')
  T.check(lever({ throttle = 1 }, 'off', 0, 0.1) < 0.25, 'without jumping')
  T.check(lever({ throttle = 0.5, collective = 1 }, 'assisted', 0.5, 1) > 0.6, 'a held key wins')
  T.near(lever({}, 'off', 0.3, 1), 0.3, 1e-9, 'without a throttle nothing changes')
end

-- ===== The doors and the ramp =======================================================================================
do
  local at0 = {}
  for _, n in ipairs(part.nodes) do if type(n[2]) == 'number' then at0[n[1]] = { x = n[2], y = n[3], z = n[4] } end end
  local made, played, motor, lengths
  local function start(remote)
    made, played, motor, lengths = {}, {}, 0, {}
    v = { data = { nodes = { [0] = { cid = 0, name = 'dl_out' }, { cid = 1, name = 'dr_out' }, { cid = 2, name = 'ramp_back' } } },
          mpVehicleType = remote and 'R' or nil }
    -- The jbeam's real nodes and beams, for the solid parts.
    v.data.beams = {}
    local id = {}
    for i, n in ipairs(NODES) do
      id[n.id or i] = i + 10; v.data.nodes[i + 10] = { cid = i + 10, name = n.id, pos = at0[n.id] }
    end
    for i, b in ipairs(part.beams) do
      if type(b[1]) == 'string' and id[b[1]] then v.data.beams[i] = { cid = i, id1 = id[b[1]], id2 = id[b[2]] } end
    end
    electrics = { values = {} }
    obj = {
      createSFXSource2 = function(_, path, _, _, node)
        local f = io.open(dir .. '/../mod/earth_freight' .. path, 'rb')
        T.check(f, 'the sound file is there: ' .. path); if f then f:close() end
        T.check(node, 'it has a place to come from')
        made[#made + 1] = path:match('([%w_]+)%.ogg$'); return #made
      end,
      setBeamLength = function(_, cid, l) lengths[cid] = l end,
      setVolume = function() end, playSFX = function(_, id) played[#played + 1] = made[id] end,
      setVolumePitchCT = function(_, _, volume) motor = volume end,
    }
    local c = dofile(dir .. '/../mod/earth_freight/vehicles/ef_packhorse/lua/controller/efHeliDoors.lua')
    c.init()
    return c, function(seconds) for _ = 1, math.floor(seconds * 60 + 0.5) do c.updateGFX(1 / 60) end end
  end
  local function heard() local s = table.concat(played, ','); played = {}; return s end
  local c, run = start()
  local e = electrics.values
  run(1); T.eq(#made, 0, 'silent while everything is shut'); T.eq(e.efh_ramp, 0, 'shut to begin with')
  c.toggle('l'); run(2)
  T.eq(e.efh_door_l, 1, 'the left door opens'); T.eq(e.efh_door_r, 0, 'only the left one'); T.eq(heard(), 'door_open', 'with its sound, once')
  c.toggle('l'); run(2); T.eq(e.efh_door_l, 0, 'and shuts'); T.eq(heard(), 'door_close', 'with a thunk')
  c.toggle('r'); run(2); c.toggleBoth(); run(2)
  T.eq(e.efh_door_l + e.efh_door_r, 0, 'the key shuts both when one is open')
  c.toggleBoth(); run(2); T.eq(e.efh_door_l + e.efh_door_r, 2, 'and opens both'); heard()
  c.toggle('ramp'); run(4)
  T.near(e.efh_ramp, 0.5, 0.02, 'the ramp is halfway after 4 seconds'); T.check(motor > 0, 'the motor runs')
  c.toggle('ramp'); run(1); T.check(e.efh_ramp < 0.45, 'pressed again halfway, it turns back')
  c.toggle('ramp'); run(8); T.eq(e.efh_ramp, 1, 'down');
  -- The solid parts swing with the meshes: same hinge, axis and angle as the props, and the right beam lengths.
  for i = 2, #part.props do
    local p = part.props[i]
    for _, door in pairs(c.DOORS) do
      if door.value == p[1] and p[2] ~= 'efp_ramp_gears' then T.eq(p[7][door.axis] * p[12], door.degrees, p[2] .. ' and its solid part turn the same way') end
    end
  end
  local function far(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end
  local tip = c.swing(c.DOORS.ramp, at0.rmp31, 1)
  T.check(tip.y > 8.5 and tip.z > 0 and tip.z < 0.2, 'the ramp\'s lip lies on the ground behind (' .. tip.y .. ', ' .. tip.z .. ')')
  T.check(c.swing(c.DOORS.l, at0.dlp01, 1).x > 2.5 and c.swing(c.DOORS.r, at0.drp01, 1).x < -2.5, 'the doors swing outward')
  local checked = 0
  for cid, l in pairs(lengths) do
    local b = part.beams[cid]
    for _, door in pairs(c.DOORS) do
      if b[1]:sub(1, #door.solid) == door.solid then
        T.near(l, far(c.swing(door, at0[b[1]], e[door.value]), at0[b[2]]), 1e-6, 'beam ' .. b[1] .. '-' .. b[2]); checked = checked + 1
      end
    end
  end
  T.eq(checked, 2 * 36 + 96, 'every holding beam is set')
  T.eq(motor, 0, 'the motor stops')
  T.eq(heard(), 'ramp_latch,ramp_motor,ramp_latch', 'locks, motor, then it lands')
  local count = #made; c.reset(); run(1)
  T.eq(e.efh_ramp, 0, 'a reset shuts it')
  for cid, l in pairs(lengths) do T.near(l, far(at0[part.beams[cid][1]], at0[part.beams[cid][2]]), 1e-6, 'and its beams go back') end
  T.eq(#made, count, 'without new sounds')
  -- Torn off: it no longer opens, and its beams are left alone.
  beamstate = { brokenBreakGroups = { efp_door_l = true } }; lengths, played = {}, {}
  c.toggle('l'); run(2); T.eq(e.efh_door_l, 0, 'a torn-off door does not open'); T.eq(heard(), '', 'nor sound')
  c.toggleBoth(); run(2); T.eq(e.efh_door_r, 1, 'the other one does'); c.toggleBoth(); run(2); T.eq(e.efh_door_r, 0, 'and shuts')
  for cid in pairs(lengths) do T.check(part.beams[cid][1]:sub(1, 3) ~= 'dlp', 'its beams are left alone') end
  beamstate = nil; heard()
  -- Another player's: it follows what arrives, and cannot be opened from here.
  c, run = start(true); e = electrics.values
  c.toggle('ramp'); c.toggleBoth(); run(1); T.eq(e.efh_ramp + e.efh_door_l, 0, 'another player\'s doors stay theirs')
  e.efh_door_l = 0.5; run(0.1); e.efh_door_l = 1; run(1)
  T.eq(e.efh_door_l, 1, 'what arrives is left alone'); T.eq(heard(), 'door_open', 'and heard')
end

-- ===== What breaks (damage.lua) ======================================================================================
do
  local H = dofile(heli .. 'damage.lua')
  local at = {}
  for _, n in ipairs(NODES) do if n.id then at[n.id] = { x = n.local_.x, y = n.local_.y, z = n.local_.z } end end
  local function where(name) return at[name] end
  local function new() return H.new(where) end
  local still = { x = 0, y = 0, z = 0 }
  local d = new()
  for part_, list in pairs(H.PARTS) do T.eq(#d.pairs[part_], #list, 'every node of ' .. part_ .. ' is in the jbeam') end
  T.eq(#H.look(d, where, still, 0, 1 / 60), 0, 'whole, nothing happens')
  -- Blades.
  T.eq(H.strike(d, 1, 0.95, 0.05), nil, 'hardly turning, a touch does nothing')
  T.eq(H.strike(d, 1, 0.98, 1), 'hit', 'the tip only chips'); T.eq(H.strike(d, 1, 0.98, 1), nil, 'the same knock counts once')
  T.check(d.rotors[1] > 0.6 and d.rotors[1] < 0.9, 'it lifts less (' .. d.rotors[1] .. ')'); T.eq(d.rotors[2], 1, 'the other is whole')
  for _ = 1, 40 do d.since[1] = 1e3; H.strike(d, 1, 0.98, 1) end
  T.eq(d.rotors[1], H.CHIPPED, 'however many touches, it stays on')
  T.eq(H.strike(d, 2, 0.6, 1), 'hit', 'one knock deep in only chips'); T.eq(d.rotors[2], H.CHIPPED, 'as far as a knock can')
  d.since[2], d.sinceDeep[2] = 5, 5; T.eq(H.strike(d, 2, 0.6, 1), 'hit', 'and so does another later')
  d.since[2], d.sinceDeep[2] = 0.3, 0.3; T.eq(H.strike(d, 2, 0.6, 1), 'hit', 'two in a row'); d.since[2], d.sinceDeep[2] = 0.3, 0.3
  T.eq(H.strike(d, 2, 0.6, 1), 'lost', 'three in a row, the blades go'); T.eq(d.rotors[2], 0, 'all of them'); T.eq(H.strike(d, 2, 0.6, 1), nil, 'only once')
  local most = 0
  for _ = 1, 60 do local a, b = H.shake(d, 1, 1, 25, 1 / 60); most = math.max(most, math.abs(a), math.abs(b)) end
  T.check(most > 1000, 'a chipped rotor shakes'); T.eq(H.shake(d, 2, 1, 25, 1 / 60), 0, 'a lost one has nothing to shake with')
  -- Bending: a crushed left engine weakens, then stops; the other runs on. A hub pushed over throws its blades.
  local function bend(names, by, dd)
    local function now(name)
      local p = at[name]
      for _, n in ipairs(names) do if n == name then return { x = p.x + by, y = p.y, z = p.z - by } end end
      return p
    end
    local out = {}
    for _, n in ipairs(H.look(dd, now, still, 0, 1 / 60)) do out[#out + 1] = n.what .. n.which end
    table.sort(out); return table.concat(out, ',')
  end
  d = new(); T.eq(bend({ 'tfl', 'tbl' }, 0.02, d), '', 'a little give is nothing'); T.eq(d.engines[1], 1, 'the engine is sound')
  T.eq(bend({ 'tfl', 'tbl' }, 0.2, d), '', 'bent more'); T.check(d.engines[1] < 1 and d.engines[1] > H.FAIL, 'it weakens'); T.eq(d.engines[2], 1, 'only that one')
  T.eq(bend({ 'tfl', 'tbl' }, 0.6, d), 'engine1', 'crushed, it stops')
  d = new(); T.eq(bend({ 'hubf' }, 0.8, d), 'rotor1', 'a bent mast loses its rotor')
  d = new(); T.eq(bend({ 'dlp21' }, 0.15, d), 'glassl', 'a bent door cracks its own glass')
  -- One engine at half strength still flies; one dead leaves the rotors turning on the other.
  for _, health in ipairs({ 0.5, 0 }) do
    local sim = newSim(60); turbine.runUp(sim.state.engines); sim.state.harm, sim.state.damage = H, new(); sim.state.damage.engines[1] = health
    local r = fly(sim, {}, 15); T.near(r.rpm, 240, 6, 'left engine at ' .. health .. ': the rotors keep their speed'); T.eq(r.engines.lit, health > 0 and 2 or 1, 'engines running')
    T.near(sim.vel.z, 0, 0.5, 'and it hovers')
  end
  -- A chipped rotor still hovers; a lost one tips it over.
  local sim = newSim(60); turbine.runUp(sim.state.engines); sim.state.harm, sim.state.damage = H, new(); sim.state.damage.rotors[1] = H.CHIPPED
  fly(sim, {}, 15); T.near(sim.vel.z, 0, 1, 'a chipped rotor is flown on'); T.check(sim.f.z > -0.35, 'nearly level (' .. sim.f.z .. ')')
  sim.state.damage.rotors[1] = 0; fly(sim, {}, 1.5); T.check(sim.f.z < -0.3, 'without its front rotor the nose drops (' .. sim.f.z .. ')')
end

-- ===== The sounds =================================================================================================
do
  local S = dofile(dir .. '/../mod/earth_freight/lua/vehicle/earthFreightHeli/sound.lua')
  T.near(S.turn(350, 240, 1 / 60), 14, 1e-9, 'the angle wraps round')
  local last = 0
  for rpm = 0, 240, 5 do
    local l = S.levels(rpm, 1500, 1)
    T.check(l.rotor[1] + l.rotor_slow[1] >= last - 0.12, 'spinning up has no quiet gap at ' .. rpm)
    last = l.rotor[1] + l.rotor_slow[1]
    for name, x in pairs(l) do T.check(x[1] >= 0 and x[1] <= 1 and x[2] >= 0.2 and x[2] <= 2, name .. ' in range') end
  end
  T.eq(S.levels(240, 1000, 1).slap[1], 0, 'no slap flying lightly')
  T.check(S.levels(240, 4000, 1).slap[1] > 0.5, 'slap when working hard')
end


-- ===== The detail that goes with distance ===========================================================================
do
  local D = require('earthFreight/packhorseDetail')
  T.eq(D.level(10, 0), 0, 'close up: everything'); T.eq(D.level(D.NEAR, 0), 1, 'further off: no inside'); T.eq(D.level(D.FAR, 1), 2, 'far: no fine detail')
  T.eq(D.level(D.NEAR * 0.95, 1), 1, 'it does not flicker at the edge'); T.eq(D.level(D.NEAR * 0.8, 1), 0, 'and all comes back')
  local alpha, calls, x, ids = {}, 0, 0, 7
  local function car(jbeam) return { jbeam = jbeam, getID = function() return ids end, getPosition = function() return { x = x, y = 0, z = 0 } end,
    setMeshAlpha = function(_, a, mesh) alpha[mesh] = a; calls = calls + 1 end } end
  local list = { car('ef_packhorse') }
  local d = D.new({ camera = function() return { x = 0, y = 0, z = 0 } end, vehicles = function() return list end })
  d:update(1); T.eq(calls, 0, 'close up the game is left alone')
  x = 120; d:update(1); T.eq(alpha.efp_cockpit, 0, 'the cockpit goes'); T.eq(alpha.efp_body_fine, 1, 'the rivets stay'); T.eq(alpha.efp_needle_rpm_l, 0, 'the needles too')
  local n = calls; d:update(0.3); T.eq(calls, n, 'told once'); d:update(2); T.check(calls > n, 'and again now and then')
  x = 400; d:update(1); T.eq(alpha.efp_body_fine, 0, 'then the rivets'); T.eq(alpha.efp_body, nil, 'never the body')
  x = 5; d:update(1); T.eq(alpha.efp_cockpit, 1, 'close again, all back'); T.eq(alpha.efp_gear_fl, 1, 'legs too')
  list[1], calls, x = car('pickup'), 0, 400; d:update(1); T.eq(calls, 0, 'no other vehicle is touched')
  T.check(pcall(function() D.new():update(1) end), 'without the game\'s calls it does nothing')
end

T.done('test_heli_flight')
