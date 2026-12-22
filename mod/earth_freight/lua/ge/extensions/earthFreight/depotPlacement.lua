-- Runtime placement uses geographic anchors, never the transient Earth world coordinates.
local location = require('earthFreight/location')
local layout = require('earthFreight/depotLayout')
local scene = require('earthFreight/depotScene')
local roads = require('earthFreight/depotRoad')
local entrance = require('earthFreight/freightEntrance')
local camera=require('earthFreight/depotCamera')
-- MAX_REBUILDS: how many times a yard whose collision isn't confirmed is taken down and built again on one visit.
-- After that it stays standing and keeps being checked, so it never flashes in and out.
-- DRIVEN_AFTER / DRIVEN_SECONDS: see drivenOn.
local M = {SEARCH_RADIUS=900, MAX_REBUILDS=2, DRIVEN_AFTER=6, DRIVEN_SECONDS=3}

local function roadOverlaps(frame, rects, nodes)
  for id, n in pairs(nodes) do
    if n.pos then
      local ax, ay = layout.localPoint(frame, n.pos.x, n.pos.y)
      for nextId in pairs(n.links or {}) do
        local b = nodes[nextId]
        if b and b.pos and tostring(id) < tostring(nextId) then
          local bx, by = layout.localPoint(frame, b.pos.x, b.pos.y)
          -- BeamNG nodes carry a road radius where the graph knows the width.
          local pad = math.max(5, tonumber(n.radius) or 0, tonumber(b.radius) or 0) + 2
          if layout.segment(rects, ax, ay, bx, by, pad) then return true end
        end
      end
    end
  end
  return false
end

local function render(p, frame, toes)
  local last = p.renderFrame
  if last and p.renderToes == toes and last.c == frame.c and last.s == frame.s
      and last.x == frame.x and last.y == frame.y and last.z == frame.z then return end
  if not p.geometry or p.renderToes ~= toes then
    p.geometry, p.ghost = scene.geometry(p.bays, toes, p.plan or (p.short and layout.shorten(p.design) or p.design),nil,p.shoulders,true), nil
  end
  -- Only lift the placeholder. A fitted preview uses the build coordinates.
  local visual=frame
  if p.camera and not toes then
    visual={x=frame.x,y=frame.y,c=frame.c,s=frame.s,z=math.max(frame.z,p.high or frame.z)+2}
  end
  p.ghost = scene.ghost(visual, p.geometry, p.ghost)
  p.renderFrame, p.renderToes = frame, toes
end

local function terrainReady(adapter, x, y, count, design, frame)
  -- Actual footprint bounds, without the old graph search padding.
  local radius = layout.radius(count, design)
  if adapter.depotTerrainReady then return adapter:depotTerrainReady(x,y,radius,frame,design and layout.rectangles(count,design)) end
  local coverage = adapter:roadSearchRadius(x, y)
  return coverage and coverage >= radius
end

local function validate(adapter, p, frame, rects, clearanceAvailable, cache)
  p.obstruction = nil
  local nodes = adapter:depotRoads()
  if not nodes then return nil, 'Waiting for the Earth road graph.', true end
  local edges
  if p.design and p.design.access then
    -- Road checks already passed for this candidate.
  elseif p.design then
    edges = roads.edges(frame, nodes, layout.radius(p.bays, p.design))
    local why,edge=roads.overlaps({rects[1]},edges)
    if why then p.obstruction={category='mapped road',id=edge.id}; return nil,why end
  elseif roadOverlaps(frame, rects, nodes) then
    return nil, 'The slab or a driveway would obstruct a road.'
  end
  for _, building in ipairs(p.buildings or {}) do
    local ring = entrance.outlineRing(building.outline, function(lat, lon)
      local x, y = adapter:entrancePoint(lat, lon)
      if x and y then return layout.localPoint(frame, x, y) end
    end)
    if ring then
      if layout.overlaps(rects, ring) then
        p.obstruction = { category = 'mapped building', id = building.id, bounds = ring, x = ring[1].x, y = ring[1].y }
        return nil, 'The footprint overlaps a mapped building.'
      end
    end
  end
  for _, pos in ipairs(adapter:depotVehicles()) do
    local x, y = layout.localPoint(frame, pos.x, pos.y)
    if layout.contains(rects, x, y, adapter.depotVehicleRadius and adapter:depotVehicleRadius(pos.id) or 12) then
      p.obstruction = { category = 'vehicle', id = pos.id, x = x, y = y, worldX = pos.x, worldY = pos.y, surface = pos.z }
      return nil, 'Move the marked vehicle clear of the slab and driveways.', true
    end
  end
  local function sample(x, y, roadZ)
    if cache and cache[x] and cache[x][y] and not roadZ then return unpack(cache[x][y]) end
    local wx,wy=layout.world(frame,x,y)
    local ground,hit=adapter:depotSurface(wx,wy)
    local wet=ground and p.water and p.water(wx,wy,ground)
    if p.retiring and ground and hit and hit>ground+0.005 and p.retiring(wx,wy,hit) then
      hit=ground
    end
    if p.driveJob and ground and hit and hit>ground+0.005 then
      local job=p.driveJob
      local z,part=scene.driveHeight(job.drive,x,y)
      if z and math.abs(hit-frame.z-z)<0.045 then
        if log and not job.logged[part] then
          job.logged[part]=true
          log('I','wwDepot',string.format('Rebuild matched old %s at local %.3f, %.3f. Hit %.3f m above ground, mesh residual %.3f m.',
            part,x,y,hit-ground,hit-frame.z-z))
        end
        -- On repeat builds the old toe may cover a raised public shoulder.
        -- Remove only its 5 mm finish when the graph corroborates the hit.
        if roadZ and math.abs(hit-roadZ)<0.15 then
          if part=='deck' then hit=math.max(ground,frame.z+z-0.005) end
        else
          hit=ground
        end
      end
    end
    if cache and ground and hit and not roadZ then
      cache[x]=cache[x] or {}
      cache[x][y]={ground,hit,wet}
    end
    return ground,hit,wet
  end
  p.short=nil
  local z, toes, terrain, obstruction
  if p.design and p.design.schema and not p.design.access then
    z,toes,terrain=layout.grade(p.bays,sample,layout.shorten(p.design))
    p.short=z and terrain.groundMax-terrain.groundMin<=0.12 or nil
  end
  local fixed=p.previous and frame.z
  if not p.short then z,toes,terrain,obstruction=layout.grade(p.bays,sample,p.design,false,fixed,p.originalOnly) end
  p.obstruction = obstruction
  local provisional = not z and obstruction and obstruction.category~='water' and clearanceAvailable and not p.clearing and not p.clearFailed
  if provisional and p.items then
    -- Only a nearby removable row can justify deferring a static hit.
    provisional=false
    for _,item in ipairs(p.items) do
      if item.clearable and item.x and item.y and (item.x-obstruction.x)^2+(item.y-obstruction.y)^2<=64 then
        provisional=true
        break
      end
    end
  end
  if provisional then
    z, toes, terrain = layout.grade(p.bays, function(x, y, roadZ)
      local ground, top, wet = sample(x, y, roadZ)
      if top and ground and top-ground>layout.OBSTRUCTION then
        for _,item in ipairs(p.items or {}) do
          if item.clearable and item.x and item.y and (item.x-x)^2+(item.y-y)^2<=64 then return ground,ground,wet end
        end
        if p.items then return ground,top,wet end
      end
      return ground, top and ground, wet
    end, p.design,false,fixed,p.originalOnly)
  end
  if not z then return nil, toes, toes == 'Waiting for collision terrain.' end
  if edges then
    local d=p.short and layout.shorten(p.design) or p.design
    local problem,edge=roads.overlaps(layout.rectangles(p.bays,d),edges,d,z,toes)
    if problem then
      p.obstruction={category='mapped road',id=edge.id,bounds={edge.ax,edge.ay,edge.bx,edge.by}}
      return nil,problem
    end
  end
  p.shoulders,terrain.shoulders=terrain.shoulders,nil
  p.terrain = terrain
  return { x = frame.x, y = frame.y, z = z, c = frame.c, s = frame.s }, toes, nil, provisional
end

-- Test complete combinations, sharing terrain probes within one preview only.
local function planAccess(adapter,p,frame,site)
  local nodes=adapter:depotRoads()
  if not nodes then return nil,'Waiting for the Earth road graph.',true end
  local edges=roads.edges(frame,nodes,layout.radius(p.bays,p.design,true))
  if p.previous and not p.manual and #edges==0 then return nil,'Waiting for nearby road links. Retry when the road loads.',true end
  local slab={layout.rectangles(p.bays,p.design)[1]}
  local why,edge=roads.overlaps(slab,edges)
  if why then p.obstruction={category='mapped road',id=edge.id,x=edge.ax,y=edge.ay}; return nil,why end
  local cache,chosen,firstIssue,waiting={},{}
  local water=adapter.depotWater and adapter:depotWater(frame)
  local scans={}
  local function inspect(d)
    if not site or not site.inspect then return {} end
    return site:inspect(frame,p.bays,d,scans)
  end
  local originalOnly=false
  local function attempt(access)
    local d=layout.withAccess(p.design,access,p.previous and p.previous.depth or layout.DEPTH)
    if not d then return nil,'Invalid entrance geometry.' end
    if not terrainReady(adapter,frame.x,frame.y,p.bays,d,frame) then return nil,'Loading collision terrain. Retrying automatically. Move the parked rig closer if needed.',true end
    if p.validateSite then
      local why=p.validateSite(d)
      if why then return nil,why end
    end
    local problem=roads.overlaps(slab,edges,d)
    if problem then return nil,problem end
    local q={originalOnly=originalOnly,design=d,bays=p.bays,retiring=p.retiring,buildings=p.buildings,clearing=p.clearing,clearFailed=p.clearFailed,water=water}
    local rects=layout.rectangles(p.bays,d)
    local items=inspect(d)
    if p.previous then
      table.remove(rects,1)
      q.previous,q.driveJob=p.previous,p
      local corridor={}
      for _,item in ipairs(items) do
        if layout.contains(rects,item.x,item.y,0.005) then corridor[#corridor+1]=item end
      end
      items=corridor
    end
    q.items=items
    for _,item in ipairs(items) do
      if not item.clearable then return nil,'Protected '..tostring(item.category)..' in construction area.',false,item end
    end
    local result,toes,retry,provisional=validate(adapter,q,frame,rects,
      #items>0 and site:supported(),cache)
    if not result then return nil,toes,retry,q.obstruction end
    local unsafe=roads.overlaps(slab,edges,d,result.z,toes)
    if unsafe then return nil,unsafe..'. Check bridge height and lane clearance.' end
    return {frame=result,toes=toes,plan=d,terrain=q.terrain,shoulders=q.shoulders,scenery=items,
      obstruction=q.obstruction or items[1],provisional=provisional or (#items>0 and not p.clearing and site:supported())}
  end
  local best
  local function check(list)
    local result,msg,retry,marker=attempt(list)
    if not result then
      if retry then waiting=msg end
      if not firstIssue or marker and not firstIssue[3] then firstIssue={msg,retry,marker} end
    end
    return result
  end
  if p.clearing and p.plan then
    best=check(p.plan.access)
  else
    local options,reason=roads.options(p.design,edges)
    p.roadIssue=reason
    local function search(listOptions,limit)
      for n,option in ipairs(listOptions) do
        if limit and n>limit then break end
        local a=option.spec
        if p.previous then
          -- Preserve every existing gate and its associated fence and paint.
          local list={}
          local match
          for i,old in ipairs(p.previous.access) do
            list[i]=old
            if old.index==a.index then list[i],match=a,true end
          end
          if match then
            best=check(list)
            if best then break end
          end
        elseif not chosen[1] or chosen[1].index~=a.index then
          local list=chosen[1] and {chosen[1],a} or {a}
          local candidate=check(list)
          if candidate then
            best,chosen=candidate,list
            if #chosen==2 then break end
          end
        end
      end
    end
    -- Preserve the first successful 8.4 gate set before widening the search.
    originalOnly=true
    search(options)
    if not best then
      originalOnly=false
      search(options,6)
      if not best then search(roads.options(p.design,edges,true),12) end
    end
  end
  if firstIssue then p.roadIssue=firstIssue[1] end
  local roadFailure=firstIssue
  if not best and p.previous then
    return nil,waiting or firstIssue and firstIssue[1] or ('No safe link at the existing gate. '..(p.roadIssue or '')),waiting~=nil
  end
  if not best and not p.clearing then
    local ranked=roads.standardOptions(p.design,edges)
    for _,length in ipairs({layout.RAMP_LENGTH,24,12,72,108}) do
      for _,gate in ipairs(ranked) do
        best=check({{index=gate.index,length=length,shift=0,skew=0,standard=true}})
        if best then break end
      end
      if best then break end
    end
  end
  if not best then
    if waiting then return nil,waiting,true end
    if firstIssue then
      local issue=roadFailure or firstIssue
      p.obstruction=issue[3]
      if not roadFailure and p.roadIssue then
        return nil,p.roadIssue..' Off-road ramp: '..issue[1],issue[2]
      end
      return nil,issue[1],issue[2]
    end
    return nil,'No safe vehicle access. Try moving clear of obstacles.'
  end
  p.plan,p.terrain,p.shoulders,p.scenery,p.obstruction=best.plan,best.terrain,best.shoulders,best.scenery,best.obstruction
  return best.frame,best.toes,nil,best.provisional
end

-- Whether a support probe that missed the deck still finds something solid at or above deck height (expected z):
-- the ground poking through a few centimetres, or a fixed object standing on the deck.
function M.covered(z, measured, ground)
  return (ground ~= nil and ground >= z - 0.045 and ground <= z + 0.6) or (measured ~= nil and measured >= z - 0.035)
end

function M.new(adapter, shared, key)
  local owned, previewKey = key or "owned", key and key.."_preview" or "preview"
  local depot = { state = 'no_depot' }
  local site = shared or adapter.depotSite and adapter:depotSite()

  function depot:planReplacement(q)
    return planAccess(adapter,q,q.frame,site)
  end

  local driveKey=owned..'_drive'
  function depot:stopDrive(reason)
    local p=self.driveJob
    if p and p.pending and self.mesh and self.mesh.drive==p.pending then
      if log then log('W','wwDepot','Drive rollback reason='..tostring(reason or 'rebuild cancelled')) end
      local restored=scene.restoreDrive(self.mesh,p.frame,p.drive)
      reason=restored and ((reason or 'Rebuild cancelled.')..' Previous surface restored.')
        or 'Driveway rollback failed. Move clear for streaming recovery.'
      self.probeAt=nil
    end
    if p and site then site:remove(driveKey) end
    self.driveJob=nil
    self.drivewayStatus=reason
    if reason and log then log('I','wwDepot',reason) end
    return false
  end

  function depot:startDrive(property,now,manual,checkSite)
    local old=property and property.depot
    if self.driveJob or self.preview or self.staged or not self.verified or self.spawned~=property
        or not old or not old.access or not self.mesh or not self.mesh.drive then return false end
    local job={previous=old,drive=self.mesh.drive,logged={},design=layout.savedTemplate(old),bays=old.bays,
      frame=self.frame,property=property,deadline=now+12,manual=manual,validateSite=checkSite}
    self.driveJob,self.driveAttempt,self.drivewayStatus=job,self.mesh,'Checking road access...'
    if not adapter.freightFootprints or not adapter:freightFootprints(property,function(reply)
      if self.driveJob==job and reply and not reply.pending then
        job.buildings=reply.buildings or {}
      end
    end,360) then job.buildings={} end
    return true
  end

  -- Keep the saved approach and its collision recipe until the engine
  -- reports the new deck. Never replan against the unverified mesh.
  function depot:verifyDrive(now,p)
    p.attempt=p.attempt+1
    local ok,ready,detail=pcall(function()
      if not scene.exists(p.pending) then return false,'mesh unregistered' end
      if not terrainReady(adapter,p.frame.x,p.frame.y,p.bays,p.plan,p.frame) then
        return false,'terrain coverage pending'
      end
      return self:supports(p.frame,p.data,p.plan,true)
    end)
    if not ok or not ready then
      local retry=ok and now<p.deadline and p.attempt<7
      if log then log('W','wwDepot',string.format('Drive support attempt=%d ready=false %s reason=%s',
        p.attempt,retry and 'retry' or 'reject',tostring(ok and detail or ready))) end
      if not retry then return self:stopDrive('Driveway support failed.') end
      p.retry=math.min(p.deadline,now+0.15)
      self.drivewayStatus='Waiting for driveway collision...'
      return
    end
    if log then log('I','wwDepot','Drive support ready=true attempt='..p.attempt) end
    p.pending=nil
    p.property.depot=p.data
    self.probeAt=nil
    if site then
      site:remove(owned)
      site:set(owned,p.frame,p.bays,p.plan)
    end
    local ramp=p.plan.ramps[1]
    self:stopDrive(string.format('Driveway rebuilt to the road shoulder. %s gate, %.1f m.',ramp.id,ramp.length))
    return true
  end

  function depot:stepDrive(now,property)
    local p=self.driveJob
    if not p then return end
    if p.property~=property or self.frame~=p.frame or self.mesh~=self.driveAttempt or not self.verified
        or property.depot~=p.previous or self.preview then return self:stopDrive('Depot changed during driveway check.') end
    if p.pending then
      if now>=p.retry then return self:verifyDrive(now,p) end
      return
    end
    if now>p.deadline then return self:stopDrive(p.issue or 'Driveway checks timed out.') end
    if not p.buildings or p.retry and now<p.retry then return end
    local old=p.previous
    local area=layout.rectangles(old.bays,layout.savedDesign(old))
    table.remove(area,1)
    for _,v in ipairs(adapter:depotVehicles()) do
      local x,y=layout.localPoint(p.frame,v.x,v.y)
      if layout.contains(area,x,y,adapter.depotVehicleRadius and adapter:depotVehicleRadius(v.id) or 12) then
        return self:stopDrive('Clear the existing driveway before rebuilding.')
      end
    end
    local f,toes,retry,provisional=planAccess(adapter,p,p.frame,site)
    if not f then
      if retry or p.clearing then p.issue,p.retry=toes,now+1; return end
      return self:stopDrive(toes)
    end
    if provisional then
      if not site:set(driveKey,p.frame,p.bays,p.plan) then return self:stopDrive('Scenery clearance unavailable.') end
      p.clearing,p.retry=now,now+0.7
      return
    end
    local data=layout.clean(old)
    if not data then return self:stopDrive('Saved driveway unavailable.') end
    data.arrival=nil
    data.access,data.toes,data.drivewayVersion=p.plan.access,toes,7
    data=layout.clean(data)
    if not data then return self:stopDrive('Invalid driveway profile.') end
    local groups=scene.geometry(data.bays,toes,p.plan,nil,p.shoulders)
    if log then
      for i,r in ipairs(p.plan.ramps) do
        local x,y=layout.world(layout.rampFrame(r),layout.path(r,0,1))
        local wx,wy,wz=layout.world(p.frame,x,y,layout.rampZ(toes[i],0,1,r.width,r.profile))
        log('I','wwDepot',string.format('Drive endpoint gate=%s length=%.2f local=(%.3f,%.3f) world=(%.3f,%.3f,%.3f)',
          r.id,r.length,x,y,wx,wy,wz))
      end
    end
    local ok,why=scene.replaceDrive(self.mesh,p.frame,groups)
    if not ok then return self:stopDrive(why) end
    p.pending,p.data,p.attempt,p.deadline=self.mesh.drive,data,0,now+1.2
    return self:verifyDrive(now,p)
  end

  function depot:cancel()
    if self.driveJob then self:stopDrive() end
    camera.close(self.preview)
    if self.staged then scene.remove(self.staged.mesh); self.staged,self.probeAt=nil,nil end
    if site then site:remove(previewKey) end
    self.preview = nil
  end

  function depot:hideFar()
    if self.far then pcall(function() self.far:delete() end) end
    self.far,self.farFrame,self.farRetry=nil,nil,nil
  end
  function depot:clear()
    self:hideFar()
    if self.unwatch then self.unwatch(); self.unwatch=nil end
    self.stream,self.driveAttempt,self.drivewayStatus=nil,nil,nil
    self:cancel()
    if site then site:remove(owned) end
    scene.remove(self.mesh)
    self.mesh, self.spawned, self.preview = nil, nil, nil
    self.frame, self.restoreAt, self.verified, self.lastAttempt, self.rebuilds = nil, nil, nil, nil, nil
    self.state, self.terrain, self.distance, self.target = 'no_depot', nil, nil, nil
  end

  local function aimPoint(sample, distance)
    return location.destination(sample, sample.cameraHeading or sample.heading or 0, distance)
  end

  function depot:aim(sample, count, design)
    self:cancel()
    local heading = sample.cameraHeading or sample.heading or 0
    local x, y = layout.dimensions(count, design)
    local distance = math.max(x, y) + layout.RAMP_LENGTH + 20
    self.preview = { point = aimPoint(sample, distance), heading = heading % 360,
      distance = distance, bays = design and design.capacity or count, design = design, state = 'pending', status = 'Checking the depot footprint...' }
  end

  function depot:adjust(action, sample)
    local p = self.preview
    if not p or p.clearing or self.staged then return false end
    p.clearFailed, p.clearanceProblem, p.scenery = nil, nil, nil
    local layoutId = action:match('^layout:(%w+)$')
    if layoutId then
      if p.relocating then return false end
      local design = layout.design(layoutId, layout.VERSION)
      if not design then return false end
      p.design, p.geometry, p.renderFrame = design, nil, nil
      p.bays,p.plan,p.shoulders=design.capacity or p.bays,nil,nil
      p.visualLift, p.visualToes = nil, nil
      p.buildings, p.lookup, p.lookupDone, p.lookupPoint = nil, nil, nil, nil
      p.state, p.status, p.checkAt = 'pending', 'Checking the new layout...', nil
      return true
    end
    local turns = { turnLeft = -1, turnRight = 1, turnLeftLarge = -15, turnRightLarge = 15 }
    local moves = { forward = 0, right = 90, back = 180, left = 270 }
    if p.camera and action=='resume' then return false end
    p.boundary=nil
    p.beforeMove=p.point
    local large=action:match('^(%a+)Large$')
    if action == 'fix' and not p.fixed then
      p.fixed = true
    elseif action == 'resume' and p.fixed then
      p.point, p.fixed = aimPoint(sample, p.distance), false
    elseif action == 'nearer' or action == 'farther' then
      if p.fixed then return false end
      p.distance = math.max(70, math.min(245, p.distance + (action == 'nearer' and -10 or 10)))
      p.point = aimPoint(sample, p.distance)
    elseif turns[action] then
      p.heading = (p.heading + turns[action]) % 360
    elseif p.fixed and moves[large] then
      p.point=location.destination(p.point,p.heading+moves[large],20)
    elseif p.fixed and moves[action] then
      p.point = location.destination(p.point, p.heading + moves[action], 1)
    else
      return false
    end
    if p.camera and location.distance(sample,p.point)>M.SEARCH_RADIUS then
      p.boundary='900 m search limit. Move the parked rig closer.'
      p.point=p.beforeMove or p.checkedPoint or aimPoint(sample,p.distance)
    end
    p.state, p.status, p.checkAt = 'pending', 'Checking the depot footprint...', nil
    return true
  end

  function depot:check(now, sample, force)
    local p = self.preview
    if not p then return end
    local x, y, reference = adapter:depotFrame(p.point)
    if not x or not reference then
      p.state, p.status, p.ghost, p.renderFrame, p.checkAt = 'pending', 'Waiting for the Earth world frame.', nil, nil, nil
      return
    end
    local frame = layout.frame(x, y, reference, adapter:depotHeading(p.point, p.heading))
    if not adapter.planDepotAccess and not terrainReady(adapter, x, y, p.bays, p.design) then
      local ground = adapter:depotGround(x, y)
      frame.z = ground and ground + layout.SLAB_CLEARANCE or reference
      p.state, p.status = 'pending', 'Waiting for terrain across the depot footprint.'
      render(p, frame)
      return
    end
    if not location.valid(sample) or location.distance(sample, p.point) > (p.camera and M.SEARCH_RADIUS or 260) then
      p.state, p.status, p.ghost, p.renderFrame, p.checkAt = 'invalid', 'Move closer to the depot or place it ahead of you.', nil, nil, nil
      return
    end
    local ref = adapter:depotGround(x, y)
    frame.z = ref and ref + (p.visualLift or layout.SLAB_CLEARANCE) or reference
    local last=p.renderFrame
    if p.checkAt==math.huge and (not last or math.abs(last.x-x)+math.abs(last.y-y)
        +math.abs(last.z-frame.z)>0.06 or math.abs(last.c-frame.c)+math.abs(last.s-frame.s)>0.0004) then
      p.checkAt=nil
    end
    if not force and p.checkAt and now < p.checkAt then
      render(p, frame, p.visualToes)
      return
    end
    if p.lookupPoint and location.distance(p.lookupPoint, p.point) > 20 then
      p.buildings, p.lookup, p.lookupDone = nil, nil, nil
    end
    if not p.lookup and not p.lookupDone then
      local token = {}
      p.coverage=nil
      p.lookup, p.lookupUntil, p.lookupPoint = token, now + 5, location.copy(p.point)
      local sent = adapter:freightFootprints(p.point, function(reply)
        if self.preview ~= p or p.lookup ~= token or type(reply) ~= 'table' then return end
        p.coverage=not reply.pending and not reply.error and type(reply.buildings)=='table' and #reply.buildings<100
        p.buildings = reply.buildings or p.buildings
        if not reply.pending then p.lookupDone, p.lookup, p.checkAt = true, nil, nil end
      end, p.design and p.design.capacity and math.ceil(layout.radius(p.bays,p.design,true))+20 or p.design and 360 or 220)
      if not sent then p.lookupDone, p.lookup = true, nil end
    end
    if p.lookup and now >= p.lookupUntil then p.lookupDone, p.lookup = true, nil end
    if p.redevelop then
      if p.lookupDone and not p.coverage then
        p.state,p.status='invalid','Building coverage unavailable or incomplete. Move and retry.'
        return
      end
      p.retiring=require('earthFreight/depotChange').retiring(self,p.relocating)
    end
    if p.camera then
      p.high=frame.z
      local w,h=layout.dimensions(p.bays,p.design)
      for i=-5,5 do for j=-6,6 do
        local ground=adapter:depotGround(layout.world(frame,i*w/5,j*h/6))
        if ground then p.high=math.max(p.high,ground) end
      end end
    end
    p.checkedPoint = location.copy(p.point)
    local plan,data,retry,provisional
    if adapter.planDepotAccess and p.design and p.design.schema then
      if not p.clearing then
        p.plan,p.obstruction,p.geometry,p.renderFrame=nil,nil,nil,nil
        p.shoulders,p.scenery,p.adjusted,p.visualToes=nil,nil,nil,nil
      end
      plan,data,retry,provisional=planAccess(adapter,p,frame,site)
    else
      plan,data,retry,provisional=validate(adapter,p,frame,layout.rectangles(p.bays,p.design),site and site:supported())
    end
    if p.clearing and site then
      local _, vegetation, protected = site:remaining(previewKey, now)
      local scan = site:diagnostics(previewKey)
      p.scenery = scan and scan.obstructions
      if protected and protected > 0 then
        for _, item in ipairs(p.scenery or {}) do
          if not item.clearable then p.obstruction = item; break end
        end
        self:reject('Protected scenery remains in the footprint. Move clear of the marked object.', now)
        return
      end
      if vegetation and vegetation > 0 and not p.plan then
        plan = nil
        data = type(data) == 'string' and data or 'Waiting for vegetation collision to clear.'
      end
    end
    if p.clearing and not plan then
      p.clearanceProblem = data
      p.state, p.status, p.checkAt = 'pending', data or 'Checking ground collision after clearing foliage.', now + 0.5
      return
    end
    if not plan then
      p.state, p.status, p.checkAt = retry and 'pending' or 'invalid', data, now + (p.fixed and (retry and 1 or 2) or 0.55)
      p.visualLift, p.visualToes = nil, nil
      if p.camera and p.fixed and not retry and not p.lookup and not p.obstruction then
        p.checkAt=math.huge
        frame.z=ref and ref+layout.SLAB_CLEARANCE or reference
      end
      render(p, frame)
      return
    end
    p.visualLift, p.visualToes = ref and plan.z - ref or nil, data
    render(p, plan, data)
    if p.lookup then
      p.state, p.status, p.checkAt = 'pending', 'Waiting for Earth building footprints...', now + 1
      return
    end
    local checked = p.clearing and now < p.clearing + 0.5
    p.state = checked and 'pending' or (provisional and 'clearance' or 'valid')
    p.status = checked and 'Waiting for the scenery collision update.'
      or provisional and 'Scenery needs inspection. Confirm to try reversible clearance and recheck collision.'
      or 'Site is ready to develop.'
    if p.plan then
      p.adjusted=p.plan.ramps[1].standard
      if not checked then
        local label=p.adjusted and 'Ready with off-road ramp' or 'Ready with road access'
        local gates={}
        for _,r in ipairs(p.plan.ramps) do gates[#gates+1]=r.id..' '..math.floor(r.length+0.5)..' m' end
        p.status=label..' | '..table.concat(gates,', ')..(p.adjusted and p.roadIssue and ' | '..p.roadIssue or '')..(provisional and '. Clear scenery and recheck on confirmation.' or '')
      end
    end
    -- Movement/layout changes invalidate checkAt. Confirmation always forces
    -- a fresh survey, even when a stationary aerial preview is cached.
    p.checkAt = p.camera and p.fixed and not p.clearing and not provisional and math.huge
      or now + (p.clearing and 0.5 or (p.fixed and 2 or 0.55))
    if not checked then return plan, data end
  end

  function depot:reject(reason, now)
    if self.staged then scene.remove(self.staged.mesh); self.staged,self.probeAt=nil,nil end
    local p = self.preview
    if not p then return end
    if p.clearing and site then site:remove(previewKey) end
    p.clearFailed = p.clearing and true or p.clearFailed
    p.clearing, p.state, p.status, p.checkAt = nil, 'invalid', reason, now and now + 2
    self.lastRejection = { reason = reason, obstruction = p.obstruction, scenery = p.scenery, at = now }
  end

  function depot:build(now, sample)
    local p = self.preview
    if not p or not p.fixed then return end
    if p.clearing and now < p.clearing + 0.5 then return end
    local frame, toes = self:check(now, sample, true)
    if not frame then
      self.lastRejection = { reason = p.status, obstruction = p.obstruction, at = now }
      return
    end
    if p.validateSite then
      local problem=p.validateSite(p.plan or p.design)
      if problem then self:reject(problem,now); return end
    end
    if not p.clearing and site and site:set(previewKey, frame, p.bays, p.plan or p.design) then
      p.clearing, p.state, p.status, p.checkAt = now, 'pending', 'Clearing the site and checking collision...', now + 0.5
      return
    end
    if p.state == 'clearance' then return end
    local spot, height = adapter:depotAnchor(frame.x, frame.y, frame.z)
    local data = spot and layout.clean({ version = p.design and p.design.version or 1, layout = p.design and p.design.id, heading = p.heading,
      height = height, drivewayVersion=7, access=p.plan and p.plan.access, depth=p.plan and p.plan.depth, short=p.short, bays = p.bays, toes = toes })
    if not data then
      self:reject('Earth could not anchor the depot here. Adjust the position and retry.', now)
      return
    end
    local mesh, err = scene.spawn(frame, scene.geometry(data.bays, data.toes, layout.savedDesign(data),nil,p.shoulders))
    if not mesh then
      self:reject('The depot mesh could not be registered. Adjust the position or retry. See the game log for details.', now)
      return nil, nil, err
    end
    self.staged = { point = spot, data = data, mesh = mesh, frame = frame, deadline = now + 7 }
    return spot, data, mesh, frame
  end

  function depot:constructionReady(now)
    local s = self.staged
    if not s then return end
    local x, y, z = adapter:depotFrame(s.point, s.data.height)
    if not x or not z or math.abs(s.frame.x - x) + math.abs(s.frame.y - y) + math.abs(s.frame.z - z) > 0.5 then
      self:reject('Earth moved the world frame during construction. Confirm the site again.', now)
      return false
    end
    if self.preview.redevelop then
      local rects=layout.rectangles(s.data.bays,layout.savedDesign(s.data))
      for _,v in ipairs(adapter:depotVehicles()) do
        local u,w=layout.localPoint(s.frame,v.x,v.y)
        if layout.contains(rects,u,w,adapter.depotVehicleRadius and adapter:depotVehicleRadius(v.id) or 12) then
          self:reject('A vehicle entered the construction area.',now)
          return false
        end
      end
    end
    local ready = scene.exists(s.mesh) and self:supports(s.frame, s.data, layout.savedDesign(s.data),false,self.preview.redevelop)
    if not ready then
      if now >= s.deadline then
        self:reject('The new foundation did not register supporting collision. Adjust the site and retry.', now)
      else
        self.preview.state, self.preview.status = 'pending', 'Verifying the new foundation collision.'
      end
    end
    return ready
  end

  function depot:use(property, mesh, frame, pay)
    -- Complete fallible scenery work before debiting or retiring collision.
    local function prepare()
      if site then
        local registered=site:set(owned,frame,property.depot.bays,layout.savedDesign(property.depot))
        if self.preview.clearing and not registered then return false end
        site:remove(previewKey)
      end
      return true
    end
    local ok,prepared=pcall(prepare)
    if not ok or not prepared or not pay() then
      if site then
        local old=self.spawned and self.spawned.depot
        if old and self.frame then
          pcall(site.set,site,owned,self.frame,old.bays,layout.savedDesign(old))
        else
          pcall(site.remove,site,owned)
        end
      end
      self:cancel()
      return false
    end
    camera.close(self.preview)
    scene.remove(self.mesh)
    self.staged = nil
    self.drivewayStatus=nil
    self.lastGrading = self.preview and self.preview.terrain
    self.preview, self.spawned, self.mesh, self.frame = nil, property, mesh, frame
    self.verified, self.state, self.probeAt, self.probeSince = nil, 'checking_collision', nil, nil
    return true
  end

  function depot:update(now,sample,property)
    if property and not self.unwatch and adapter.watchEntranceFrame then
      self.unwatch=adapter:watchEntranceFrame(function()
        self.probeAt,self.restoreAt,self.verified=nil,nil,nil
        self:hideFar()
      end)
    end
    self:refresh(now,sample,property)
    if self.driveAttempt~=self.mesh then self.driveAttempt=nil end
    if self.mesh or not property or not self.distance or self.distance>layout.UNLOAD_RADIUS
        or self.distance<60 or self.state=='waiting_for_earth_frame' then self:hideFar() end
    if self.stream then
      local s=self.stream
      if self.far or self.mesh then s.visual=s.visual or self.distance end
      if self.mesh then s.solid=s.solid or self.distance end
      if self.verified then s.ready=s.ready or self.distance end
      if s.state~=self.state then
        s.state,s.since=self.state,now
        if log then log('I','wwDepot',string.format('%s footprint=%.1fm proxy=%s terrain=%s',self.state,self.distance or -1,tostring(self.far~=nil),tostring(self.terrain))) end
      end
    end
  end

  function depot:refresh(now, sample, property)
    if site then site:sync() end
    local p = self.preview
    if p and not camera.update(p,adapter,now) then local why=p.cameraStop; self:cancel(); p=nil; self.interrupted=why or true end
    if p and sample and sample.valid then
      if not p.fixed then
        p.point = aimPoint(sample, p.distance)
        if p.checkedPoint and location.distance(p.checkedPoint, p.point) > 0.5 then
          p.state, p.status = 'pending', 'Checking the moving footprint...'
        end
      end
      if not self.staged then self:check(now, sample) end
      if not self.staged and p.clearing and p.state ~= 'valid' and now >= p.clearing + 9 then
        self:reject((p.clearanceProblem or 'The clearance check did not finish.') ..
          ' Move clear of the marked area, or unlock and retry.', now)
      end
      if p.ghost then scene.draw(p.ghost, p.adjusted and p.state=='valid' and 'clearance' or p.state, p.renderFrame, p.obstruction) end
    end
    local data = property and property.depot
    local distance = data and sample and sample.valid and layout.distanceToFootprint(property, sample)
    self.distance = distance or nil
    if not data or self.spawned and self.spawned ~= property
        or self.mesh and (not scene.exists(self.mesh) or not self.keepForFleet and distance and distance > layout.UNLOAD_RADIUS) then
      scene.remove(self.mesh)
      if site then site:remove(owned) end
      self.mesh, self.spawned, self.frame, self.verified, self.probeAt, self.restoreAt, self.probeSince = nil, nil, nil, nil, nil, nil, nil
      self.rebuilds = nil
    end
    if not data then self.state,self.stream = 'no_depot',nil; return end
    if not distance then self.state,self.verified,self.probeAt = 'waiting_for_player',nil,nil; return end
    if distance>layout.UNLOAD_RADIUS and not self.mesh then self.stream=nil end
    if distance>layout.LOAD_RADIUS and not self.mesh and not self.stream then self.state='out_of_range'; return end
    self.stream=self.stream or {requested=distance}
    local design = layout.savedDesign(data)
    local x, y, z = adapter:depotFrame(property, data.height)
    if not x or not z then
      self.state, self.terrain, self.verified,self.probeAt = 'waiting_for_earth_frame', nil, nil,nil
      return
    end
    local nextFrame = layout.frame(x, y, z, adapter:depotHeading(property, data.heading))
    self.target, self.terrain = nextFrame, terrainReady(adapter, x, y, data.bays, design,nextFrame)
    local far=self.farFrame
    if far and (math.abs(far.x-x)+math.abs(far.y-y)+math.abs(far.z-z)>0.06 or not scene.exists({solid=self.far})) then self:hideFar() end
    if distance>=60 and not self.mesh and not self.far and now>=(self.farRetry or 0) then
      self.far=scene.distant(nextFrame,data,design)
      self.farFrame,self.farRetry=self.far and nextFrame,now+5
    end
    local f = self.frame
    local same = f and math.abs(f.x - x) + math.abs(f.y - y) + math.abs(f.z - z) < 0.06
      and math.abs(f.s - nextFrame.s) + math.abs(f.c - nextFrame.c) < 0.0004
    local rects = layout.rectangles(data.bays, design)
    self.blocker=nil
    local function occupied()
      for _, pos in ipairs(adapter:depotVehicles()) do
        local px, py = layout.localPoint(nextFrame, pos.x, pos.y)
        local margin=6
        if adapter.depotVehicleRadius then margin=adapter:depotVehicleRadius(pos.id) end
        if layout.contains(rects,px,py,margin) then
          self.blocker={id=pos.id,x=px,y=py,at=now}
          return true
        end
      end
      return false
    end
    -- Earth can rebase directly into the yard without an out-of-range tick.
    -- A previous frame's mesh cannot prove support at the new coordinates.
    if self.mesh and not same then
      scene.remove(self.mesh)
      if site then site:remove(owned) end
      self.mesh,self.frame,self.spawned,self.verified=nil,nil,nil,nil
      self.restoreAt,self.probeSince,self.probeAt=nil,nil,nil
    end
    if self.mesh and same then
      if site then
        site:set(owned, f, data.bays, design)
        if not self.siteCheckAt or now >= self.siteCheckAt then
          site:remaining(owned, now)
          self.siteCheckAt = now + 15
        end
      end
      -- The saved profile still describes the retired surface during a swap.
      if self.staged or self.driveJob and self.driveJob.pending then return end
      self:checkSupport(now, data, design)
      if self.verified then self.rebuilds = nil; return end
      if not self.probeSince or now < self.probeSince + 3 then return end
      -- A standing yard is never taken down under a vehicle, and only rebuilt a few times a visit: past that it
      -- stays up (it is drivable) and keeps being checked, rather than flashing in and out (issue 391).
      if occupied() or (self.rebuilds or 0) >= M.MAX_REBUILDS then return end
      self.rebuilds = (self.rebuilds or 0) + 1
      if log then log('W','wwDepot',string.format('Rebuilding the yard (%d of %d): %s',self.rebuilds,M.MAX_REBUILDS,
        tostring(self.lastAttempt and self.lastAttempt.detail))) end
      scene.remove(self.mesh)
      self.mesh, self.frame, self.probeSince, self.probeAt = nil, nil, nil, nil
      self.restoreAt, self.state = now + 2, 'retrying_collision'
      return
    end
    if not self.terrain then
      self.state, self.verified = 'waiting_for_collision_terrain', nil
      return
    end
    if self.restoreAt and now < self.restoreAt then return end
    if not self.mesh then
      -- Never introduce a plane through a vehicle waiting on bare Earth. Resume stages the rig outside.
      if occupied() then
        self.state='vehicle_in_unbuilt_footprint'
        if not self.holdLog or now>=self.holdLog+10 then
          self.holdLog=now
          if log then log('I','wwDepot',string.format('Rebuild held for vehicle %s at local %.1f, %.1f',tostring(self.blocker.id),self.blocker.x,self.blocker.y)) end
        end
        return
      end
      local nodes = adapter:depotRoads()
      if not nodes then self.state = 'waiting_for_road_safety_check'; return end
      if roads.overlaps(rects, roads.edges(nextFrame, nodes, layout.radius(data.bays, design)),design,z,data.toes) then
        self.state = 'protected_road_in_saved_footprint'
        return
      end
    end
    local shoulders=layout.shoulders(data.bays,design,z,data.toes,function(u,v)
      if adapter.depotGround then return adapter:depotGround(layout.world(nextFrame,u,v)) end
    end)
    local mesh, err = scene.spawn(nextFrame, scene.geometry(data.bays, data.toes, design,nil,shoulders))
    if not mesh then
      self.restoreAt, self.state, self.verified = now + 3, 'construction_failed', nil
      self.lastAttempt = { at = now, result = tostring(err) }
      return
    end
    scene.remove(self.mesh)
    self.spawned, self.mesh, self.frame, self.restoreAt = property, mesh, nextFrame, nil
    if site then site:set(owned, nextFrame, data.bays, design) end
    self.lastAttempt, self.verified, self.probeAt, self.probeSince = { at = now, result = 'registered' }, nil, nil, nil
    self:checkSupport(now, data, design)
  end

  function depot:supports(frame, data, design,driveOnly,replacing)
    if not adapter.depotSupport then return true end
    local w, h = layout.dimensions(data.bays, design)
    local probes = {{0,0},{0,h*0.6},{0,-h*0.6}}
    for _,x in ipairs({-w+2,w-2}) do
      for _,y in ipairs({-h+2,h-2}) do probes[#probes+1]={x,y} end
    end
    if driveOnly then probes={} end
    for i,r in ipairs(layout.ramps(data.bays,design)) do
      local rf=layout.rampFrame(r)
      local row=data.toes and data.toes[i]
      local before=#probes
      local function probe(t,required)
        local x,y,z
        local steps=r.profile and #r.profile-1
        if steps then
          -- Probe inside the same (a,c,b) triangle emitted by depotScene.
          -- A shared vertex can fall between one-sided collision faces.
          local j=math.floor(steps*t)
          local function vertex(u,k)
            local v=k/steps
            local px,py=layout.world(rf,layout.path(r,u,v))
            return px,py,layout.rampZ(row,u,v,r.width,r.profile)
          end
          local ax,ay,az=vertex(0,j)
          local bx,by,bz=vertex(r.width/layout.RAMP_LANES,j)
          local cx,cy,cz=vertex(r.width/layout.RAMP_LANES,j+1)
          x,y,z=(ax+bx+cx)/3,(ay+by+cy)/3,(az+bz+cz)/3
        else
          x,y=layout.world(rf,layout.path(r,0,t))
          z=layout.rampZ(row,0,t,r.width)
        end
        local ground=adapter.depotGround and adapter:depotGround(layout.world(frame,x,y))
        if required or not ground or frame.z+z>ground+0.045 then
          probes[#probes+1]={x,y,z,gate=r.id,segment=steps and math.floor(steps*t)+1 or t}
        end
      end
      probe(0.2,not r.profile)
      if r.shift then probe(0.5) end
      if driveOnly and r.profile then
        probe(0.8)
        if #probes==before then probe(0,true) end
      end
    end
    local deck=0
    for _,p in ipairs(probes) do
      local x,y,z=layout.world(frame,p[1],p[2],p[3])
      local ready,reason,measured,ground=adapter:depotSupport(x,y,z)
      if not ready and replacing and measured and measured>z+0.035 then
        -- A smaller staged deck can sit just below the retiring surface.
        ready=adapter:depotSupport(x,y,z,0.03)
      end
      if ready then
        deck=deck+1
      elseif not driveOnly and M.covered(z,measured,ground) then
        -- The ground or a fixed object is level with or above the deck here, so a vehicle is held up all the same.
        -- Only a probe that finds nothing at deck height (missing collision, or bare ground below the deck) fails.
      else
        local function height(v) return v and string.format('%.4f',v) or 'missing' end
        return false,string.format('%s gate=%s segment=%s local=(%.3f,%.3f) world=(%.3f,%.3f) expected=%.4f measured=%s terrain=%s',
          reason or 'unsupported',tostring(p.gate),tostring(p.segment),p[1],p[2],x,y,z,height(measured),height(ground))
      end
    end
    -- At least one probe has to find the deck itself, so a slab buried under the ground doesn't count as built.
    if not driveOnly and #probes>0 and deck==0 then return false,'no probe found the deck itself' end
    return true
  end

  -- The player's own vehicle standing on the deck at deck height for DRIVEN_SECONDS is proof the yard holds a vehicle up,
  -- whatever the probes say (issue 391: a yard that stood but never confirmed kept its bays, jobs and pumps shut). Only
  -- once the probes have been failing for DRIVEN_AFTER, and kept for this yard's frame.
  local function drivenOn(self, now, data, design)
    if self.proven == self.frame then return true end
    if not adapter.depotVehiclePose or not self.probeSince or now < self.probeSince + M.DRIVEN_AFTER then return false end
    local _, _, world = adapter:depotVehiclePose()
    local slab = world and layout.rectangles(data.bays, design)[1]
    local on = false
    if slab and location.finite(world.x) and location.finite(world.y) and location.finite(world.z) then
      local x, y = layout.localPoint(self.frame, world.x, world.y)
      local rise = world.z - self.frame.z
      on = x > slab[1] + 3 and x < slab[3] - 3 and y > slab[2] + 3 and y < slab[4] - 3 and rise > -0.1 and rise < 3
    end
    if not on then self.drivenSince = nil; return false end
    self.drivenSince = self.drivenSince or now
    if now < self.drivenSince + M.DRIVEN_SECONDS then return false end
    self.proven, self.drivenSince = self.frame, nil
    if log then log('I','wwDepot','Yard confirmed: your vehicle is standing on it') end
    return true
  end

  function depot:checkSupport(now, data, design)
    if not self.probeAt or now >= self.probeAt then
      local ready, why = self:supports(self.frame, data, design)
      if not ready and drivenOn(self, now, data, design) then ready, why = true, nil end
      self.verified, self.probeAt = ready or nil, now + (ready and 2 or 0.5)
      if ready then
        self.probeSince = nil
      else
        self.probeSince = self.probeSince or now
        -- What failed goes in the log once per reason, so a report can say why a yard won't finish.
        if log and why and why ~= (self.lastAttempt and self.lastAttempt.detail) then log('W','wwDepot','Yard support not ready: '..why) end
        self.lastAttempt = { at = now, result = 'slab support ray not ready', detail = why }
      end
    end
    self.state = self.verified and 'ready' or 'checking_collision'
    scene.drawMarkings(self.mesh, self.frame)
  end

  function depot:diagnostics(property)
    local objects = scene.describe(self.mesh)
    local frame = self.target or self.frame
    local p, preview = property and property.depot, self.preview
    return { driveway=self.drivewayStatus, blocker=self.blocker, placement = preview and { layout = preview.design and preview.design.id, width = preview.design and preview.design.width,
        length = preview.design and preview.design.length, stage = preview.fixed and 'locked' or 'aiming',
        state = preview.state, status = preview.status, point = preview.point, heading = preview.heading,
        obstruction = preview.obstruction, scenery = preview.scenery, clearing = preview.clearing ~= nil,
        terrain = preview.terrain, buildingLookupPending = preview.lookup ~= nil },
      lastPlacementRejection = self.lastRejection, owned = p ~= nil, latitude = p and property.latitude, longitude = p and property.longitude,
      layout = p and (p.layout or 'legacy'), heading = p and p.heading,
      world = frame and { x = frame.x, y = frame.y, z = frame.z }, distanceToFootprintMetres = self.distance,
      streamMetres=self.stream, loadMetres=layout.LOAD_RADIUS, unloadMetres=layout.UNLOAD_RADIUS, distantVisual=self.far~=nil,
      terrainReady = self.terrain == true, state = self.state, lastAttempt = self.lastAttempt,
      foundationHeight = p and p.height, placementTerrain = self.preview and self.preview.terrain or self.lastGrading,
      expectedObjects = p and (p.access and 3 or 2) or 0, instantiatedObjects = #objects, objects = objects,
      foundationCollisionReady = self.verified == true,
      siteClearance = site and site:active(owned) and 'active' or 'inactive',
      remainingForestGroups = site and site:remaining(owned) or nil,
      clearance = site and site.diagnostics and (site:diagnostics(owned) or site:diagnostics(previewKey)) or nil,
      previewClearance = site and site:active(previewKey) or false }
  end

  return depot
end

return M
