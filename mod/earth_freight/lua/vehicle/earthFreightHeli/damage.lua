-- earthFreightHeli/damage: what a knock does to the parts of MadMerick's EF-2 Packhorse that the game's own bending
-- metal can't show (docs/HELICOPTER.md, "Damage, failures and autorotation"): the rotor blades, the two engines and the
-- cockpit glass. The body, doors and wheel legs bend and tear by themselves, by the beams in ef_packhorse.jbeam. Pure
-- maths: no game calls. SI units.
local M = {}

-- One-line settings. Starting values; tune them after crashing.
-- Rotors. A blade that meets something loses health by how far in from the tip it struck, STRIKE_LEAST at the tip up to
-- STRIKE_MOST more at the hub, times how fast it turns. The same knock isn't counted again for STRIKE_AGAIN seconds.
-- Knocks never take a rotor below CHIPPED, which still flies. Only flying on into something throws the blades: DEEP_KNOCKS
-- knocks nearer the hub than DEEP (a share of the blade), each within DEEP_SECONDS of the one before.
M.STRIKE_LEAST, M.STRIKE_MOST, M.STRIKE_AGAIN = 0.1, 1, 0.2
M.CHIPPED, M.DEEP, M.DEEP_KNOCKS, M.DEEP_SECONDS = 0.6, 0.7, 3, 0.5
M.TURNING = 0.15          -- below this share of full speed the blades only touch
M.HUB_BENT = 0.45         -- metres its hub can move against the body before the blades go
-- Engines: a bent tower takes health from ENGINE_BENT metres, all of it at ENGINE_CRUSHED. Below FAIL one stops for good.
M.ENGINE_BENT, M.ENGINE_CRUSHED, M.FAIL = 0.05, 0.45, 0.35
M.GLASS_BENT = 0.06       -- metres a window frame bends before its glass cracks
-- A crash the body felt: this much energy bent into the metal (joules) with this change of speed (m/s) in SHOCK_SECONDS.
-- Both, because being moved by the game changes the speed but bends nothing.
M.SHOCK_ENERGY, M.SHOCK_SECONDS = 10000, 0.25
M.SHOCK_GLASS, M.SHOCK_ENGINE, M.SHOCK_ENGINE_HEALTH = 5, 7, 0.07     -- the last is health lost for each m/s over
M.SHAKE = 9000            -- newtons a badly chipped rotor shakes its hub with at full speed

-- Which nodes tell how each part has bent: how far each pair has moved nearer together or further apart.
M.PARTS = {
  hub1 = { { 'hubf', 's1fl' }, { 'hubf', 's1fr' }, { 'hubf', 's2fc' } },
  hub2 = { { 'hubr', 's4fl' }, { 'hubr', 's4fr' }, { 'hubr', 's5fc' } },
  engine1 = { { 'tfl', 's4rl' }, { 'tfl', 's5rl' }, { 'tbl', 's5rl' }, { 'tbl', 's4rl' }, { 'tfl', 'tbl' } },
  engine2 = { { 'tfr', 's4rr' }, { 'tfr', 's5rr' }, { 'tbr', 's5rr' }, { 'tbr', 's4rr' }, { 'tfr', 'tbr' } },
  cab = { { 's0fl', 's0rr' }, { 's0fr', 's0rl' }, { 'nml', 's0rl' }, { 'nmr', 's0rr' }, { 'nml', 'nmr' }, { 'nmc', 's0rc' } },
  l = { { 'dlp00', 'dlp21' }, { 'dlp01', 'dlp20' }, { 'dlp10', 'dlp11' } },
  r = { { 'drp00', 'drp21' }, { 'drp01', 'drp20' }, { 'drp10', 'drp11' } },
}
M.GLASS = { 'cab', 'l', 'r' }

local function apart(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end
local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- Everything whole. rest(name) = where a node stands in the undamaged helicopter, or nil.
function M.new(rest)
  local d = { rotors = { 1, 1 }, engines = { 1, 1 }, glass = {}, since = { 1e3, 1e3 }, deep = { 0, 0 }, sinceDeep = { 1e3, 1e3 }, phase = 0, pairs = {}, shocks = {} }
  for part, list in pairs(M.PARTS) do
    d.pairs[part] = {}
    for _, p in ipairs(list) do
      local a, b = rest(p[1]), rest(p[2])
      if a and b then table.insert(d.pairs[part], { p[1], p[2], apart(a, b) }) end
    end
  end
  return d
end

-- A blade of rotor i met something reach (0 at the hub to 1 at the tip) along it, with the rotor at share n of full
-- speed. Returns 'hit', 'lost' or nil when it was too slow or the same knock.
function M.strike(d, i, reach, n)
  if d.rotors[i] <= 0 or n < M.TURNING or d.since[i] < M.STRIKE_AGAIN then return nil end
  if reach < M.DEEP then
    d.deep[i] = (d.sinceDeep[i] <= M.DEEP_SECONDS and d.deep[i] or 0) + 1
    d.sinceDeep[i] = 0
  end
  d.since[i] = 0
  local left = d.rotors[i] - (M.STRIKE_LEAST + M.STRIKE_MOST * clamp(1 - reach, 0, 1)) * math.min(1, n)
  d.rotors[i] = d.deep[i] >= M.DEEP_KNOCKS and 0 or math.max(M.CHIPPED, left)
  return d.rotors[i] == 0 and 'lost' or 'hit'
end

-- How far a part has bent, in metres. now(name) = where a node is.
function M.bent(d, part, now)
  local most = 0
  for _, p in ipairs(d.pairs[part]) do
    local a, b = now(p[1]), now(p[2])
    if a and b then most = math.max(most, math.abs(apart(a, b) - p[3])) end
  end
  return most
end

-- The hardest change of speed felt lately, or 0 when the body bent too little for a crash. vel = velocity now, energy =
-- the energy bent into the metal so far.
function M.shock(d, vel, energy, dt)
  local list = d.shocks
  for _, s in ipairs(list) do s.age = s.age + dt end
  while list[1] and list[1].age > M.SHOCK_SECONDS do table.remove(list, 1) end
  local first, jolt = list[1], 0
  if first and energy - first.energy >= M.SHOCK_ENERGY then
    for _, s in ipairs(list) do jolt = math.max(jolt, apart(vel, s.vel)) end
  end
  list[#list + 1] = { age = 0, energy = energy, vel = { x = vel.x, y = vel.y, z = vel.z } }
  return jolt
end

-- One look at how the helicopter has bent. Returns a list of what has just happened: { what = 'rotor', 'engine' or
-- 'glass', which }.
function M.look(d, now, vel, energy, dt)
  local news = {}
  for i = 1, 2 do d.since[i], d.sinceDeep[i] = d.since[i] + dt, d.sinceDeep[i] + dt end
  local jolt = M.shock(d, vel, energy, dt)
  local fresh = math.max(0, jolt - (d.jolt or 0))      -- one crash is felt over many frames: only count it growing
  if jolt > 0 then d.jolt = math.max(jolt, d.jolt or 0) else d.jolt = nil end
  for i = 1, 2 do
    if d.rotors[i] > 0 and M.bent(d, 'hub' .. i, now) > M.HUB_BENT then
      d.rotors[i] = 0; news[#news + 1] = { what = 'rotor', which = i }
    end
    local was = d.engines[i]
    if was > 0 then
      local crushed = (M.bent(d, 'engine' .. i, now) - M.ENGINE_BENT) / (M.ENGINE_CRUSHED - M.ENGINE_BENT)
      local over = math.max(0, jolt - M.SHOCK_ENGINE)
      local health = math.min(was, 1 - clamp(crushed, 0, 1)) - math.min(over, fresh) * M.SHOCK_ENGINE_HEALTH
      d.engines[i] = health < M.FAIL and 0 or health
      if d.engines[i] == 0 then news[#news + 1] = { what = 'engine', which = i } end
    end
  end
  for _, pane in ipairs(M.GLASS) do
    if not d.glass[pane] and (jolt > M.SHOCK_GLASS or M.bent(d, pane, now) > M.GLASS_BENT) then
      d.glass[pane] = true; news[#news + 1] = { what = 'glass', which = pane }
    end
  end
  return news
end

-- The push (N, along the disc: forward, right) a chipped rotor shakes its hub with, once a turn. Nothing when whole or gone.
function M.shake(d, i, n, omega, dt)
  if i == 1 then d.phase = (d.phase + omega * dt) % (2 * math.pi) end
  local health = d.rotors[i]
  if health <= 0 or health >= 1 then return 0, 0 end
  local size = M.SHAKE * (1 - health) * n * n
  local way = i == 1 and 1 or -1
  return size * math.cos(d.phase), way * size * math.sin(d.phase)
end

return M
