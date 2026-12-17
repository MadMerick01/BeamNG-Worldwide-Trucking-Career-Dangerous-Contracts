local layout = require('earthFreight/depotLayout')
local cfg = require('earthFreight/infrastructureConfig')
local M = {}
local serial=0
local gatePath='/assets/meshes/architecture/modular/architectural_elements/fences/metal/s_metal_fence_gate_0'
local industrialGate='/levels/west_coast_usa/art/shapes/objects/s_metal_gate_right.dae'
local function move(obj,f,x,y,z,angle)
  local a=math.atan2(f.s,f.c)+math.rad(angle)
  local r=quatFromDir(vec3(math.sin(a),math.cos(a),0),vec3(0,0,1))
  local wx,wy,wz=layout.world(f,x,y,z)
  obj:setPosRot(wx,wy,wz,r.x,r.y,r.z,r.w)
end
local function spawn(f,o,created)
  if not FS or not FS.fileExists or not FS:fileExists(o.path) then return end
  serial=serial+1
  local obj=createObject('TSStatic')
  if created then table.insert(created,obj) end
  obj.canSave=false
  obj:setField('shapeName',0,o.path)
  obj:setField('collisionType',0,o.collision and 'Collision Mesh' or 'None')
  obj:setScale(vec3(o.scale,o.depth or o.scale,o.height or o.depth or o.scale))
  move(obj,f,o.x,o.y,o.z,o.heading or 0)
  if obj:registerObject('earthFreightExtra'..serial)==false then obj:delete(); return end
  scenetree.MissionGroup:add(obj.obj)
  return obj
end
local function release(list)
  for _,obj in pairs(list or {}) do pcall(function() obj:delete() end) end
end
local station=require('earthFreight/depotStation')
function M.vehicleBox(c,f,v)
  local b=c.garage and c.garage.depotVehicleGeometry and c.garage:depotVehicleGeometry(v.id)
  local x,y=layout.localPoint(f,b and b.cx or v.x,b and b.cy or v.y)
  return require('earthFreight/depotClearance').envelope({x=x,y=y,width=b and b.halfWidth*2 or 30,
    length=b and b.halfLength*2 or 30,heading=(b and b.heading or 0)-math.deg(math.atan2(f.s,f.c))},'vehicle')
end

function M.stationClear(c,s)
  local f=c.depot.frame
  if not f then return false end
  local _,half=station.parts(s)
  local check=require('earthFreight/depotClearance')
  local area=check.envelope({x=s.x,y=s.y,width=11,length=2*half,heading=s.heading})
  for _,v in ipairs(c.adapter:depotVehicles()) do
    if check.overlap(area,M.vehicleBox(c,f,v),0.5) then return false end
  end
  return true
end
function M.pump(frame,socket)
  local list={}
  local ok,err=pcall(function()
    for _,o in ipairs(station.parts(socket)) do
      assert(spawn(frame,o,list),'Missing '..o.path)
    end
    be:reloadCollision()
  end)
  if ok then return list end
  release(list)
  if #list>0 then pcall(function() be:reloadCollision() end) end
  return nil,tostring(err)
end
function M.stationAlive(mesh,s)
  if not mesh.station then return false end
  if s then
    local k=s.station or {count=2,covered=true}
    local n=k.covered and k.count*5+1 or k.count*4
    if #mesh.station~=n then M.removeStation(mesh); return false end
  end
  if scenetree and scenetree.findObjectById then
    for _,obj in ipairs(mesh.station) do
      local ok,alive=pcall(function()
        local found=scenetree.findObjectById(obj:getId())
        return found and found:getName()==obj:getName()
      end)
      if not ok or not alive then
        release(mesh.station)
        mesh.station=nil
        be:reloadCollision()
        return false
      end
    end
  end
  return true
end
function M.removeStation(mesh)
  release(mesh.station)
  mesh.station=nil
  be:reloadCollision()
end
function M.clear(mesh)
  require('earthFreight/depotRoadside').clear(mesh)
  release(mesh.station)
  mesh.station=nil
  release(mesh.extras)
  for _,g in ipairs(mesh.gates or {}) do release(g.panels) end
  mesh.gates,mesh.extras=nil,nil
end
-- Earth loads the WCUSA building/objects and garage material sets. These
-- additional stock libraries are outside those top-level directories.
local detailMaterials={
  '/art/shapes/garage_and_dealership/Clutter/main.materials.json',
  '/art/shapes/objects/m_wca_objects1/main.materials.json',
  '/levels/west_coast_usa/art/shapes/buildings/west_coast_LOD_materials/s_bld_office_mobile_003/m_bld_office_mobile_003_LOD.materials.json',
}
local materialsReady=false
function M.load(mesh,frame,d)
  if not d or not d.schema or not quatFromDir or not FS then return end
  if d.capacity and not materialsReady and loadJsonMaterialsFile then
    for _,path in ipairs(detailMaterials) do
      if FS:fileExists(path) then loadJsonMaterialsFile(path) end
    end
    materialsReady=true
  end
  mesh.extras,mesh.gates={},{}
  for _,o in ipairs(d.objects or {}) do
    local obj=spawn(frame,o)
    if obj then table.insert(mesh.extras,obj) else error('Missing depot object '..o.path) end
  end
  if d.capacity then
    -- No shadows or ticking lights. Keep the two work lights in the same
    -- removal list as the fittings, including staged construction failures.
    local w=d.warehouse
    for _,sign in ipairs({-1,1}) do
      local ok,err=pcall(function()
        local light=createObject('PointLight')
        light.canSave=false
        light:setField('color',0,'0.95 0.97 1 1')
        light:setField('brightness',0,'1.5')
        light:setField('range',0,tostring(w.length*0.36+4))
        light:setField('castShadows',0,'0')
        serial=serial+1
        if light:registerObject('earthFreightWorkLight'..serial)==false then light:delete(); return end
        table.insert(mesh.extras,light)
        light:setPosition(vec3(layout.world(frame,w.x,w.y+sign*w.length/4,w.height-1)))
        scenetree.MissionGroup:add(light.obj)
      end)
      if not ok and log then log('W','wwDepot','Workshop lighting unavailable '..tostring(err)) end
    end
  end
  for _,r in ipairs(d.ramps) do
    if r.gate then
      table.insert(mesh.gates,{r=r,offset=0,panels={},industrial=d.capacity and FS:fileExists(industrialGate)})
    end
  end
end

-- Gate panels have ordinary static collision only once closed and clear.
-- Never rebuild the global collision tree for each animation frame.
-- How near the player has to be to a gate to hear it open or close. A gate closes once the player is past its approach
-- (gateApproach), so this reaches further than that.
M.GATE_SOUND_METRES=100

function M.step(g,now,dt,authorised,inside,occupied)
  if authorised or inside or (occupied and g.offset>0) then g.untilAt=now+cfg.gateDwell end
  local opening=g.untilAt and g.untilAt>now
  local speed=g.r.gate.speed or cfg.gateSpeed
  g.offset=math.max(0,math.min(g.r.gate.travel,g.offset+(opening and 1 or -1)*speed*math.min(dt,0.25)))
end

function M.panel(r,offset)
  local span=r.width+2
  local x,y=layout.world(layout.rampFrame(r),r.gate.direction*offset-span/2,0)
  return x,y,span
end

-- Project the oriented vehicle bounds onto the gate normal and track.
-- NPCs can hold a moving panel clear but cannot request opening.
function M.obstructs(r,f,b,across,along)
  local x,y=4,8
  if b and b.heading then
    local a=math.rad(b.heading-r.heading)-math.atan2(f.s,f.c)
    local s,c=math.abs(math.sin(a)),math.abs(math.cos(a))
    x,y=c*b.halfWidth+s*b.halfLength,s*b.halfWidth+c*b.halfLength
  end
  local centre=r.gate.direction*r.gate.travel/2
  return math.abs(along)<=y+0.8 and math.abs(across-centre)<=x+(r.width+2+r.gate.travel)/2+0.5
end

-- Opens and closes a yard's gates. With no runtime: this player's own depot, opening for their own vehicle. Given
-- another player's yard (depotNeighbours.lua), allowed(vehicleId) says whose vehicles it opens for: its owner's and
-- their corp's.
-- How often the gates look for vehicles (the panels still move every frame), and how far outside a gate's approach a
-- vehicle has to be before its size is no longer read: no vehicle reaches that far from its middle.
M.SCAN_SECONDS=0.1
M.SCAN_MARGIN=60
local function scanGates(c,d,mesh,allowed)
  local vehicles=c.adapter:depotVehicles()
  local player=c.lastSample and c.lastSample.vehicle and c.lastSample.vehicle.id
  local geometry,near={},{}
  for i,p in ipairs(vehicles) do
    local x,y=layout.localPoint(d.frame,p.x,p.y)
    for _,g in ipairs(mesh.gates) do
      local across,along=layout.localPoint(layout.rampFrame(g.r),x,y)
      if math.abs(across)<g.r.width/2+M.SCAN_MARGIN and math.abs(along)<g.r.gate.approach+M.SCAN_MARGIN then
        near[i]=true
        break
      end
    end
    if near[i] and c.garage and c.garage.depotVehicleGeometry then geometry[p.id]=c.garage:depotVehicleGeometry(p.id) end
  end
  for _,g in ipairs(mesh.gates) do
    local r=g.r
    local rf=layout.rampFrame(r)
    local approach,occupied,inside=false,false,false
    local heard=false
    for i,p in ipairs(vehicles) do
      local b=geometry[p.id]
      local x,y=layout.localPoint(d.frame,b and b.cx or p.x,b and b.cy or p.y)
      local across,along=layout.localPoint(rf,x,y)
      local radius=b and math.sqrt(b.halfLength^2+b.halfWidth^2)+2 or 15
      if player and p.id==player and across*across+along*along<=M.GATE_SOUND_METRES^2 then heard=true end
      if near[i] then
        if math.abs(across)<r.width/2+radius and math.abs(along)<r.gate.approach+radius then
          if allowed then
            if allowed(p.id) then approach=true end
          elseif player and p.id==player and not c.suspended then approach=true
          elseif c.corpVehicle and c:corpVehicle(p.id) then approach=true end
        end
        if M.obstructs(r,d.frame,b,across,along) then occupied=true end
      end
    end
    if not allowed and c.onFoot and c.lastSample and c.depotSite then
      local x,y=layout.geographicLocal(c.depotSite,c.lastSample)
      if x then
        local a,l=layout.localPoint(rf,x,y)
        if math.abs(a)<r.width and math.abs(l)<r.gate.approach then approach=true; occupied=true end
        if a*a+l*l<=M.GATE_SOUND_METRES^2 then heard=true end
      else occupied=true end
    end
    g.seen={approach=approach,occupied=occupied,inside=inside,heard=heard}
    -- An Earth scene reset may remove just the panel, leaving its
    -- animation state intact. Recreate only the missing panel.
    if g.panels[1] and scenetree and scenetree.findObjectById then
      local ok,live=pcall(function()
        for _,panel in ipairs(g.panels) do
          local found=scenetree.findObjectById(panel:getId())
          if not found or found:getName()~=panel:getName() then return false end
        end
        return true
      end)
      if not ok or not live then release(g.panels); g.panels={}; g.solid=nil end
    end
  end
end

function M.update(c,runtime,allowed)
  local d=runtime or c.depot
  local mesh=d.mesh
  if not mesh or not mesh.gates or not d.verified or not d.frame then return end
  -- Vehicles are looked for 10 times a second, not every frame, and only those near a gate have their size read:
  -- every vehicle in the game, every frame, for each yard nearby was a lot of work online.
  local now=c.clock or 0
  if not d.gateScanAt or now-d.gateScanAt>=M.SCAN_SECONDS or now<d.gateScanAt or d.gateMesh~=mesh then
    d.gateScanAt,d.gateMesh=now,mesh
    scanGates(c,d,mesh,allowed)
  end
  local dirty=false
  for _,g in ipairs(mesh.gates) do
    local r=g.r
    local rf=layout.rampFrame(r)
    local seen=g.seen or {}
    local approach,occupied,inside,heard=seen.approach,seen.occupied,seen.inside,seen.heard
    local old=g.offset
    M.step(g,c.clock,c.clock-(g.at or c.clock-0.1),approach,inside,occupied)
    -- The gate sound (the HUD's gate_open.wav): once as a closed gate starts to open, and once as it starts to close,
    -- when the player is near it.
    local closing=g.offset<old
    if heard and c.gateSound and ((old==0 and g.offset>0) or (closing and not g.closing)) then c:gateSound() end
    if g.offset~=old then g.closing=closing end
    g.at=c.clock
    local solid=g.offset==0 and (g.solid or not occupied) and not approach and not inside
    local rebuild=g.solid~=solid
    if rebuild then release(g.panels); g.panels={}; g.solid=solid; dirty=true end
    if rebuild or old~=g.offset or not g.panels[1] then
      -- The native 01 mesh has its pivot on the left edge.
      local x,y,span=M.panel(r,g.offset)
      if g.industrial then
        -- Five 5.01 m leaves travel as one. Local +Y runs from pivot to tip.
        local pitch=span/5
        for i=1,5 do
          local u,v=layout.world(rf,r.gate.direction*g.offset-span/2+(i-1)*pitch,-0.4)
          if g.panels[i] then move(g.panels[i],d.frame,u,v,0,r.heading+90)
          else
            g.panels[i]=spawn(d.frame,{path=industrialGate,scale=1,depth=pitch/5.01,height=1,
              heading=r.heading+90,x=u,y=v,z=0,collision=solid})
            if not g.panels[i] then
              release(g.panels)
              g.panels,g.industrial,g.solid={},false,nil
              break
            end
          end
        end
      elseif not g.panels[1] then
        g.panels[1]=spawn(d.frame,{path=gatePath..'1.dae',scale=span/3.15,
          depth=1,heading=r.heading,x=x,y=y,z=0,collision=solid})
      else move(g.panels[1],d.frame,x,y,0,r.heading) end
    end
  end
  if dirty then be:reloadCollision() end
end
return M
