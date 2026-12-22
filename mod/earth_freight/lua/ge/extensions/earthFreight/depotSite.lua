-- Earth Forest rows handle both visuals and collision. Scope suppression to authored vegetation/prop groups.
local layout = require('earthFreight/depotLayout')
local M = {}
local removable = {
  deciduous = true, conifer = true, pine_west = true, oak_west = true, palm = true, juniper = true,
  creosote = true, tropical = true, shrub = true, desert_shrub = true, tuft = true, fern = true,
  deciduous_clump = true, conifer_clump = true, oak_west_clump = true, mediterranean_clump = true,
  eucalyptus = true, eucalyptus_clump = true, poplar = true,
  oak = true, beech = true, birch = true, pine = true, fir = true, redwood = true,
  cypress = true, olive = true, holm_oak = true, leafoff_n = true, leafoff_s = true,
  mediterranean = true, nz_broadleaf = true, nz_evergreen = true, nz_pine = true, nz_palm = true,
  nz_shrub_north = true, nz_shrub_south = true,
  rock = true, desert_rock = true, slope_rock = true,
  bench = true, bin = true, picnictable = true, picnicgrill = true,
}

-- A group the depot may clear: one of ours, or a tree group Earth itself lists (trees.TREE_GROUPS), so a new kind of
-- tree Earth adds is cleared too.
local function clearable(group, trees)
  return removable[group] == true or (trees and type(trees.TREE_GROUPS) == 'table' and trees.TREE_GROUPS[group] == true) or false
end
M.clearable = clearable

function M.new(modules)
  local regions = {}
  -- previousGroups: Earth's trees.suppressGroups as we found it. Earth asks trees.suppress only about the groups in
  -- suppressGroups (navgraph sets it to its signal groups with its own suppress), so ours is only asked about trees
  -- once our groups are in it too (issue 391: the yard's plants were never asked about, and stayed).
  local hooked, previous, previousGroups, ourGroups
  local site = {}

  local function refresh(t, region)
    if not t then return end
    -- Legacy forests are scoped to the live anchor. Geo forests use a nil tile anchor with world-space centres.
    t.refreshNear(region.anchorId, region.frame.x, region.frame.y, region.radius)
    t.refreshNear(nil, region.frame.x, region.frame.y, region.radius)
    -- Earth 1.10's refreshNear marks rows but does not wake an idle update pass. Refreshing a group
    -- with no rows wakes that pass without requesting a rescan of the entire forest.
    if t.refresh then t.refresh('earthFreightDepotWake') end
  end

  local function suppress(group, x, y)
    if previous and (previousGroups == nil or previousGroups[group]) and previous(group, x, y) then return true end
    local trees, state = modules()
    if not clearable(group, trees) then return false end
    if not state then return false end
    for _, r in pairs(regions) do
      if state.anchor == r.anchor and math.abs(x - r.frame.x) <= r.radius and math.abs(y - r.frame.y) <= r.radius then
        local px, py = layout.localPoint(r.frame, x, y)
        if layout.contains(r.rects, px, py, 0.005) then return true end
      end
    end
    return false
  end

  function site:supported()
    local trees, state = modules()
    return trees and type(trees.refreshNear) == 'function' and type(trees.hiders) == 'table'
      and state and state.anchor ~= nil or false
  end

  -- Earth can replace its own traffic-sign callback. Reinstall our wrapper around the new owner,
  -- without restoring stale callbacks or changing the behavior of their groups.
  -- The groups Earth asks our suppress about: what it asked before (nil: every group) and every group we clear.
  local function groupsFor(t, found)
    if found == nil then return nil end
    local all = {}
    for g, on in pairs(found) do all[g] = on end
    for g in pairs(removable) do all[g] = true end
    for g, on in pairs(type(t.TREE_GROUPS) == 'table' and t.TREE_GROUPS or {}) do if on then all[g] = true end end
    return all
  end
  local function unhook(t)
    if t and t.suppress == suppress then t.suppress = previous end
    if t and ourGroups ~= nil and t.suppressGroups == ourGroups then t.suppressGroups = previousGroups end
  end

  function site:sync()
    local t = modules()
    if not self:supported() or not next(regions) then return end
    if hooked == t and t.suppress == suppress and t.suppressGroups == ourGroups then return end
    if hooked and hooked ~= t then unhook(hooked) end
    -- Earth (navgraph) puts in its own suppress and groups a few times a minute: wrap the new pair again.
    if t.suppress ~= suppress then previous, previousGroups = t.suppress, t.suppressGroups
    elseif t.suppressGroups ~= ourGroups then previousGroups = t.suppressGroups end
    hooked = t
    ourGroups = groupsFor(t, previousGroups)
    t.suppress, t.suppressGroups = suppress, ourGroups
    for _, r in pairs(regions) do refresh(t, r) end
  end

  function site:set(key, frame, count, design)
    if not self:supported() then return false end
    local trees, state = modules()
    local old = regions[key]
    if old and old.anchor == state.anchor and old.frame == frame then self:sync(); return true end
    local r = { frame = frame, rects = layout.rectangles(count, design), radius = layout.radius(count, design),
      anchorId = state.anchorId, anchor = state.anchor }
    regions[key] = r
    self:sync()
    if old and old.anchor == state.anchor then refresh(trees, old) end
    refresh(trees, r)
    return true
  end

  function site:remove(key)
    local r = regions[key]
    if not r then return end
    regions[key] = nil
    local _, state = modules()
    if not next(regions) then unhook(hooked) end
    if state and state.anchor == r.anchor then refresh(hooked, r) end
    if not next(regions) then hooked, previous, previousGroups, ourGroups = nil, nil, nil, nil end
  end

  -- Current Earth exposes debugTiles rather than itemsNear. Iterate only live
  -- rows in nearby tiles. Never mutate packed data or keep a tile reference.
  local function nearby(frame,radius)
    local trees,state,geo=modules()
    if not trees then return {} end
    if trees.itemsNear then return trees.itemsNear(frame.x,frame.y,radius) end
    if not (trees.debugTiles and state and trees.STRIDE==8) then return {} end
    local rows={}
    for key,t in pairs(trees.debugTiles()) do
      if t.made and t.solid and t.f and t.s and t.s>=8 and t.cx and t.cy and not t.drop and not t.ghost
          and math.abs(t.cx-frame.x)<=radius+128 and math.abs(t.cy-frame.y)<=radius+128
          and ((t.geo and t.pl and geo and geo.apply) or (not t.geo and t.anchor==state.anchorId)) then
        local groups=t.groups or {'deciduous','conifer','shrub','rock'}
        for i,item in pairs(t.made) do
          if item and type(i)=='number' and i>=1 and i<=t.n then
            local b=(i-1)*t.s
            local x,y,z=t.f[b+2],t.f[b+3],t.f[b+4]
            if t.geo then x,y,z=geo.apply(t.madePl or t.pl,x,y,z) end
            if math.abs(x-frame.x)<=radius and math.abs(y-frame.y)<=radius then
              rows[#rows+1]={id=tostring(key)..'/'..i,x=x,y=y,z=z,solid=t.solid[i],
                group=groups[t.f[b+1]+1] or 'unknown'}
            end
          end
        end
      end
    end
    return rows
  end

  -- Read-only classification. Never install a hider for an unconfirmed preview.
  function site:inspect(frame,count,design,cache)
    local items={}
    local rects=layout.rectangles(count,design)
    local rows=cache and cache.rows or nearby(frame,cache and 360 or layout.radius(count,design))
    if cache then cache.rows=rows end
    for _,row in ipairs(rows) do
      local x,y=layout.localPoint(frame,row.x,row.y)
      local free=clearable(row.group,modules())
      if layout.contains(rects,x,y,0.005) and (row.solid or free) then
        items[#items+1]={category=row.group,id=row.id,x=x,y=y,surface=row.z,solid=row.solid,clearable=free}
      end
    end
    return items
  end

  function site:remaining(key, now)
    local r, t = regions[key], modules()
    if not r or not (t and (t.itemsNear or t.debugTiles)) then return end
    if now and r.scanAt and now < r.scanAt + 0.65 then return r.groups, r.removableCount, r.protectedSolid end
    local started = os.clock()
    local groups, removableCount, protectedSolid, blocks = {}, 0, 0, {}
    for _, row in ipairs(nearby(r.frame,r.radius)) do
      local x, y = layout.localPoint(r.frame, row.x, row.y)
      if layout.contains(r.rects, x, y, 0.005) then
        groups[row.group] = (groups[row.group] or 0) + 1
        local free = clearable(row.group, t)
        if free and row.solid then removableCount = removableCount + 1
        elseif not free and row.solid then protectedSolid = protectedSolid + 1 end
        if row.solid and #blocks < 16 then
          blocks[#blocks + 1] = { category = row.group, x = x, y = y, worldX = row.x, worldY = row.y,
            surface = row.z, id = row.id, clearable = free }
        end
      end
    end
    if now and removableCount > 0 and (not r.checkedAt or now >= r.checkedAt + 12) then
      r.checkedAt = now
      refresh(t, r)
    end
    r.scanAt, r.groups, r.removableCount, r.protectedSolid = now, groups, removableCount, protectedSolid
    r.obstructions = blocks
    r.scanMs = (os.clock() - started) * 1000
    return groups, removableCount, protectedSolid
  end

  function site:diagnostics(key)
    local r = regions[key]
    if not r then return end
    return { groups = r.groups, remainingRemovable = r.removableCount, protectedSolid = r.protectedSolid,
      obstructions = r.obstructions, lastRefresh = r.checkedAt, scanMs = r.scanMs }
  end

  function site:active(key) return regions[key] ~= nil end
  return site
end

return M
