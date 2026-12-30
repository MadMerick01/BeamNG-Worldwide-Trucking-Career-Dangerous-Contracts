-- Vehicle Lua: which parts of this vehicle are damaged, for the repair bill (partBill.lua in GE). A part is damaged,
-- as the game's own career sees it, once it is broken or bent past a threshold, or once it has failed (an engine, a
-- flat tyre, a leaking radiator or tank). How much more it is hit after that changes nothing: it is replaced once.
-- Built on Hobo's component probe (pull request 575). Returns { valid = true, parts = { [partPath] = row } } with only
-- the damaged parts, row = { id, name, value, why }, or { reason = '...' } when the game gives no part data.
local cache

-- A share of a part's beams bent this much, or this many broken, or a break group lost, and it needs replacing.
local BENT_RATIO, BENT_SHARE, BROKEN_BEAMS = 0.01, 0.01, 2

local function index(data)
  local t = { data = data, beams = data.beams, active = data.activeParts, defs = data.activePartsData, parts = {}, groups = {},
    devices = {}, tanks = {} }
  for path, id in pairs(data.activeParts) do
    local part = data.activePartsData[id]
    if part then
      local info = part.information or {}
      local slot = type(part.slotType) == 'string' and part.slotType:lower() or ''
      local helper = slot == 'main' or slot == 'paint_design' or slot == 'driver' or slot == 'config' or slot == 'metadata'
      t.parts[path] = { helper = helper or nil, id = id, name = info.name, value = tonumber(info.value), count = 0, groups = 0, seen = {} }
      for _, section in pairs(part) do
        if type(section) == 'table' and section.radiatorArea and not section.inertia then t.radiator = path end
      end
    end
  end
  for _, mesh in pairs(data.flexbodies or {}) do
    local p = t.parts[mesh.partPath]
    if p then p.flex = true end
  end
  for _, b in pairs(data.beams or {}) do
    local p = t.parts[b.partPath]
    if p then
      if b.beamType ~= 7 then
        p.count = p.count + 1
        local strength = b.beamStrength or math.huge
        if strength < math.huge or (b.beamDeform or math.huge) < strength then p.enabled = true end
      end
      if b.breakGroup then
        for _, g in ipairs(type(b.breakGroup) == 'table' and b.breakGroup or { b.breakGroup }) do
          if not p.seen[g] then
            p.seen[g], p.groups = true, p.groups + 1
            -- The game keys a lost group by the name before any ':' (Hobo's probe does the same).
            local key = tostring(g):match('^[^:]+') or ''
            t.groups[key] = t.groups[key] or {}
            table.insert(t.groups[key], b.partPath)
          end
        end
      end
    end
  end
  for _, p in pairs(t.parts) do p.seen = nil end
  for _, row in pairs(data.powertrain or {}) do
    if row.name and row.partPath then t.devices[row.name] = row.partPath end
  end
  for _, row in pairs(data.energyStorage or {}) do
    if row.name and row.partPath then t.tanks[row.name] = row.partPath end
  end
  return t
end

local function changed(d)
  if not cache or cache.data ~= d or cache.beams ~= d.beams or cache.active ~= d.activeParts or cache.defs ~= d.activePartsData then return true end
  return false
end

return function()
  local d = v and v.data
  if not d or not (d.activeParts and d.activePartsData and d.beams) then
    cache = nil
    return { reason = 'no part data' }
  end
  if not (beamstate and type(beamstate.deformedBeams) == 'table' and type(beamstate.brokenBreakGroups) == 'table') then
    return { reason = 'no part damage data' }
  end
  if changed(d) then cache = index(d) end
  local counts = {}
  local function tally(path)
    local p = path and cache.parts[path]
    if not p then return nil end
    counts[path] = counts[path] or { bent = 0, broken = 0, lost = 0 }
    return counts[path], p
  end
  for cid, ratio in pairs(beamstate.deformedBeams) do
    local b = d.beams[cid]
    if b and b.beamType ~= 7 then
      local n = tally(b.partPath)
      if n and type(ratio) == 'number' then
        if ratio >= BENT_RATIO then n.bent = n.bent + 1 end
        if ratio >= 0.9 then n.broken = n.broken + 1 end
      end
    end
  end
  for group, broken in pairs(beamstate.brokenBreakGroups) do
    if broken then
      for _, path in ipairs(cache.groups[tostring(group):match('^[^:]+') or ''] or {}) do
        local n = tally(path)
        if n then n.lost = n.lost + 1 end
      end
    end
  end
  local out = {}
  local function add(path, why, key)
    local p = path and cache.parts[path]
    if p then
      if not out[path] then out[path] = { id = p.id, name = p.name, value = p.value, helper = p.helper, why = why } end
    elseif key then
      out[key] = out[key] or { name = why, why = why }
    end
  end
  for path, n in pairs(counts) do
    local p = cache.parts[path]
    if p.flex then
      local beams = p.enabled and p.count or 0
      local bent = beams > 0 and (n.bent > beams * BENT_SHARE or n.broken > BROKEN_BEAMS)
      local lost = n.lost > 1 or (p.groups > 0 and n.lost == p.groups)
      if bent or lost then add(path, lost and 'broken' or 'bent') end
    end
  end
  -- Failures: they need the part replaced even with no dent showing.
  local function damaged(name) return damageTracker and damageTracker.getDamage('engine', name) == true end
  for _, name in ipairs({ 'engineLockedUp', 'engineHydrolocked', 'headGasketDamaged', 'rodBearingsDamaged', 'pistonRingsDamaged',
    'cylinderWallsMelted', 'blockMelted', 'catastrophicOverrevDamage', 'catastrophicOverTorqueDamage' }) do
    if damaged(name) then add(cache.devices.mainEngine, 'failed', '!engine') break end
  end
  if powertrain and powertrain.getDevices then
    for name, device in pairs(powertrain.getDevices() or {}) do
      if device.isBroken == true or (damageTracker and damageTracker.getDamage('powertrain', name) == true) then
        add(cache.devices[name], 'failed', '!device/' .. tostring(name))
      end
    end
  end
  if damaged('radiatorLeak') then add(cache.radiator, 'leaking', '!radiator') end
  for id, w in pairs(wheels and wheels.wheels or {}) do
    if w.isTireDeflated then
      local wheel = d.wheels and d.wheels[id]
      add(wheel and wheel.partPath, 'flat', '!tyre/' .. tostring(w.name or id))
    end
  end
  for name, tank in pairs(energyStorage and energyStorage.getStorages and energyStorage.getStorages() or {}) do
    if (tank.currentLeakRate or 0) > 0 then add(cache.tanks[name], 'leaking', '!tank/' .. tostring(name)) end
  end
  return { valid = true, parts = out }
end
