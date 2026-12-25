-- earthFreightPlane/body: carries the EF-3 Jahash's air forces (flight.lua, in the aircraft's own axes) into the game's
-- world for one frame. A frame is long for an aeroplane: its roll and pitch settle within a few hundredths of a second. So
-- the forces are worked out several times within it, each time for the speed and spin the last push gave, and the frame's
-- whole push comes back as one. That keeps it steady at 20 frames a second. Pure maths: no game calls.
local M = {}

M.STEP = 0.005                   -- seconds: no force is held longer than this
M.MOST_STEPS = 24

-- The density of the air at a height above sea level (kg/m3).
function M.density(height) return 1.225 * math.max(0.1, 1 - 2.25577e-5 * math.max(-500, height)) ^ 4.2559 end

-- fly = a step from flight.new(); load = { mass, aft, height } of the centre of mass; b = { vel, w (world), f, u (unit nose
-- and up), I (inertia, world axes, 3x3), rho, agl }; c = the surfaces and power, as flight.lua wants them. solve =
-- earthFreightHeli/flight.solve3. Returns the change of speed and of spin (world axes) over dt from the air and the
-- propeller, not gravity, and the last forces.
function M.push(fly, load, b, c, dt, solve)
  local f, u = b.f, b.u
  -- The aircraft's right: nose x up.
  local sx, sy, sz = f.y * u.z - f.z * u.y, f.z * u.x - f.x * u.z, f.x * u.y - f.y * u.x
  local function onto(a) return a.x * f.x + a.y * f.y + a.z * f.z, a.x * sx + a.y * sy + a.z * sz, -(a.x * u.x + a.y * u.y + a.z * u.z) end
  local function out(x, y, z) return { x = f.x * x + sx * y - u.x * z, y = f.y * x + sy * y - u.y * z, z = f.z * x + sz * y - u.z * z } end
  local U, V, W = onto(b.vel)
  local p, q, r = onto(b.w)
  local gx, gy, gz = -9.81 * f.z, -9.81 * sz, 9.81 * u.z
  local n = math.max(1, math.min(M.MOST_STEPS, math.ceil(dt / M.STEP)))
  local h = dt / n
  local dvx, dvy, dvz, dwx, dwy, dwz = 0, 0, 0, 0, 0, 0
  local air, got = { rho = b.rho, agl = b.agl }, nil
  for _ = 1, n do
    air.u, air.v, air.w, air.p, air.q, air.r = U, V, W, p, q, r
    got = fly(load, air, c, h)
    local ax, ay, az = got.x / load.mass, got.y / load.mass, got.z / load.mass
    local turn = solve(b.I, out(got.roll, got.pitch, got.yaw)) or { x = 0, y = 0, z = 0 }
    dvx, dvy, dvz = dvx + ax * h, dvy + ay * h, dvz + az * h
    dwx, dwy, dwz = dwx + turn.x * h, dwy + turn.y * h, dwz + turn.z * h
    local P, Q, R = onto(turn)
    U, V, W = U + (ax + gx + r * V - q * W) * h, V + (ay + gy + p * W - r * U) * h, W + (az + gz + q * U - p * V) * h
    p, q, r = p + P * h, q + Q * h, r + R * h
  end
  return out(dvx, dvy, dvz), { x = dwx, y = dwy, z = dwz }, got
end

return M
