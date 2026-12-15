-- Overture business tiles use the same naming, size and local grid as GeoNames.
local location = require('earthFreight/location')
local places = require('earthFreight/places')
local M = { CACHE_TILES = 12, CACHE_RECORDS = 75000, diagnostics = false }
local STEP, CELL = places.TILE_DEGREES, places.CELL_DEGREES
local COLS = 360 / CELL
local floor = math.floor

local function readTile(key)
  local path = 'earthFreight/freightCatalogTiles/' .. key
  local rows = require(path)
  package.loaded[path] = nil
  return rows
end

function M.new(index, read, capacity)
  if not index then
    local ok, bundled = pcall(require, 'earthFreight/freightCatalogTiles/index')
    if not ok then return nil end
    index = bundled
  end
  read, capacity = read or readTile, capacity or M.CACHE_TILES
  local cache, count, clock, records, evictions = {}, 0, 0, 0, 0
  local catalog = { release = index.release }

  -- Keep small answers independently of the tile LRU. A dense query can span
  -- more records than the entire cache. Never memoize arbitrary predicates.
  local answers, cursor = {}, 0
  local hits, misses, loads, searches, elapsed, reused = 0, 0, 0, 0, 0, 0
  function catalog:cacheStats()
    return { tiles = count, records = records, evictions = evictions, hits = hits, misses = misses,
      loads = loads, searches = searches, seconds = elapsed, reused = reused }
  end

  local function tile(key)
    if not index.tiles[key] then return nil end
    clock = clock + 1
    local entry = cache[key]
    if entry then hits = hits + 1; entry.used = clock; return entry.cells end
    misses = misses + 1
    local ok, rows = pcall(read, key)
    if not ok or type(rows) ~= 'string' then return nil end
    loads = loads + 1
    entry = { cells = {}, used = clock, records = 0 }
    for id, y, x, kind, name in rows:gmatch('([0-9a-f]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\n]+)\n') do
      local place = places.business(id, name, tonumber(y), tonumber(x), index.categories[tonumber(kind)])
      if place then
        place.catalog = true
        local cell = floor(place.latitude / CELL) * COLS + floor(place.longitude / CELL) % COLS
        local bucket = entry.cells[cell] or {}
        entry.cells[cell] = bucket
        bucket[#bucket + 1] = place
        entry.records = entry.records + 1
      end
    end
    if entry.records > M.CACHE_RECORDS then return entry.cells end
    while count >= capacity or records + entry.records > M.CACHE_RECORDS do
      local oldest
      for k, value in pairs(cache) do
        if not oldest or value.used < cache[oldest].used then oldest = k end
      end
      records, evictions = records - cache[oldest].records, evictions + 1
      cache[oldest] = nil
      count = count - 1
    end
    count = count + 1
    cache[key], records = entry, records + entry.records
    return entry.cells
  end

  local function before(rank, metres, id, b)
    if rank ~= b.rank then return rank < b.rank end
    return metres < b.metres or metres == b.metres and id < b.place.id
  end

  function catalog:within(point, minKm, maxKm, limit, exclude, rank, eligible, policy, visit)
    if not location.valid(point) then return {} end
    local memo = not visit and limit and limit > 0 and limit <= 12 and (policy or not (rank or eligible))
    if memo then
      for _, q in ipairs(answers) do
        if q.lat == point.latitude and q.lon == point.longitude and q.lo == minKm and q.hi == maxKm
            and q.limit == limit and q.exclude == exclude and q.rank == rank and q.policy == policy then
          reused = reused + 1
          return q.rows
        end
      end
    end
    searches = searches + 1
    local started = M.diagnostics and os.clock()
    local found, touched = {}, {}
    local function consider(place, metres)
      local score = rank and rank(place)
      if limit and limit > 0 then
        if #found == limit and not before(score, metres, place.id, found[limit]) then return end
        for i, row in ipairs(found) do
          if row.place.id == place.id then
            if not before(score, metres, place.id, row) then return end
            table.remove(found, i)
            break
          end
        end
        local i = #found + 1
        while i > 1 and before(score, metres, place.id, found[i-1]) do i = i - 1 end
        table.insert(found, i, { place = place, metres = metres, rank = score })
        found[limit+1] = nil
      else
        found[#found + 1] = { place = place, metres = metres, rank = score }
      end
    end
    local angular = maxKm / places.ROAD_FACTOR / 6371
    local degrees = math.deg(angular)
    local south = math.max(-90, point.latitude - degrees)
    local north = math.min(90, point.latitude + degrees)
    local ratio = math.sin(angular) / math.cos(math.rad(point.latitude))
    local half = (math.abs(point.latitude) + degrees >= 90 or ratio >= 1) and 180 or math.deg(math.asin(ratio))
    local west = floor((point.longitude - half) / CELL)
    local east = math.min(west + COLS - 1, floor((point.longitude + half) / CELL))
    for tileY = floor(south / STEP), math.min(90 / STEP - 1, floor(north / STEP)) do
      for tileX = floor(west * CELL / STEP), floor(east * CELL / STEP) do
        local key = places.tileKey(tileY * STEP, tileX * STEP)
        local cells = touched[key]
        if cells == nil then cells = tile(key) or false; touched[key] = cells end
        if cells then
          local tileSouth, tileWest = tileY * STEP / CELL, tileX * STEP / CELL
          local tileNorth = tileSouth + STEP / CELL - (tileY == 90 / STEP - 1 and 0 or 1)
          for y = math.max(tileSouth, floor(south / CELL)), math.min(tileNorth, floor(north / CELL)) do
            for x = math.max(tileWest, west), math.min(tileWest + STEP / CELL - 1, east) do
              for _, place in ipairs(cells[y * COLS + x % COLS] or {}) do
                local metres = places.roadEstimate(point, place)
                if place.id ~= exclude and metres and (minKm == 0 or metres > minKm * 1000) and metres <= maxKm * 1000
                    and (not eligible or eligible(place, metres)) then
                  if visit then visit(place, metres) else consider(place, metres) end
                end
              end
            end
          end
        end
      end
    end
    if started then elapsed = elapsed + os.clock() - started end
    if visit then return end
    if memo then
      cursor = cursor % 24 + 1
      answers[cursor] = { lat = point.latitude, lon = point.longitude, lo = minKm, hi = maxKm,
        limit = limit, exclude = exclude, rank = rank, policy = policy, rows = found }
    end
    if limit and limit > 0 then return found end
    table.sort(found, function(a, b)
      if a.rank ~= b.rank then return a.rank < b.rank end
      return a.metres == b.metres and a.place.id < b.place.id or a.metres < b.metres
    end)
    local nearest, ids = {}, {}
    for _, row in ipairs(found) do
      local id = row.place.id
      if not ids[id] then
        nearest[#nearest + 1] = row
        if #nearest == limit then break end
        ids[id] = true
      end
    end
    return nearest
  end
  return catalog
end

return M
