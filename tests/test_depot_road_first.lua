local dir=arg[0]:match('^(.*)[/\\]') or '.'
local T=dofile(dir..'/testlib.lua')
local json=require('json')
local files={}
local ids={'micro','workshop','transport','warehouse','roadtrain','distribution','classic','industrial','fleet','logistics','truckstop'}
for _,id in ipairs(ids) do files[#files+1]=dir..'/../mod/earth_freight/gameplay/wwDepot/'..id..'.json' end
FS={findFiles=function() return files end}
function jsonReadFile(path)
  local f=assert(io.open(path))
  local s=f:read('*a')
  f:close()
  return json.decode(s)
end
local layout=require('earthFreight/depotLayout')
local road=require('earthFreight/depotRoad')
local scene=require('earthFreight/depotScene')
local placement=require('earthFreight/depotPlacement')
local frame=layout.frame(0,0,10,0)
local nodes,profile,probes={},nil,0
local adapter={planDepotAccess=true,depotTerrainReady=function() return true end,
  depotVehicles=function() return {} end,depotRoads=function() return nodes end,
  depotSurface=function(_,x,y) probes=probes+1; return profile(x,y) end,
  depotGround=function(_,x,y) return profile(x,y) end,
  depotFrame=function() return 0,0,10 end,depotHeading=function(_,_,h) return h end,
  freightFootprints=function(_,_,cb) cb({buildings={}}); return true end}
local runtime=placement.new(adapter)
local function graph(d,radius,link,z)
  local y=-d.length/2-30-radius
  nodes={a={pos={x=-180,y=y,z=z or 10},radius=radius,links={b=link}},
         b={pos={x=180,y=y,z=z or 10},radius=radius,links={a=link}}}
end
local function plan(d)
  local q={frame=frame,design=d,bays=d.capacity,buildings={}}
  local f,toes=runtime:planReplacement(q)
  assert(f,toes)
  return f.z,toes,q
end
local function downhill(d)
  return function(_,y)
    local v=10-math.min(7,math.max(0,30+d.length/2+y)*0.2)
    return v,v
  end
end
for i=1,6 do
  local d=assert(layout.design(ids[i],4))
  graph(d,1.75,{drivability=0.2,rough=true,lanes=1,highway='track',surface='gravel'})
  profile=downhill(d)
  local h,toes,q=plan(d)
  local r=q.plan.ramps[1]
  T.check(not r.standard and r.id=='south',d.id..' connects to track')
  T.near(h,10.005,1e-6,'level with road above falling terrain')
  T.near(r.length,30,1e-6,'measured edge')
  T.near(math.max(unpack(r.profile)),0,1e-6,'flat driveway')
  T.check(q.plan.depth>7 and q.plan.depth<=10,'deep foundation')
  local mesh=scene.geometry(d.capacity,toes,q.plan,nil,q.shoulders)
  T.eq(mesh.driveStart[9],5,'four retaining faces stay with slab')
  T.eq(#mesh[9]-4,2*(#r.profile-1),'both verges have walls')
  for _,wall in ipairs(mesh[9]) do
    local v=wall[1].z<wall[3].z and wall[1] or wall[3]
    T.check(h+v.z<=profile(v.x,v.y),'support reaches terrain')
  end
  local save=assert(layout.clean({layout=d.id,version=4,bays=d.capacity,height=h,heading=0,
    access=q.plan.access,depth=q.plan.depth,toes=toes,drivewayVersion=7}))
  T.eq(layout.savedDesign(save).depth,q.plan.depth,'saved depth')
  T.eq(save.height,h,'saved platform')
end
local d=layout.design('micro',4)
local function options() return road.options(d,road.edges(frame,nodes,300)) end
for _,link in ipairs({{highway='residential'},{speedLimit=36,highway='primary'},
    {highway='service',lanes=1},{surface='dirt',drivability=0.18}}) do
  graph(d,1.5,link)
  T.check(#options()>0,'suitable surface and traffic')
end
for _,link in ipairs({{bridge=true},{tunnel=true},{oneWay=true},{highway='footway'},
    {drivability=0},{access='private'},{controlledAccess=true}}) do
  graph(d,4,link)
  T.eq(#options(),0,'protected link')
end
graph(d,1.2,{})
T.eq(#options(),0,'too narrow')
graph(d,4,{speedLimit=33})
profile=function() return 10,10 end
local h,toes,q=plan(d)
T.near(h,10.35,1e-6,'flat clearance')
T.check(not q.plan.ramps[1].standard,'highway connection')
profile=function(x,y)
  local v=10+math.min(1.2,math.max(0,y+56)*0.04)
  if y>0 then v=v+0.1*math.sin(x) end
  return v,v
end
h,toes,q=plan(d)
T.check(not q.plan.ramps[1].standard and h>=11.55,'uphill over uneven slab')
local r=q.plan.ramps[1]
assert(r.profile,q.roadIssue)
local last,g=0,0
for j=1,#r.profile-1 do
  local z=layout.rampZ(toes[1],0,j/(#r.profile-1),r.width,r.profile)
  local slope=(z-last)*(#r.profile-1)/r.length
  T.check(math.abs(slope)<=0.085 and math.abs(slope-g)<=0.045,'grade and transition')
  last,g=z,slope
end
T.near(h+last,10.005,1e-6,'uphill seam')
local function grade(fn)
  local p=layout.withAccess(d,{options()[1].spec},5)
  assert(not road.overlaps(layout.rectangles(2,p),road.edges(frame,nodes,300),p))
  return layout.grade(2,fn,p)
end
local raised,ends=grade(function(_,y)
  local z=10+0.50*math.exp(-((y+28.5)/1.6)^2)
  return z,z
end)
T.check(raised and raised>10.35 and raised<11,'raise and refit a near-gate crest')
T.near(raised+ends[1][3],10.005,1e-6,'refit keeps the road seam')
profile=function(_,y)
  local v=10-7*math.exp(-((y+41)/4)^2)
  return v,v
end
h,toes,q=plan(d)
T.check(q.plan.depth>7 and not q.plan.ramps[1].standard,'driveway hollow deeper than foundation')
profile=function(_,y)
  local v=math.abs(y+56)<0.01 and 10.1 or 6
  return v,v
end
h,toes,q=plan(d)
T.near(h,10.105,1e-6,'collision sets elevation even when graph reports 10 m')
local _,why=grade(function(_,y) local z=y<-55 and 10 or 14; return z,z end)
T.check(why:find('gradient'),'excess grade')
local _,drop=grade(function(_,y) local z=y<-55 and 10 or -3; return z,z end)
T.check(drop:find('support'),'support limit')
graph(d,4,{},20)
local _,bridge=grade(function() return 10,10 end)
T.check(bridge:find('bridge'),'graph alone cannot raise a driveway')
nodes={}
profile=function() return 4,4 end
h,toes,q=plan(d)
T.check(q.plan.ramps[1].standard and q.roadIssue:find('No nearby'),'terrain fallback')
T.near(h,4.35,1e-6,'terrain based')
-- Synthetic local terrain at the reported geographic anchor.
local sample={latitude=47.21856,longitude=12.16831,valid=true,heading=0}
runtime:aim(sample,2,d)
local p=runtime.preview
p.point,p.fixed,p.camera,p.heading=sample,true,{},0
graph(d,1.75,{drivability=0.2})
profile=downhill(d)
scene.ghost=function(f) return {height=f.z} end
local f=assert(runtime:check(0,sample,true))
T.near(p.ghost.height,f.z,1e-6,'aerial ghost uses actual elevation')
local before=probes
runtime:check(10,sample)
T.eq(probes,before,'stationary preview reuses survey')
runtime:adjust('turnRight',sample)
runtime:check(11,sample)
T.check(probes>before,'rotation refits')
before=probes
runtime:adjust('forward',sample)
runtime:check(12,sample)
T.check(probes>before,'movement refits')
-- A 45 cm ridge at the middle station used to trip the adjacent
-- transition, and the quarter-station case lay between profile rows.
graph(d,1.75,{drivability=0.2})
for _,dist in ipairs({15,16.25}) do
  profile=function(_,y)
    local z=10+0.45*math.exp(-((y+26+dist)/0.65)^2)
    return z,z
  end
  local spec=options()[1].spec
  local base=layout.withAccess(d,{spec},5)
  local old,reason=layout.grade(2,profile,base,false,nil,true)
  T.check(not old and (reason:find('grade') or reason:find('transition') or reason:find('protrude')),'reproduce 8.4 rejection')
  h,toes,q=plan(d)
  r=q.plan.ramps[1]
  T.check(not r.standard and r.shift==0,'same alignment recovered')
  local g,last=0,0
  for j=1,#r.profile-1 do
    local z=layout.rampZ(toes[1],0,j/(#r.profile-1),r.width,r.profile)
    local slope=(z-last)*(#r.profile-1)/r.length
    T.check(math.abs(slope)<=0.085 and math.abs(slope-g)<=0.045,'refined surface within bounds')
    local mid=-26-(j-0.5)*r.length/(#r.profile-1)
    T.check(h+(last+z)/2>=profile(0,mid),'midpoint clear')
    g,last=slope,z
  end
  T.check(math.abs(g)<=0.045 and math.abs(h+last-10.005)<1e-6,'level transition and pinned toe')
end
profile=function() return 10,10 end
local obstacle={inspect=function(_,_,n,design)
  if layout.contains(layout.rectangles(n,design),9.8,-54,0) then
    return {{category='pole',clearable=false,x=9.8,y=-54}}
  end
  return {}
end}
local shifted={frame=frame,design=d,bays=2,buildings={}}
assert(placement.new(adapter,obstacle):planReplacement(shifted))
local drive=shifted.plan.ramps[1]
T.check(not drive.standard and math.abs(drive.shift)>0 and math.abs(drive.shift)<3,'short approach sidesteps pole')
T.check(not layout.contains(layout.rectangles(2,shifted.plan),9.8,-54,0),'pole outside swept corridor')
profile=function(_,y) local z=y<-55 and 10 or 14; return z,z end
local rejected={frame=frame,design=d,bays=2,buildings={}}
runtime:planReplacement(rejected)
T.check(not rejected.plan or rejected.plan.ramps[1].standard,'refinement cannot bypass grade')
T.done('Road-first construction')
