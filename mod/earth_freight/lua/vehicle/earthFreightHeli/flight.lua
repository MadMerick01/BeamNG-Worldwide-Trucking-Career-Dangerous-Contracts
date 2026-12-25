-- earthFreightHeli/flight: the rigid-body side of MadMerick's EF-2 Waler. Turns each rotor's thrust into a force
-- in the world, adds the fuselage's air drag, and works out the turn (angular acceleration) the forces give about the
-- centre of mass from the node masses. Pure maths on plain {x, y, z} tables: no game calls, so it is tested outside the
-- game. The game glue (vehicles/ef_packhorse/lua/controller/efHeliFlight.lua) feeds it positions from BeamNG.
local M = {}

-- Fuselage drag areas in m2 along the body's forward, sideways and up axes (section 11), and the drag coefficient
-- they are measured with (already included in the forward flat-plate area).
M.DRAG_FORWARD, M.DRAG_SIDE, M.DRAG_UP = 5.5, 32, 38 * 0.8
-- The disc follows a tilt command with this lag (s), and thrust follows the rotor model with this one.
M.TILT_LAG, M.THRUST_LAG = 0.08, 0.1

-- Vector helpers on plain tables (BeamNG's vec3 has the same x, y, z fields, so either goes in).
local function v(x, y, z) return { x = x, y = y, z = z } end
local function add(a, b) return v(a.x + b.x, a.y + b.y, a.z + b.z) end
local function sub(a, b) return v(a.x - b.x, a.y - b.y, a.z - b.z) end
local function mul(a, s) return v(a.x * s, a.y * s, a.z * s) end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function cross(a, b) return v(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) end
local function len(a) return math.sqrt(dot(a, a)) end
local function unit(a) local l = len(a); return l > 1e-9 and mul(a, 1 / l) or v(0, 0, 0) end
M.vec = { v = v, add = add, sub = sub, mul = mul, dot = dot, cross = cross, len = len, unit = unit }

-- Attitude and turn rates from the body axes (forward f, up u, right r = f x u) and the angular velocity w (world).
-- pitch + = nose up, roll + = right side down, yaw rate + = nose turning right.
function M.attitude(f, u, w)
  local r = cross(f, u)
  local function asin(x) return math.asin(math.max(-1, math.min(1, x))) end
  return { pitch = asin(f.z), roll = -asin(r.z), pitchRate = dot(w, r), rollRate = dot(w, f), yawRate = -dot(w, u) }
end

-- Where the air meets a rotor: the hub's own velocity (the vehicle's plus its turning, w x r) against still air
-- (minus the wind). Returns the disc normal n (the shaft, tilted by cyclic forward and right, in radians), the speed of
-- the air coming down through the disc along n (vc, positive climbing) and across it (side, and its direction).
function M.hubAir(vel, w, rHub, f, u, tiltForward, tiltRight, wind)
  local r = cross(f, u)
  local n = unit(add(u, add(mul(f, math.tan(tiltForward or 0)), mul(r, math.tan(tiltRight or 0)))))
  local va = add(vel, cross(w, rHub))
  if wind then va = sub(va, wind) end
  local vc = dot(va, n)
  local edge = sub(va, mul(n, vc))
  local side = len(edge)
  return n, vc, side, side > 1e-6 and mul(edge, 1 / side) or v(0, 0, 0)
end

-- The rotor's force in the world: thrust along the disc normal, tipped back from the oncoming air by blowback, less
-- the rotor's drag (H-force) along the disc.
function M.rotorForce(n, edgeDir, thrust, hForce, blowback)
  local nb = unit(sub(n, mul(edgeDir, math.tan(blowback or 0))))
  return sub(mul(nb, thrust), mul(edgeDir, hForce or 0))
end

-- Fuselage drag (N, world) from the air velocity va (the vehicle's velocity minus the wind) and density rho.
function M.drag(va, f, u, rho)
  local r = cross(f, u)
  local function part(axis, area) local s = dot(va, axis); return mul(axis, -0.5 * rho * area * s * math.abs(s)) end
  return add(part(f, M.DRAG_FORWARD), add(part(r, M.DRAG_SIDE), part(u, M.DRAG_UP)))
end

-- Centre of mass, total mass and inertia tensor (world axes, about the centre) of point masses { pos, mass }.
function M.massProperties(points)
  local total, mid = 0, v(0, 0, 0)
  for _, p in ipairs(points) do total = total + p.mass; mid = add(mid, mul(p.pos, p.mass)) end
  if total <= 0 then return nil end
  mid = mul(mid, 1 / total)
  local I = { 0, 0, 0, 0, 0, 0, 0, 0, 0 }
  for _, p in ipairs(points) do
    local d = sub(p.pos, mid)
    local m = p.mass
    I[1] = I[1] + m * (d.y * d.y + d.z * d.z); I[5] = I[5] + m * (d.x * d.x + d.z * d.z); I[9] = I[9] + m * (d.x * d.x + d.y * d.y)
    I[2] = I[2] - m * d.x * d.y; I[3] = I[3] - m * d.x * d.z; I[6] = I[6] - m * d.y * d.z
  end
  I[4], I[7], I[8] = I[2], I[3], I[6]
  return total, mid, I
end

-- Solves I a = t for a (3x3, row-major), or nil when I cannot be inverted.
function M.solve3(I, t)
  local a, b, c, d, e, f, g, h, i = I[1], I[2], I[3], I[4], I[5], I[6], I[7], I[8], I[9]
  local det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
  if math.abs(det) < 1e-9 then return nil end
  local x = (t.x * (e * i - f * h) - b * (t.y * i - f * t.z) + c * (t.y * h - e * t.z)) / det
  local y = (a * (t.y * i - f * t.z) - t.x * (d * i - f * g) + c * (d * t.z - t.y * g)) / det
  local z = (a * (e * t.z - t.y * h) - b * (d * t.z - t.y * g) + t.x * (d * h - e * g)) / det
  return v(x, y, z)
end

-- How a total force F and moment T about the centre of mass become a push on each node for one physics step, so the
-- whole helicopter moves and turns as one rigid body (the same way the Hover Rhino is flown): every node gets its
-- share of the straight push by mass, plus the turn alpha x r. Returns the velocity change per frame for the straight
-- part and the angular acceleration; the glue multiplies by each node's mass over the physics step.
function M.rigidPush(F, T, total, I)
  local alpha = M.solve3(I, T) or v(0, 0, 0)
  return mul(F, 1 / total), alpha
end

-- Transfer a small part of the impulse to its source in Simulation mode.
-- Return the exact translation and rotation to subtract from the rigid push.
-- Cap direct velocity change at each node to avoid a large single-step kick.
function M.localLoads(points, mid, total, I, loads, dt)
  local impulse, moment = v(0,0,0), v(0,0,0)
  local share = 0.1 * math.min(dt, 1/30)
  for _, point in ipairs(points) do
    local force = point.source and loads[point.source]
    if force and point.mass > 0 then
      local kick = mul(force, math.min(share, 0.20 * point.mass / math.max(1e-9, len(force))))
      impulse = add(impulse, kick)
      moment = add(moment, cross(sub(point.pos, mid), kick))
      point.kick = kick
    end
  end
  local spin = M.solve3(I, moment)
  if not spin then
    for _, point in ipairs(points) do point.kick = nil end
    return v(0,0,0), v(0,0,0)
  end
  return mul(impulse, 1/total), spin
end

-- A first-order lag: moves x toward target with time constant tau over dt.
function M.lag(x, target, tau, dt)
  if tau <= 0 then return target end
  return x + (target - x) * math.min(1, dt / tau)
end

-- ===== One frame of flying =========================================================================================
-- Ties the rotor model, the mixer and the assists together. The game glue and the tests both call this, so the tests
-- fly the same code the game does.

M.G = 9.81
M.GROUND_CLEARANCE = 0.35    -- belly this close to the ground (m) counts as sitting on it
-- Rotor damping: the discs resist the helicopter turning (flapping), this share of its inertia per second.
M.ANGULAR_DAMP = 0.6
-- Taxiing: at full stick the discs tip this far (rad), carrying this share of the weight.
M.TAXI_TILT, M.TAXI_LIFT = math.rad(10), 0.5
-- Both engines out, assists on: the lever is set to keep the rotors turning (autorotation) at this share of full speed.
-- Then, just high enough for the rotors to stop the fall with FLARE of the lift they have to spare, the energy left in
-- them is spent on slowing down to TOUCH m/s at the ground.
M.AUTO_SPEED, M.AUTO_LEVER, M.AUTO_GAIN, M.FLARE, M.FLARE_GAIN, M.TOUCH = 1.03, 0.5, 8, 0.8, 0.15, 0.8

-- A new flight state from the maths modules (earthFreightHeli/rotor, mixer, assists, turbine, ground and damage), engines off.
function M.new(rotor, mixer, assists, turbine, ground, harm)
  return { rotor = rotor, mixer = mixer, assists = assists, turbine = turbine, ground = ground, harm = harm, pilot = assists.new(),
           engines = turbine.new(), steer = 0, thrust = { 0, 0 }, tilt = { { 0, 0 }, { 0, 0 } }, air = {} }
end

-- Inertia tensor times a vector.
local function imul(I, a) return v(I[1] * a.x + I[2] * a.y + I[3] * a.z, I[4] * a.x + I[5] * a.y + I[6] * a.z,
                                   I[7] * a.x + I[8] * a.y + I[9] * a.z) end
M.imul = imul

-- The lever (0 to 1) with both engines out: down far enough for the air to keep the rotors turning, then up near the
-- ground. spare = the most the rotors can lift, beyond the weight, as a share of it.
function M.autorotate(s, belly, climb, leverHold, n, spare)
  local slow = M.FLARE * math.max(0.1, spare) * M.G
  local wanted = -math.sqrt(M.TOUCH ^ 2 + 2 * slow * math.max(0, belly or 1e6))
  if belly and climb < wanted or s.flaring then
    s.flaring = true
    return math.max(0, math.min(1, leverHold + M.FLARE_GAIN * (wanted - climb)))
  end
  return math.max(0, math.min(1, M.AUTO_LEVER + M.AUTO_GAIN * (n - M.AUTO_SPEED)))
end

-- input = { forward, right, pedal, collective, throttle, brake, fuelled (false with an empty tank) }. body = { vel, w, f, u (world vectors), mid (centre of mass),
-- hubs = { front, rear } (positions in the same frame as mid), total (kg), I (inertia about mid), heights =
-- { front, rear } (each hub above the ground, nil when none found), belly (lowest point above the ground), z (height
-- above sea level) }. s.damage, when there is one, is earthFreightHeli/damage's record: a chipped rotor lifts less and
-- shakes, a lost one does nothing, and the engines give what they have left. Returns the total force F and moment T
-- about the centre of mass (newtons, world axes, gravity not included: the game adds its own) and a table of readings
-- for the gauges.
function M.update(s, input, body, dt)
  local rotor, mixer, assists = s.rotor, s.mixer, s.assists
  local rho = rotor.density(body.z or 0)
  local hurt = s.damage
  s.engines.health = hurt and hurt.engines or nil
  local engines = s.turbine.step(s.engines, rho / rotor.RHO0, input.fuelled ~= false, dt)
  local n = s.engines.n
  local omega = rotor.OMEGA * n
  local f, u, vel, w = body.f, body.u, body.vel, body.w
  local att = M.attitude(f, u, w)
  local onGround = body.belly ~= nil and body.belly < M.GROUND_CLEARANCE
  local air = body.wind and sub(vel, body.wind) or vel
  local flat = len(v(air.x, air.y, 0))
  -- The collective that holds the weight here, for the height assist.
  local need = body.total * M.G / 2 / math.max(u.z, 0.5)
  -- Each rotor's air from the last frame, less the climb itself (the climb assist handles that): flying along with
  -- the discs tipped forward, the air comes down through them and they need more collective for the same thrust.
  local leverHold = 1
  if omega > 1 then
    leverHold = 0
    for i, key in ipairs({ 'front', 'rear' }) do
      local air = s.air[i] or { vc = 0, side = flat }
      leverHold = leverHold + 0.5 * mixer.leverOf(rotor.collectiveFor(need / math.max(0.5, hurt and hurt.rotors[i] or 1), air.vc,
        air.side, body.heights and body.heights[key], rho, omega))
    end
  end
  leverHold = math.max(0, math.min(1, leverHold))
  local state = { pitch = att.pitch, roll = att.roll, pitchRate = att.pitchRate, rollRate = att.rollRate,
                  yawRate = att.yawRate, climb = vel.z, onGround = onGround }
  local cf, cr, pedal, lever = assists.step(s.pilot, input, state, leverHold, dt)
  local assisted, ready = s.pilot.mode == 'assisted', n >= s.turbine.READY and engines.lit > 0
  local wheels = s.ground.controls(input, { onGround = onGround, speed = dot(vel, f), ready = ready, assisted = assisted })
  s.steer = s.ground.steer(s.steer, wheels.steer, dt)
  if onGround or engines.lit > 0 then s.flaring = nil end
  if assisted then
    if onGround and not ready then
      lever = math.min(lever, assists.GROUND_LEVER)              -- no lift-off until the rotors are up to speed
    elseif onGround and wheels.taxi ~= 0 then
      lever, cf = lever + (leverHold - lever) * M.TAXI_LIFT * math.abs(wheels.taxi), 0
    elseif not onGround and engines.lit == 0 then
      local most = 2 * rotor.CT_SIGMA_MAX * rotor.solidity() * rho * rotor.area() * (omega * rotor.RADIUS) ^ 2
      lever = M.autorotate(s, body.belly, vel.z, leverHold, n, most / (body.total * M.G) - 1)
    end
    s.pilot.lever = lever
  end
  local front, rear = mixer.mix(lever, cf, cr, pedal, dot(air, f))
  front.forward, rear.forward = front.forward + wheels.taxi * M.TAXI_TILT, rear.forward + wheels.taxi * M.TAXI_TILT
  -- In Simulation, cant the upstream wake towards the other disc as
  -- airspeed builds. Use previous-frame induced velocity to avoid loop bias.
  local along = dot(air, f)
  local upstream = along >= 0 and 1 or 2
  local wake = 0
  if s.pilot.mode == 'off' and s.air[upstream] then
    local alignment = math.abs(along) / math.max(1, flat)
    wake = math.min(1.5, math.max(0, s.air[upstream].vi or 0) * 0.08)
      * math.min(1, math.abs(along)/25) * alignment
  end
  local F, T = v(0, 0, 0), v(0, 0, 0)
  local readings = { lever = lever, spool = n, rpm = omega * 30 / math.pi, onGround = onGround, power = 0,
    engines = engines, wheels = wheels, steer = s.steer }
  for i, cmd in ipairs({ front, rear }) do
    local key = i == 1 and 'front' or 'rear'
    local tilt = s.tilt[i]
    tilt[1] = M.lag(tilt[1], cmd.forward, M.TILT_LAG, dt)
    tilt[2] = M.lag(tilt[2], cmd.right, M.TILT_LAG, dt)
    local r = sub(body.hubs[key], body.mid)
    local n, vc, side, edge = M.hubAir(air, w, r, f, u, tilt[1], tilt[2])
    local out = rotor.step(cmd.theta, vc, side, body.heights and body.heights[key], rho, omega, i ~= upstream and wake or 0)
    local whole = hurt and hurt.rotors[i] or 1
    s.air[i] = { vc = vc - vel.z * n.z, side = side, vi = out.vi * whole }
    s.thrust[i] = M.lag(s.thrust[i], out.thrust * whole, whole > 0 and M.THRUST_LAG or 0, dt)
    local force = M.rotorForce(n, edge, s.thrust[i], out.hForce * whole, out.blowback)
    if hurt then
      local ahead, across = s.harm.shake(hurt, i, s.engines.n, omega, dt)
      force = add(force, add(mul(f, ahead), mul(cross(f, u), across)))
    end
    F = add(F, force)
    T = add(T, cross(r, force))
    readings[key] = { force = force, thrust = s.thrust[i], theta = cmd.theta, vrs = out.vrs, stalled = out.stalled }
    readings.power = readings.power + (whole > 0 and out.power or 0)
  end
  s.engines.load = readings.power
  F = add(F, M.drag(air, f, u, rho))
  T = sub(T, mul(imul(body.I, w), M.ANGULAR_DAMP * math.min(1, n)))
  return F, T, readings
end

return M
