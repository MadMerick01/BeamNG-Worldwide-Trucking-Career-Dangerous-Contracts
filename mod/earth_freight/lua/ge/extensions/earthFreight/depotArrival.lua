-- The base remains the billing/territory anchor. Only the booked landing
-- uses the driveway. Persist a surveyed candidate number, never world XYZ.
local layout=require('earthFreight/depotLayout')
local road=require('earthFreight/depotRoad')
local geo=require('earthFreight/location')
local M={}

local function radius(c)
  local v=c.lastSample and c.lastSample.vehicle
  local a=c.adapter
  local r=v and v.id and a.depotVehicleRadius and a:depotVehicleRadius(v.id) or 8
  return math.max(7,math.ceil(r))
end

-- Use the fitted mouth rather than the nominal length or the depot centre.
-- Work in gate coordinates so a rebase cannot invalidate a saved survey.
function M.candidates(site,r)
  local data=site.depot
  local d=layout.savedDesign(data)
  local rects=layout.rectangles(data.bays,d)
  local extension=data.connection
  if extension then
    for _,row in ipairs(extension.sections) do
      local left,right=row[1],row[#row]
      rects[#rects+1]={math.min(left.x,right.x)-4,math.min(left.y,right.y)-4,
        math.max(left.x,right.x)+4,math.max(left.y,right.y)+4}
    end
  end
  local list={}
  for index,ramp in ipairs(layout.ramps(data.bays,d)) do
    local f=layout.rampFrame(ramp)
    local x,y=layout.path(ramp,0,1)
    local k=(layout.reach(ramp,ramp.width/2)-layout.reach(ramp,-ramp.width/2))/ramp.width
    local connected=ramp.shift~=nil and not ramp.standard
    if extension and extension.ramp==index then
      local row=extension.sections[#extension.sections]
      x,y=layout.localPoint(f,row[math.ceil(#row/2)].x,row[math.ceil(#row/2)].y)
      connected=true
    end
    local function add(side,out)
      local px,py=layout.world(f,x+side,y+k*side+out)
      if layout.contains(rects,px,py,r+2) then return end
      local p=layout.geographicPoint(site,px,py)
      p.heading=(data.heading+math.deg(math.atan2(ramp.x-px,ramp.y-py)))%360
      list[#list+1]={x=px,y=py,point=p,distance=math.sqrt(side^2+(k*side+out)^2),
        order=#list+1,connected=connected,toe=data.toes[index][math.floor(layout.RAMP_LANES/2)+1]}
    end
    local gap=r+3
    for _,extra in ipairs({0,6,14,26}) do
      if connected then
        -- A setback on either side of the approach, or the opposite verge.
        for sign=-1,1,2 do
          local side=sign*(ramp.width/2+layout.SHOULDER+gap+extra)
          add(side,-gap*math.sqrt(1+k*k))
          add(side,-gap*math.sqrt(1+k*k)-6)
        end
        for _,side in ipairs({0,-gap,gap}) do
          add(side,math.max(unpack(ramp.mouth or {y}))-y+gap+6+extra)
        end
      else
        for _,side in ipairs({0,-gap,gap,-2*gap,2*gap}) do add(side,gap+extra) end
      end
    end
  end
  table.sort(list,function(a,b)
    if a.connected~=b.connected then return a.connected and true or false end
    if a.distance~=b.distance then return a.distance<b.distance end
    return a.order<b.order
  end)
  return list
end

local function onRoad(edges,p,r)
  for _,e in ipairs(edges) do
    local dx,dy=e.bx-e.ax,e.by-e.ay
    local t=math.max(0,math.min(1,((p.x-e.ax)*dx+(p.y-e.ay)*dy)/math.max(0.001,dx*dx+dy*dy)))
    if (p.x-e.ax-t*dx)^2+(p.y-e.ay-t*dy)^2<(e.ar+t*(e.br-e.ar)+r)^2 then return true end
  end
end

local function clear(a,x,y,r,water)
  -- Sample an envelope independent of the vehicle's incoming heading.
  local n=math.ceil(r/1.6)
  local high,low=-math.huge,math.huge
  local previous={}
  for i=-n,n do
    local last
    for j=-n,n do
      local u,v=x+i*r/n,y+j*r/n
      local g,h=a:depotSurface(u,v)
      if not g or not h or math.abs(g-h)>0.16 or water and water(u,v,g) then return end
      if last and math.abs(last-h)>0.12*r/n or previous[j] and math.abs(previous[j]-h)>0.12*r/n then return end
      previous[j],last=h,h
      high,low=math.max(high,h),math.min(low,h)
      if high-low>1.2 then return end
    end
  end
  return high
end

function M.find(c,site,localOnly)
  local a,data=c.adapter,site.depot
  local r=radius(c)
  if r>40 then return nil,'Vehicle exceeds the roadside clearance search area.' end
  local list=M.candidates(site,r)
  local x,y,z
  if a.depotFrame then x,y,z=a:depotFrame(site,data.height) end
  local frame=x and y and z and a.depotTerrainReady and layout.frame(x,y,z,a:depotHeading(site,data.heading))
  local loaded=false
  local edges,water,vehicles,scenery,cache
  local own=c.lastSample and c.lastSample.vehicle
  local fallback
  for index,p in ipairs(list) do
    if frame then
      local u,v=layout.world(frame,p.x,p.y)
      if a:depotTerrainReady(u,v,r+2) then
        if not loaded then
          local nodes=a:depotRoads()
          if not nodes or p.connected and not next(nodes) then return nil,'Waiting for road data at the depot.' end
          edges=road.edges(frame,nodes,layout.radius(data.bays,layout.savedDesign(data))+120)
          water=a.depotWater and a:depotWater(frame)
          vehicles=a:depotVehicles()
          scenery=a.depotSite and a:depotSite()
          loaded=true
        end
        local blocked=onRoad(edges,p,r)
        for _,obj in ipairs(vehicles) do
          if not own or not own.id or obj.id~=own.id then
            local other=a.depotVehicleRadius and a:depotVehicleRadius(obj.id) or 12
            if (obj.x-u)^2+(obj.y-v)^2<(r+other+1)^2 then blocked=true; break end
          end
        end
        if not blocked and c.pumpSite and c.pumpSite.depot then
          blocked=layout.distanceToFootprint(c.pumpSite,p.point)<=r+2
        end
        if not blocked and scenery and scenery.inspect then
          if not cache or math.abs(cache.x-u)>250 or math.abs(cache.y-v)>250 then cache={x=u,y=v} end
          local pad={width=2*r+2,length=2*r+2,ramps={}}
          blocked=#scenery:inspect(layout.frame(u,v,0,0),1,pad,cache)>0
        end
        if not blocked then
          local high=clear(a,u,v,r,water)
          if high and (not a.depotArrivalClear or a:depotArrivalClear(u,v,high,r)) then
            -- Prefer a pad close to road elevation to an isolated shelf
            -- directly above or below it. Keep the nearest safe fallback.
            if math.abs(high-frame.z-p.toe)<=2 then
              data.arrival={radius=r,index=index}
              return p.point,nil,high
            end
            fallback=fallback or {point=p.point,index=index,high=high}
          end
        end
      end
    end
  end
  if fallback then
    data.arrival={radius=r,index=fallback.index}
    return fallback.point,nil,fallback.high
  end
  if loaded then
    return nil,'No clear roadside arrival. Check the depot approach for obstructions.'
  end
  if localOnly then return nil,'Waiting for roadside collision.' end
  local saved=data.arrival
  if saved and saved.radius>=r then
    local p=M.candidates(site,saved.radius)[saved.index]
    if p then return p.point end
  end
  -- Old saves away from the loaded physics block have no survey. Earth's
  -- normal safeTeleport stages outside construction, then finish rechecks.
  if not saved then
    for _,p in ipairs(list) do
      if not c.pumpSite or layout.distanceToFootprint(c.pumpSite,p.point)>r+2 then return p.point end
    end
  elseif saved.radius<r then
    return nil,'This vehicle exceeds the surveyed depot arrival clearance.'
  end
  return nil,'No exterior approach available.'
end

function M.target(c)
  local home=c:homeDestination()
  if not home then return nil,'The original base is unavailable.' end
  if not (c.depotSite and c.depotSite.depot) then return home end
  local p,why=M.find(c,c.depotSite)
  if not p then return nil,why end
  home.latitude,home.longitude=p.latitude,p.longitude
  return home
end

-- Run once the original paid booking lands. Do not wait for a slab, move a
-- different vehicle, or pull the player back after they have driven away.
function M.finish(c,sample)
  local job=c.roadsideLanding
  if not job then return end
  if c.clock>job.untilTime or job.site~=c.depotSite or c.onFoot or c.booking then
    c.roadsideLanding=nil
    return
  end
  if not sample or not sample.valid or not sample.vehicle or c.clock<job.next then return end
  if sample.vehicle.id~=job.id then c.roadsideLanding=nil; return end
  if (geo.distance(sample,job.point) or math.huge)>35 then return end
  job.next=c.clock+0.5
  local p,why,high=M.find(c,job.site,true)
  if not p then
    c.shippingFeedback=why
    if not job.warned and log then log('W','wwDepot','Roadside survey: '..tostring(why)) end
    job.warned=true
    return
  end
  local g=c.garage and c.garage.depotVehicleGeometry and c.garage:depotVehicleGeometry(job.id)
  if not g or not geo.finite(g.speed) or not geo.finite(g.halfHeight) then return end
  if g.speed>1 and math.abs(g.z-high)>2 then return end
  c.roadsideLanding=nil
  c.shippingFeedback=nil
  if g.speed<1 and c.adapter.depotRestoreVehicle and not (c.trailerOut and c.trailerOut.hitched) then
    local z=high+math.max(0.2,g.z-g.cz+g.halfHeight+0.12)
    if not c.adapter:depotRestoreVehicle(p,z) then
      c.shippingFeedback='Could not align at the depot approach.'
    elseif log then
      log('I','wwDepot',string.format('Roadside arrival %.6f, %.6f heading %.1f clearance %.1f m',
        p.latitude,p.longitude,p.heading,layout.distanceToFootprint(job.site,p)))
    end
  end
end

return M
