local layout = require('earthFreight/depotLayout')
local location = require('earthFreight/location')
local M = {}
local cfg=require('earthFreight/infrastructureConfig')
local STREAM_IN, STREAM_OUT, LIMIT = cfg.fleetIn,cfg.fleetOut,cfg.parkedLimit

function M.identity(id)
  return type(id) == 'string' and #id <= 75 and id:match('^[%w%-]+$') and id or nil
end

function M.clean(p)
  if type(p) ~= 'table' or type(p.bay) ~= 'string' or not p.bay:match('^[%w%-]+$') or #p.bay > 32 or
      not M.identity(p.id) then return end
  if not (location.finite(p.x) and math.abs(p.x) <= 180 and location.finite(p.y) and math.abs(p.y) <= 180
    and location.finite(p.heading) and p.heading >= 0 and p.heading < 360) then return end
  local height = location.finite(p.height) and p.height >= -0.15 and p.height <= 4 and p.height or nil
  return { id = p.id, bay = p.bay, x = p.x, y = p.y, heading = p.heading, height = height }
end

function M.cleanSize(size)
  if type(size) ~= 'table' or not (location.finite(size.halfWidth) and size.halfWidth > 0 and size.halfWidth < 6
      and location.finite(size.halfLength) and size.halfLength > 0 and size.halfLength < 35) then return end
  local function offset(v) return location.finite(v) and math.abs(v) < 35 and v or 0 end
  return { halfWidth = size.halfWidth, halfLength = size.halfLength, offsetX = offset(size.offsetX),
    offsetY = offset(size.offsetY), height = offset(size.height) }
end

function M.findBay(bays, x, y, halfWidth, halfLength, heading, occupied, spawned)
  for _, bay in ipairs(bays) do
    local f = layout.frame(bay.x, bay.y, 0, bay.heading)
    local dx, dy = layout.localPoint(f, x, y)
    local angle = math.rad(heading - bay.heading)
    local across = math.abs(math.cos(angle)) * halfWidth + math.abs(math.sin(angle)) * halfLength
    local along = math.abs(math.sin(angle)) * halfWidth + math.abs(math.cos(angle)) * halfLength
    local sideMargin, endMargin = 0.25, 0.4
    if spawned then sideMargin, endMargin = 0, 0 end
    if not occupied[bay.id] and math.abs(dx) + across <= bay.width / 2 - sideMargin
        and math.abs(dy) + along <= bay.length / 2 - endMargin then return bay end
  end
end

function M.attach(c)
  local function bays(self)
    local data = self.depotSite and self.depotSite.depot
    return data and layout.parking(data.bays, layout.savedDesign(data)) or {}
  end

  local function assignments(self, withVirtual, includeActive)
    local list = {}
    local function stored(record, kind)
      if record and (record.parking or withVirtual) then list[#list + 1] = { record = record, parking = record.parking, kind = kind } end
    end
    for _, record in ipairs(self.storedCars or {}) do stored(record, 'vehicle') end
    if self.trailer and self.trailer.stored then stored(self.trailer, 'trailer') end
    for _, record in ipairs(self.spareTrailers or {}) do stored(record, 'trailer') end
    if includeActive then
      if self.depotActiveCarBay then list[#list + 1] = { parking = self.depotActiveCarBay, kind = 'vehicle', active = true } end
      if self.trailer and not self.trailer.stored and self.trailer.parking then
        list[#list + 1] = { parking = self.trailer.parking, record = self.trailer, kind = 'trailer', active = true }
      end
      for _, unit in ipairs(self.train or {}) do
        if unit.t.parking then list[#list + 1] = { parking = unit.t.parking, record = unit.t, kind = 'trailer', active = true } end
      end
      for _, unit in ipairs(self.trainComing or {}) do
        if unit.parking then list[#list + 1] = { parking = unit.parking, record = unit, kind = 'trailer', active = true } end
      end
    end
    return list
  end

  function c:insideFleetDepot()
    return self.depot and self.depotSite and self.depotSite.depot
      and layout.distanceToFootprint(self.depotSite, self.lastSample) == 0 or false
  end

  function c:parkingSize(id)
    local g = self.garage
    local unit = g and g.depotVehicleGeometry and g:depotVehicleGeometry(id)
    if not unit then return end
    local f = layout.frame(unit.cx, unit.cy, 0, unit.heading)
    local x, y = layout.localPoint(f, unit.x, unit.y)
    return M.cleanSize({ halfWidth = unit.halfWidth, halfLength = unit.halfLength, offsetX = x, offsetY = y,
      height = self:insideFleetDepot() and unit.z and self.depot.frame and unit.z - self.depot.frame.z or 0 })
  end

  function c:depotParkingEligibility(id, existing, truckMayBeOutside)
    if not truckMayBeOutside and not self:insideFleetDepot() then return nil, 'Drive into your depot first.' end
    if not self.depot or not self.depot.verified or not self.depot.frame or not self.garage.depotVehicleGeometry then
      return nil, 'Wait for the depot to load.'
    end
    local unit = id and self.garage:depotVehicleGeometry(id)
    if not unit then return nil, 'Wait for the vehicle dimensions.' end
    local frame = self.depot.frame
    local x, y = layout.localPoint(frame, unit.cx, unit.cy)
    local angle = unit.heading - math.deg(math.atan2(frame.s, frame.c))
    local occupied, nearest, distance = {}, nil, math.huge
    for _, row in ipairs(assignments(self, false, true)) do
      if row.parking.id ~= existing then occupied[row.parking.bay] = true end
    end
    local slots = bays(self)
    for _, bay in ipairs(slots) do
      local gap = (x - bay.x)^2 + (y - bay.y)^2
      if not occupied[bay.id] and unit.halfWidth <= bay.width / 2 - 0.25
          and unit.halfLength <= bay.length / 2 - 0.4 and gap < distance then nearest, distance = bay, gap end
    end
    if unit.speed > 0.12 then return nil, 'Stop completely before parking.', nearest end
    local bay = M.findBay(slots, x, y, unit.halfWidth, unit.halfLength, angle, occupied)
    if not bay then return nil, 'Park fully inside an available bay.', nearest end
    return bay, nil, bay, unit
  end

  function c:depotBayFeedback(id)
    if not self:insideFleetDepot() or not id then return end
    local existing = id == (self.ownedParts and self.ownedParts.id) and self.depotActiveCarId
      or self.trailerOut and self.trailerOut.id == id and self.trailer and self.trailer.assetId
    local bay, reason = self:depotParkingEligibility(id, existing)
    return bay and (bay.id .. ' - ready to park.') or reason
  end

  function c:findDepotParking(id, kind, existing, truckMayBeOutside)
    local bay, reason = self:depotParkingEligibility(id, existing, truckMayBeOutside)
    if not bay then return nil, reason end
    self.depotParkingSerial = (self.depotParkingSerial or 0) + 1
    local identity = existing or kind .. '-' .. tostring(self.profile.generation or 0) .. '-' .. self.depotParkingSerial
    return M.clean({ id = identity, bay = bay.id, x = bay.x, y = bay.y, heading = bay.heading })
  end

  local function canDrop(self, row)
    local active = self.lastSample and self.lastSample.vehicle
    local own = self.ownedParts and self.ownedParts.id
    local connections = self.depotConnections and self.depotConnections[row.id]
    return not next(row.coupled) and not (connections and next(connections))
      and row.id ~= own and not (active and active.id == row.id)
      and not (self.trailerOut and self.trailerOut.id == row.id)
      and (not row.retrievalUntil or (self.depotFleetNow or self.clock or 0) >= row.retrievalUntil)
  end

  function c:dropDepotAsset(record, take, physicallyConnected, recalled)
    local p = record and record.parking
    local objects = self.depotFleetObjects or {}
    local row = p and objects[p.id]
    if not row then return true end
    if row.record ~= record then return false end
    if next(row.coupled) and not (take and physicallyConnected == row.id) then return false end
    if not take and recalled then row.retrievalUntil = nil end
    if not take and not canDrop(self, row) then return false end
    if not take and self.garage.exists and self.garage:exists(row.id)
        and not self.garage:removeVehicle(row.id) then return false end
    objects[p.id] = nil
    return true, row.id
  end

  function c:canMoveDepotFleet()
    for _, row in pairs(self.depotFleetObjects or {}) do
      if not canDrop(self, row) then return false end
    end
    return true
  end

  function c:clearDepotFleet()
    for _, row in pairs(self.depotFleetObjects or {}) do self:dropDepotAsset(row.record) end
    self.depotFleetFrame, self.depotFleetCheck = nil, nil
  end

  function c:depotParkedVehicle(id)
    if self.depotSpawningAsset then return true end
    if id == nil then return false end
    for _, row in pairs(self.depotFleetObjects or {}) do
      if row.id == id then return true end
    end
    return false
  end

  function c:depotAssetByObject(id)
    for _, row in pairs(self.depotFleetObjects or {}) do
      if row.id == id then return row end
    end
  end

  function c:depotFleetCoupled(a, b, attached)
    for _, row in pairs(self.depotFleetObjects or {}) do
      local other = row.id == a and b or row.id == b and a
      if other then row.coupled[other] = attached and true or nil end
    end
  end

  local function insideMeasuredBay(self, frame, bay, id)
    if not self.garage.depotVehicleGeometry then return true end
    local unit = self.garage:depotVehicleGeometry(id)
    if not unit then return nil end
    local cx, cy = layout.localPoint(frame, unit.cx, unit.cy)
    local angle = unit.heading - math.deg(math.atan2(frame.s, frame.c))
    local across, along = layout.localPoint(layout.frame(bay.x, bay.y, 0, bay.heading), cx, cy)
    local measured = { centreX = unit.cx, centreY = unit.cy, centreZ = unit.cz,
      originX = unit.x, originY = unit.y, originZ = unit.z, across = across, along = along, speed = unit.speed }
    local onDeck = not (unit.cz and unit.halfHeight)
      or math.abs(unit.cz - unit.halfHeight - frame.z) <= 1.2
    local fits = onDeck and M.findBay({ bay }, cx, cy, unit.halfWidth, unit.halfLength, angle, {}, true) ~= nil
    return fits and (not unit.speed or unit.speed < 0.35), measured
  end

  function c:depotAssetIssue(record)
    if not record or not (self.depotSite and self.depotSite.depot) then return nil end
    local p = record.parking
    if not p then return 'In storage' end
    local state = self.depotFleetFailures and self.depotFleetFailures[p.id]
    local row = self.depotFleetObjects and self.depotFleetObjects[p.id]
    if row and row.record == record and row.verified then return 'In bay ' .. p.bay end
    -- Online, parked vehicles wait in storage rather than standing in their bays (watchDepotFleet): say so, so an
    -- empty bay isn't taken for a lost vehicle (issue 391).
    if self.mp and not row and not state then return 'Waiting in storage for bay ' .. p.bay .. '. Retrieve brings it out.' end
    return state and state.reason or 'Stored in bay ' .. p.bay
  end

  function c:guideDepotBay(bay, asset)
    self.depotBayGuide = { bay = bay, asset = asset, expires = (self.clock or 0) + 45 }
  end

  function c:depotRepresentation(record, requested)
    local p = record and record.parking
    local f = self.depot and self.depot.verified and self.depot.frame
    if not p then return end
    local now = self.depotFleetNow or self.clock or 0
    self.depotFleetFailures = self.depotFleetFailures or {}
    local failures = self.depotFleetFailures
    local function fail(message, delay, attempt)
      failures[p.id] = { reason = message, retry = now + (delay or 4), attempt = attempt }
      return nil, message
    end
    if not f then return fail('Waiting for your yard to load.', 1) end
    if failures[p.id] and failures[p.id].retry > now and not requested then return end
    local objects = self.depotFleetObjects or {}
    self.depotFleetObjects = objects
    local byBay, byVehicle = {}, {}
    for _, bay in ipairs(bays(self)) do byBay[bay.id] = bay end
    local bay = byBay[p.bay]
    if not bay then return fail('That bay isn\'t in this layout. Use Garage to bring it to you.') end
    local old = objects[p.id]
    if old and self.garage:exists(old.id) then
      if old.record ~= record or old.frame ~= f then return fail('Another vehicle is in that bay.') end
      if requested then old.retrievalUntil = now + 20 end
      old.verified, old.measured = insideMeasuredBay(self, f, bay, old.id)
      if old.verified then
        if not old.settled and self.garage.enableDepotAsset then self.garage:enableDepotAsset(old.id, false, not record.model) end
        old.settled, failures[p.id] = true, nil
        return old.id
      end
      if old.settled then
        return fail('It has moved out of bay ' .. bay.id .. '. Use Garage to bring it to you.', 3,
          { object = old.id, expected = old.expected, measured = old.measured })
      end
      if now >= old.verificationDeadline then
        local removed = self:dropDepotAsset(record, false, nil, true)
        return fail('It couldn\'t park safely in bay ' .. bay.id .. '.', 5,
          { object = old.id, expected = old.expected, measured = old.measured, removed = removed })
      end
      return nil, 'Checking the physical vehicle in bay ' .. p.bay .. '.'
    end
    if old then objects[p.id] = nil end
    if not self.garage.spawnDepotAsset then return fail('Can\'t bring it out here.') end
    for _, item in ipairs(assignments(self, false, true)) do
      if item.record ~= record and (item.parking.id == p.id or item.parking.bay == p.bay) then return fail('Two trailers share that bay. Use Garage to bring it to you.') end
    end
    local objectCount = 0
    local candidate, farthest
    for _, row in pairs(objects) do
      byVehicle[row.id] = row
      objectCount = objectCount + 1
      local park = row.record.parking
      local distance = park and (park.x - p.x)^2 + (park.y - p.y)^2
      if distance and distance > 25^2 and canDrop(self, row) and (not farthest or distance > farthest) then
        candidate, farthest = row, distance
      end
    end
    if objectCount >= LIMIT and (not requested or not candidate or not self:dropDepotAsset(candidate.record)) then
      return fail('Too many trailers out at once. Put one away first.')
    end
    local x, y, z = layout.world(f, bay.x, bay.y, 0)
    for _, v in ipairs(self.adapter:depotVehicles()) do
      if (v.x - x)^2 + (v.y - y)^2 < 16^2 then
        local neighbour = v.id and byVehicle[v.id]
        local other = neighbour and neighbour.record.parking and byBay[neighbour.record.parking.bay]
        -- Adjacent marked bays are safely disjoint. A vehicle that moved out of its assignment
        -- or has an unverified bounding box still uses the conservative exclusion.
        local fits = other and other.id ~= p.bay and insideMeasuredBay(self, f, other, v.id)
        if not fits then return fail('Move vehicles out of bay ' .. p.bay .. ' and try again.', 2) end
      end
    end
    local heading = bay.heading + math.deg(math.atan2(f.s, f.c))
    local model = record.model or record.config.model
    self.depotSpawningAsset = true
    local ok, id, why = pcall(self.garage.spawnDepotAsset, self.garage, model, record.config, x, y, z, heading, not record.model)
    self.depotSpawningAsset = nil
    if not ok or not id then return fail(why or 'BeamNG did not spawn the vehicle.', 5) end
    for _, row in pairs(objects) do
      if row.id == id then return fail('Couldn\'t bring it out. Try again.') end
    end
    failures[p.id] = nil
    local verified, measured = insideMeasuredBay(self, f, bay, id)
    objects[p.id] = { id = id, record = record, coupled = {}, frame = f,
      verified = verified, settled = verified, retrievalUntil = requested and now + 20 or nil, measured = measured, expected = { x = x, y = y, deckZ = z, heading = heading },
      verificationDeadline = now + 4 }
    if verified then
      if self.garage.enableDepotAsset then self.garage:enableDepotAsset(id, false, not record.model) end
      return id
    end
    return nil, 'Checking the physical vehicle in bay ' .. p.bay .. '.'
  end

  function c:adoptDepotAsset(record, id)
    if not self.garage:enableDepotAsset(id, false, not record.model) then return false end
    self.depotFleetObjects = self.depotFleetObjects or {}
    self.depotFleetObjects[record.parking.id] = { id = id, record = record, coupled = {}, frame = self.depot.frame, verified = true, settled = true }
    return true
  end

  -- Plan against fresh bay transforms. Do not mutate a record until construction succeeds.
  function c:replacementParking(design,count)
    local slots,used,plan=layout.parking(count,design),{},{}
    local rows=assignments(self,false,true)
    -- Keep active reservations first. Stored units already have full virtual records.
    local ordered,ids={},{}
    for _,active in ipairs({true,false}) do
      for _,row in ipairs(rows) do
        if (row.active==true)==active then ordered[#ordered+1]=row end
      end
    end
    for _,row in ipairs(ordered) do
      local old=row.parking
      if not M.identity(old.id) or ids[old.id] or row.record and row.record.assetId and row.record.assetId~=old.id then
        return nil,'Resolve conflicting fleet identities before redevelopment.'
      end
      ids[old.id]=true
      local size=row.record and M.cleanSize(row.record.parkingSize)
      if not size then
        -- Existing parking is evidence of fit only in an equivalent or larger bay.
        for _,prior in ipairs(bays(self)) do
          if prior.id==old.bay then
            local dx,dy=layout.localPoint(layout.frame(prior.x,prior.y,0,prior.heading),old.x,old.y)
            size={halfWidth=prior.width/2,halfLength=prior.length/2,offsetX=dx,offsetY=dy,height=old.height,legacy=true}
          end
        end
      end
      local assigned
      for _,b in ipairs(slots) do
        if size and M.findBay({b},b.x,b.y,size.halfWidth,size.halfLength,b.heading,used,size.legacy) then
          local x,y=layout.world(layout.frame(b.x,b.y,0,b.heading),size.offsetX,size.offsetY)
          assigned=M.clean({id=old.id,bay=b.id,x=x,y=y,heading=b.heading,height=size.height})
          if assigned then used[b.id]=true; break end
        end
      end
      if not assigned and (row.active or not design.capacity or not row.record) then
        return nil,'No safe replacement bay for '..tostring(old.id)
      end
      plan[#plan+1]={record=row.record,parking=assigned,id=old.id}
    end
    return plan
  end

  function c:applyDepotParking(plan)
    self.depotBayGuide=nil
    for _,item in ipairs(plan) do
      if item.record then
        item.record.assetId=item.record.assetId or item.id
        item.record.parking=item.parking
      else
        self.depotActiveCarBay=item.parking
      end
    end
  end

  -- Release 8 stored local poses. Move them by bay number once, before streaming.
  function c:refreshDepotParking()
    local data=self.depotSite and self.depotSite.depot
    local d=data and layout.savedDesign(data)
    if not d or not d.capacity or data.parkingRevision==81 then return end
    local slots=layout.parking(data.bays,d)
    for _,row in ipairs(assignments(self,false,true)) do
      local old=row.parking
      local index=tonumber(old.bay:match('(%d+)$'))
      if index and d.id=='roadtrain' and old.bay:sub(1,1)=='E' then index=index+10 end
      local b=slots[index]
      if b then
        local size=row.record and M.cleanSize(row.record.parkingSize)
        old.bay,old.heading=b.id,b.heading
        old.x,old.y=layout.world(layout.frame(b.x,b.y,0,b.heading),size and size.offsetX or 0,size and size.offsetY or 0)
      end
    end
    data.parkingRevision=81
  end

  function c:allocateDepotBays()
    local list, slots, occupied = assignments(self, true, true), bays(self), {}
    for _, row in ipairs(list) do if row.parking then occupied[row.parking.bay] = true end end
    local changed
    for _, row in ipairs(list) do
      local record, size = row.record, row.record and row.record.parkingSize
      if not row.active and not row.parking and size and (row.kind == 'vehicle' or record.at == 'base') then
        for _, bay in ipairs(slots) do
          if M.findBay({ bay }, bay.x, bay.y, size.halfWidth, size.halfLength, bay.heading, occupied) then
            local frame = layout.frame(bay.x, bay.y, 0, bay.heading)
            local x, y = layout.world(frame, size.offsetX, size.offsetY)
            self.depotParkingSerial = (self.depotParkingSerial or 0) + 1
            local id = record.assetId or row.kind .. '-' .. tostring(self.profile.generation or 0) .. '-' .. self.depotParkingSerial
            record.parking = M.clean({ id = id, bay = bay.id, x = x, y = y, heading = bay.heading, height = size.height })
            record.assetId, occupied[bay.id], changed = id, true, true
            break
          end
        end
      end
    end
    if changed then self:autoSaveSoon('assigning fleet bays') end
  end

  function c:watchDepotFleet(now)
    self.depotFleetNow = now
    if not self.garage or not self.depot then return end
    local depot = self.depot
    local guide = self.depotBayGuide
    if guide and (now > guide.expires or not self:insideFleetDepot()) then self.depotBayGuide = nil; guide = nil end
    if guide and depot.frame and debugDrawer and debugDrawer.drawText and vec3 and ColorF then
      for _, b in ipairs(bays(self)) do
        if b.id == guide.bay then
          local x, y, z = layout.world(depot.frame, b.x, b.y, 4)
          debugDrawer:drawText(vec3(x, y, z), 'Bay ' .. b.id, ColorF(1, 0.8, 0.2, 1))
          break
        end
      end
    end
    local distance = depot.distance
    if not depot.verified or not distance or distance > STREAM_OUT or self.depotFleetFrame ~= depot.frame then
      self:clearDepotFleet()
      self.depotFleetFrame = depot.frame
    end
    -- Online, parked units are kept as records only: every spawned car counts against the server's car limit and is
    -- shown to everyone, so the bays aren't filled with them. Retrieve still spawns the one asked for.
    if self.mp then return end
    if not (self.arrived and depot.verified and distance and distance <= STREAM_IN and self.garage.spawnDepotAsset) then return end
    if self.depotFleetCheck and now < self.depotFleetCheck then return end
    self.depotFleetCheck = now + 0.65
    self:allocateDepotBays()
    local assigned, seen, occupied, count = assignments(self), {}, {}, 0
    for _, item in ipairs(assigned) do
      local p = item.parking
      if not seen[p.id] and not occupied[p.bay] then seen[p.id], occupied[p.bay] = item.record, true end
    end
    for id, row in pairs(self.depotFleetObjects or {}) do
      if not self.garage:exists(row.id) then
        self.depotFleetObjects[id] = nil
      elseif seen[id] ~= row.record then
        self:dropDepotAsset(row.record)
      else
        count = count + 1
      end
    end
    for _, row in pairs(self.depotFleetObjects or {}) do
      if not row.settled and seen[row.record.parking.id] == row.record then self:depotRepresentation(row.record) end
    end
    if count >= LIMIT then return end
    for _, item in ipairs(assigned) do
      local p = item.parking
      if seen[p.id] == item.record and not (self.depotFleetObjects and self.depotFleetObjects[p.id])
          and self:depotRepresentation(item.record) then return end
    end
  end

  function c:depotFleetStatus(describe)
    local status = { bays = #bays(self), occupied = 0, streamed = 0, streamLimit = LIMIT, assets = {}, duplicates = 0 }
    local seen, used = {}, {}
    for _, item in ipairs(assignments(self, describe, true)) do
      local p = item.parking
      if p then
        local row = self.depotFleetObjects and self.depotFleetObjects[p.id]
        if seen[p.id] or used[p.bay] then status.duplicates = status.duplicates + 1 end
        if not used[p.bay] then status.occupied = status.occupied + 1 end
        seen[p.id], used[p.bay] = true, true
        local failure = self.depotFleetFailures and self.depotFleetFailures[p.id]
        local asset = { id = p.id, bay = p.bay, kind = item.kind, sceneId = row and row.id, reserved = item.active or nil, canonical = p,
          status = item.active and 'Reserved for active equipment' or self:depotAssetIssue(item.record), lastFailure = failure }
        if describe then
          asset.model = item.record and item.record.model
          asset.missing = failure and not row or nil
          if row then
            asset.expected, asset.measured, asset.verified = row.expected, row.measured, row.verified
            if self.garage.depotVehicleGeometry then asset.position = self.garage:depotVehicleGeometry(row.id) end
          end
        end
        status.assets[#status.assets + 1] = asset
        if row then status.streamed = status.streamed + 1 end
      else
        local record = item.record
        status.assets[#status.assets + 1] = { id = record.assetId, kind = item.kind,
          model = record.model or record.config and record.config.model, status = 'In storage' }
      end
    end
    status.distance = self.depot and self.depot.distance
    status.collisionReady = self.depot and self.depot.verified
    status.activeCar = self.depotActiveCarId
    status.activeTrailer = self.trailerOut and self.trailerOut.id
    status.guide = self.depotBayGuide
    return status
  end
end

return M
