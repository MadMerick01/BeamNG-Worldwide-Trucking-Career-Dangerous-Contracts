-- earthFreightPlane/damage: what a knock does to MadMerick's EF-3 Jahash (docs/PLANE.md, "Damage"). The metal bends by
-- itself, by the beams in ef_jahash.jbeam. This looks at how far each part has bent out of place and what the wings and the
-- propeller have met, and says how well each still works and when it tears off. Pure maths: no game calls. SI units.
local heli = require('earthFreightHeli/damage')        -- a propeller blade's knocks and a crash's jolt are the Waler's
local M = {}

-- One-line settings. Starting values; tune them after crashing.
-- Each part: the nodes that show how far it has moved, against the cabin or against another part (against), the metres it
-- can bend before it works less well, and those at which it tears off.
M.PIECES = {
  tip_l = { nodes = { 'wl3ft', 'wl3rb' }, against = { 'wl1ft', 'wl1rb' }, bent = 0.3, torn = 1.0 },
  tip_r = { nodes = { 'wr3ft', 'wr3rb' }, against = { 'wr1ft', 'wr1rb' }, bent = 0.3, torn = 1.0 },
  wing_l = { nodes = { 'wl1ft', 'wl1rb' }, bent = 0.12, torn = 0.55 },
  wing_r = { nodes = { 'wr1ft', 'wr1rb' }, bent = 0.12, torn = 0.55 },
  tail = { nodes = { 'elm', 'erm' }, against = { 't1rl', 't1rr' }, bent = 0.12, torn = 0.55 },
}
M.ORDER = { 'wing_l', 'wing_r', 'tip_l', 'tip_r', 'tail' }
M.HOLDS = { wing_l = 'tip_l', wing_r = 'tip_r' }       -- a wing takes its tip with it
-- A wing that meets something thin, such as a pole, between its nodes. A knock at KNOCK_SPEED takes KNOCK of a part's health,
-- less by the square of the speed below that and none below KNOCK_SLOW. One knock never takes it below KNOCKED; one more
-- after that tears it off.
M.KNOCK, M.KNOCK_SPEED, M.KNOCK_SLOW, M.KNOCK_AGAIN, M.KNOCKED = 0.75, 50, 13, 0.2, 0.25
M.TIP_FROM = 4.75                -- metres out: beyond this the tip is hit, inside it the wing
-- The engine: a crushed nose takes health from ENGINE_BENT metres, all of it at ENGINE_CRUSHED. Below FAIL it stops for good.
M.ENGINE_BENT, M.ENGINE_CRUSHED, M.FAIL = 0.1, 0.6, 0.35
M.SHOCK_ENGINE, M.SHOCK_ENGINE_HEALTH = 9, 0.07        -- a jolt this hard (m/s) hurts it, and by this much for each m/s over
M.HUB_BENT = 0.5                 -- metres the hub can move before the propeller is smashed
M.GLASS_BENT, M.SHOCK_GLASS = 0.12, 6
M.SHAKE = 8000                   -- newtons a chipped propeller shakes the nose with at full speed

M.ENGINE_NODES, M.GLASS_NODES = { 'n0fl', 'n0fr', 'n0rl', 'n0rr' }, { 'c0rl', 'c0rr', 'n2rl', 'n2rr' }

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end
local function minus(a, b) return { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z } end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function unit(a) local l = math.sqrt(dot(a, a)); return { x = a.x / l, y = a.y / l, z = a.z / l } end

-- Where a node is, seen from the cabin's floor: across, along and up. nil when the nodes it goes by aren't there.
local function view(at)
  local o, l, r, top = at('c1fc'), at('c1fl'), at('c1fr'), at('c1rc')
  if not (o and l and r and top) then return nil end
  local a, u = unit(minus(l, r)), minus(top, o)
  local d = dot(u, a)
  u = unit({ x = u.x - a.x * d, y = u.y - a.y * d, z = u.z - a.z * d })
  local b = { x = u.y * a.z - u.z * a.y, y = u.z * a.x - u.x * a.z, z = u.x * a.y - u.y * a.x }
  return function(name)
    local p = at(name)
    if not p then return nil end
    p = minus(p, o)
    return { x = dot(p, a), y = dot(p, b), z = dot(p, u) }
  end
end

-- Everything whole. rest(name) = where a node stands in the undamaged aircraft, or nil.
function M.new(rest)
  local d = { health = { engine = 1 }, torn = {}, since = { l = 1e3, r = 1e3 }, home = {}, rotors = { 1 }, deep = { 0 },
              shocks = {}, glass = false, phase = 0 }
  -- The Waler's blade maths keeps these by rotor.
  d.prop = { rotors = d.rotors, deep = d.deep, since = { 1e3 }, sinceDeep = { 1e3 } }
  local from = view(rest)
  local function keep(list) for _, n in ipairs(list or {}) do d.home[n] = from and from(n) end end
  for name, p in pairs(M.PIECES) do d.health[name] = 1; keep(p.nodes); keep(p.against) end
  keep(M.ENGINE_NODES); keep(M.GLASS_NODES); keep({ 'hub' })
  return d
end

-- The mean move of some nodes from where they belong.
local function moved(d, seen, list)
  local x, y, z, n = 0, 0, 0, 0
  for _, name in ipairs(list or {}) do
    local now, home = seen(name), d.home[name]
    if now and home then x, y, z, n = x + now.x - home.x, y + now.y - home.y, z + now.z - home.z, n + 1 end
  end
  if n == 0 then return { x = 0, y = 0, z = 0 } end
  return { x = x / n, y = y / n, z = z / n }
end
local function bend(d, seen, nodes, against)
  local m = minus(moved(d, seen, nodes), moved(d, seen, against))
  return math.sqrt(dot(m, m))
end

local function tear(d, name, news)
  if d.torn[name] then return end
  d.torn[name], d.health[name] = true, 0
  news[#news + 1] = name
  local tip = M.HOLDS[name]
  if tip then d.torn[tip], d.health[tip] = true, 0 end
end

-- The left ('l') or right ('r') wing met something out metres along it, at speed m/s. Returns what was hit and whether it
-- tore off, or nil when it was too slow or the same knock.
function M.knock(d, side, out, speed)
  local name = (out >= M.TIP_FROM and 'tip_' or 'wing_') .. side
  if d.torn[name] or speed < M.KNOCK_SLOW or d.since[side] < M.KNOCK_AGAIN then return nil end
  d.since[side] = 0
  local loss = M.KNOCK * math.min(1, (speed / M.KNOCK_SPEED) ^ 2)
  if d.health[name] <= M.KNOCKED then tear(d, name, {}); return name, true end
  d.health[name] = math.max(M.KNOCKED, d.health[name] - loss)
  return name, false
end

-- The propeller met something reach (0 at the hub to 1 at the tip) along a blade, at share n of full speed. Returns 'hit',
-- 'lost' or nil, as the Waler's rotors do.
function M.strike(d, reach, n) return heli.strike(d.prop, 1, reach, n) end

-- One look at how it has bent. at(name) = where a node is; vel = velocity; energy = what has been bent into the metal so far.
-- Returns a list of what has just gone: a piece's name when it tears off, or 'prop', 'engine' or 'glass'.
function M.look(d, at, vel, energy, dt)
  local news = {}
  for k, s in pairs(d.since) do d.since[k] = s + dt end
  d.prop.since[1], d.prop.sinceDeep[1] = d.prop.since[1] + dt, d.prop.sinceDeep[1] + dt
  local jolt = heli.shock(d, vel, energy, dt)
  local fresh = math.max(0, jolt - (d.jolt or 0))      -- one crash is felt over many frames: only count it growing
  d.jolt = jolt > 0 and math.max(jolt, d.jolt or 0) or nil
  local seen = view(at)
  if not seen then return news end
  for _, name in ipairs(M.ORDER) do
    if not d.torn[name] then
      local p = M.PIECES[name]
      local far = bend(d, seen, p.nodes, p.against)
      if far >= p.torn then tear(d, name, news)
      else d.health[name] = math.min(d.health[name], 1 - 0.8 * clamp((far - p.bent) / (p.torn - p.bent), 0, 1)) end
    end
  end
  if d.rotors[1] > 0 and bend(d, seen, { 'hub' }) > M.HUB_BENT then d.rotors[1] = 0; news[#news + 1] = 'prop' end
  local was = d.health.engine
  if was > 0 then
    local crushed = clamp((bend(d, seen, M.ENGINE_NODES) - M.ENGINE_BENT) / (M.ENGINE_CRUSHED - M.ENGINE_BENT), 0, 1)
    local health = math.min(was, 1 - crushed) - math.min(math.max(0, jolt - M.SHOCK_ENGINE), fresh) * M.SHOCK_ENGINE_HEALTH
    d.health.engine = health < M.FAIL and 0 or health
    if d.health.engine == 0 then news[#news + 1] = 'engine' end
  end
  if not d.glass and (jolt > M.SHOCK_GLASS or bend(d, seen, M.GLASS_NODES) > M.GLASS_BENT) then d.glass = true; news[#news + 1] = 'glass' end
  return news
end

-- Tells flight.lua, through its controls c, how much of the wings, tail and propeller is left.
function M.fly(d, c)
  c.whole, c.lost = c.whole or {}, c.lost or {}
  for i = 1, 20 do
    local name = ((i - 1) % 10 >= 6 and 'tip_' or 'wing_') .. (i <= 10 and 'l' or 'r')
    c.whole[i], c.lost[i] = d.health[name], d.torn[name] or nil
  end
  c.tail, c.blades = d.health.tail, d.rotors[1]
end

-- The push (N, right and up) a chipped propeller shakes the nose with. Nothing when it is whole or gone.
function M.shake(d, n, omega, dt)
  local health = d.rotors[1]
  if health <= 0 or health >= 1 then return 0, 0 end
  d.phase = (d.phase + omega * n * dt) % (2 * math.pi)
  local size = M.SHAKE * (1 - health) * n * n
  return size * math.cos(d.phase), size * math.sin(d.phase)
end

return M
