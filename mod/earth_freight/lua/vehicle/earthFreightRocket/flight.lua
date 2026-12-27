-- earthFreightRocket/flight: how MadMerick's EF-4 test rocket flies (docs/ROCKET.md). Engines, thin air, steering, and an
-- autopilot that holds still, falls belly first and lands on its engines. Pure maths: no game calls. SI units; the world's z is up.
local heli = require('earthFreightHeli/flight')      -- the vector and rigid body maths are the Waler's
local V = heli.vec
local v, add, sub, mul, dot, cross, len, unit = V.v, V.add, V.sub, V.mul, V.dot, V.cross, V.len, V.unit
local M = { vec = V, massProperties = heli.massProperties, rigidPush = heli.rigidPush }

-- One-line settings. Starting values; tune them after flying.
M.THRUST = 1.2e6                 -- newtons, all seven engines: four times its weight
M.SPOOL = 0.35                   -- seconds the engines take to follow the throttle
M.BURN_SECONDS = 420             -- a full tank lasts this long at full power
M.REFILL_SECONDS = 20            -- standing with its engines off, a test rocket fills itself
M.CEILING = 390000               -- metres: the engines cut when it would coast higher. The Earth looks wrong from above this
M.R, M.G = 6371000, 9.81
M.RHO, M.AIR_SCALE = 1.225, 8500 -- air at sea level (kg/m3), and the metres over which it thins by 2.7
M.DRAG_LONG, M.DRAG_SIDE = 9, 125        -- drag area (m2) nose first or tail first, and belly first
-- Assisted: let go below HOLD_BELOW and it stays where it is; let go higher and it coasts. It comes back belly first, turns
-- upright, brakes at BRAKE and stops HOVER metres up. Hold down to set it on the ground.
M.HOLD_BELOW, M.HOVER, M.BRAKE = 2000, 40, 11
M.CLIMB_LOW, M.CLIMB_MORE = 6, 0.4       -- going up by hand (m/s), and more for each metre of height: gentle off the ground
M.SINK_SHARE, M.SINK_LEAST, M.SINK_MOST = 0.3, 1.0, 14   -- going down by hand near the ground: metres a second for each metre of height
M.BELLY_FROM, M.BELLY_SPEED, M.UPRIGHT = 5000, 60, 2200  -- belly first from this high and this fast, until this height
M.AIR_BRAKES = 12000             -- above this the air is left to do the braking, however fast it falls
M.TILT, M.TILT_SPACE = math.rad(20), math.rad(80)
M.DRIFT, M.DRIFT_TILT = 0.05, math.rad(14)               -- lean (rad) against each m/s of drift, and the most of it
M.TURN, M.TURN_GAIN, M.TURN_HOLD, M.YAW = 0.35, 1.4, 3, 0.6      -- the fastest it swings (rad/s), and how firmly
M.MANUAL_TURN, M.LEVER = 0.45, 0.5
-- Landing by hand. Coming down upright below EASY_BELOW, up and down set how fast it falls instead of the throttle, the stick
-- leans it a little and it stops drifting by itself. In the last SOFT_BELOW metres it slows by itself to SOFT_LAND.
M.EASY_BELOW, M.EASY_UPRIGHT, M.EASY_LEAN = 2000, 0.85, math.rad(12)
M.EASY_MORE, M.EASY_LESS, M.EASY_CLIMB = 25, 8, 15        -- how quickly up and down change the speed (m/s each second); climbing this fast it is the throttle again
M.SOFT_BELOW, M.SOFT_LAND, M.SOFT_BRAKE = 40, 1.5, 4
-- The landing guide: how fast it may fall and still stop with GUIDE_BRAKE (m/s2), about half of what the engines can do. Shown
-- below GUIDE_BELOW, counting down from GUIDE_SOON seconds.
M.GUIDE_BRAKE, M.GUIDE_BELOW, M.GUIDE_SOON = 15, 12000, 8
-- The rescue: every moment it works out what would happen if Assisted took over LOOK seconds from now. If even that would hit the
-- ground faster than HARD (m/s), Assisted has to take over at once.
M.LOOK, M.HARD, M.WATCH_BELOW, M.WATCH_STEPS = 0.5, 4, 60000, 60
M.GLOW_FLUX = { 2.5e5, 2.5e6 }   -- half the air's density times speed cubed (W/m2) at which the belly glows, and glows bright
-- Boost: the engines at this share of their normal push, burning fuel as much faster. The pilot switches it by hand; Assisted
-- uses it when normal power is not enough, and the Arc climbs on it above BOOST_FROM metres and brakes on it at ARC_BRAKE.
M.BOOST, M.BOOST_FROM = 1.5, 12000
-- The Arc: flies to a landing site up to ARC_MOST metres away. It climbs straight up for ARC_TURN_FROM metres, then leans
-- towards the site, no more than ARC_LEAN from upright and only all of it from ARC_FLAT up, until it is fast enough to coast
-- over the top at ARC_TOP and come down ARC_REENTRY metres above the site. Air then slows it, over about ARC_SHORT seconds of
-- its speed across. In space it puts right anything ARC_FIX m/s off, and lower down it leans towards the site at up to
-- ARC_GLIDE m/s. Until the ground there has loaded, and it is within ARC_NEAR metres of the site, it waits ARC_WAIT metres up.
M.ARC_MOST, M.ARC_TOP, M.ARC_REENTRY, M.ARC_SHORT = 2500000, 370000, 70000, 40
M.ARC_TURN_FROM, M.ARC_FLAT, M.ARC_LEAN, M.ARC_GAIN = 800, 30000, math.rad(78), 0.4
M.ARC_FIX, M.ARC_GLIDE, M.ARC_NEAR, M.ARC_WAIT, M.ARC_BRAKE, M.ARC_RESERVE = 25, 70, 150, 2000, 18, 0.2
M.ARC_GIVE_UP = 15000            -- metres from the site, low down, past which it lands where it is
-- The pilot's steps (MadMerick, 27 Dec: every flight the same, no steering, W to engage each new manoeuvre). With s.steps on,
-- every flight is an Arc, to the site picked or back to where it took off, the stick does nothing and each step waits for
-- the pilot's go (M.press, W). The timed ones go by themselves after ASK_SECONDS, or sooner when waiting would be unsafe, so it
-- never leaves its course. The rest wait as long as it takes.
M.STEPS = { 'ignite', 'liftoff', 'boost', 'cutoff', 'reentry', 'burn', 'touchdown' }
M.TIMED = { boost = true, cutoff = true, reentry = true, burn = true }
M.ASK_SECONDS = 10
M.BURN_ASK = 1.5                 -- the landing burn is asked for this many times UPRIGHT up
-- About how many seconds it takes from each height (m) in the fall to standing on the ground, the pilot quick to press:
-- flown in tests/test_rocket_flight.lua. From re-entry, ARC_REENTRY * 1.3 up, the first.
M.DOWN = { { 91000, 235 }, { 80000, 230 }, { 60000, 222 }, { 40000, 213 }, { 30000, 207 }, { 20000, 195 }, { 15000, 173 },
  { 10000, 137 }, { 7000, 109 }, { 5000, 87 }, { 3000, 66 }, { 2000, 48 }, { 0, 5 } }
function M.downSeconds(height)
  local d = M.DOWN
  if height >= d[1][1] then return d[1][2] end
  for i = 2, #d do
    if height >= d[i][1] then
      local a, b = d[i - 1], d[i]
      return b[2] + (a[2] - b[2]) * (height - b[1]) / (a[1] - b[1])
    end
  end
  return d[#d][2]
end

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

function M.gravity(z) local k = M.R / (M.R + math.max(0, z)); return M.G * k * k end
-- How high it coasts from height z with this climb (m/s), gravity easing as it goes.
function M.coast(z, climb)
  local from = M.R + math.max(0, z)
  return 1 / (1 / from - math.max(0, climb) ^ 2 / (2 * M.G * M.R * M.R)) - M.R
end
function M.air(z) return M.RHO * math.exp(-math.max(-500, z) / M.AIR_SCALE) end

-- Its engines off on the ground. mode: 'assisted' or 'simulation'.
function M.new()
  return { on = false, power = 0, fuel = 1, mode = 'assisted', lever = 0, belly = false, returning = false, heading = nil, ground = nil, most = 0, easy = false, landing = false, aim = 0,
    boost = false, boosting = false, brake = M.BRAKE, site = nil, arc = nil, steps = false, passed = {}, wasOn = false }
end

-- The pilot's go for the step asked for now (s.ask). False when nothing is asked.
function M.press(s)
  if not s.ask then return false end
  s.go = true
  return true
end

-- Whether step name may go ahead: the pilot pressed W, or it is timed and has waited ASK_SECONDS, or must is true. Until then
-- it is the step asked for (s.ask, and s.askFor seconds so far).
local function asked(s, name, dt, must)
  if s.passed[name] then return true end
  if s.asking ~= name then s.asking, s.askFor, s.go = name, 0, false end
  s.ask, s.askFor = name, s.askFor + dt
  local by = s.go and 'you' or (must or M.TIMED[name] and s.askFor >= M.ASK_SECONDS) and 'auto' or nil
  if not by then return false end
  s.passed[name], s.ask, s.asking, s.askFor, s.go = by, nil, nil, nil, false
  return true
end
M.asked = asked

-- The most it may fall at, height metres above the ground, and still stop at HOVER, braking at brake (default BRAKE).
function M.safeFall(height, brake) return math.sqrt(2 * (brake or M.BRAKE) * math.max(0, height - M.HOVER)) end

-- The landing site, as the game sees it now: east and north (m) from the rocket, and whether the ground there has loaded.
-- nil clears it. Between calls the caller moves it by the rocket's own speed (M.drift).
function M.setSite(s, east, north, ready)
  if not east or not north then s.site, s.arc = nil, nil; return end
  s.site = { east = east, north = north, ready = ready == true }
end
function M.drift(s, vel, dt)
  if s.site then s.site.east, s.site.north = s.site.east - vel.x * dt, s.site.north - vel.y * dt end
end
function M.siteDistance(s) return s.site and math.sqrt(s.site.east ^ 2 + s.site.north ^ 2) or nil end

-- The gravity a coasting rocket feels this high, moving across at speed (m/s): less the faster it goes, as the ground curves away.
-- k: how much of that the game has turned out to give (M.arcLearn).
local function settle(z, across, k) return math.max(0.5, (M.gravity(z) - across * across / (M.R + math.max(0, z))) * (k or 1)) end

-- Where it comes down from here with its engines off, as a point: the distance (m) east and north it still goes before the
-- air has slowed it to a fall, and the seconds that takes. Falling, it lies belly first. k as for settle.
function M.arcLands(z, height, vel, k)
  local x, y, vx, vy, vz, t, step = 0, 0, vel.x, vel.y, vel.z, 0, 1
  local total = 30000
  while t < 3000 do
    local across = math.sqrt(vx * vx + vy * vy)
    if height < 20000 or (vz < 0 and across < 30) then break end
    local speed = math.sqrt(across * across + vz * vz)
    local drag = 0.5 * M.air(z) * speed * (vz < 0 and M.DRAG_SIDE or M.DRAG_LONG) / total
    step = drag * step > 0.2 and step / 2 or (height < 120000 and 0.25 or 2)
    vx, vy = vx - vx * drag * step, vy - vy * drag * step
    vz = vz - (vz * drag + settle(z, across, k)) * step
    x, y, z, height, t = x + vx * step, y + vy * step, z + vz * step, height + vz * step, t + step
  end
  return x, y, t
end

-- What the Arc needs now, height metres up, distance metres from the site and climbing at climb (m/s): the speed across and
-- up it wants, and the seconds left until it is back down at ARC_REENTRY. coasting: it goes by the climb it has, not the one
-- that takes it over ARC_TOP.
function M.arcNeed(distance, height, climb, coasting, k)
  local across, g, up, t = 0, M.G, 0, 1
  for _ = 1, 3 do
    g = settle(coasting and height or (height + M.ARC_TOP) / 2, across, k)
    if coasting then
      up = climb
      t = (climb + math.sqrt(math.max(0, climb * climb + 2 * g * (height - M.ARC_REENTRY)))) / g
    else
      up = math.sqrt(2 * g * math.max(0, M.ARC_TOP - height))
      t = up / g + math.sqrt(2 * math.max(0, M.ARC_TOP - M.ARC_REENTRY) / g)
    end
    across = math.max(0, distance) / math.max(1, t + M.ARC_SHORT)
  end
  return across, up, t
end

-- The turn (N m) that brings its front to wantF and its top to wantU, or that turns it at spin when that is given.
local function steer(b, wantF, wantU, spin, gain)
  local s, turn = cross(b.f, b.u), spin
  if not turn then
    local e = add(add(cross(b.u, wantU), cross(b.f, wantF)), cross(s, cross(wantF, wantU)))
    turn = mul(e, 0.5 * M.TURN_GAIN)
    -- Turned right round, the pull above fades away. The turn it needs is then about the line halfway between is and wanted.
    if dot(b.u, wantU) + dot(b.f, wantF) + dot(s, cross(wantF, wantU)) < 0 and len(turn) < M.TURN then
      local x, y = add(b.u, wantU), add(b.f, wantF)
      turn = mul(len(turn) > 0.05 and unit(turn) or unit(len(x) > len(y) and x or y), M.TURN)
    end
    local fast = len(turn)
    if fast > M.TURN then turn = mul(turn, M.TURN / fast) end
  end
  return heli.imul(b.I, mul(sub(turn, b.w), gain or M.TURN_HOLD))
end

-- The vertical speed Assisted wants (m/s), or nil to coast with the engines off.
local function wanted(s, up, height, climb, g)
  if up > 0.05 then
    s.returning = false
    s.hold = nil
    return (M.CLIMB_LOW + M.CLIMB_MORE * height) * up      -- soon more than all the power there is
  end
  if up < -0.05 and height < M.HOLD_BELOW and climb < 30 then
    s.returning, s.hold = false, nil
    return -clamp(height * M.SINK_SHARE, M.SINK_LEAST, math.min(M.SINK_MOST, 1 + M.safeFall(height + M.HOVER, s.brake)))
  end
  local top = height + (climb > 0 and climb * climb / (2 * g) or 0)
  if top > M.HOLD_BELOW then s.returning = true end
  if not s.returning then
    if climb < -20 then return -M.safeFall(height, s.brake) end
    if climb > 4 and not s.hold then return nil end       -- it coasts to a stop first
    s.hold = s.hold or math.max(height, 6)
    return clamp((s.hold - height) * 0.5, -6, 6)
  end
  s.hold = nil
  local safe = M.safeFall(height, s.brake)
  if climb < 0 and -climb >= safe - 2 then
    if height < M.HOVER * 1.5 and climb > -3 then s.returning, s.hold = false, M.HOVER end
    return -safe
  end
  return nil
end

-- How fast it may safely fall this high, by the guide.
function M.guideSpeed(height) return 2 + math.sqrt(2 * M.GUIDE_BRAKE * math.max(0, height - 10)) end

-- What the landing guide shows, or nil when there is nothing to say. state: 'good', 'soon' (seconds left) or 'now'.
function M.guide(height, climb, upright)
  if height > M.GUIDE_BELOW or climb > -1 then return nil end
  local fall, safe = -climb, M.guideSpeed(height)
  local out = { fall = fall, safe = safe, state = 'good' }
  if fall > safe then out.state = 'now'
  else
    -- The seconds until it is too low for this speed. Lying down, it first has to stand up.
    local needs = 10 + math.max(0, fall - 2) ^ 2 / (2 * M.GUIDE_BRAKE)
    local left = (height - needs) / fall - math.acos(clamp(upright, -1, 1)) / M.TURN
    if fall > 8 and left < M.GUIDE_SOON then out.state, out.seconds = left <= 0 and 'now' or 'soon', math.max(0, left) end
  end
  out.lying = upright < M.EASY_UPRIGHT
  return out
end

local ONES = { 1, 0, 0, 0, 1, 0, 0, 0, 1 }
-- Whether Assisted has to take over now to save it. It flies the rescue ahead of time with the same maths, WATCH_STEPS steps
-- a frame, so call it every frame. w = {} at first, kept by the caller.
function M.mustSave(w, s, body, dt)
  if body.onGround or body.vel.z > -M.HARD or body.height > M.WATCH_BELOW or s.fuel <= 0 then w.run = nil; return false end
  local r = w.run
  if not r then
    -- First on as it goes now for LOOK seconds and a frame, its engines doing nothing more.
    -- The last metres of an easy landing slow by themselves, so there it can wait until later.
    local ahead = (s.easy and body.height < M.SOFT_BELOW and 0.15 or M.LOOK) + dt
    local vel = add(body.vel, v(0, 0, math.min(0, s.power * M.THRUST / body.total * body.u.z - M.gravity(body.z)) * ahead))
    local down = vel.z * ahead
    r = { s = M.new(), vel = vel, w = body.w, f = body.f, u = body.u, z = body.z + down, height = body.height + down, total = body.total, I = ONES }
    r.s.on, r.s.fuel, r.s.power = true, s.fuel, s.power
    w.run = r
  end
  local step = 0.1
  for _ = 1, M.WATCH_STEPS do
    if r.height <= 0.5 then w.run = nil; return r.vel.z < -M.HARD end
    if r.vel.z > -M.HARD then w.run = nil; return false end
    local F, T = M.update(r.s, { up = 0, forward = 0, right = 0, yaw = 0 }, r, step)
    r.vel = add(r.vel, mul(add(mul(F, 1 / r.total), v(0, 0, -M.gravity(r.z))), step))
    r.w = add(r.w, mul(T, step))            -- its weight being all ones, the turn it asks for is how it speeds up
    r.u = unit(add(r.u, mul(cross(r.w, r.u), step))); r.f = add(r.f, mul(cross(r.w, r.f), step)); r.f = unit(sub(r.f, mul(r.u, dot(r.f, r.u))))
    r.z, r.height = r.z + r.vel.z * step, r.height + r.vel.z * step
  end
  return false
end

-- Leaning by the stick, and against its drift when the stick is let go. Returns the top and front it wants.
-- want: the speed across (m/s) it leans to keep when let go, or nil to stop.
local function leaning(ahead, stick, tilt, steady, vel, want)
  local lean = add(mul(ahead, stick.forward * tilt), mul(cross(ahead, v(0, 0, 1)), stick.right * tilt))
  if math.abs(stick.forward) + math.abs(stick.right) < 0.05 and steady then
    local drift = mul(sub(v(vel.x, vel.y, 0), want or v(0, 0, 0)), -M.DRIFT)
    local much = len(drift)
    lean = much > M.DRIFT_TILT and mul(drift, M.DRIFT_TILT / much) or drift
  end
  local a = len(lean)
  local wantU = a > 1e-6 and add(mul(v(0, 0, 1), math.cos(a)), mul(lean, math.sin(a) / a)) or v(0, 0, 1)
  return unit(sub(ahead, mul(wantU, dot(ahead, wantU)))), wantU
end

local function flatv(x) return v(x.x, x.y, 0) end

-- The Arc, one frame: nil when it leaves the flying to Assisted, else the front and top it wants, the throttle and Boost.
-- It also keeps s.arc.phase ('climb', 'coast', 'fall'), and in the fall the heading and the speed across it wants (s.arc.want).
local function arcStep(s, body, dt)
  local a, site = s.arc, s.site
  local vel, height = body.vel, body.height
  local toGo = v(site.east, site.north, 0)
  local d = len(toGo)
  local dir = d > 1 and mul(toGo, 1 / d) or (s.heading or v(0, 1, 0))
  local across = flatv(vel)
  local g = M.gravity(body.z)
  a.want, a.nextIn, a.eta = nil, nil, nil
  if a.phase == 'climb' and not s.passed.boost and height < M.BOOST_FROM then a.nextIn = (M.BOOST_FROM - height) / math.max(1, vel.z) end
  if a.phase == 'climb' then
    if s.fuel < M.ARC_RESERVE then a.phase = 'coast'; if s.steps then asked(s, 'cutoff', dt, true) end
    elseif height < M.ARC_TURN_FROM then
      return s.heading, v(0, 0, 1), 1, false
    else
      local need, up = M.arcNeed(d, height, vel.z, false)
      local goal = add(mul(dir, need), v(0, 0, up))
      local gap = sub(goal, vel)
      -- Fast enough along the way it has to go: it coasts from here. Waiting for the pilot it keeps that speed.
      if height > M.ARC_FLAT and dot(gap, unit(goal)) < 2 and (not s.steps or asked(s, 'cutoff', dt)) then a.phase = 'coast'
      else
        local push = add(mul(gap, M.ARC_GAIN), v(0, 0, settle(body.z, len(across))))
        -- Lean no more than the air allows: straight up low down, all of ARC_LEAN from ARC_FLAT.
        local most = M.ARC_LEAN * clamp((height - M.ARC_TURN_FROM) / (M.ARC_FLAT - M.ARC_TURN_FROM), 0, 1)
        local side, upward = len(flatv(push)), math.max(1e-3, push.z)
        if math.atan2(side, upward) > most then
          local flat = side > 1e-6 and mul(flatv(push), 1 / side) or dir
          push = add(mul(flat, math.sin(most)), v(0, 0, math.cos(most)))
          push = mul(push, len(gap) * M.ARC_GAIN + g)
        end
        local boost = height > M.BOOST_FROM and (not s.steps or asked(s, 'boost', dt))
        local wantU = unit(push)
        local thrust = M.THRUST * (boost and M.BOOST or 1)
        local wantF = unit(sub(dir, mul(wantU, dot(dir, wantU))))
        if len(sub(dir, mul(wantU, dot(dir, wantU)))) < 0.05 then wantF = s.heading end
        -- Thrust only goes where it points: full until it lines up.
        local throttle = clamp(len(push) * body.total / thrust, 0, 1) * clamp((dot(body.u, wantU) - 0.7) / 0.25, 0, 1)
        return wantF, wantU, throttle, boost
      end
    end
  end
  if a.phase == 'coast' then
    -- How the game's gravity compares with the sums: learned while it coasts out of the air, the engines off. Moving the
    -- world under it can make the ground's curve count, or not, and in steps; over half a minute that evens out.
    if a.lastVz and s.power < 0.01 and height > 100000 and dt > 0 then
      local seen = -(vel.z - a.lastVz) / dt / settle(body.z, len(across))
      if seen > 0.2 and seen < 3 then a.k = (a.k or 1) + (seen - (a.k or 1)) * math.min(1, dt / 30) end
    end
    a.lastVz = vel.z
    local sg = settle(body.z, len(across), a.k)
    a.nextIn = math.max(0, (vel.z + math.sqrt(math.max(0, vel.z * vel.z + 2 * sg * (height - M.ARC_REENTRY * 1.3)))) / sg)
    a.eta = a.nextIn + M.DOWN[1][2]
    if vel.z < 0 and height < M.ARC_REENTRY * 1.3 and (not s.steps or asked(s, 'reentry', dt, height < M.ARC_REENTRY)) then a.phase = 'fall'
    else
      -- Where it would come down now, once a second: the speed across that puts that on the site.
      a.lookAt = (a.lookAt or 0) - dt
      if a.lookAt <= 0 or not a.gap then
        a.lookAt = 1
        local x, y, t = M.arcLands(body.z, height, vel, a.k)
        a.gap = mul(v(site.east - x, site.north - y, 0), 1 / math.max(20, t))
        a.vel = vel
      end
      local gap = a.gap
      local off = len(gap)
      if off > M.ARC_FIX and s.fuel > M.ARC_RESERVE * 0.5 then a.fixing = true elseif off < 1 then a.fixing = false end
      if a.vel then a.gap = sub(a.gap, flatv(sub(vel, a.vel))) end      -- what it has gained since
      a.vel = vel
      -- It lies belly first the whole coast, its front, with the heat tiles and the cabin's windows, facing the Earth and its
      -- engines level along a.lie (MadMerick, 27 Dec: in the coast the cockpit faced space and it swung back and forth). A burn
      -- to put it right only turns it about the upright to where it must push, and it stays that way after.
      if not a.lie then
        local top = flatv(body.u)
        a.lie = len(top) > 0.1 and unit(top) or unit(mul(s.heading, -1))
      end
      local throttle = 0
      if a.fixing and off > 0.5 then
        a.lie = mul(gap, 1 / off)
        throttle = clamp(off * body.total / M.THRUST, 0.03, 1) * clamp((dot(body.u, a.lie) - 0.95) / 0.04, 0, 1)
      else a.fixing = false end
      s.heading = mul(a.lie, -1)          -- so the fall goes on lying the same way
      return v(0, 0, -1), a.lie, throttle, false
    end
  end
  -- The fall: Assisted's way home, aimed at the site. It waits high up until the ground there is ready. Too far off or short
  -- of fuel low down, it gives up and comes down where it is.
  if height < M.UPRIGHT and (d > M.ARC_GIVE_UP or s.fuel < M.ARC_RESERVE * 0.5) then s.arc, s.arcMissed = nil, true; return nil end
  s.returning = s.returning or vel.z < -20
  s.brake = M.ARC_BRAKE
  if not s.passed.burn and height > M.UPRIGHT * M.BURN_ASK then a.nextIn = (height - M.UPRIGHT * M.BURN_ASK) / math.max(1, -vel.z) end
  a.eta = M.downSeconds(height)
  a.want = mul(dir, math.min(M.ARC_GLIDE, math.sqrt(2 * 0.8 * d)))
  if s.belly or height > M.UPRIGHT then
    -- Lying belly first. Fast across, it lies across the way it goes, so the air brakes that too. Slower, it slides the way its
    -- nose points along: that turns towards the site.
    local fast = len(across) > 150
    local to = fast and unit(cross(across, v(0, 0, 1))) or d > 50 and dir or nil
    if to then
      if fast and dot(to, s.heading) < 0 then to = mul(to, -1) end
      local turn = clamp(cross(s.heading, to).z + (dot(s.heading, to) < 0 and 1 or 0), -1, 1) * 0.3 * dt
      s.heading = unit(add(s.heading, mul(cross(v(0, 0, 1), s.heading), turn)))
    end
    if fast then a.want = nil end
  end
  a.ready = site.ready and d < M.ARC_NEAR
  return nil
end

-- One frame. stick: up (-1 to 1), forward, right, yaw (-1 to 1 each), lever (0 to 1 from a throttle axis, or nil).
-- body: vel, w (turning), f, u (its front and top), total, I, z (height above the sea), height (its feet above the ground),
-- onGround. Returns the force (N, without gravity) and turn (N m) about its middle, and readings.
function M.update(s, stick, body, dt)
  local g, rho = M.gravity(body.z), M.air(body.z)
  local vel, u, f = body.vel, body.u, body.f
  local speed, climb = len(vel), vel.z
  local level = v(f.x, f.y, 0)
  if len(level) > 0.5 and not s.belly then level = unit(level); s.heading = s.heading or level end
  -- Taking over while it lies down: the way that needs the least turning.
  if not s.heading then s.heading = math.abs(u.z) < 0.9 and unit(v(-u.x, -u.y, 0)) or v(0, -1, 0) end
  local assisted = s.mode == 'assisted'
  -- The pilot's steps: no steering, and W gives the go (M.press).
  s.ask = nil
  if s.steps then
    assisted = true
    if s.on and not s.wasOn then s.passed = { ignite = s.passed.ignite or 'you' } end
    if not s.on and body.onGround and s.fuel > 0.01 and asked(s, 'ignite', dt) then s.on = true; s.passed = { ignite = s.passed.ignite } end
    s.wasOn = s.on
    -- Down: the engines stop and it fills up again for the next flight.
    if s.landingGo and body.onGround then
      s.on, s.wasOn, s.landingGo, s.landed, s.arcDone, s.arcMissed = false, false, false, true, nil, nil
      s.passed = {}
    end
    if s.on then s.landed = nil end
    -- Lift-off: every flight is an Arc, back to where it took off when no site is picked.
    if s.on and body.onGround and not s.arc and not s.landingGo and asked(s, 'liftoff', dt) then
      if not s.site then M.setSite(s, 0, 0, true); s.home = true end
      s.arc, s.arcDone, s.arcMissed = { phase = 'climb' }, nil, nil
    end
    -- Waiting above the site, or where it gave up: set it down.
    if (s.arcDone or s.arcMissed) and not s.arc and not body.onGround and not s.landingGo and body.height < M.HOVER * 1.5 and math.abs(climb) < 2
      and asked(s, 'touchdown', dt) then s.landingGo = true end
    stick = { up = s.landingGo and -1 or 0, forward = 0, right = 0, yaw = 0 }
  end
  local wantF, wantU, spin, throttle
  local tooHigh = M.coast(body.z, climb + s.power * M.THRUST / body.total * M.SPOOL) > M.CEILING
  local boost = s.boost and not assisted       -- by hand, the pilot's switch
  s.brake = M.BRAKE

  -- The Arc: with a landing site set, it starts as Assisted lifts off. Flying by hand leaves it waiting for Assisted again.
  if not s.site then s.arc = nil end
  if assisted and not s.steps and s.site and not s.arc and s.on and body.onGround and stick.up > 0.05 then s.arc, s.arcDone, s.arcMissed = { phase = 'climb' }, nil, nil end
  local arcF, arcU, arcThrottle, arcBoost
  if assisted and s.arc then
    if body.onGround and s.arc.phase == 'fall' then s.arc = nil
    else arcF, arcU, arcThrottle, arcBoost = arcStep(s, body, dt) end
  end
  if s.arc and s.arc.phase == 'fall' and assisted then
    -- Until the ground there is ready it stops ARC_WAIT metres up, as if the ground were that much higher.
    if not s.arc.ready then
      s.arc.waited = true
      body = setmetatable({ height = body.height - (M.ARC_WAIT - M.HOVER) }, { __index = body })
    elseif s.arc.waited then
      s.arc.waited = false
      if not s.returning and body.height > M.HOVER * 3 then s.returning, s.hold = true, nil end
    end
    -- Waiting above the site: the Arc is done and Assisted has it.
    if s.arc.ready and not s.returning and s.hold == M.HOVER and math.abs(climb) < 1 then s.arc, s.arcDone = nil, true end
  end
  local want = assisted and s.arc and s.arc.want or nil

  -- Coming down by hand near the ground.
  if assisted or not s.on or body.onGround and stick.up <= 0.05 or body.height > M.EASY_BELOW * 1.1 or climb > M.EASY_CLIMB then s.easy = false
  elseif not s.easy and not body.onGround and body.height < M.EASY_BELOW and u.z > M.EASY_UPRIGHT and climb < -2 then s.easy, s.aim = true, climb end

  if arcU then
    wantF, wantU, throttle, boost = arcF, arcU, arcThrottle, arcBoost
    s.belly, s.returning, s.hold, s.lever = false, false, nil, arcThrottle
  elseif s.easy then
    s.belly, s.returning, s.hold = false, false, nil
    s.heading = unit(add(s.heading, mul(cross(v(0, 0, -1), s.heading), stick.yaw * M.YAW * dt)))
    local before = s.aim
    -- A throttle lever: its middle holds still, pulled right back it comes down as fast as the guide says is safe.
    if stick.lever then
      local want = stick.lever < 0.5 and -(1 - 2 * stick.lever) * math.min(60, M.guideSpeed(body.height)) or (2 * stick.lever - 1) * 1.5 * M.EASY_CLIMB
      s.aim = s.aim + clamp(want - s.aim, -M.EASY_LESS * dt, M.EASY_MORE * dt)
    else
      -- Finer when it is slow.
      local quick = clamp(math.abs(s.aim) * 0.8, 3, 25) / 25
      s.aim = s.aim + stick.up * (stick.up > 0 and M.EASY_MORE or M.EASY_LESS) * quick * dt
    end
    if body.height < M.SOFT_BELOW then s.aim = math.max(s.aim, -M.SOFT_LAND - math.sqrt(2 * M.SOFT_BRAKE * math.max(0, body.height - 4))) end
    wantF, wantU = leaning(s.heading, stick, M.EASY_LEAN, true, vel)
    local need = body.total * (g + (s.aim - climb) * 2 + clamp((s.aim - before) / dt, -M.EASY_LESS, M.EASY_MORE)) - 0.5 * rho * M.DRAG_LONG * speed * -math.min(0, climb)
    boost = s.boost or need > M.THRUST * math.max(0.5, u.z)
    throttle = clamp(need / (M.THRUST * (boost and M.BOOST or 1) * math.max(0.5, u.z)), 0, 1)
    s.lever, s.landing = throttle, true
  elseif assisted then
    s.heading = unit(add(s.heading, mul(cross(v(0, 0, -1), s.heading), stick.yaw * M.YAW * dt)))
    local ahead, right = s.heading, cross(s.heading, v(0, 0, 1))
    local aim = wanted(s, stick.up, body.height, climb, g)
    if stick.up > 0.05 and tooHigh then aim = nil end
    -- Belly first while it falls through the air fast and high.
    local brakes = body.height > M.AIR_BRAKES or -climb < math.sqrt(2 * 22 * math.max(1, body.height - 150))
    -- The landing burn waits for the pilot, lying belly first, unless it is getting too low or too fast.
    local holding = s.steps and s.arc and s.arc.phase == 'fall' and s.belly and not s.passed.burn
    if holding and body.height < M.UPRIGHT * M.BURN_ASK then holding = not asked(s, 'burn', dt, body.height < M.UPRIGHT * 0.6 or not brakes) end
    if s.belly then s.belly = s.returning and (body.height > M.UPRIGHT or holding) and brakes and climb < 0
      if not s.belly and s.steps and s.arc then s.passed.burn = s.passed.burn or 'auto' end
    else s.belly = s.returning and body.height > M.BELLY_FROM and climb < -M.BELLY_SPEED and brakes end
    if s.belly then
      aim = nil
      local lean = add(mul(ahead, -stick.forward * 0.35), mul(right, stick.right * 0.35))   -- the stick slides it a little
      -- Aimed at a site, its nose tipped towards it slides it that way.
      if want then lean = mul(ahead, clamp(dot(sub(want, v(vel.x, vel.y, 0)), ahead) * 0.02, -0.35, 0.35)) end
      -- Its front, with the tiles and the cabin's tempered glass, faces the ground: the pilots look down at the Earth.
      wantF = unit(sub(v(0, 0, -1), lean)); wantU = unit(sub(mul(ahead, -1), mul(wantF, dot(mul(ahead, -1), wantF))))
    else
      local tilt = rho < 0.02 and M.TILT_SPACE or M.TILT
      wantF, wantU = leaning(ahead, stick, tilt, body.height < 20000 and (stick.up <= 0.05 or body.height < 500), vel, want)
    end
    if aim and not (body.onGround and stick.up <= 0.05) then
      local need = body.total * (g + (aim - climb) * 1.6 - (aim < -20 and climb < -20 and -s.brake or 0)) - 0.5 * rho * M.DRAG_LONG * speed * -math.min(0, climb)
      -- More than the engines' normal push: Boost.
      boost = u.z > 0.5 and need > M.THRUST * u.z and (aim < 0 or body.height > M.BOOST_FROM)
      throttle = u.z > 0.5 and clamp(need / (M.THRUST * (boost and M.BOOST or 1) * u.z), 0, 1) or stick.up > 0.05 and stick.up or 0
    else throttle = 0 end
    s.lever = throttle
  else
    s.belly, s.returning, s.hold, s.heading = false, false, nil, nil
    s.lever = stick.lever or clamp(s.lever + stick.up * M.LEVER * dt, 0, 1)
    -- Just landed: the engines idle until W is held, or a throttle lever has been right back once.
    if not body.onGround or stick.up > 0.05 or (stick.lever or 1) < 0.1 then s.landing = false end
    if s.landing then s.lever = 0 end
    throttle = (tooHigh or body.z > M.CEILING) and u.z > 0 and 0 or s.lever       -- pointing down, they still bring it home
    local right = cross(f, u)
    spin = add(add(mul(right, -stick.forward * M.MANUAL_TURN), mul(f, stick.right * M.MANUAL_TURN)), mul(u, -stick.yaw * M.MANUAL_TURN))
  end

  if not s.on or s.fuel <= 0 then throttle = 0 end
  s.boosting = boost and throttle > 0 or false
  local strength = s.boosting and M.BOOST or 1
  s.power = throttle + (s.power - throttle) * math.exp(-dt / M.SPOOL)
  if throttle == 0 and s.power < 0.01 then s.power = 0 end
  s.fuel = math.max(0, s.fuel - s.power * strength * dt / M.BURN_SECONDS)
  if body.onGround and not s.on and s.power == 0 then s.fuel = math.min(1, s.fuel + dt / M.REFILL_SECONDS) end

  local F = mul(u, M.THRUST * strength * s.power)
  -- The air's push, along and across it. Never more than would stop it within the frame.
  local along = dot(vel, u)
  local across = sub(vel, mul(u, along))
  local q = -0.5 * rho * speed
  local air = add(mul(u, q * M.DRAG_LONG * along), mul(across, q * M.DRAG_SIDE))
  local hardest = 0.3 * body.total * speed / dt
  if len(air) > hardest then air = mul(air, hardest / len(air)) end
  F = add(F, air)

  -- Standing, its legs hold it: steering starts once the engines carry it.
  local carried = not body.onGround or s.power * M.THRUST > 0.9 * body.total * g
  local T = v(0, 0, 0)
  if carried then T = steer(body, wantF, wantU, spin) end
  s.most = math.max(s.most, body.z)
  local flux = 0.5 * rho * speed ^ 3
  if not s.ask then s.asking, s.askFor, s.go = nil, nil, false end
  if s.home and not s.arc then s.home = nil; if s.arcDone or s.arcMissed or body.onGround then s.site = nil end end
  return F, T, {
    ask = s.ask, askLeft = s.ask and M.TIMED[s.ask] and math.max(0, M.ASK_SECONDS - s.askFor) or nil,
    passed = s.passed,
    nextIn = s.arc and s.arc.nextIn or nil, eta = s.arc and s.arc.eta or nil, landed = s.landed,
    power = s.power, fuel = s.fuel, lever = s.lever, easy = s.easy, belly = s.belly, returning = s.returning, air = len(air) / body.total,
    glow = flux > M.GLOW_FLUX[2] and 2 or flux > M.GLOW_FLUX[1] and 1 or 0, speed = speed, climb = climb, flux = flux,
    boosting = s.boosting, arc = s.arc and s.arc.phase or nil, fixing = s.arc and s.arc.fixing or nil, waiting = s.arc and s.arc.phase == 'fall' and not s.arc.ready or nil,
  }
end

return M
