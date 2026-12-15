local dir=arg[0]:match('^(.*)[/\\]') or '.'
local T=dofile(dir..'/testlib.lua')
local root=dir..'/../'
local json=require('json')
local files={}
for _,name in ipairs({'classic','industrial','fleet','logistics','truckstop'}) do
  files[#files+1]=root..'mod/earth_freight/gameplay/wwDepot/'..name..'.json'
end
FS={findFiles=function() return files end}
function jsonReadFile(path)
  local f=assert(io.open(path))
  local s=f:read('*a')
  f:close()
  return json.decode(s)
end
local layout=require('earthFreight/depotLayout')
local clearance=require('earthFreight/depotClearance')
local scene=require('earthFreight/depotScene')
for _,path in ipairs(files) do
  local d=jsonReadFile(path)
  assert(require('earthFreight/depotTemplate').validate(d))
  T.eq(layout.design(d.id,4).schema,2,'runtime reads '..d.id)
  T.eq(#clearance.validate(d,20),0,'clearance '..d.id)
  local short=layout.shorten(d)
  local socket=d.fuelSocket
  local station=require('earthFreight/depotStation')
  local parts=station.parts(socket)
  T.check(#parts==11 and parts[11].z==5.6 and parts[11].heading==socket.heading,'canopy orientation and height')
  T.check(math.abs(socket.x-d.warehouse.x)==19 and socket.y==d.warehouse.y,'beside shed')
  for i=1,6,5 do
    T.check(parts[i].path:find('2015.dae',1,true) and parts[i+1].path:find(socket.station.brand,1,true)
      and parts[i].x==parts[i+1].x and parts[i].y==parts[i+1].y and parts[i].z==0,'overlay on grounded pump')
    T.near(parts[i+2].y,parts[i].y-2,0.001,'support offset')
    T.near(parts[i+4].y-parts[i+3].y,6.94,0.001,'bollard spacing')
  end
  local alt={x=0,y=0,heading=90,station={brand='apex',covered=false,count=4,spacing=8}}
  T.eq(#station.parts(alt),16,'uncovered four pump variant')
  local z,toes,grade=layout.grade(20,function(x,y) local h=1+x*0.0002; return h,h end,short)
  local deck=scene.geometry(20,toes,short,nil,grade.shoulders)[1]
  for i,r in ipairs(short.ramps) do
    for _,sign in ipairs({-1,1}) do
      local x,y=layout.world(layout.rampFrame(r),sign*(r.width/2+4),r.length/2)
      local found=false
      for _,q in ipairs(deck) do for _,v in ipairs(q) do
        if math.abs(v.x-x)+math.abs(v.y-y)<0.001 and math.abs(z+v.z-1-x*0.0002+0.025)<0.001 then found=true end
      end end
      T.check(found,'collision follows sampled shoulder')
    end
  end
  local data=layout.clean({layout=d.id,version=4,short=true,height=z,toes=toes,bays=20,heading=45})
  T.eq(layout.savedDesign(data).ramps[1].length,12,'short driveway round trip')
  T.check(#scene.geometry(20,toes,short)[1]>0,'geometry')
  for _,path in ipairs(clearance.paths(d)) do
    local obstacles={}
    for _,o in ipairs(clearance.occupied(d,20)) do if o.label~=path.bay then table.insert(obstacles,o) end end
    if not path.warehouse then table.insert(obstacles,clearance.envelope(d.warehouse,'warehouse')) end
    local ok,hit=clearance.sweep(path.points,path.vehicle,obstacles)
    T.check(ok,d.id..' '..path.name..' '..tostring(hit))
  end
  for _,r in ipairs(d.ramps) do
    local gates=require('earthFreight/depotObjects')
    local x,y,span=gates.panel(r,r.gate.travel)
    local across=layout.localPoint(layout.rampFrame(r),x,y)
    T.check(across>=12.9 or across+span<=-12.9,'single gate clears opening')
    local ex,ey=layout.world(layout.frame(x,y,0,r.heading),span,0)
    T.check(math.max(math.abs(x),math.abs(ex))<=100.01 and math.max(math.abs(y),math.abs(ey))<=150.01,'gate contained')
  end
  d.ramps[3].gate.direction=1
  T.check(not require('earthFreight/depotTemplate').validate(d),'reject towards near corner')
  d.ramps[3].gate.direction=-1
  d.ramps[1].gate.travel=0
  T.check(not require('earthFreight/depotTemplate').validate(d),'unsafe travel')
end
local cfg=require('earthFreight/infrastructureConfig')
T.eq(layout.LOAD_RADIUS,1000,'static loading')
T.eq(layout.UNLOAD_RADIUS,1500,'static unloading')
T.check(cfg.fleetOut<layout.LOAD_RADIUS,'separate parked budget')
local objects=require('earthFreight/depotObjects')
local r={heading=0,width=24,gate={travel=26,direction=1}}
local b={heading=90,halfLength=12,halfWidth=1.5}
T.check(not objects.obstructs(r,layout.frame(0,0,0,0),b,0,6),'passing NPC outside panel')
T.check(objects.obstructs(r,layout.frame(0,0,0,0),b,38,1),'obstruction at pocket')
b.heading=0
T.check(objects.obstructs(r,layout.frame(0,0,0,0),b,0,11),'long trailer')
-- The retired on-deck swaps are now covered by paid aerial replacement tests in test_depot_sizes.
T.done('Depot templates')
