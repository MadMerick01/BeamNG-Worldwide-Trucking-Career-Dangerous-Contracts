-- earthFreightHeli/turbine: the two engines of MadMerick's EF-2 Packhorse, the governor that holds the rotors at full
-- speed, and the rotor speed itself (docs/HELICOPTER.md, "Engines, turbine model, drivetrain and rotor speed governor").
-- The rotors speed up when the engines give more power than the blades take and slow down when they give less, so a
-- stopped engine, an empty tank and autorotation all follow from the same sum. Pure maths: no game calls. SI units.
local M = {}

-- One-line settings. Starting values; tune them after flying.
M.MAX_POWER = 2300e3             -- W from each engine at sea level
M.IDLE = 0.62                    -- gas generator speed at idle, as a share of full
M.START_SECONDS = 8              -- from the starter to idle
M.STAGGER = 4                    -- the second engine starts this long after the first
M.RUN_UP = 10                    -- seconds the governor takes to bring the rotors up to speed
M.LAG = 0.6                      -- seconds an engine takes to answer the governor
M.RUN_DOWN = 5                   -- seconds a stopped engine takes to lose most of its speed
M.LOSS = 0.96                    -- share of the power left after the gears
M.INERTIA = 16200                -- both rotors and their shafts, kg m2 at rotor speed
M.OMEGA = 240 * math.pi / 30     -- 240 rpm at 100%
M.GOVERNOR = 0.4                 -- seconds in which the governor aims to put a speed error right
M.MOST = 1.1                     -- the blades never turn faster than this share of full speed
M.BRAKE_BELOW, M.BRAKE = 0.4, 0.05   -- the rotor brake: engines off, below this share, it takes off this much a second
M.READY = 0.95                   -- rotor speed from which it may lift off
-- Fuel: kg for each kWh of work, and kg an hour for each engine just to keep it alight.
M.FUEL_PER_KWH, M.FUEL_IDLE = 0.30, 60
M.FUEL_KG_PER_LITRE = 0.85       -- it burns diesel, which turbines take happily

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- on = the pilot wants the engines running; n = rotor speed, want = the speed the governor holds, as shares of full;
-- load = the power the rotors took last frame (W).
function M.new()
  return { on = false, since = 0, n = 0, want = 0, load = 0, engines = { { ng = 0, lit = false }, { ng = 0, lit = false } } }
end

-- Everything at full speed at once (after a reset in flight).
function M.runUp(s)
  s.on, s.since, s.n, s.want = true, 1e3, 1, 1
  for _, e in ipairs(s.engines) do e.ng, e.lit = 0.9, true end
end

-- The most one engine gives at gas generator speed ng, and the speed that gives this much.
function M.available(ng, thin) return M.MAX_POWER * thin * clamp((ng - 0.6) / 0.4, 0, 1) ^ 1.5 end
function M.speedFor(power, thin) return 0.6 + 0.4 * clamp(power / (M.MAX_POWER * thin), 0, 1) ^ (1 / 1.5) end

-- Whether a starter is turning an engine that has yet to light.
function M.starting(s, fuelled)
  for i, e in ipairs(s.engines) do
    if s.on and fuelled and not e.lit and (s.health and s.health[i] or 1) > 0 then return true end
  end
  return false
end

-- One step. s.health (each engine's, 0 to 1, or nil for sound ones): a damaged engine gives less, and one at 0 never
-- lights again. air = density as a share of sea level's; fuelled = whether there is fuel. Moves s.n and returns
-- { power (W from both), flow (kg/s), ng (the average), lit (how many run), starting }.
function M.step(s, air, fuelled, dt)
  s.since = s.on and s.since + dt or 0
  local thin = math.max(0.1, air) ^ 0.8
  local lit = 0
  for i, e in ipairs(s.engines) do
    local health = s.health and s.health[i] or 1
    if not s.on or not fuelled or health <= 0 then
      e.lit, e.ng = false, e.ng * math.exp(-3 * dt / M.RUN_DOWN)
    elseif not e.lit and s.since >= (i - 1) * M.STAGGER then
      e.ng = math.min(M.IDLE, e.ng + M.IDLE * dt / M.START_SECONDS)
      e.lit = e.ng >= M.IDLE
    end
    if e.lit then lit = lit + 1 end
  end
  -- The governor: the power the blades take, plus what brings the rotors to the speed it holds.
  s.want = lit > 0 and math.min(1, math.max(s.want, s.n) + dt / M.RUN_UP) or 0
  local KE = M.INERTIA * M.OMEGA * M.OMEGA                 -- twice the energy at full speed
  local rise = lit > 0 and s.want < 1 and 1 / M.RUN_UP or 0
  local demand = lit > 0 and math.max(0, s.load + KE * math.max(s.n, 0.05) * ((s.want - s.n) / M.GOVERNOR + rise)) / M.LOSS or 0
  local power, ng = 0, 0
  for i, e in ipairs(s.engines) do
    if e.lit then
      local target = math.max(M.IDLE, M.speedFor(demand / lit, thin))
      e.ng = e.ng + (target - e.ng) * math.min(1, dt / M.LAG)
      power = power + math.min(demand / lit, M.available(e.ng, thin) * (s.health and s.health[i] or 1))
    end
    ng = ng + e.ng / #s.engines
  end
  local energy = 0.5 * KE * s.n * s.n + (power * M.LOSS - s.load) * dt
  s.n = clamp(math.sqrt(math.max(0, 2 * energy / KE)), 0, M.MOST)
  if lit == 0 and s.n < M.BRAKE_BELOW then s.n = math.max(0, s.n - M.BRAKE * dt) end
  return { power = power, ng = ng, lit = lit, starting = M.starting(s, fuelled), flow = (power / 1000 * M.FUEL_PER_KWH + lit * M.FUEL_IDLE) / 3600 }
end

return M
