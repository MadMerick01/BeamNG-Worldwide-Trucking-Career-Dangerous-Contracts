-- Business discovery and nearby freight doors and signs.
local location = require('earthFreight/location')
local places = require('earthFreight/places')
local pickups = require('earthFreight/pickups')
local jobs = require('earthFreight/jobs')
local depotFreight = require('earthFreight/depotFreight')
local M = {}
local catalogConfig = require('earthFreight/freightCatalog')
-- Metres and seconds. Door lookup and collection retain their own limits.
local LOCAL_RADIUS, REFRESH, SCENE_RANGE, REMOVE_RANGE = 1500, 500, 600, 800
local SCAN_SECONDS, WORK_SECONDS, COMPASS_MOVE = 1, 0.25, 100
local SEARCH_RADIUS, DOOR_RANGE = 3000, 500
local EXPANSION = { 12000, 50000 }
local TOWN_RANGE, TOWN_REMOVE = 180, 225
local RETRY_SECONDS, MAX_PER_TOWN = 20, 3
local DOOR_RETRY_SECONDS, DOOR_TIMEOUT = 5, 15
local SIGN_RECHECK_SECONDS = 12
M.WALK_RADIUS = 3
M.VEHICLE_RADIUS = pickups.RADIUS

local function clean(row)
  if type(row) ~= 'table' or type(row.id) ~= 'string' or type(row.name) ~= 'string'
      or row.name == '' or row.open == 'permanently_closed' or row.open == 'temporarily_closed' then return nil end
  local key = row.id:lower():gsub('-', '')
  return places.business(key, row.name, row.lat, row.lon, row.category)
end

function M.new(adapter, scene, report, catalog, townPickup)
  local d = { towns = {}, revision = 0 }
  local query, retryAt, release, scanAt, workAt, doorClock
  local markers, entrances, request = {}, {}, nil
  local catalogCache, localTown, localDepots, commercial = {}, nil, {}, {}
  local ownedDepot, ownedProperty, ownedName
  local centre, localRows, approach, outer, expanded, compass, lastScan
  local refreshes, destinations, reportAt = 0, 0, 60

  function d:invalidate()
    centre, localRows, approach, expanded, compass, lastScan, scanAt = nil, nil, nil, nil, nil, nil, nil
    outer, catalogCache = nil, {}
    self.generation = (self.generation or 0) + 1
  end

  local function remove(object)
    if object then pcall(function() object:delete() end) end
  end

  local function releaseMarker(marker)
    remove(marker.sign)
    local entrance = marker.entrance
    if entrance then
      entrance.count = entrance.count - 1
      if entrance.count == 0 then
        remove(entrance.door)
        remove(entrance.sign)
        entrances[entrance] = nil
      end
    end
  end

  local function clearScene()
    compass = nil
    for _, marker in pairs(markers) do releaseMarker(marker) end
    markers, entrances, request, scanAt, workAt = {}, {}, nil, nil, nil
  end

  function d:clear()
    self:invalidate()
    clearScene()
    if release then release(); release = nil end
    query, retryAt = nil, nil
    self.towns = {}
    ownedDepot, ownedProperty, ownedName = nil, nil, nil
    catalogCache, localTown, localDepots, commercial = {}, nil, {}, {}
  end

  function d:setOwnedDepot(property, name)
    if ownedProperty == property and ownedName == name then return end
    if ownedDepot and markers[ownedDepot.id] then
      releaseMarker(markers[ownedDepot.id])
      markers[ownedDepot.id] = nil
    end
    ownedProperty, ownedName = property, name
    ownedDepot = depotFreight.stop(property, name)
    scanAt = nil
    self.revision = self.revision + 1
  end

  local function search(point, radius, limit)
    return catalog and catalog:within(point, 0, radius * places.ROAD_FACTOR / 1000, limit) or {}
  end

  local function refresh(point)
    if centre and location.distance(centre, point) < REFRESH then return end
    d:invalidate()
    centre, localRows = location.copy(point), search(point, LOCAL_RADIUS)
    refreshes = refreshes + 1
  end

  -- Filter the overlapping window at the current position, keeping the three
  -- local interaction candidates separate from all visible signs.
  local function closest(point, radius, limit)
    local out = {}
    for _, row in ipairs(localRows) do
      local metres = location.distance(point, row.place)
      if metres <= radius then
        local i = #out + 1
        while i > 1 and (metres < out[i-1].metres or
            metres == out[i-1].metres and row.place.id < out[i-1].place.id) do i = i - 1 end
        if i <= limit then
          table.insert(out, i, { place = row.place, metres = metres })
          out[limit+1] = nil
        end
      end
    end
    return out
  end

  function d:catalogNearby(point, distance)
    if not catalog or not location.valid(point) then return {} end
    refresh(point)
    if distance == 'scene' then return localRows end
    if distance == 'local' then return closest(point, DOOR_RANGE, 3) end
    if distance == 'approach' then
      if not approach or location.distance(approach.point, point) >= 10 then
        local rows = closest(point, SCENE_RANGE, 6)
        if #rows == 0 then rows = closest(point, LOCAL_RADIUS, 6) end
        if #rows == 0 then
          if not outer or location.distance(outer.point, point) >= COMPASS_MOVE then
            outer = { point = location.copy(point), rows = search(point, SEARCH_RADIUS, 6) }
          end
          rows = outer.rows
        end
        approach = { point = location.copy(point), rows = rows }
      end
      return approach.rows
    end
    local key = distance or 'any'
    local cached = catalogCache[key]
    if cached and location.distance(cached.point, point) < 0.01 then return cached.rows end
    local band = jobs.FILTERS[key] or { 0, jobs.LONG_KM }
    destinations = destinations + 1
    local rows = catalog:within(point, band[1], band[2], 6)
    catalogCache[key] = { point = location.copy(point), rows = rows }
    return rows
  end

  function d:nearby(current, distance)
    local found = {}
    if ownedDepot and (distance ~= 'approach' or location.distance(current, ownedDepot) <= SEARCH_RADIUS) then
      found[1] = ownedDepot
    end
    for _, row in ipairs(self:catalogNearby(current, distance)) do found[#found + 1] = row.place end
    for _, depots in pairs(self.towns) do
      for _, depot in ipairs(depots) do
        if distance ~= 'approach' or location.distance(current, depot) <= SEARCH_RADIUS then found[#found + 1] = depot end
      end
    end
    return found
  end

  function d:depots(townId)
    local found = self.towns[townId]
    if localTown ~= townId or #localDepots == 0 then return found end
    if not found or #found == 0 then return localDepots end
    local out, seen = {}, {}
    for _, source in ipairs({ localDepots, found }) do
      for _, depot in ipairs(source) do
        if not seen[depot.id] then
          seen[depot.id] = true
          out[#out + 1] = depot
        end
      end
    end
    return out
  end

  function d:nearestTown(current)
    if not location.valid(current) then return nil end
    local nearest
    for _, town in ipairs(places.within(current, SEARCH_RADIUS)) do
      local metres = location.distance(current, town)
      if metres and metres <= SEARCH_RADIUS and (not nearest or metres < nearest.metres
          or metres == nearest.metres and town.id < nearest.town.id) then nearest = { town = town, metres = metres } end
    end
    return nearest and nearest.town
  end

  function d:proximity(stop, current, onFoot, live, accepted)
    local marker = markers[stop.id]
    local hit = marker and marker.entrance and marker.entrance.hit
    local metres, radius
    if onFoot and hit then
      local pose = live or adapter.entrancePose and adapter:entrancePose()
      if not pose then
        local _, _, frame = adapter:entranceFrame(stop)
        pose = frame
      end
      if pose and math.abs(hit.pos.z - pose.z) <= M.WALK_RADIUS then
        metres = math.sqrt((hit.pos.x - pose.x)^2 + (hit.pos.y - pose.y)^2)
      end
      radius = M.WALK_RADIUS
    else
      metres, radius = location.distance(current, self:accessPoint(stop)), M.VEHICLE_RADIUS
      -- A saved delivery keeps its original pin valid if new scenery resolves a different approach.
      if accepted then metres = math.min(metres or math.huge, location.distance(current, stop) or math.huge) end
    end
    return (not onFoot or hit ~= nil) and metres ~= nil and metres <= radius, metres, hit ~= nil, radius
  end

  function d:nearPickup(current, origins, onFoot)
    local nearest, stop
    local live = onFoot and adapter.entrancePose and adapter:entrancePose()
    for _, depot in ipairs(origins) do
      local near, metres = self:proximity(depot, current, onFoot, live)
      if near and (not stop or metres < nearest or metres == nearest and depot.id < stop.id) then
        nearest, stop = metres, depot
      end
    end
    return stop
  end

  function d:pickupPoint(stop)
    local marker = markers[stop.id]
    local point = marker and marker.doorPoint
    return point or stop, point
  end

  function d:accessPoint(stop)
    local marker = markers[stop.id]
    local point = marker and (marker.entrance and marker.entrance.access or marker.access)
    return point or stop, point
  end

  function d:compass(current, heading, onFoot)
    if current then refresh(current) end
    if not current or (not ownedDepot and next(self.towns) == nil and not localTown and not catalog) then return nil end
    -- Select once per scan or meaningful movement. Direction, actual access
    -- distance and pickup eligibility remain live between scans.
    local function display(stop, town, catalogued)
      local target = onFoot and self:pickupPoint(stop) or self:accessPoint(stop)
      local view = pickups.compass(current, target, heading)
      if not view then return end
      local inside, _, door, radius = self:proximity(stop, current, onFoot)
      view.id, view.town, view.name, view.catalog = stop.id, town, stop.name, catalogued
      view.inZone, view.door, view.radiusMetres = inside, door, radius
      return view
    end
    if compass and compass.foot == onFoot and compass.revision == self.revision
        and location.distance(compass.point, current) < COMPASS_MOVE then
      if compass.stop then return display(compass.stop, compass.town, compass.catalog) end
      return nil
    end
    compass = { point = location.copy(current), foot = onFoot, revision = self.revision }
    local best, seen = nil, {}
    local function approach(stop, town, catalogued)
      local point = onFoot and self:pickupPoint(stop) or self:accessPoint(stop)
      local view = pickups.compass(current, point, heading)
      if not view or view.distanceMetres > SEARCH_RADIUS then return end
      if best and (view.distanceMetres > best.distanceMetres
          or view.distanceMetres == best.distanceMetres and stop.id >= best.id) then return end
      view.id = stop.id
      compass.stop, compass.town, compass.catalog = stop, town, catalogued
      best = view
    end
    if ownedDepot and not onFoot then approach(ownedDepot) end
    -- Discovery covers 3 km around each town, so any pickup within 3 km is linked to a town within 6 km.
    for _, town in ipairs(places.within(current, 2 * SEARCH_RADIUS)) do
      for _, depot in ipairs(self:depots(town.id) or {}) do
        seen[depot.id] = true
        approach(depot, town.id)
      end
    end
    for _, row in ipairs(self:catalogNearby(current, 'approach')) do
      if not seen[row.place.id] then approach(row.place, nil, true) end
    end
    if not best and catalog then
      if not expanded or location.distance(expanded.point, current) >= REFRESH then
        expanded = { point = location.copy(current) }
        for i = 1, #EXPANSION do
          local row = search(current, EXPANSION[i], 1)[1]
          if row then expanded.stop = row.place; break end
        end
      end
      compass.stop, compass.catalog = expanded.stop, true
    end
    if compass.stop then return display(compass.stop, compass.town, compass.catalog) end
  end

  function d:origins(townId)
    local out, seen = {}, {}
    if ownedDepot then out[1], seen[ownedDepot.id] = ownedDepot, true end
    for _, stop in ipairs(self:depots(townId) or localDepots) do
      out[#out + 1], seen[stop.id] = stop, true
    end
    for id, marker in pairs(markers) do
      if not seen[id] and marker.stop.type == 'business' then out[#out + 1] = marker.stop end
    end
    return out
  end

  function d:hasLocations()
    return ownedDepot ~= nil or catalog ~= nil or next(self.towns) ~= nil
  end

  function d:context(stop)
    if stop.type ~= 'business' or stop.boost then return stop end
    places.ensure(stop)
    local nearest = places.nearest(stop, 1)[1]
    local region = nearest and nearest.metres <= jobs.LONG_KM * 1000 and nearest.place
    stop.region, stop.boost = region and region.region or nil, places.boost(region)
    return stop
  end

  local function nearer(a, b)
    return a.km < b.km or a.km == b.km and a.place.id < b.place.id
  end

  -- Filtered boards select the closest unused stop to each seeded distance.
  -- At most N-1 stops can already be used, so N distinct matches per target
  -- suffice even when the long parcel repeats the first parcel's target.
  local function targetCollector(targets)
    local buckets = {}
    for i in ipairs(targets) do buckets[i] = {} end
    local function visit(place, metres)
      local km = metres / 1000
      for i, target in ipairs(targets) do
        local rows, gap = buckets[i], math.abs(km - target)
        local last = rows[#targets]
        if not last or gap <= last.gap then
          local position = #rows + 1
          for j, row in ipairs(rows) do
            if gap < row.gap or gap == row.gap and (km < row.km or km == row.km and place.id < row.place.id) then
              position = j
              break
            end
          end
          if position <= #targets then
            local duplicate
            for j, row in ipairs(rows) do if row.place.id == place.id then duplicate = j; break end end
            if not duplicate or position <= duplicate then
              if duplicate then table.remove(rows, duplicate) end
              table.insert(rows, position, { place = place, km = km, gap = gap })
              rows[#targets+1] = nil
            end
          end
        end
      end
    end
    return visit, buckets
  end

  -- Independent of the moving scene window. Keep only small filtered answers
  -- across board revisions, never the regional tile set or all Long matches.
  local filtered, slot = {}, 0
  function d:candidates(origin, band, targets, haulTargets)
    destinations = destinations + 1
    local found, seen = {}, {}
    local far = {}
    -- The best few towns and the best few businesses for each long haul's distance: as many as
    -- there are long hauls, since earlier long hauls can only have taken one fewer.
    local hauls = {}
    for i = 1, 2 * #(haulTargets or {}) do hauls[i] = {} end
    local keep = haulTargets and #haulTargets or 0
    local function eligible(stop, metres) return jobs.freightDistanceAllowed(origin, stop, metres) end
    local function add(stop, metres)
      if stop.id == origin.id or seen[stop.id] or not metres or metres <= band[1]*1000
          or metres > band[2]*1000 or not eligible(stop, metres) then return end
      local km = metres / 1000
      -- With a local pool the ordinary jobs cannot use a stop beyond 20 km. Only the best long-haul
      -- matches there can win. If the local pool is empty the original selector needs the entire
      -- sparse list.
      if haulTargets and km > jobs.MAX_KM then
        for i, target in ipairs(haulTargets) do
          local rows, gap = hauls[2 * i - (stop.type == 'business' and 0 or 1)], math.abs(km - target)
          local position = #rows + 1
          for j, row in ipairs(rows) do
            if gap < row.gap or gap == row.gap and (km < row.km or km == row.km and stop.id < row.place.id) then
              position = j
              break
            end
          end
          if position <= keep then
            table.insert(rows, position, { place = stop, km = km, gap = gap })
            rows[keep + 1] = nil
          end
        end
        if #found == 0 then
          seen[stop.id] = true
          far[#far+1] = { place = stop, km = km }
        end
        return
      end
      seen[stop.id] = true
      found[#found+1] = { place = stop, km = km }
    end
    if catalog and targets then
      local key = table.concat({origin.id, origin.latitude, origin.longitude, band[1], band[2], table.concat(targets, ',')}, ':')
      local buckets
      for _, entry in ipairs(filtered) do if entry.key == key then buckets = entry.rows; break end end
      if not buckets then
        local visit
        visit, buckets = targetCollector(targets)
        catalog:within(origin, band[1], band[2], nil, origin.id, nil, eligible, nil, visit)
        slot = slot % 12 + 1
        filtered[slot] = { key = key, rows = buckets }
      end
      for _, rows in ipairs(buckets) do
        for _, row in ipairs(rows) do add(row.place, row.km * 1000) end
      end
    elseif catalog then
      -- Any uses seeded indices into distance-ordered pools, not target gaps.
      catalog:within(origin, band[1], band[2], nil, origin.id, nil, eligible, nil, add)
    end
    for _, depots in pairs(self.towns) do
      for _, stop in ipairs(depots) do add(stop, places.roadEstimate(origin, stop)) end
    end
    if ownedDepot then add(ownedDepot, places.roadEstimate(origin, ownedDepot)) end
    -- A business pickup sends loads to towns as well as businesses: the board takes turns
    -- between them (jobs.board). A town's own board already covers the towns.
    if origin.type == 'business' then
      places.ensure(origin)
      for _, town in ipairs(places.within(origin, band[2] * 1000 / places.ROAD_FACTOR)) do
        add(town, places.roadEstimate(origin, town))
      end
    end
    if #found == 0 then found = far
    else
      local added = {}
      for _, row in ipairs(found) do added[row.place.id] = true end
      for _, rows in ipairs(hauls) do
        for _, row in ipairs(rows) do
          if not added[row.place.id] then
            added[row.place.id] = true
            found[#found+1] = { place = row.place, km = row.km }
          end
        end
      end
    end
    if #found == 0 and origin.type == 'business' then
      for _, row in ipairs(jobs.destinations(origin, math.max(jobs.MAX_KM, band[2]))) do
        if eligible(row.place, row.km * 1000) then found[#found+1] = row end
      end
    end
    table.sort(found, nearer)
    return found
  end

  local function remember(ticket, rows, source)
    query = nil
    d.towns[ticket.town] = rows
    d.revision = d.revision + 1
    report('freight_businesses', ticket.town .. ': ' .. #rows .. (source and (' (' .. source .. ')') or ''))
  end

  local function pickupRows(result)
    local seen, rows = {}, {}
    for _, row in ipairs(type(result.places) == 'table' and result.places or {}) do
      local depot = clean(row)
      if depot and not seen[depot.id] then
        seen[depot.id] = true
        rows[#rows + 1] = depot
      end
      if #rows >= MAX_PER_TOWN then break end
    end
    return rows
  end

  local commercialRadii = { 3000, 10000, 25000 }
  local function seekCommercial(ticket, town, stage)
    local radius = commercialRadii[stage]
    if not radius or not adapter.findCommercialFreight then
      remember(ticket, {}, 'commercial fallback')
      return
    end
    local sent = adapter:findCommercialFreight(town, function(result)
      if query ~= ticket or type(result) ~= 'table' or result.pending then return end
      local rows = not result.error and pickupRows(result) or {}
      if #rows == 0 then
        if not result.complete then ticket.incomplete = true end
        if stage < #commercialRadii then seekCommercial(ticket, town, stage + 1)
        elseif ticket.incomplete then query = nil
        else remember(ticket, {}, 'commercial fallback') end
        return
      end
      for _, depot in ipairs(rows) do commercial[depot.id] = depot end
      remember(ticket, rows, 'commercial fallback')
    end, radius)
    if not sent and query == ticket then
      if stage == 1 then query = nil
      elseif ticket.incomplete then query = nil
      else remember(ticket, {}, 'commercial fallback') end
    end
  end

  function d:discover(current, town, clock)
    town = town or self:nearestTown(current)
    local rows = self:catalogNearby(current, 'local')
    local closeCommercial = {}
    if #rows == 0 then
      for _, depot in pairs(commercial) do
        local metres = location.distance(current, depot)
        if metres and metres <= DOOR_RANGE then closeCommercial[#closeCommercial + 1] = depot end
      end
    end
    localTown, localDepots = town and town.id, {}
    for _, row in ipairs(rows) do localDepots[#localDepots + 1] = row.place end
    for _, depot in ipairs(closeCommercial) do localDepots[#localDepots + 1] = depot end
    if query and (not town or query.town ~= town.id or clock >= query.untilAt) then query = nil end
    if town and adapter.findFreightDepots and (#rows == 0 and #self:catalogNearby(current, 'approach') == 0)
        and location.distance(current, town) <= SEARCH_RADIUS
        and not query and not self.towns[town.id] and (not retryAt or clock >= retryAt) then
      local ticket = { town = town.id, untilAt = clock + 130 }
      query, retryAt = ticket, clock + RETRY_SECONDS
      local sent = adapter:findFreightDepots(town, function(result)
        if query ~= ticket or type(result) ~= 'table' or result.pending then return end
        if result.error or result.truncated or not result.complete then query = nil; return end
        local rows = pickupRows(result)
        if #rows > 0 then remember(ticket, rows)
        else seekCommercial(ticket, town, 1) end
      end)
      if not sent and query == ticket then query = nil end
    end
  end

  local function doorFailure(marker, reason)
    if marker.failure ~= reason and doorClock >= (marker.logAt or 0) then
      report('freight_door_unavailable', marker.stop.name .. ': ' .. tostring(reason))
      marker.failure, marker.logAt = reason, doorClock + RETRY_SECONDS
    end
    marker.retry = doorClock + DOOR_RETRY_SECONDS
  end

  local function placeDoor(marker, buildings)
    local ok, hit, reason = pcall(scene.resolve, adapter, marker.stop, buildings)
    if ok and hit then
      local entrance
      for existing in pairs(entrances) do
        local other = existing.hit
        local sameWall = hit.buildingId and hit.buildingId == other.buildingId and hit.outward and other.outward
          and hit.outward.x * other.outward.x + hit.outward.y * other.outward.y > 0.95
        local radius = sameWall and 2.0 or 0.65
        if (hit.pos.x - other.pos.x)^2 + (hit.pos.y - other.pos.y)^2 <= radius^2
            and math.abs(hit.pos.z - other.pos.z) <= 0.5 then
          entrance = existing
          break
        end
      end
      local shared = entrance ~= nil
      if not entrance then
        local spawned, object = pcall(scene.spawn, hit)
        if spawned and object then
          entrance = { hit = hit, door = object, count = 0 }
          entrances[entrance] = true
        end
      end
      if entrance then
        entrance.count = entrance.count + 1
        marker.entrance = entrance
        marker.doorPoint = adapter.entranceGeo and adapter:entranceGeo(entrance.hit.pos)
        if entrance.sign then remove(marker.sign) else entrance.sign = marker.sign end
        marker.sign = nil
        marker.signRetry = nil
        report('freight_door', string.format('%s | building %s | %.2f,%.2f,%.2f%s', marker.stop.name,
          tostring(hit.buildingId or '?'), entrance.hit.pos.x, entrance.hit.pos.y, entrance.hit.pos.z, shared and ' | shared' or ''))
        return
      end
      reason = 'door prop could not be placed'
    end
    doorFailure(marker, ok and (reason or 'no suitable entrance') or hit)
  end

  function d:update(current, town, clock, load, selected)
    doorClock = clock
    if not current then
      if centre then self:invalidate() end
      clearScene()
      query, localTown, localDepots = nil, nil, {}
      return
    end
    if not centre or location.distance(centre, current) >= REFRESH then scanAt = nil end
    if clock >= (scanAt or 0) then
      refresh(current)
      if lastScan and location.distance(lastScan, current) >= 10 then
        compass, lastScan = nil, nil
      end
      lastScan = lastScan or location.copy(current)
      if catalogConfig.diagnostics and catalog and clock >= reportAt then
        reportAt = clock + 60
        local stats, signs = catalog:cacheStats(), 0
        for _, marker in pairs(markers) do
          if marker.stop.type == 'business' and (marker.sign or marker.entrance and marker.entrance.sign) then signs = signs + 1 end
        end
        report('freight_perf', string.format('cumulative queries=%d local=%d destinations=%d hits=%d misses=%d loads=%d evictions=%d reused=%d seconds=%.3f records=%d flags=%d',
          stats.searches, refreshes, destinations, stats.hits, stats.misses, stats.loads, stats.evictions,
          stats.reused, stats.seconds, stats.records, signs))
      end
      scanAt = clock + SCAN_SECONDS
      self:discover(current, town, clock)
      local function include(stop, radius, priority, flag)
        if not stop then return end
        local business = stop.type == 'business'
        if not business and not townPickup then return end
        if not business and priority == 3 then radius = TOWN_RANGE end
        local point = flag or stop
        if not business then
          local accepted = load and load.destination == stop
          local pickup = accepted and (stop.access or stop) or townPickup(stop)
          point = { id = stop.id, name = stop.name, latitude = pickup.latitude, longitude = pickup.longitude,
            roadside = pickup.roadside or accepted and stop.access ~= nil }
        end
        local metres = location.distance(current, point)
        if metres <= radius then
          local marker = markers[stop.id] or { stop = stop }
          if marker.point and (marker.point.latitude ~= point.latitude or marker.point.longitude ~= point.longitude) then
            marker.signMoved, marker.signRetry = true, nil
          end
          marker.point = point
          marker.metres, marker.priority, marker.keep = metres, math.min(priority, marker.priority or priority), true
          markers[stop.id] = marker
        end
      end
      for _, marker in pairs(markers) do marker.keep, marker.priority = nil, nil end
      for _, row in ipairs(self:catalogNearby(current, 'scene')) do include(row.place, SCENE_RANGE, 3) end
      for _, stops in pairs(self.towns) do
        for _, stop in ipairs(stops) do include(stop, SCENE_RANGE, 3) end
      end
      if townPickup then
        -- A town point can be snapped up to 200 m from its geographic pin.
        for _, stop in ipairs(places.within(current, TOWN_RANGE + pickups.MAX_SNAP_METRES)) do
          include(stop, SCENE_RANGE, 3)
        end
        -- A roadside pickup may be outside its town's discovery circle.
        include(town, SCENE_RANGE, 3)
      end
      if ownedDepot then
        local target=load and (load.destination or load.business)
        local delivering=type(target)=='table' and target.id==ownedDepot.id
        include(ownedDepot, SCENE_RANGE, 2, delivering and ownedDepot.deliveryFlag or ownedDepot.pickupFlag)
      end
      local function ordinary(stop) return not depotFreight.isStop(stop) and stop or nil end
      include(ordinary(selected), DOOR_RANGE, 2)
      include(ordinary(load and (load.origin or places.get(load.from))), DOOR_RANGE, 2)
      if load and not load.drop and not load.business then
        include(ordinary(load.destination or places.get(load.to)), DOOR_RANGE, 1)
      end
      for id, marker in pairs(markers) do
        if not marker.keep then
          marker.metres = location.distance(current, marker.point)
          marker.priority = 3
          local removal = marker.stop.type == 'business' and REMOVE_RANGE or TOWN_REMOVE
          if marker.metres > removal then
            if request and request.marker == marker then request = nil end
            releaseMarker(marker)
            markers[id] = nil
            compass = nil
          end
        end
      end
    end

    if request and clock >= request.untilAt then
      doorFailure(request.marker, 'building lookup timed out')
      request = nil
    end
    if clock < (workAt or 0) or next(markers) == nil then return end
    workAt = clock + WORK_SECONDS
    if not release and adapter.watchEntranceFrame then release = adapter:watchEntranceFrame(clearScene) end
    if not release then return end
    local function before(a, b)
      return not b or a.priority < b.priority or a.priority == b.priority and
        (a.metres < b.metres or a.metres == b.metres and a.stop.id < b.stop.id)
    end
    local sign, door
    for _, marker in pairs(markers) do
      if marker.keep then
        local entrance = marker.entrance
        local checkSign = not entrance or not entrance.mounted or marker.signMoved
        if scene.signSite and clock >= (marker.signRetry or 0)
            and checkSign and before(marker, sign) then sign = marker end
        if not request and marker.stop.type == 'business' and not depotFreight.isStop(marker.stop) and marker.metres <= DOOR_RANGE and scene.resolve and scene.spawn and not entrance
            and clock >= (marker.retry or 0) and before(marker, door) then door = marker end
      end
    end
    if sign then
      sign.signRetry = clock + DOOR_RETRY_SECONDS
      local entrance = sign.entrance
      local signOwner = entrance or sign
      local site
      if ownedDepot and sign.stop == ownedDepot then
        local x, y, z
        if adapter.depotFrame then x, y, z = adapter:depotFrame(sign.point, ownedDepot.foundation) end
        if x and z then
          local heading = math.rad(ownedDepot.flagHeading + 180)
          site = { pos = { x = x, y = y, z = z }, outward = { x = math.sin(heading), y = math.cos(heading), z = 0 } }
        end
      else
        site = scene.signSite(adapter, sign.point, entrance and entrance.hit)
      end
      if site and site.pos and not entrance then
        for _, other in pairs(markers) do
          local p = other.signPosition
          if other ~= sign and other.sign and p and (site.pos.x - p.x)^2 + (site.pos.y - p.y)^2 < 2.25
              and math.abs(site.pos.z - p.z) < 1 then
            site = nil
            break
          end
        end
      end
      if site then
        signOwner.sign = scene.showSign(site, signOwner.sign)
        if signOwner.sign then
          if entrance then entrance.mounted = true end
          sign.signMoved = nil
          local access = site.access and adapter.entranceGeo and adapter:entranceGeo(site.access)
          if (location.distance(signOwner.access, access) or math.huge) > 0.5 then signOwner.access = access end
          sign.signPosition = site.pos
          sign.signRetry = clock + SIGN_RECHECK_SECONDS
        end
      elseif not entrance and sign.sign then
        remove(sign.sign)
        sign.sign, sign.access, sign.signPosition = nil, nil, nil
      end
      if (signOwner.sign == nil) ~= (sign.signUnavailable == true) then
        sign.signUnavailable = signOwner.sign == nil
        report('freight_sign', sign.stop.name .. (sign.signUnavailable and ': waiting for a clear site' or ': placed'))
      end
    end
    if not door or not adapter:entranceFrame(door.stop) then return end
    if door.buildings then placeDoor(door, door.buildings); return end
    if not adapter.freightFootprints then return end
    local ticket = { marker = door, untilAt = clock + DOOR_TIMEOUT }
    request = ticket
    local sent = adapter:freightFootprints(door.stop, function(result)
      if request ~= ticket or type(result) ~= 'table' or result.pending then return end
      request = nil
      if result.error or result.truncated or not result.complete then
        doorFailure(door, result.error or 'building outlines incomplete')
        return
      end
      local buildings = result.buildings or {}
      if #buildings > 0 then door.buildings = buildings end
      placeDoor(door, buildings)
    end)
    if not sent and request == ticket then
      request = nil
      doorFailure(door, 'building lookup unavailable')
    end
  end
  return d
end

return M
