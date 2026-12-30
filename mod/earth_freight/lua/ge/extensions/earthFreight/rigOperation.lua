-- Short-lived, single-player operations on the existing commercial chain.
-- Use the live coupling graph for movement. The respawn registry alone can
-- retain a broken link, or still name a trailer the driver just unhitched.
local M = {}
local clearance = require('earthFreight/depotClearance')
local hitch = require('earthFreight/rigHitch')
local serial = 0
local changed = 'Check the hitch and owned vehicles, then retry.'
local stop = 'Stop the whole rig before repair.'

local function request(c,kind)
  serial=serial+1
  return {kind=kind,id=serial,at=c.clock or 0,rows={}}
end

function M.action(c,kind,fn)
  if c.mp then return fn(c) end
  local op=request(c,kind)
  c.rigRequest=op
  local ok,result=pcall(fn,c)
  c.rigRequest=nil
  if not ok then
    c.diag:event('rig_request',tostring(result),'E')
    local msg='Rig request interrupted. Check the rig before retrying.'
    if kind=='tow' then c.repairFeedback=msg else c.recoverFeedback=msg end
    result=false
  end
  return result
end

local function chain(c,registered)
  local car = c.ownedParts
  if not car or c.foreignTrailer then return end
  local rows = {{id=car.id, asset=c.depotActiveCarId or car, model=car.model}}
  local function add(t, out)
    if not out then return false end
    if not out.hitched and not registered then return false end
    assert(t and not t.stored, 'inconsistent active trailer')
    rows[#rows+1] = {id=out.id, asset=t.assetId or t, model=t.model, record=t, out=out}
    return true
  end
  if add(c.trailer, c.trailerOut) then
    for _,el in ipairs(c.train or {}) do
      if not add(el.t, el.out) then break end
    end
  end
  return rows
end

-- Dynamic fields survive extension reload on the same live objects. Never
-- claim an unmarked vehicle by model, proximity or native trailer registry.
local field='earthFreightRigOwner'
local function identity(c,t,index)
  return table.concat({c.ownedParts.id,c.depotActiveCarId or '-',index,t.assetId or '-',t.model},'/')
end

function M.remember(c)
  if c.mp or not c.ownedParts then return end
  for i,row in ipairs(chain(c,true) or {}) do
    if row.record then
      local v=getObjectByID(row.id)
      if v and v:getJBeamFilename()==row.model and (not row.out.rigObject or row.out.rigObject==v) then
        v:setDynDataFieldbyName(field,0,identity(c,row.record,i-1))
      end
    end
  end
end

function M.existing(c,t,index)
  if c.mp or t.stored or not c.ownedParts or not be or not be.getObjectCount then return end
  local key=identity(c,t,index)
  local found
  for i=0,be:getObjectCount()-1 do
    local v=be:getObject(i)
    if v and v.getDynDataFieldbyName and v:getDynDataFieldbyName(field,0)==key then
      if found or v:getJBeamFilename()~=t.model or v.getActive and not v:getActive() then
        return nil,'Conflicting saved rig identities. Reload the level.'
      end
      found=v
    end
  end
  if found then
    found:setDynDataFieldbyName(field,0,'')
    return found:getID()
  end
end

-- Avoid falling through to a solo move while a link event is still in flight.
function M.problem(c,moving)
  if c.mp then return end
  if moving then
    if c.foreignTrailer then return changed end
    if c.rigOperation and c.rigOperation.kind=='repair' then return 'Wait for the current repair.' end
    if c.trailerOut or c.trailer and not c.trailer.stored then return end
  end
  if c.rigOperation or c.rigStage or c.insideDepotRigHold or c.trailerReturning or c.trainComing and #c.trainComing>0 then
    return 'Wait for the rig to finish assembling.'
  end
  if c.foreignTrailer then return changed end
  if c.trailerOut and c.trailerOut.hitched then
    if c.load and (c.load.trailerUnits or 0)>0 then
      for _,el in ipairs(c.train or {}) do if not (el.out and el.out.hitched) then return changed end end
    end
    return
  end
  if c.trailerOut and c.load and (c.load.trailerUnits or 0)>0 then return changed end
  local id = c.ownedParts and c.ownedParts.id
  for _,link in ipairs(core_vehicles and core_vehicles.attachedCouplers or {}) do
    if link[1]~=link[2] and (link[1]==id or link[2]==id) and hitch.current(link[1],link[2]) then return changed end
  end
end

-- Repairs alone require the entire registered manifest and a stable pose.
local function snapshot(c, op, initial)
  local rows = chain(c,op.moved~=nil)
  if not rows or not initial and #rows ~= #op.rows then return end
  local ids, linked = {}, {}
  for i,row in ipairs(rows) do
    local prior = op.rows[i]
    if prior and (row.asset ~= prior.asset or row.model ~= prior.model) then return end
    if not row.id or ids[row.id] then return end
    if prior and not op.moved and (prior.id~=row.id or prior.obj~=getObjectByID(row.id)) then return end
    if prior and prior.obj ~= getObjectByID(row.id) and getObjectByID(prior.id) == prior.obj then return end
    ids[row.id] = i
    local obj = getObjectByID(row.id)
    if not obj or obj:getJBeamFilename() ~= row.model or obj.getActive and not obj:getActive() then return end
    if row.out and row.out.rigObject and row.out.rigObject~=obj and not row.out.hitched then return end
    if obj:getDirectionVectorUp().z < .97 then return end
    if initial and (not obj.setClusterPosRelRot or not obj.applyClusterVelocityScaleAdd) then return end
    row.obj, row.g = obj, c.garage:depotVehicleGeometry(row.id)
    if not row.g then return end
  end
  for _,pair in ipairs(core_vehicles.attachedCouplers) do
    local a,b = ids[pair[1]],ids[pair[2]]
    if pair[1] ~= pair[2] and (a or b) and hitch.current(pair[1],pair[2]) then
      if not a or not b or math.abs(a-b) ~= 1 then return end
      local index=math.max(a,b)
      local rear,front=pair[3],pair[4]
      if a>b then rear,front=front,rear end
      local prior=op.rows[index] and op.rows[index].link
      if prior and (prior.rear~=rear or prior.front~=front) then return end
      linked[index] = true
      rows[index].link=hitch.resolve(rows[index-1],rows[index],true,rear,front)
    end
  end
  local waiting=false
  for i=2,#rows do
    local row=rows[i]
    row.connected=linked[i]==true
    local captured=op.rows[i]
    if captured and not op.moved and captured.connected~=row.connected then return end
    if not linked[i] then
      if not op.moved then return end
      row.link=hitch.resolve(rows[i-1],row,false)
      if row.link and row.obj.getNodeClusters then
        for _,part in ipairs({{rows[i-1].obj,row.link.rear},{row.obj,row.link.front}}) do
          local clusters=part[1]:getNodeClusters()
          if not clusters[part[2]+1] or clusters[part[2]+1]~=clusters[part[1]:getRefNodeId()+1] then return end
        end
      end
      if not row.link then
        op.captureReason='No unique compatible hitch for '..rows[i-1].id..' -> '..row.id
        return
      end
      local expected=op.rows[i] and op.rows[i].link
      if expected and (expected.tag~=row.link.tag or expected.front~=row.link.front or expected.rear~=row.link.rear) then return end
      if op.moved then
        local prior=op.rows[i].link
        if not prior or prior.rear~=row.link.rear or prior.front~=row.link.front
          or row.obj~=op.rows[i].obj or rows[i-1].obj~=op.rows[i-1].obj then return end
        if c.clock-op.moved>=2 and (prior.tries or 0)<3 and c.clock>=(prior.due or 0) then
          hitch.request(rows[i-1],row,prior,true)
          prior.tries,prior.due=(prior.tries or 0)+1,c.clock+.45
        end
        waiting=true
      end
    elseif not row.out.hitched then
      waiting=true
    end
    if row.link and linked[i] and not op.moved then
      row.record.rigLink,row.out.rigObject=row.link.hint,row.obj
    end
  end
  if not waiting then return rows,ids end
end

-- Membership comes from active commercial records, independent of gap or hints.
function M.localSave(c)
  return not c.mp and not c.rigOperation and not c.foreignTrailer and c.ownedParts
    and c.trailer and not c.trailer.stored and c.trailerOut~=nil
end

local function allLinked(c)
  if c.trainComing or not c.trailerOut then return false end
  if not core_vehicles or not core_vehicles.attachedCouplers then return false end
  local rows=chain(c,true)
  if not rows or #rows~=2+#(c.train or {}) then return false end
  for i=2,#rows do
    if not hitch.edge(rows[i-1].id,rows[i].id) then return false end
  end
  return true
end

function M.hitched(c, parent, child)
  if not c.mp and c.flash and c.flash.title=='CHECK HITCH' and allLinked(c) then
    c.flash,c.trailerFeedback,c.recoverFeedback=nil,nil,nil
  end
  if c.mp or not c.clock then return end
  serial = serial+1
  local op = {id=serial,kind='couple',parent=parent,child=child,due=c.clock+2}
  c.rigHitch = op
  M.sampleHitch(c,op)
end

function M.sampleHitch(c,op)
  pcall(function()
    local rows = chain(c,true)
    for i,row in ipairs(rows) do
      if i>1 and row.id==op.child and rows[i-1].id==op.parent then
        local parent=rows[i-1]
        local link=hitch.resolve(parent,row,hitch.edge(parent.id,row.id))
        if link and not c.rigOperation and not c.rigStage then row.record.rigLink,row.out.rigObject=link.hint,getObjectByID(row.id) end
        return
      end
    end
  end)
end

-- Earth already owns recoupling. Watch the exact live records through its
-- retry window, including detach events delivered just before phase two.
function M.audit(c,info)
  if not c or c.mp or not info then return end
  if c.rigOperation then c.rigOperation.anchorChanged=true end
  local op={at=c.clock,links={}}
  local rows=chain(c,true)
  if not rows then return end
  for i,row in ipairs(rows) do
    row.g=c.garage:depotVehicleGeometry(row.id)
    if not row.g then return end
    if i>1 then
      local parent=rows[i-1]
      local live,a,b=hitch.edge(parent.id,row.id)
      if live or row.out.hitched or row.out.detachedAt and c.clock-row.out.detachedAt<.5 then
        op.links[row.out]={parent.id,row.id,a,b}
      end
    end
  end
  if info.purpose~='teleport' and #rows>1 then c.rigRebase=op end
end

function M.checkRebase(c,early)
  local op=c.rigRebase
  if early then op.early=true else c.rigRebase=nil end
  local rows=chain(c,true)
  if not rows then return end
  for i,row in ipairs(rows) do
    local e=row.out and op.links[row.out]
    if e and e[1]==rows[i-1].id and e[2]==row.id then
      local live,a,b=hitch.edge(e[1],e[2])
      local ok=live and (not e[3] or a==e[3] and b==e[4])
      if not ok and not early then
        c:showFlash('cancelled','CHECK YOUR RIG','A hitch is open after the map shifted. Stop safely and check the whole train before continuing.')
        return
      end
    end
  end
end

local function envelope(g, dx, dy)
  return clearance.envelope({x=g.cx+dx,y=g.cy+dy,width=2*g.halfWidth,
    length=2*g.halfLength,heading=g.heading})
end

-- Footprints stay rigid. No per-vehicle spawn search that could pull a hitch apart.
local function ready(c,r,tow)
  -- A single bounding circle reaches far across thin trailers. Cover the
  -- footprint with smaller circles when a neighbouring Earth tile is missing.
  if c.adapter:rigReady(r.x,r.y,r.l+r.w,tow) then return true end
  if r.l<=r.w or not (r.l>0 and r.l<50 and r.w>0) then return false end
  local count=math.min(8,math.ceil(r.l/r.w))
  local radius=math.sqrt((r.l/count)^2+r.w^2)
  for j=1,count do
    local offset=r.l*((2*j-1)/count-1)
    if not c.adapter:rigReady(r.x+offset*r.s,r.y+offset*r.c,radius) then return false end
  end
  return true
end

local function blocked(c, rows, ids, dx, dy, walker, dz, checked)
  if not (be and be.getObjectCount and be.getObject) then return 'vehicle list unavailable' end
  local shapes = {}
  for i,row in ipairs(rows) do
    local g = row.g
    if g.speed > .18 then return stop end
    local r = envelope(g,dx,dy)
    for j=1,i-2 do if clearance.overlap(shapes[j],r,0) then return "non-adjacent overlap" end end
    if walker then
      local p=getObjectByID(walker):getPosition()
      if clearance.overlap(r,clearance.envelope({x=p.x,y=p.y,width=.8,length=.8}),.3) then return "walker clearance" end
    end
    shapes[i] = r
    if not checked and not ready(c,r) then return 'streaming' end
    local floor = g.cz-g.halfHeight+(dz or 0)
    if not (r.l>0 and r.l<50 and r.w>0 and r.w<10) then return 'invalid dimensions' end
    -- A post or wall may lie between the downward ground samples.
    for side=-1,1 do
      local x,y = r.x+side*r.w*r.c-r.l*r.s,r.y-side*r.w*r.s-r.l*r.c
      local grade=g.grade or 0
      local scale=math.sqrt(1+grade*grade)
      local hit=castRayStatic(vec3(x,y,floor+.7-r.l*grade),vec3(r.s/scale,r.c/scale,grade/scale),2*r.l*scale+.1)
      if not hit or hit<2*r.l*scale then return 'wall or static object' end
    end
    local steps = math.ceil(2*r.l)
    for j=0,steps do
      local along = r.l*(2*j/steps-1)
      for edge=-1,1 do
        local x = r.x+along*r.s+edge*r.w*r.c
        local y = r.y+along*r.c-edge*r.w*r.s
        local height = 2*g.halfHeight+.35
        local hit = castRayStatic(vec3(x,y,floor+height+along*(g.grade or 0)),vec3(0,0,-1),height+1)
        if not hit or math.abs(hit-height) > (walker and .55 or .35) then return "ground or overhead clearance" end
      end
    end
  end
  for _,v in ipairs(c.adapter:depotVehicles()) do
    if not ids[v.id] and v.id ~= walker then
      local other = c.garage:depotVehicleGeometry(v.id)
      if not other then return 'unmeasured vehicle #'..v.id end
      for _,r in ipairs(shapes) do
        if clearance.overlap(r,envelope(other,0,0),walker and .4 or 1.5) then
          local traffic=gameplay_traffic and gameplay_traffic.getTrafficData and gameplay_traffic.getTrafficData()
          return (traffic and traffic[v.id] and 'traffic vehicle #' or 'other vehicle #')..v.id
        end
      end
    end
  end
end

local function isolated(ids)
  for _,e in ipairs(core_vehicles.attachedCouplers) do
    local a,b=ids[e[1]],ids[e[2]]
    if e[1]~=e[2] and (a or b) and hitch.current(e[1],e[2]) and (not a or not b or math.abs(a-b)~=1) then return end
  end
  return true
end

-- Resolve current objects by active record only. Never move a vehicle with
-- an unknown neighbour or an object that has replaced a recorded member.
local function owned(c,prior,inspectOnly,limit)
  local rows=chain(c,true)
  if not rows then return end
  if limit then for i=#rows,limit+1,-1 do rows[i]=nil end end
  if prior and #prior~=#rows then return end
  local ids={}
  for i,row in ipairs(rows) do
    local v=getObjectByID(row.id)
    local old=prior and prior[i]
    if not v or ids[row.id] or v:getJBeamFilename()~=row.model
      or v.getActive and not v:getActive() and not (c.rigWaiting and c.rigWaiting[row.id]==v)
      or row.out and row.out.rigObject and row.out.rigObject~=v
      or old and (old.obj~=v or old.asset~=row.asset or old.out~=row.out) then return end
    row.obj,ids[row.id]=v,i
  end
  if inspectOnly then return rows,ids end
  if isolated(ids) then return rows end
end

-- Only temporarily deactivate our own detached recovery queue. Native
-- safeTeleport enumerates active vehicles. Never delete or respawn a live unit.
local function wake(c,id,aborted)
  local v=c.rigWaiting and c.rigWaiting[id]
  if not v then return end
  if getObjectByID(id)==v then
    v:setActive(1)
    -- An aborted queue may now have another vehicle in its original space.
    -- Ask native placement to clear that space before physics resumes.
    if aborted and spawn and spawn.safeTeleport then
      local g=c.garage:depotVehicleGeometry(id)
      for _,other in ipairs(c.adapter:depotVehicles()) do
        local h=other.id~=id and c.garage:depotVehicleGeometry(other.id)
        if g and h and math.abs(g.cz-h.cz)<g.halfHeight+h.halfHeight
          and clearance.overlap(envelope(g,0,0),envelope(h,0,0),0) then
          pcall(spawn.safeTeleport,v,v:getPosition(),quatFromDir(v:getDirectionVector(),v:getDirectionVectorUp()),
            nil,nil,false,false,false)
          break
        end
      end
    end
  end
  c.rigWaiting[id]=nil
end

function M.clearWaiting(c)
  for id in pairs(c.rigWaiting or {}) do
    local ok,err=pcall(wake,c,id,true)
    if not ok then c.diag:event('rig_wake_failed',id..' '..tostring(err),'W') end
  end
  c.rigWaiting,c.rigWaitingAt=nil,nil
end

function M.release(c)
  M.clearWaiting(c)
  c.rigRecovering=nil
end

function M.spawnFailed(c,t)
  if c.mp then return end
  if c.rigRecovering then
    M.release(c)
    c.recoveredAt=nil
    c.recoverFeedback='Trailer spawn failed. Retry recovery.'
  end
  c.trailerFeedback='Saved trailer could not spawn. Retry with Recover rig.'
  if c.showFlash then c:showFlash('cancelled','CHECK HITCH',c.trailerFeedback) end
end

function M.stage(c,t,out)
  if c.mp or c.insideDepotRigHold or not out or c.rigStage or c.rigOperation then return end
  local op=request(c,'restore')
  op.out,op.child,op.record,op.head=out,out.id,t,c.ownedParts
  op.restage,out.rigReturn=out.rigReturn,nil
  op.nextCheck,op.last,op.elapsed=op.at+.1,op.at,0
  c.rigStage=op
end

-- Only the child moves. Check its destination against other vehicles and
-- obvious obstructions without asking Earth to certify a whole road tile.
local function obstruction(c,child,parent,pose,ignore)
  local g=c.garage:depotVehicleGeometry(child.id)
  if not g then return 'waiting for geometry' end
  local offset=vec3(g.cx,g.cy,g.cz)-child.obj:getPosition()
  local centre=pose.pos+(pose.q and pose.q*offset or offset)
  if pose.q then
    local dir=pose.q*child.obj:getDirectionVector()
    g.heading=math.deg(math.atan2(dir.x,dir.y))%360
  end
  local r=envelope(g,centre.x-g.cx,centre.y-g.cy)
  for _,v in ipairs(c.adapter:depotVehicles()) do
    if v.id~=child.id and v.id~=parent.id and not (ignore and ignore[v.id]) then
      local other=c.garage:depotVehicleGeometry(v.id)
      if other and clearance.overlap(r,envelope(other,0,0),0) then return 'vehicle in the way' end
    end
  end
  for side=-1,1 do
    local from=vec3(r.x+side*r.w*r.c-r.l*r.s,r.y-side*r.w*r.s-r.l*r.c,centre.z)
    local hit=castRayStatic(from,vec3(r.s,r.c,0),2*r.l+.1)
    if hit and hit<2*r.l then return 'obstruction behind truck' end
  end
end

local function align(c,op,dt)
  if op.cancel then return op.cancel,true end
  if c.ownedParts~=op.head or c.mp or c.insideDepotRigHold or c.rigOperation
    or c.pendingTrailerParts or c.pendingParts then return changed,true end
  -- A marked lead can still have a live suffix waiting in trainComing.
  -- Observe its existing link before enforcing isolation for a move.
  local rows,ids=owned(c,op.rows[1] and op.rows,true)
  if not rows then return changed,true end
  op.rows=rows
  local parent,child,index
  for i=2,#rows do
    if rows[i].out==op.out then parent,child,index=rows[i-1],rows[i],i break end
  end
  if not child or child.record~=op.record or child.id~=op.child then return changed,true end
  op.parent=parent.id
  local out=child.out
  local live,a,b=hitch.edge(parent.id,child.id)
  if live then
    if op.link and (a~=op.link.rear or b~=op.link.front) then return 'unexpected hitch',true end
    if not out.hitched then c:couplerChanged(parent.id,child.id,true) end
    local link=hitch.resolve(parent,child,true,a,b)
    if link then child.record.rigLink=link.hint end
    out.rigObject,out.rigVerified=child.obj,true
    if out.rigMoved and c.garage.pinReset then c.garage:pinReset(child.id) end
    local gap=(parent.obj:getPosition()+parent.obj:getNodePosition(a)-child.obj:getPosition()-child.obj:getNodePosition(b)):length()
    return 'physical hitch verified',true,true
  end
  if not isolated(ids) then return changed,true end
  if out.hitched then
    if not op.openSince then op.openSince=c.clock end
    if c.clock-op.openSince<.4 then return end
    c:couplerChanged(parent.id,child.id,false)
  end
  if c.onFoot or c.rigRebase or getPlayerVehicle(0)~=rows[1].obj then
    return 'waiting for driver or map'
  end
  if c.odometer and c.odometer.stopped and not c.odometer:stopped() then
    local speed=rows[1].obj:getVelocity()
    return speed.x^2+speed.y^2>=1 and 'driver moving' or 'settling'
  end
  for i=1,index-1 do
    if i>1 and not hitch.edge(rows[i-1].id,rows[i].id) then
      op.elapsed=op.elapsed+dt
      return 'previous hitch open'
    end
    if rows[i].obj:getVelocity():length()>=1 then return 'rig moving' end
  end
  op.elapsed=op.elapsed+dt
  if op.moved and op.elapsed>2 then return 'hitch did not latch',true end
  local u,v=parent.obj,child.obj
  if rows[index+1] and hitch.edge(child.id,rows[index+1].id) then return 'coupled tail',true end
  if op.restage then
    op.restage=nil
    wake(c,child.id)
    if not c.garage:stageRigChild(u,v) then return 'trailer placement failed',true end
    out.rigMoved=true
    if c.garage.hitch then c.garage:hitch(child.id,parent.id) end
    op.nextCheck=c.clock+.15
    return
  end
  if not op.moved and v:getVelocity():length()>.45 then return 'trailer still moving' end
  local link=hitch.resolve(parent,child,false,nil,nil,true)
  if not link then return 'no unique compatible hitch' end
  if op.link and (op.link.rear~=link.rear or op.link.front~=link.front) then return changed,true end
  if not op.moved then
    for _,part in ipairs({{u,link.rear},{v,link.front}}) do
      local obj,cid=part[1],part[2]
      if obj.getNodeClusters then
        local clusters=obj:getNodeClusters()
        if not clusters[cid+1] or clusters[cid+1]~=clusters[obj:getRefNodeId()+1] then
          return 'detached coupler node',true
        end
      end
    end
    local anchor=u:getPosition()+u:getNodePosition(link.rear)
    local drawbar=link.tag=='pintle'
    local pose=hitch.pose(v,link.front,anchor,u:getDirectionVector(),u:getDirectionVectorUp(),drawbar)
    local delta=pose.pos-v:getPosition()
    -- A recovered dolly may rest with its eye on the ground. Close
    -- the horizontal gap and let the locked pintle lift the drawbar
    -- within its own capture radius instead of dropping the whole dolly.
    if drawbar and delta.z>.65 and delta.z<(core_vehicles.vehsCouplerCache[parent.id][link.rear].couplerRadius or .2) then
      pose.pos.z=v:getPosition().z
      delta=pose.pos-v:getPosition()
    elseif not drawbar and pose.q and math.abs(delta.z)>.65 and math.abs(pose.dz)<=.65 then
      -- Copying a pitched dolly's full rotation can bury a long trailer.
      -- Match yaw alone when the actual kingpin height was already close.
      local dir,forward=u:getDirectionVector(),v:getDirectionVector()
      local up=vec3(0,0,1)
      pose.q=quatFromDir(vec3(forward.x,forward.y,0),up):inversed()*quatFromDir(vec3(dir.x,dir.y,0),up)
      pose.pos=anchor-pose.q*v:getNodePosition(link.front)
      delta=pose.pos-v:getPosition()
    end
    op.link=link
    -- A resting drawbar can pitch down. Test the corrected reference
    -- movement rather than rejecting the raw vertical separation of the pins.
    if delta:length()>8 or math.abs(delta.z)>.65 or pose.dot<.5 then
      if not op.followed then
        op.followed,op.restage=true,true
        return 'restaging behind predecessor'
      end
      return delta:length()>8 and 'approach distance' or math.abs(delta.z)>.65 and 'height difference' or 'heading difference',true
    end
    if u:getDirectionVectorUp().z<.9 or v:getDirectionVectorUp().z<.7 then return 'check orientation',true end
    local why=obstruction(c,child,parent,pose)
    if why then return why end
    op.moved,op.elapsed=c.clock,0
    local move=pose.gap>.015 or pose.q~=nil
    if move then
      hitch.move(v,pose)
      out.rigMoved=true
    end
    -- GE node positions can still describe the old frame. Allow native
    -- coupling to finish first, especially on an armed fifth wheel.
    op.nextCheck=c.clock+.05
    return 'checking physical link'
  end
  if not op.sent then
    local sent=hitch.request(parent,child,link)
    op.sent=sent
    if sent then op.nextCheck=c.clock+.05 end
  end
  return 'waiting for latch'
end

function M.settleStage(c)
  local op=c.rigStage
  if not op or c.clock<op.nextCheck then return end
  local dt=c.clock-op.last
  op.last,op.nextCheck=c.clock,c.clock+.1
  local ok,why,final,success=pcall(align,c,op,dt)
  if not ok then c.diag:event('rig_operation',tostring(why),'E') why,final='assembly interrupted',true end
  if why~=op.reason then
    op.reason=why
  end
  if c.rigRecovering then
    c.recoverFeedback=why=='driver moving' and 'Stop to continue assembly.'
      or why=='waiting for driver or map' and 'Waiting for driver or map.'
      or op.record.model=='dolly' and 'Connecting dolly...' or 'Assembling trailers...'
  end
  if not final and op.elapsed<(op.moved and 2 or c.configuration and c.configuration.rigStageSeconds or 12) then return end
  c.rigStage=nil
  if not success and allLinked(c) then success=true end
  if not success then
    local recovery=c.rigRecovering
    if recovery then
      M.release(c)
      c.recoveredAt=nil
      c.recoverFeedback='Check connections before driving.'
    end
    local graph=core_vehicles and core_vehicles.vehsCouplings
    local open=graph and graph[op.parent] and graph[op.child] and not hitch.edge(op.parent,op.child)
    c.trailerFeedback=open and 'Trailer disconnected. Hitch manually or use Recover rig.'
      or (recovery and 'Recovery complete. ' or '')..'Check all trailer connections before driving.'
    if c.showFlash then c:showFlash('cancelled','CHECK HITCH',c.trailerFeedback) end
  elseif c.rigRecovering and not c.trainComing and op.rows[#op.rows].out==op.out then
    M.release(c)
    c.recoverFeedback='Rig recovered.'
  end
end

-- Feed the native road callback one on-road point. Its fallback would
-- otherwise search around the distant truck when the walker is off-road.
local function walkingRoad(walker)
  local pos=walker:getPosition()
  local a,b=map.findClosestRoad(pos)
  local nodes=map.getMap().nodes
  if not (nodes[a] and nodes[b]) then return end
  local start=nodes[a].pos
  local span=nodes[b].pos-start
  local length2=span:dot(span)
  if length2<=0 then return end
  local t=math.max(0,math.min(1,(pos-start):dot(span)/length2))
  return {head=1,tail=1,{pos=start+span*t}}
end

-- Capture the connected prefix before releasing anything. A loose dolly
-- and everything behind it remain commercial members, but are not towed.
function M.start(c,kind,done)
  if c.mp or c.rigOperation and c.rigOperation.kind=='repair' then return false,changed end
  local limit
  if kind=='tow' then
    local list=chain(c,true)
    if not list then return false,changed end
    limit=1
    while list[limit+1] and hitch.edge(list[limit].id,list[limit+1].id) do limit=limit+1 end
  end
  local rows=owned(c,nil,false,limit)
  if not rows then return false,changed end
  local op=c.rigRequest or request(c,kind)
  op.rows,op.driver,op.done=rows,getPlayerVehicle(0),done
  if kind=='road' and c.onFoot then
    if not op.driver or op.driver==rows[1].obj or not c.garage:isWalker(op.driver:getID()) then return false,changed end
    op.points=walkingRoad(op.driver)
    if not op.points then return false,'No road found near you.' end
    op.walking,op.received=true,true
  elseif kind=='road' and op.driver~=rows[1].obj or kind=='tow' and not c.onFoot then return false,changed end
  for i=2,#rows do
    local parent,child=rows[i-1],rows[i]
    local live,a,b=hitch.edge(parent.id,child.id)
    if live then
      if type(a)~='number' or type(b)~='number' then return false,changed end
      child.link=hitch.resolve(parent,child,true,a,b)
      if child.link then child.record.rigLink=child.link.hint end
      if kind=='tow' and not child.link then return false,'Cannot identify the connected hitch.' end
    end
  end
  if c.insideDepotRigHold then c:finishHomeRig(c.insideDepotRigHold,'recovery','Recovery took over assembly.') end
  if c.rigRecovering then c.recoveredAt=nil end
  c.rigOperation,c.rigStage=nil,nil
  M.release(c)
  if c.trailerOut then c.trailerOut.rigReturn=nil end
  for _,unit in ipairs(c.train or {}) do unit.out.rigReturn=nil end
  if kind=='tow' then c.recoverFeedback=nil end
  op.reason='releasing hitches'
  c.rigOperation=op
  return true
end

local function complete(c,op,problem)
  if c.rigOperation~=op then return end
  c.rigOperation=nil
  if not problem then
    if op.kind=='road' then
      c.rigRecovering=c.trailerOut~=nil or c.trailer and not c.trailer.stored or nil
      if not c.rigRecovering then M.release(c) end
      if c.trainComing then c.trainComing.failed=nil end
      if c.rigRecovering and not c.trailerOut then c.trailerRestored,c.trailerReturning=nil,true end
      for i=2,#op.rows do
        local out=op.rows[i].out
        out.rigReturn,out.rigVerified,out.rigMoved=true,nil,true
        if out.hitched then c:couplerChanged(op.rows[i-1].id,out.id,false) end
      end
    end
    if op.done then op.done() end
    if op.walking and not c.garage:enterTowed(op.rows[1].obj) then
      problem='Truck recovered. Enter your truck to continue.'
    end
  else
    M.release(c)
  end
  if problem and c.showFlash then c:showFlash('cancelled','RIG CHECK',problem) end
  if op.kind=='road' then c.recoverFeedback=problem or (c.rigRecovering and 'Assembling trailers...' or 'Truck recovered.')
  elseif op.kind=='repair' then c.repairFeedback=problem or 'Rig repair verified.'
  elseif problem then c.repairFeedback=problem end
end

-- Solve all targets from the actual native truck pose and the rotated
-- deformed offsets before touching a child. Never read a just-moved pose.
local function straighten(c,op,placed,head)
  local rows=op.rows
  local truck=rows[1].obj
  local dir,up=truck:getDirectionVector(),truck:getDirectionVectorUp()
  local plan={{pos=truck:getPosition()}}
  if placed and head then
    -- safeTeleport publishes its final reference pose before GE updates
    -- node reads. Apply the same relative rotation as spawn.lua.
    local q=head.rot:inversed()*quat(placed.rx,placed.ry,placed.rz,placed.rw)
    dir,up=q*head.dir,q*head.up
    plan[1]={pos=vec3(placed.x,placed.y,placed.z),rear=q*head.rear}
  end
  local ids={}
  for _,row in ipairs(rows) do ids[row.id]=true end
  for i=2,#rows do
    local parent,child=rows[i-1],rows[i]
    local previous,link=plan[i-1],child.link
    local rear=previous.rear or parent.obj:getNodePosition(link.rear)
    local anchor=previous.pos+(previous.q and previous.q*rear or rear)
    local pose=hitch.pose(child.obj,link.front,anchor,dir,up,true)
    if (previous.pos-pose.pos):dot(dir)<=0 then return 'Check tow hitch geometry.' end
    local why=obstruction(c,child,parent,pose,ids)
    if why then return 'Tow blocked by '..why..'. Check the rig.' end
    plan[i]=pose
  end
  for i=2,#rows do
    local row=rows[i]
    hitch.move(row.obj,plan[i])
    row.out.rigMoved=true
  end
  op.moved,op.reason=c.clock,'verifying tow hitches'
end

local function verifyTow(c,op)
  local pending=false
  for i=2,#op.rows do
    local parent,child=op.rows[i-1],op.rows[i]
    local link=child.link
    local live,a,b=hitch.edge(parent.id,child.id)
    if live then
      if a~=link.rear or b~=link.front then return changed end
      if not child.out.hitched then c:couplerChanged(parent.id,child.id,true) end
      if not link.verified then
        local gap=(parent.obj:getPosition()+parent.obj:getNodePosition(a)-child.obj:getPosition()-child.obj:getNodePosition(b)):length()
        if c.garage.pinReset then c.garage:pinReset(child.id) end
        link.verified=true
      end
    else
      pending=true
      -- Unlike reload, Tow moves both neighbours at once. Allow the
      -- leading fifth wheel to settle first, then one guarded re-arm
      -- if the live graph still lacks the pintle after settling.
      local age=c.clock-op.moved
      local pintle=link.tag=='pintle'
      local ready=not pintle or i==2 or parent.link.verified or age>=.5
      -- A rear trailer that latches before the dolly can become its
      -- native parent. Give the pintle first opportunity to register.
      if i>2 and parent.link.tag=='pintle' and not parent.link.verified then ready=false end
      local retry=pintle and link.sentAt and not link.rearmed and c.clock-link.sentAt>=.65
      if ready and (not link.sent or retry) and age>=.05 and age<=2 then
        local sent=hitch.request(parent,child,link)
        if sent then
          link.sent,link.sentAt,link.rearmed=true,c.clock,retry
        end
      end
    end
  end
  if not pending then return complete(c,op) end
  if c.clock-op.moved>2 then return 'Tow hitch incomplete. No charge. Hitch manually or recover.' end
end

local function advance(c,op)
  if op.anchorChanged then return 'Map shifted. Retry the operation.' end
  if c.clock-op.at>8 then return 'Timed out '..(op.reason or 'checking rig')..'. Retry.' end
  if op.kind=='repair' then
    if not op.reset or c.clock-op.at<2 or not M.repaired(c,op) then return end
    for _,row in ipairs(chain(c)) do
      local sample=c.garage:inspect(row.id)
      if not sample or sample.id~=row.id or sample.damage>=require('earthFreight/pricing').REPAIR_MIN_DAMAGE then return end
    end
    return complete(c,op)
  end
  local rows=owned(c,op.rows,false,op.kind=='tow' and #op.rows or nil)
  if not rows then return changed end
  if op.towed then
    if op.moved then return verifyTow(c,op) end
    if c.clock-op.towed<.04 then return end
    if getPlayerVehicle(0)~=rows[1].obj then return 'Tow driver changed. No charge.' end
    return straighten(c,op)
  end
  if op.driver~=getPlayerVehicle(0) then return 'Driver changed. Retry.' end
  local waiting=false
  for i=2,#rows do
    local parent,child=rows[i-1],rows[i]
    local live,a,b=hitch.edge(parent.id,child.id)
    if live then
      local captured=op.rows[i]
      if op.kind=='tow' and (a~=captured.link.rear or b~=captured.link.front) then return changed end
      if not captured.released then
        -- Recheck the exact partner in vehicle Lua before touching a coupler.
        parent.obj:queueLuaCommand(string.format([[
          local e=beamstate.attachedCouplers[%d]
          if e and e.obj2id==%d and e.obj2nodeId==%d then obj:detachCoupler(%d,0) end
        ]],a,child.id,b,a))
        captured.released=true
      end
      op.reason='releasing hitch '..parent.id..' -> '..child.id
      waiting=true
    end
  end
  if waiting then return end
  if op.kind=='tow' then
    local why=c:towProblem()
    if why then return why end
    local truck,head=rows[1].obj
    if #rows>1 and truck.getClusterRotationSlow then
      head={pos=truck:getPosition(),rot=quat(truck:getClusterRotationSlow(truck:getRefNodeId())),
        dir=truck:getDirectionVector(),up=truck:getDirectionVectorUp(),
        rear=truck:getNodePosition(op.rows[2].link.rear)}
    end
    local ok,_,placed=c.garage:towHere(rows[1].id,true)
    if not ok then return 'Tow failed. No charge.' end
    if #rows==1 then return complete(c,op) end
    op.towed,op.reason=c.clock,'positioning connected trailers'
    if placed and head then
      local blocked=straighten(c,op,placed,head)
      if blocked then
        -- Planning rejected the tail before any child moved. Request
        -- native clearance near the starting pose without a physics reset.
        spawn.safeTeleport(truck,head.pos,quatFromDir(head.dir,head.up),nil,nil,false,false,false)
        return blocked
      end
      return
    end
    return
  elseif not op.received then
    if not op.queued then
      op.queued,op.reason=true,'waiting for native road callback'
      queueCallbackInVehicle(op.driver,'earthFreight_core.rigRoadPoints','recovery.recoveryPoints',op.id)
    end
    return
  end
  c.rigWaiting,c.rigWaitingAt={},c.clock
  for i=2,#rows do
    local row=rows[i]
    if row.obj.setActive then
      c.rigWaiting[row.id]=row.obj
      row.obj:setActive(0)
    end
  end
  spawn.teleportToLastRoadCallback(op.points,{resetVehicle=false},rows[1].id)
  complete(c,op)
end


function M.tick(c)
  local op=c.rigOperation
  if not op then return end
  local ok,why=pcall(advance,c,op)
  if not ok then c.diag:event('rig_operation',tostring(why),'E') why='Rig operation interrupted. Check the truck and retry.' end
  if why then complete(c,op,why) end
end

function M.roadPoints(c,data,id)
  local op=c and c.rigOperation
  if op and op.kind=='road' and op.id==id and op.queued and not op.received then
    op.received,op.points=true,data
    M.tick(c)
  end
end

-- Only reset the head. Native trailerRespawn positions and resets each
-- registered child from its coupler nodes. A second reset fights that cascade.
local function repair(c,expected)
  serial = serial+1
  local op = {id=serial,kind='repair',rows={},at=c.clock}
  local rows,ids = snapshot(c,op,true)
  if not rows or #rows<2 or expected and #expected~=#rows then return nil,changed end
  local reg = core_trailerRespawn.getTrailerData()
  local first = rows[1]
  if first.obj ~= getPlayerVehicle(0) then return nil,changed end
  for i,row in ipairs(rows) do
    local link = reg[row.id]
    if expected and expected[i].id ~= row.id then return nil,changed end
    local edge=rows[i+1] and rows[i+1].link
    if edge and (not link or edge.rear~=link.node or edge.front~=link.trailerNode) then return nil,changed end
    if (link and link.trailerId) ~= (rows[i+1] and rows[i+1].id) then return nil,changed end
  end
  local why = blocked(c,rows,ids,0,0)
  if why then
    if why==stop then return nil,why end
    return nil,'Repair clearance check failed ('..why..'). Use Recover rig if needed.'
  end
  if not c.garage:pinReset(first.id) then return nil,changed end
  first.obj:resetBrokenFlexMesh()
  if first.obj:queueLuaCommand('obj:requestReset(RESET_PHYSICS)') == false then return nil,changed end
  op.rows,op.moved=rows,c.clock
  return op
end

function M.repair(c,expected)
  if c.mp or c.insideDepotRigHold or c.rigOperation or c.rigStage then return nil,'Wait for the current rig operation.' end
  local ok,op,why = pcall(repair,c,expected)
  if not ok then return nil,changed end
  return op,why
end

function M.repaired(c,op)
  local ok,rows=pcall(snapshot,c,op)
  if not ok or not rows then return false end
  for i,row in ipairs(rows) do
    local g,b=row.g,op.rows[i].g
    if g.speed>.18 or (g.x-b.x)^2+(g.y-b.y)^2+(g.z-b.z)^2>64
      or math.cos(math.rad(g.heading-b.heading))<.819 then return false end
  end
  return true
end

return M
