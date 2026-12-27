-- The EF-4 test rocket's flight maths, flown as one rigid body: up to space and back, a still hover, sideways and by hand.
package.path = "mod/earth_freight/lua/vehicle/?.lua;" .. package.path
local flight = require('earthFreightRocket/flight')
local V = flight.vec
local v, add, sub, mul, dot, cross, len, unit = V.v, V.add, V.sub, V.mul, V.dot, V.cross, V.len, V.unit
local checks = 0
local function check(ok, words) checks = checks + 1; assert(ok, words) end

local TOTAL, IX, IZ, GROUND = 30000, 1.6e6, 1.5e5, 30        -- a 24 m rod, near enough; the ground is 30 m above the sea
local DT = 1 / 60

local function rocket()
  return { s = flight.new(), pos = v(0, 0, GROUND), vel = v(0, 0, 0), w = v(0, 0, 0), f = v(0, -1, 0), u = v(0, 0, 1), landed = true, hit = 0, t = 0, top = 0, g = 0 }
end

-- curve: how much the ground curving away under it eases gravity, from 0 (a flat world) to 1 (the real Earth).
local function fly(r, given, seconds, stop, gusts, curve)
  for _ = 1, math.floor(seconds / DT) do
    local stick = { up = given.up or 0, forward = given.forward or 0, right = given.right or 0, yaw = given.yaw or 0, lever = given.lever }
    local s = cross(r.f, r.u)
    -- Inertia in the world's axes: IX about its sides, IZ about its long axis.
    local function at(a, b, d) return (a == b and IX or 0) + (IZ - IX) * d end
    local u = r.u
    local I = { at(1,1,u.x*u.x), at(1,2,u.x*u.y), at(1,3,u.x*u.z), at(2,1,u.x*u.y), at(2,2,u.y*u.y), at(2,3,u.y*u.z), at(3,1,u.x*u.z), at(3,2,u.y*u.z), at(3,3,u.z*u.z) }
    local F, T, now = flight.update(r.s, stick, { vel = r.vel, w = r.w, f = r.f, u = r.u, total = TOTAL, I = I, z = r.pos.z, height = r.pos.z - GROUND, onGround = r.landed }, DT)
    r.now = now
    if gusts then F = add(F, v(6000 * math.sin(r.t * 0.7), 9000 * math.sin(r.t * 0.31), 0)) end
    local a = sub(mul(F, 1 / TOTAL), v(0, 0, flight.gravity(r.pos.z) - (curve or 0) * (r.vel.x ^ 2 + r.vel.y ^ 2) / (flight.R + r.pos.z)))
    r.g = math.max(r.g, len(F) / TOTAL)
    r.vel = add(r.vel, mul(a, DT))
    -- Turning, with the turn about each axis eased apart: along and across its long axis.
    local along = dot(T, u)
    r.w = add(r.w, add(mul(u, along / IZ * DT), mul(sub(T, mul(u, along)), DT / IX)))
    r.pos = add(r.pos, mul(r.vel, DT))
    r.u = unit(add(r.u, mul(cross(r.w, r.u), DT))); r.f = add(r.f, mul(cross(r.w, r.f), DT)); r.f = unit(sub(r.f, mul(r.u, dot(r.f, r.u))))
    r.landed = r.pos.z <= GROUND
    if r.landed then
      if r.vel.z < -0.3 then r.hit = -r.vel.z; r.lean = r.u.z end
      r.pos.z, r.vel, r.w = GROUND, v(0, 0, math.max(0, r.vel.z)), v(0, 0, 0)
    end
    r.t, r.top = r.t + DT, math.max(r.top, r.pos.z)
    check(r.pos.z == r.pos.z and len(r.w) < 3 and len(r.vel) < 9000, 'it stays sane')
    if stop and stop(r) then return r.t end
  end
end
local function height(r) return r.pos.z - GROUND end

-- Engines off, it stands. Engines on, it stands until you climb.
local r = rocket()
fly(r, { up = 1 }, 3); check(height(r) == 0, 'engines off')
r.s.on = true
fly(r, {}, 3); check(height(r) == 0, 'idling')

-- To space and back, touching nothing but climb, then down at the end.
local reached = fly(r, { up = 1 }, 400, function(q) return q.pos.z > 100000 end)
check(reached and reached < 140, 'the edge of space in about two minutes')
local fuel = r.now.fuel
fly(r, {}, 1200, function(q) return q.vel.z < -5 end)
check(r.top > 370000 and r.top < flight.CEILING * 1.003, 'as high as a low satellite')
local bellied, glowed, quickest = false, 0, 0
fly(r, {}, 1500, function(q)
  bellied = bellied or q.now.belly and math.abs(q.u.z) < 0.2
  if q.now.glow > glowed then glowed = q.now.glow end
  quickest = math.max(quickest, len(q.vel))
  return not q.s.returning
end)
check(bellied, 'it falls belly first'); check(glowed >= 1, 'and glows')
fly(r, {}, 30)
print(('trip %.0f s, '):format(r.t))
print(('up %.0f s, top %.0f km, fuel left %.0f%% at 100 km, %.0f%% now, fastest %.0f m/s, most push %.1f g, hover at %.1f m, %.0f m away'):format(
  reached, r.top / 1000, fuel * 100, r.now.fuel * 100, quickest, r.g / 9.81, height(r), math.sqrt(r.pos.x ^ 2 + r.pos.y ^ 2)))
check(math.abs(height(r) - flight.HOVER) < 5 and len(r.vel) < 0.5 and r.u.z > 0.999, 'it stops and waits above the ground')
check(math.sqrt(r.pos.x ^ 2 + r.pos.y ^ 2) < 350, 'near where it left')
check(r.g < 180, 'a hard but real braking: every part of the frame is pushed alike, so it does not strain')
check(r.hit == 0, 'without touching it')
fly(r, { up = -1 }, 60, function(q) return q.landed end)
check(r.landed and r.hit < 1.6 and r.lean > 0.995, 'and sets down softly: ' .. r.hit)
check(r.now.fuel > 0.2, 'with fuel to spare')
fly(r, {}, 3); check(height(r) == 0, 'it stays down')

-- The highest it can go: climb held until the ceiling cuts the engines, and still home by itself.
r = rocket(); r.s.on = true
fly(r, { up = 1 }, 500, function(q) return q.vel.z < -20 end)
print(('held: top %.0f km'):format(r.top / 1000))
check(r.top > 370000 and r.top < flight.CEILING * 1.003, 'the ceiling')
fly(r, {}, 1500, function(q) return not q.s.returning end); fly(r, {}, 30)
check(math.abs(height(r) - flight.HOVER) < 5 and r.hit == 0, 'home from the ceiling')

-- Short hops, let go at any height: it always stops above the ground.
for _, climb in ipairs({ 3, 8, 15, 25, 40, 60 }) do
  r = rocket(); r.s.on = true
  fly(r, { up = 1 }, climb); fly(r, {}, 600, function(q) return q.t > climb + 5 and not q.s.returning and len(q.vel) < 0.5 end); fly(r, {}, 10)
  check(r.hit == 0 and len(r.vel) < 0.5 and height(r) > 20, ('a %d s hop: %.1f m, hit %.1f, %.1f m/s'):format(climb, height(r), r.hit, len(r.vel)))
end

-- Let go low it holds, in wind too; lean and it moves off, let go and it stops.
r = rocket(); r.s.on = true
fly(r, { up = 1 }, 3); fly(r, {}, 25, nil, true)
local z = height(r); fly(r, {}, 20, nil, true)
check(math.abs(height(r) - z) < 1 and len(r.vel) < 3, 'a hover in gusts')
fly(r, { forward = 1 }, 8); check(r.vel.y < -10 and math.abs(r.vel.x) < 2, 'forward')
fly(r, {}, 40); check(len(r.vel) < 0.6, 'and stops')
fly(r, { right = 1 }, 6); check(r.vel.x < -8, 'right of a rocket facing -y is -x')
fly(r, {}, 40)
local front = r.f; fly(r, { yaw = 1 }, 2); check(cross(front, r.f).z < -0.3, 'D turns it right'); fly(r, {}, 20)
fly(r, { up = -1, forward = 0.3 }, 200, function(q) return q.landed end); check(r.hit < 1.6, 'down')

-- By hand: the lever stays put, and the stick turns it and stops turning it.
r = rocket(); r.s.on, r.s.mode = true, 'simulation'
fly(r, { up = 1 }, 1.5); check(r.s.lever > 0.7, 'lever'); fly(r, {}, 4); check(height(r) > 50 and r.now.power > 0.7, 'stays')
fly(r, { forward = 1 }, 1); check(r.u.y < -0.2, 'nose forward'); fly(r, {}, 2); check(len(r.w) < 0.02, 'stops turning')
fly(r, { lever = 0.2 }, 3); check(math.abs(r.now.power - 0.2) < 0.01, 'a throttle axis')
r.s.mode = 'assisted'; fly(r, {}, 300, function(q) return q.t > 60 and len(q.vel) < 0.5 end); check(r.hit == 0 and r.u.z > 0.999, 'Assisted saves it')

-- Full power by hand all the way: the engines still cut in time.
r = rocket(); r.s.on, r.s.mode = true, 'simulation'
fly(r, { lever = 1 }, 900, function(q) return q.t > 60 and q.vel.z < 0 end)
check(r.top > 380000 and r.top < flight.CEILING * 1.003, ('by hand it stops at %.0f km'):format(r.top / 1000))

-- Landing by hand. From 1,500 m up, falling: let go holds the speed, W slows it, and the last metres are soft by themselves.
local function falling(up, speed, lean)
  local q = rocket(); q.s.on, q.s.mode, q.s.power, q.landed = true, 'simulation', 0, false
  q.pos.z, q.vel, q.u, q.f = GROUND + up, v(0, 0, -speed), v(0, math.sin(lean or 0), math.cos(lean or 0)), v(0, -math.cos(lean or 0), math.sin(lean or 0))
  return q
end
r = falling(1500, 60)
fly(r, {}, 8); check(r.now.easy and math.abs(r.vel.z + 60) < 3, ('let go, it holds its speed: %.1f'):format(r.vel.z))
fly(r, { up = 1 }, 2.2); check(r.vel.z > -25 and r.vel.z < -5, ('W slows it: %.1f'):format(r.vel.z))
local slow = r.vel.z; fly(r, {}, 3); check(math.abs(r.vel.z - slow) < 6 and r.vel.z < -5, ('and it stays slower: %.1f, %.1f'):format(slow, r.vel.z))
fly(r, { forward = 1 }, 5); check(r.vel.y < -4, 'the stick still moves it'); fly(r, {}, 25); check(math.abs(r.vel.y) < 1, 'and it stops drifting')
fly(r, {}, 120, function(q) return q.landed end); check(r.landed and r.hit < 2.5 and r.lean > 0.99, ('down softly: %.1f'):format(r.hit))
fly(r, {}, 5); check(height(r) == 0 and r.now.power < 0.02, 'and it stays down')
fly(r, { up = 1 }, 3); check(height(r) > 1, 'until W')
-- With a throttle lever: the middle holds still, and right back comes down.
r = falling(1500, 50); fly(r, { lever = 0.5 }, 12); check(math.abs(r.vel.z) < 1, 'the lever in the middle holds')
fly(r, { lever = 0.4 }, 300, function(q) return q.landed end); check(r.landed and r.hit < 2.5, 'below the middle it lands')
fly(r, { lever = 0.4 }, 5); check(height(r) == 0, 'and does not take off again'); fly(r, { lever = 0 }, 1); fly(r, { lever = 0.6 }, 3); check(height(r) > 1, 'until it has been back')

-- The guide.
check(flight.guide(500, 5, 1) == nil and flight.guide(20000, -900, 1) == nil, 'nothing to say')
check(flight.guide(1000, -20, 1).state == 'good', 'slow enough'); check(flight.guide(300, -90, 1).state == 'soon', 'soon'); check(flight.guide(300, -130, 1).state == 'now', 'now')
check(flight.guide(300, -60, 0).state == 'now' and flight.guide(300, -60, 0).lying, 'lying down it needs longer')

-- The rescue: whatever the pilot does, Assisted takes over in time, and never sooner than it has to.
local function crashing(q, stick, frames)
  local w, at = {}, nil
  local step = DT
  DT = frames and 1 / frames or DT
  fly(q, stick or {}, 900, function(p)
    if p.s.mode ~= 'assisted' and flight.mustSave(w, p.s, { vel = p.vel, w = p.w, f = p.f, u = p.u, total = TOTAL, z = p.pos.z, height = height(p), onGround = p.landed }, DT) then
      p.s.mode, p.s.on, at = 'assisted', true, { up = height(p), speed = -p.vel.z }
      stick = nil
    end
    return at and p.vel.z > -0.5 and height(p) < 200 or p.landed
  end)
  DT = step
  return at
end
for _, case in ipairs({ { 1500, 60, 0 }, { 1900, 230, 0 }, { 1500, 60, 1.57 }, { 3000, 100, 1.57 }, { 3000, 150, 3 }, { 9000, 400, 0 }, { 50000, 1500, 0 }, { 50000, 1900, 3 }, { 300, 40, 0.5 } }) do
  for _, frames in ipairs({ 25, 60, 150 }) do
    r = falling(case[1], case[2], case[3]); r.s.easy = false
    local at = crashing(r, {}, frames)
    local name = ('%d m, %d m/s, leaning %.1f, %d fps'):format(case[1], case[2], case[3], frames)
    check(at, name .. ' is seen'); if frames == 60 then print(name, ('taken over %.0f m up at %.0f m/s, lowest %.1f m, hit %.1f'):format(at.up, at.speed, height(r), r.hit)) end
    check(r.hit < 5, name .. (' is saved: hit at %.1f'):format(r.hit))
  end
end
-- Its engines were off; and a good landing is left alone.
r = falling(2500, 100); r.s.on = false; check(crashing(r) and r.hit < 5 and r.s.on, 'it lights the engines again')
for _, speed in ipairs({ 8, 25, 28 }) do
r = falling(400, speed); local w = {}
fly(r, {}, 200, function(p) check(not flight.mustSave(w, p.s, { vel = p.vel, w = p.w, f = p.f, u = p.u, total = TOTAL, z = p.pos.z, height = height(p), onGround = p.landed }, DT), ('a good landing is the pilot\'s own, %.0f m up at %.1f'):format(height(p), p.vel.z)); return p.landed end)
check(r.landed and r.hit < 2.5, 'landed by hand')
end

-- Upside down in Assisted, it rights itself. An empty tank stops the engines; standing refills it.
r = rocket(); r.s.on, r.pos.z, r.u = true, 9000, v(0, 0.01, -1)
fly(r, {}, 200, function(q) return len(q.vel) < 0.5 and q.t > 20 end); check(r.u.z > 0.99 and r.hit == 0, ('rights itself %.2f %.1f h%.0f t%.0f v%.1f ret %s hold %s'):format(r.u.z,r.hit,height(r),r.t,r.vel.z,tostring(r.s.returning),tostring(r.s.hold)))
r = rocket(); r.s.on, r.s.fuel = true, 0; fly(r, { up = 1 }, 3); check(height(r) == 0, 'empty')
r.s.on = false; fly(r, {}, 21); check(r.s.fuel == 1, 'full again')

-- Boost by hand: half as much push again, and fuel half as fast again. Assisted leaves the pilot's switch alone.
r = rocket(); r.s.on, r.s.mode = true, 'simulation'
fly(r, { lever = 0.5 }, 2); local plain, used = r.vel.z, r.s.fuel
r = rocket(); r.s.on, r.s.mode, r.s.boost = true, 'simulation', true
fly(r, { lever = 0.5 }, 2)
check(r.now.boosting and r.vel.z > plain * 1.8, ('Boost pushes harder: %.1f against %.1f'):format(r.vel.z, plain))
check(1 - r.s.fuel > (1 - used) * 1.4, 'and burns more')

-- The Arc: to a landing site up to ARC_MOST away, whether or not the game's world curves away under it, as it may or may not
-- when Earth moves the world. ready: the seconds before the ground at the site has loaded.
local function arc(distance, bearing, curve, ready, steps)
  local q = rocket(); q.s.on = true
  local tx, ty = distance * math.sin(math.rad(bearing)), distance * math.cos(math.rad(bearing))
  local out = { waited = 0, phases = {} }
  local function dist() return math.sqrt((tx - q.pos.x) ^ 2 + (ty - q.pos.y) ^ 2) end
  local stick = { up = 1 }
  local step = DT
  fly(q, stick, 2400, function(p)
    flight.setSite(p.s, tx - p.pos.x, ty - p.pos.y, p.t > (ready or 0) and dist() < 5000)
    if steps then steps(p) end
    if p.t > 2 then stick.up = 0 end
    if p.now.arc then out.phases[p.now.arc] = true end
    if p.now.waiting and height(p) < 5000 and math.abs(p.vel.z) < 2 then out.waited = out.waited + DT; out.high = math.max(out.high or 0, height(p)) end
    if p.s.arcDone then stick.up = -1 end
    return p.landed and p.t > 10
  end, nil, curve)
  out.miss, out.t, out.fuel, out.hit = dist(), q.t, q.s.fuel, q.hit
  return out, q
end
for _, case in ipairs({ { 2160000, 250, 1 }, { 2160000, 250, 0 }, { 2500000, 20, 1 }, { 300000, 120, 0 } }) do
  local got = arc(case[1], case[2], case[3])
  local name = ('%.0f km, the world %s'):format(case[1] / 1000, case[3] == 1 and 'curving' or 'flat')
  print(('arc %s: %.1f minutes, %.0f m off, %.0f%% fuel left, landed at %.1f m/s'):format(name, got.t / 60, got.miss, got.fuel * 100, got.hit))
  check(got.phases.climb and got.phases.coast and got.phases.fall, name .. ': climbs, coasts and falls')
  check(got.miss < 60, name .. ' lands on the site: ' .. got.miss)
  check(got.t < 17 * 60, name .. ' in about the time of going straight up and back')
  check(got.fuel > 0.3 and got.hit < 1.6, name .. ' with fuel to spare, softly')
end
-- The ground at the site loads late: it waits 2 km up until it has.
local late = arc(400000, 300, 1, 1100)
check(late.waited > 60 and late.high > flight.ARC_WAIT - 100 and late.high < flight.ARC_WAIT + 300, ('it waits %.0f s about 2 km up (%.0f m)'):format(late.waited, late.high or 0))
check(late.miss < 60 and late.hit < 1.6, 'then lands on the site')
-- Flying by hand for a while on the way up: the Arc waits, and carries on from there.
local handed = false
local paused = arc(1000000, 45, 1, 0, function(p)
  if not handed and p.t > 60 then p.s.mode, handed = 'simulation', p.t end
  if handed and p.s.mode == 'simulation' and p.t > 75 then p.s.mode = 'assisted' end
end)
check(paused.miss < 60 and paused.hit < 1.6, ('back in Assisted it still gets there: %.0f m'):format(paused.miss))
-- Without a site, lifting off flies no Arc.
r = rocket(); r.s.on = true
fly(r, { up = 1 }, 20); check(r.s.arc == nil and r.now.arc == nil, 'no site, no Arc')
-- Too far from the site low down: it gives up and lands where it is.
r = falling(1800, 30); r.s.mode = 'assisted'; r.s.easy = false; flight.setSite(r.s, 40000, 0, true); r.s.arc = { phase = 'fall' }
fly(r, {}, 5); check(r.s.arc == nil and r.s.arcMissed, 'too far: it lands here')

-- The pilot's steps: every flight an Arc, no steering, and W (flight.press) gives the go for each step. pressAfter: the seconds
-- the pilot takes to press once a step is asked, or nil for one who leaves the timed steps alone. The site is east and north of where it
-- took off, or nil to come back there.
local function stepped(east, north, pressAfter, curve)
  local q = rocket(); q.s.steps = true
  local out = { asked = {}, by = {}, at = {}, etas = {}, mostAsk = 0, facing = 1, spin = 0 }
  local function off() return math.sqrt(((east or 0) - q.pos.x) ^ 2 + ((north or 0) - q.pos.y) ^ 2) end
  local wander = { up = 1, forward = 1, right = -1, yaw = 1 }       -- the pilot's keys, which do nothing
  fly(q, wander, 2600, function(p)
    if east then flight.setSite(p.s, east - p.pos.x, north - p.pos.y, off() < 5000) else flight.drift(p.s, p.vel, DT) end
    local ask = p.now.ask
    if ask then
      out.asked[ask] = (out.asked[ask] or 0) + DT
      out.mostAsk = math.max(out.mostAsk, out.asked[ask])
      local wait = flight.TIMED[ask] and pressAfter or not flight.TIMED[ask] and (pressAfter or 1)
      if wait and out.asked[ask] >= wait then check(flight.press(p.s), 'a press is taken while asked') end
    end
    for name, by in pairs(p.now.passed) do if not out.by[name] then out.by[name], out.at[name] = by, p.t end end
    -- Coasting, once it has turned: its front faces the Earth, and it holds still.
    if p.now.arc == 'coast' and out.at.cutoff and p.t > out.at.cutoff + 40 and not p.s.arc.fixing then
      out.facing, out.spin = math.min(out.facing, -p.f.z), math.max(out.spin, len(p.w))
    end
    if p.now.eta and math.floor(p.t) % 30 == 0 and not out.etas[math.floor(p.t)] then out.etas[math.floor(p.t)] = p.now.eta end
    return p.now.landed
  end, nil, curve or 1)
  out.miss, out.t, out.fuel, out.hit, out.on = off(), q.t, q.s.fuel, q.hit, q.s.on
  return out, q
end
for _, case in ipairs({ { nil, nil, 1.5, 'back home, pressing W' }, { nil, nil, nil, 'back home, never pressing' }, { -2030000, -740000, 2, '2,160 km, pressing W' }, { 900000, 300000, nil, '950 km, never pressing' } }) do
  local got = stepped(case[1], case[2], case[3])
  local order = {}
  for _, name in ipairs(flight.STEPS) do order[#order + 1] = ('%s %s %.0f s'):format(name, tostring(got.by[name]), got.at[name] or -1) end
  print(('steps %s: %.1f minutes, %.0f m off, %.0f%% fuel, hit %.1f m/s; %s'):format(case[4], got.t / 60, got.miss, got.fuel * 100, got.hit, table.concat(order, ', ')))
  local etas = {}
  for t, eta in pairs(got.etas) do etas[#etas + 1] = ('%d:%.0f'):format(t, t + eta - got.t) end
  table.sort(etas); print('  landing time guessed, less the real one: ' .. table.concat(etas, ' '))
  for t, eta in pairs(got.etas) do if t > got.at.cutoff + 30 then check(math.abs(t + eta - got.t) < 90, ('%s: at %d s the landing time is about right: %.0f s off'):format(case[4], t, t + eta - got.t)) end end
  print(('  coasting: its front %.3f down at the least, turning %.4f rad/s at the most'):format(got.facing, got.spin))
  check(got.facing > 0.98 and got.spin < 0.02, case[4] .. ': coasting, its front and windows face the Earth, held still')
  check(got.miss < 60 and got.hit < 1.6 and not got.on, case[4] .. ': it lands on the site, softly, and the engines stop: ' .. got.miss)
  for _, name in ipairs(flight.STEPS) do
    if case[3] then check(got.by[name] == 'you', case[4] .. ': the pilot gave the go for ' .. name)
    elseif flight.TIMED[name] then check(got.by[name] == 'auto', case[4] .. ': ' .. name .. ' went by itself') end
  end
end
print(('rocket flight: %d checks passed'):format(checks))
