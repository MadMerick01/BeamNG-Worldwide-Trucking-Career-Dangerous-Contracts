-- Vehicle Lua only. Keep JBeam topology local, send positive paths and counts.
local cache
-- Cache only existing physical spans. An origin alone cannot distinguish
-- two copies of the same installed part.
local function owns(node,b,p)
  if not node or not node.pos or node.wheelID or node.wheelId then return false end
  if node.partPath then return node.partPath==b.partPath end
  return p.unique and b.partOrigin==p.id and node.partOrigin==p.id
end

local function indexGeometry(t,data)
  local counts,points={},{}
  local function endpoint(id)
    if not points[id] then points[id]={id=id} end
    return points[id]
  end
  for _,id in pairs(data.activeParts) do counts[id]=(counts[id] or 0)+1 end
  for _,p in pairs(t.parts) do p.unique=counts[p.id]==1 end
  local moving={}
  for _,h in pairs(data.hydros or {}) do
    if h.beamCID then moving[h.beamCID]=true end
  end
  for cid,b in pairs(data.beams or {}) do
    local p=t.parts[b.partPath]
    if p and not p.helper and not moving[cid] and not b.hydro and not b.wheelID
        and (not b.beamType or b.beamType==0 or b.beamType==7) then
      local a,z=data.nodes[b.id1],data.nodes[b.id2]
      if owns(a,b,p) and owns(z,b,p) then
        local length=(vec3(a.pos)-vec3(z.pos)):length()
        if length>0 and length<math.huge then
          local spans=p.spans or {}
          spans[#spans+1]={endpoint(b.id1),endpoint(b.id2),length}
          p.spans=spans
        end
      end
    end
  end
end

local function index(data)
  local t={data=data,beams=data.beams,active=data.activeParts,defs=data.activePartsData,flex=data.flexbodies,groups={},parts={},devices={},tanks={},mapped=0}
  for path,id in pairs(data.activeParts) do
    local part=data.activePartsData[id]
    if part then
      local info=part.information or {}
      local slot=type(part.slotType)=='string' and part.slotType:lower() or ''
      local helper=slot=='main' or slot=='paint_design' or slot=='driver' or slot=='config' or slot=='metadata'
      t.parts[path]={helper=helper or nil,id=id,name=info.name,value=tonumber(info.value),count=0,groups=0,seen={}}
      for _,section in pairs(part) do
        if type(section)=='table' and section.radiatorArea and not section.inertia then
          t.radiator=path
        end
      end
    end
  end
  for _,mesh in pairs(data.flexbodies or {}) do
    local p=t.parts[mesh.partPath]
    if p then p.flex=true end
  end
  for _,b in pairs(data.beams or {}) do
    local p=t.parts[b.partPath]
    if p then
      if b.beamType~=7 then
        p.count=p.count+1
        local strength=b.beamStrength or math.huge
        if strength<math.huge or (b.beamDeform or math.huge)<strength then p.enabled=true end
      end
      if b.breakGroup then
        for _,g in ipairs(type(b.breakGroup)=='table' and b.breakGroup or {b.breakGroup}) do
          if not p.seen[g] then
            p.seen[g],p.groups=true,p.groups+1
            local key=tostring(g):match('^[^:]+') or ''
            t.groups[key]=t.groups[key] or {}
            table.insert(t.groups[key],b.partPath)
          end
        end
      end
    end
  end
  for _,p in pairs(t.parts) do
    p.seen=nil
    if p.flex and (p.enabled or p.groups>0) then t.mapped=t.mapped+1 end
  end
  for _,row in pairs(data.powertrain or {}) do
    if row.name and row.partPath then t.devices[row.name]=row.partPath end
  end
  for _,row in pairs(data.energyStorage or {}) do
    if row.name and row.partPath then t.tanks[row.name]=row.partPath end
  end
  t.nodes,t.hydros=data.nodes,data.hydros
  if data.nodes and vec3 and obj and obj.getNodePosition then
    local ok=pcall(indexGeometry,t,data)
    if not ok then for _,p in pairs(t.parts) do p.spans=nil end end
  end
  return t
end

local function changed(d)
  if not cache or cache.data~=d or cache.beams~=d.beams or cache.active~=d.activeParts
      or cache.defs~=d.activePartsData or cache.flex~=d.flexbodies or cache.nodes~=d.nodes or cache.hydros~=d.hydros then return true end
  for path,p in pairs(cache.parts) do if d.activeParts[path]~=p.id then return true end end
  for path,id in pairs(d.activeParts) do if not cache.parts[path] and d.activePartsData[id] then return true end end
end

-- Shared endpoints are sampled once per survey, in vehicle coordinates.
local function sample(point,serial)
  if point.serial~=serial then
    local v=obj:getNodePosition(point.id)
    if not v.x then v=vec3(v) end
    point.x,point.y,point.z=v.x,v.y,v.z
    point.serial=serial
  end
  return point
end
local function affected(spans,tolerance,serial)
  local n=0
  for _,span in ipairs(spans) do
    local a,b=sample(span[1],serial),sample(span[2],serial)
    local x,y,z=a.x-b.x,a.y-b.y,a.z-b.z
    local length=math.sqrt(x*x+y*y+z*z)
    if not (length<math.huge) then return end
    if length>span[3]+tolerance or length<span[3]-tolerance then n=n+1 end
  end
  return n
end

-- Metadata references stay fixed for one index. Only acknowledge a payload
-- that GE still holds for this asset and incarnation.
local function same(a,b)
  for path,r in pairs(a) do
    local old=b[path]
    if not old then return false end
    for k,v in pairs(r) do if old[k]~=v then return false end end
    for k in pairs(old) do if r[k]==nil then return false end end
  end
  for path in pairs(b) do if not a[path] then return false end end
  return true
end

return function(status,previous,serial,tolerance,minimum,ratio)
  local d=v.data
  if not (d.activeParts and d.activePartsData) then
    cache=nil
    return {reason='no part API'}
  end
  if changed(d) then cache=index(d) end
  local available=beamstate and type(beamstate.deformedBeams)=='table'
    and type(beamstate.brokenBreakGroups)=='table' and d.flexbodies and d.beams
  local scores=available and beamstate.getPartDamageData and beamstate.getPartDamageData() or {}
  local reason=not available and 'no part API' or cache.mapped==0 and 'no eligible structure' or nil
  local rows={}
  local function row(path)
    local p=cache.parts[path]
    if not p then return end
    if not rows[path] then
      rows[path]={helper=p.helper,id=p.id,name=p.name,value=p.value,count=p.enabled and p.count or 0,compiled=p.count,flex=p.flex,groups=p.groups,lost=0,score=0,affected=0,broken=0}
    end
    return rows[path]
  end
  for path,signal in pairs(scores) do
    local r=row(path)
    if r then r.score=signal.damage else reason='unmapped part signal' end
  end
  -- The exported sparse table aliases the native tracker in 0.41.
  for cid,ratio in pairs(available and beamstate.deformedBeams or {}) do
    local b=d.beams[cid]
    local r=b and row(b.partPath)
    if r and b.beamType~=7 then
      r.observed=true
      if ratio>=.01 then r.affected=r.affected+1 end
      if ratio>=.9 then r.broken=r.broken+1 end
      if b.deformSwitches then r.material=true end
    elseif r then r.support=true end
  end
  for group,broken in pairs(available and beamstate.brokenBreakGroups or {}) do
    if broken then
      for _,path in ipairs(cache.groups[group] or {}) do
        local r=row(path)
        r.lost=r.lost+1
      end
    end
  end
  for group,cid in pairs(available and beamstate.deformGroupsTriggerBeam or {}) do
    local b=d.beams[cid]
    local r=b and rows[b.partPath]
    if r and tostring(group):lower():find('break',1,true) then r.material=true end
  end
  local function fault(path,key,name)
    local r=row(path)
    if not r then
      rows[key]=rows[key] or {name=name,score=0,count=0,broken=0,affected=0}
      r=rows[key]
    end
    r.fault=r.fault or name
    status.failure=status.failure or name
  end
  if status.engineFault then
    fault(cache.devices.mainEngine,'!powertrain','Engine failure')
  end
  for name in pairs(status.failedDevices or {}) do
    local path=cache.devices[name]
    if not status.engineFault or name~='mainEngine' then
      fault(path,'!device/'..name,'Powertrain failure')
    end
  end
  if status.failure and not status.engineFault and not status.failedDevices then
    fault(cache.devices[status.failure] or cache.devices.mainEngine,'!powertrain','Powertrain failure')
  end
  if damageTracker and damageTracker.getDamage('engine','radiatorLeak') then
    fault(cache.radiator,'!radiator','Radiator leak')
  end
  for id,w in pairs(wheels and wheels.wheels or {}) do
    if w.isTireDeflated then
      local wheel=d.wheels and d.wheels[id]
      local label=tostring(w.name or id)
      fault(wheel and wheel.partPath,'!tyre/'..label,'Tyre '..label)
    end
  end
  for name,tank in pairs(energyStorage and energyStorage.getStorages and energyStorage.getStorages() or {}) do
    if (tank.currentLeakRate or 0)>0 then fault(cache.tanks[name],'!tank/'..name,'Leaking tank') end
  end
  local failed=false
  for _,r in pairs(rows) do
    if r.fault then failed=true end
    if not reason and r.flex and (r.count>0 or r.groups>0) then
      local beams=r.count>0 and (r.affected>r.count*.01 or r.broken>2)
      local groups=r.lost>1 or (r.groups>0 and r.lost==r.groups)
      r.integrity=(beams or groups) and 0 or 1
    end
  end
  if reason and not failed then cache.lastSurvey=nil return {reason=reason} end
  if tolerance then
    local consecutive=serial and cache.lastSurvey==serial-1 and previous==cache.token
    for path,p in pairs(cache.parts) do
      local r=rows[path]
      local qualifies=false
      if not reason and p.spans and #p.spans>=minimum and not (r and (r.integrity==0 or r.fault)) then
        local ok,n=pcall(affected,p.spans,tolerance,serial)
        if ok and n and n>=minimum and n>=#p.spans*ratio then
          qualifies=true
          r=row(path)
          r.distorted,r.internal=n,#p.spans
          if consecutive and p.candidate then r.geometry=true else r.pendingGeometry=true end
        end
      end
      p.candidate=qualifies
    end
    cache.lastSurvey=not reason and serial or nil
  end
  if previous and previous==cache.token and reason==cache.reason and same(rows,cache.rows) then
    return {unchanged=previous}
  end
  cache.token,cache.rows,cache.reason=serial,rows,reason
  return {valid=true,rows=rows,fallback=reason,token=serial}
end
