local dir=arg[0]:match('^(.*)[/\\]') or '.'
local T=dofile(dir..'/testlib.lua')
local json=require('json')
local files={}
local ids={'workshop','transport','warehouse','roadtrain','distribution','classic','industrial','fleet','logistics','truckstop'}
for _,id in ipairs(ids) do files[#files+1]=dir..'/../mod/earth_freight/gameplay/wwDepot/'..id..'.json' end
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
local placement=require('earthFreight/depotPlacement')
local objects=require('earthFreight/depotObjects')
local station=require('earthFreight/depotStation')
local camera=require('earthFreight/depotCamera')
local infra=require('earthFreight/infrastructure')
local geo=require('earthFreight/location')
local options=layout.options()
T.eq(#options,5,'five new choices')
local function flat() return 10,10 end
local base={latitude=-27,longitude=153,radiusKm=2}
local buildings,roads={},{}
local adapter={planDepotAccess=true,depotSurface=flat,depotGround=flat,depotTerrainReady=function() return true end,
  depotVehicles=function() return {} end,depotRoads=function() return roads end,
  entrancePoint=function(_,x,y) return x,y end,
  freightFootprints=function(_,_,cb) cb({buildings=buildings}); return true end}
local function road(y)
  return {a={pos={x=-140,y=y,z=10},radius=4,links={b={}}},
          b={pos={x=140,y=y,z=10},radius=4,links={a={}}}}
end
-- Ninety-degree slow forward entries from a road centre 4 m off the shoulder.
-- The tractor takes the outer half of the apron so trailer wheels can cut in.
for _,case in ipairs({{16,12,'semi'},{20,15,'bDouble'},{24,18,'double'}}) do
  local width,radius,kind=unpack(case)
  for _,sign in ipairs({-1,1}) do
    local offset=width/6
    local path={{-80*sign,-4},{sign*(offset-radius),-4}}
    for i=1,36 do
      local a=math.pi*i/72
      path[#path+1]={sign*(offset-radius+radius*math.sin(a)),-4+radius*(1-math.cos(a))}
    end
    path[#path+1]={sign*offset,65}
    local edges={}
    for _,side in ipairs({-1,1}) do
      edges[#edges+1]=clearance.envelope({x=side*(width/2+50),y=40,width=100,length=80},'drive edge')
    end
    T.check(clearance.sweep(path,clearance.vehicles[kind],edges),kind..' apron entry')
  end
end
local frame=layout.frame(0,0,10.35,0)
local runtime=placement.new(adapter)
runtime:aim(base,20,layout.design('classic',4))
local saved={}
for index,opt in ipairs(options) do
  T.eq(opt.id,ids[index],'selection order')
  local d=layout.design(opt.id,4)
  local n=({5,10,10,20,20})[index]
  T.eq(opt.capacity,n,'advertised capacity')
  T.eq(opt.price,({600000,1200000,1500000,2300000,2600000})[index],'approved price')
  for _,r in ipairs(d.ramps) do T.eq(r.width,({16,20,20,24,24})[index],'drive width') end
  T.check(runtime:adjust('layout:'..opt.id,base) and runtime.preview.bays==n,'switch preview capacity')
  local issues=clearance.validate(d,n)
  T.eq(#issues,0,d.id..' '..table.concat(issues,', '))
  local bays=layout.parking(n,d)
  T.eq(#bays,n,'physical slots')
  local obstacles=clearance.occupied(d,n)
  for _,o in ipairs(d.objects) do
    if o.collision then table.insert(obstacles,clearance.envelope(o,o.path)) end
  end
  for _,flag in ipairs({d.freight.pickupFlag,d.freight.deliveryFlag}) do
    local marker=clearance.envelope({x=flag.x,y=flag.y,width=1,length=1},'flag')
    for _,o in ipairs(obstacles) do assert(not clearance.overlap(o,marker),d.id..' flag at '..o.label) end
    obstacles[#obstacles+1]=marker
  end
  for _,b in ipairs(bays) do
    local path=layout.frame(b.x,b.y,0,b.heading)
    local other={}
    for _,o in ipairs(obstacles) do if o.label~=b.id then other[#other+1]=o end end
    local a,b0=layout.world(path,0,d.pullThrough and -16 or 0)
    local u,v=layout.world(path,0,18)
    local ok,hit=clearance.sweep({{a,b0},{u,v}},clearance.vehicles.semi,other)
    T.check(ok,d.id..' '..b.id..' access '..tostring(hit))
    local fleet=require('earthFreight/depotFleet')
    T.eq(fleet.findBay(bays,b.x,b.y,1.5,8,b.heading,{}).id,b.id,'bay detection')
  end
  local function sweep(x,y,u,v,label,vehicle)
    local ok,hit=clearance.sweep({{x,y},{u,v}},vehicle or clearance.vehicles.semi,obstacles)
    T.check(ok,d.id..' '..label..' '..tostring(hit))
  end
  local w,a,s=d.warehouse,d.assembly,d.fuelSocket
  for _,dx in ipairs(w.width<24 and {0} or {-w.width/4,w.width/4}) do
    sweep(w.x+dx,w.y-w.length/2,w.x+dx,w.y+w.length/2+12,'through workshop')
  end
  sweep(a.x,a.y-5,a.x,a.y+a.length/2,'coupling',n==20 and clearance.vehicles.double)
  sweep(s.approach.x,s.approach.y,s.departure.x,s.departure.y,'fuel')
  sweep(0,-d.length/2,0,d.length/2,'central spine')
  sweep(-d.width/2,d.ramps[3].y,d.width/2,d.ramps[3].y,'cross yard')
  T.eq(#station.parts(s),s.station.count*5+1,'upgrade assembly')
  for _,r in ipairs(d.ramps) do
    local x,y,span=objects.panel(r,26)
    local u,v=layout.world(layout.frame(x,y,0,r.heading),span,0)
    T.check(math.max(math.abs(x),math.abs(u))<=d.width/2+0.01 and math.max(math.abs(y),math.abs(v))<=d.length/2+0.01,'retracted gate inside fence')
    local across=layout.localPoint(layout.rampFrame(r),x,y)
    T.check(across>=12.99 or across+span<=-12.99,'opening fully clear')
  end
  roads=road(d.length/2+34)
  local q={frame=frame,design=d,bays=n,buildings={}}
  local f,toes=runtime:planReplacement(q,0)
  assert(f,toes)
  local plan=q.plan
  T.check(not plan.ramps[1].standard and plan.ramps[1].id=='north','automatic connection')
  T.near(plan.ramps[1].length,30,0.001,'shoulder')
  T.eq(#layout.fence(n,plan),5,'unused sides continuous')
  local data=assert(layout.clean({version=4,layout=d.id,heading=0,height=f.z,bays=n,toes=toes,access=plan.access,depth=plan.depth,drivewayVersion=7}))
  saved[index]=data
  local restored=layout.savedDesign(layout.clean(data))
  local rect=layout.rectangles(n,restored)[1]
  T.check(rect[3]*2==opt.width and rect[4]*2==opt.length,'exact saved land')
  T.check(#layout.homePads({depot=data,latitude=base.latitude,longitude=base.longitude},26,3)>0,'assembly spawn')
  local g=scene.geometry(n,data.toes,restored,nil,q.shoulders)
  T.check(g.driveStart and #g[4]>n*3,'reconstructed geometry and markings')
  local smallCircle={latitude=base.latitude,longitude=base.longitude,radiusKm=0.121}
  T.eq(not infra.validate(smallCircle,base,0,n,restored),n<20,'restricted land')
  local moved=layout.frame(123,-345,10.35,65)
  local x,y=layout.world(moved,opt.width/2-1,0)
  T.near(layout.deckAt(moved,data,x,y,restored),10.35,0.001,'relocated deck')
  x,y=layout.world(moved,opt.width/2+2,0)
  T.check(not layout.deckAt(moved,data,x,y,restored),'no invisible deck')
end
runtime:cancel()
local target=geo.copy(base)
local cash,payments,saves=30000000,0,0
local c={adapter=adapter,clock=0,state='READY',arrived=true,property=base,storedCars={},
  diag={event=function() end},odometer={stopped=function() return true end},
  lastSample=geo.destination(base,180,250),baseCircle=function() return base end,
  canAfford=function(_,cost) return cash>=cost end,
  spend=function(_,cost) assert(cash>=cost); cash=cash-cost; payments=payments+1; return true end,
  saveNowOrSoon=function() saves=saves+1 end}
c.lastSample.valid=true
adapter.depotFrame=function(_,_,h) return 0,0,h or 10 end
adapter.depotHeading=function(_,_,h) return h end
adapter.depotAnchor=function(_,_,_,h) return target,h end
camera.close=function() end
camera.open=function(p) p.fixed=true; p.camera={}; return true end
scene.ghost=function() return {} end
scene.spawn=function(_,g) return {groups=g,yard=g} end
scene.exists=function() return true end
scene.remove=function(m) if m then m.removed=true end end
objects.pump=function(_,socket) return station.parts(socket) end
require('earthFreight/depotController').attach(c)
runtime=c.depot
local function command(s) return c:depotCommand(s) end
local function open(id)
  if c.depotSite then
    assert(command('replace:'..id))
    assert(command('approve:'..id),c.homeFeedback)
  else assert(command('start:'..id),c.homeFeedback) end
  local p=runtime.preview
  p.point=target
  runtime:check(c.clock,c.lastSample,true)
  return p
end
roads={}
cash=599999
T.check(not command('start:workshop') and payments==0,'short purchase')
cash=30000000
local spawn=scene.spawn
scene.spawn=function() return nil,'failed' end
open('workshop')
T.check(not command('confirm') and not c.depotSite and payments==0,'failed purchase')
command('cancel')
scene.spawn=spawn
local p=open('workshop')
T.check(command('confirm') and cash==29400000 and payments==1,p.status)
T.check(not command('confirm') and payments==1,'no duplicate purchase')
local site,oldMesh=c.depotSite,runtime.mesh
local stock={socket=true,revision=3,diesel=123000,gasoline=4000}
local truck={assetId='unit',parking={id='unit',bay='E-01',x=7.6,y=0,heading=0},parkingSize={halfWidth=1.4,halfLength=8}}
c.infrastructure.stock=stock
c.storedCars={truck}
c:resolveInfrastructure()
T.check(not command('replace:workshop'),'different layout required')
command('replace:distribution')
cash=2599999
T.check(not command('approve:distribution') and not runtime.preview,'short redevelopment')
cash=29400000
stock.shipment={}
T.check(not command('approve:distribution'),'shipment lock')
stock.shipment=nil
c.load={}
T.check(not command('approve:distribution'),'cargo lock')
c.load=nil
open('distribution')
T.check(command('cancel') and payments==1 and c.depotSite==site,'cancelled')
local function reject(reason)
  local p=open('distribution')
  T.check(not command('confirm') and p.status:find(reason,1,true),p.status)
  T.check(c.depotSite==site and not oldMesh.removed and truck.parking.id=='unit' and payments==1,'rollback')
  command('cancel')
end
roads=road(110)
reject('road')
roads={}
buildings={{outline={{75,85},{80,85},{80,95},{75,95}}}}
reject('building')
buildings={}
adapter.depotSurface=function(_,x,y) return 10,x>10 and 19 or 10 end
reject('collision')
adapter.depotSurface=flat
base.radiusKm=0.13
reject('base circle')
base.radiusKm=2
local pay=c.spend
c.spend=function() return false end
open('distribution')
T.check(not command('confirm') and not runtime.staged and not oldMesh.removed and c.depotSite==site and payments==1,'payment declined at commit')
c.spend=pay
local vehicles=adapter.depotVehicles
adapter.depotVehicles=function() return {{id=555,x=0,y=0}} end
T.check(not command('approve:distribution') and payments==1,'active vehicle at old site')
adapter.depotVehicles=vehicles
local pump=objects.pump
objects.pump=function() end
reject('Station')
objects.pump=pump
adapter.depotSupport=function() return false end
open('distribution')
T.check(not command('confirm') and runtime.staged and c.depotSite==site,'waiting for collision')
c.clock=9
T.check(not command('confirm') and not runtime.staged and payments==1 and not oldMesh.removed,'collision timeout')
command('cancel')
adapter.depotSupport=function() return true end
target=geo.destination(base,0,500)
runtime.mesh,runtime.frame,runtime.spawned=nil,nil,nil
roads=road(184)
p=open('distribution')
T.check(command('confirm') and c.depotSite.depot.bays==20 and cash==26800000,p.status)
T.check(geo.distance(c.depotSite,site)>490 and c.infrastructure.parent==infra.key(base),'remote redevelopment')
T.check(c.depotSite.depot.access[1].length==30 and c.stock==stock and truck.parking.id=='unit','new access and inventory')
c.spareTrailers={{assetId='virtual',stored=true,at='base'}}
for i=2,7 do
  local id='t'..i
  c.spareTrailers[i]={assetId=id,stored=true,at='base',parking={id=id,bay=string.format('E-%02d',i),x=72,y=-82+i*7,heading=270},
    parkingSize={halfWidth=1.4,halfLength=8}}
end
roads={}
local prior=runtime.mesh
adapter.depotSurface=function() return 10,runtime.frame.z end
p=open('workshop')
T.check(command('confirm') and prior.removed and payments==3 and cash==26200000,p.status)
T.check(c.depotSite.depot.bays==5 and c.depotSite.depot.access[1].standard and truck.parking.heading==0,'same-site downsize')
T.check(#c.spareTrailers==7 and c.spareTrailers[5].parking and not c.spareTrailers[6].parking and not c.spareTrailers[7].parking,'overflow stored')
for i=2,7 do T.eq(c.spareTrailers[i].assetId,'t'..i,'trailer identity') end
local persistence=require('earthFreight/persistence')
local profile=persistence.newProfile(base,c.lastSample,{model='semi'},cash)
profile.generation,profile.property,profile.infrastructure=1,geo.copy(base),c.infrastructure
profile.property.paid=100000
truck.config={model='semi'}
profile.storedCars,profile.spareTrailers=c.storedCars,c.spareTrailers
profile.trailer={model='semi',config='flatbed',paid=50,name='Primary',stored=true,at='base'}
for _,t in ipairs(profile.spareTrailers) do t.model,t.config,t.name,t.paid='semi','flatbed',t.assetId,80 end
local restored=assert(persistence.validate(json.decode(json.encode(profile))))
local reload=restored.infrastructure
T.check(restored.progression.balance==cash and restored.storedCars[1].parking.heading==0,'persist paid total and truck')
T.check(restored.spareTrailers[1].assetId=='virtual' and restored.spareTrailers[5].parking
  and restored.spareTrailers[7].assetId=='t7' and not restored.spareTrailers[7].parking,'persist overflow')
local oldPad=json.decode(json.encode(saved[2]))
oldPad.access[1].width=nil
local migrated=assert(layout.clean(oldPad))
T.eq(layout.savedDesign(migrated).ramps[1].width,24,'retain old terrain samples')
local legacy={depotSite={depot=migrated},storedCars={{assetId='r8',parking={id='r8',bay='E-08',x=33,y=15,heading=270}}}}
require('earthFreight/depotFleet').attach(legacy)
legacy:refreshDepotParking()
local updated=legacy.storedCars[1].parking
T.check(updated.bay=='N-03' and updated.heading==0 and updated.x==32.6,'Release 8 remap')
legacy:refreshDepotParking()
T.eq(updated.bay,'N-03','remap only once')
T.check(reload.stock.diesel==123000 and reload.stock.gasoline==4000 and reload.stock.socket,'fuel retained')
T.check(reload.site.depot.layout=='workshop' and not reload.selection and saves==3 and not command('confirm') and payments==3,'no replay')
T.eq(require('earthFreight/infrastructureConfig').fuelPrice,100000,'fuel upgrade')
adapter.depotSurface=flat
for i,opt in ipairs(options) do
  local buyer={adapter=adapter,clock=1,state='READY',arrived=true,property=base,lastSample=c.lastSample,
    odometer=c.odometer,baseCircle=c.baseCircle,diag=c.diag,saveNowOrSoon=function() end,
    canAfford=c.canAfford,spend=c.spend}
  require('earthFreight/depotController').attach(buyer)
  cash=opt.price-1
  T.check(not buyer:depotCommand('start:'..opt.id),'reject underfunded '..opt.id)
  cash=opt.price
  T.check(buyer:depotCommand('start:'..opt.id),'start '..opt.id)
  buyer.depot.preview.point=target
  local view=buyer:infrastructureView({})
  T.eq(view.physical.price,opt.price,'preview quote')
  T.check(buyer:depotCommand('confirm') and cash==0 and buyer.depotSite.depot.layout==opt.id,'deduct '..opt.id)
end
-- Stream the saved site in, unload beyond the outer radius and rebuild
-- in a different Earth frame. Recreate the road in the same local frame.
local origin=frame
adapter.depotHeading=function() return math.deg(math.atan2(origin.s,origin.c)) end
adapter.depotFrame=function() return origin.x,origin.y,origin.z end
local function rebuild(data,point)
  roads=road(layout.savedDesign(data).length/2+34)
  for _,node in pairs(roads) do
    local p=node.pos
    p.x,p.y=layout.world(origin,p.x,p.y)
  end
  local home=geo.copy(point)
  home.depot=data
  point.valid=true
  return home
end
for i,data in ipairs(saved) do
  local sim=placement.new(adapter)
  origin=frame
  local home=rebuild(data,base)
  sim:refresh(1,base,home)
  T.check(sim.verified and sim.mesh and sim.mesh.groups.design.id==ids[i],'stream in '..ids[i])
  local first=sim.mesh
  local away=geo.destination(base,0,2200)
  away.valid=true
  sim:refresh(4,away,home)
  T.check(not sim.mesh and first.removed,'unload '..ids[i])
  origin=layout.frame(384,-112,10.35,34)
  home=rebuild(data,away)
  sim:refresh(7,away,home)
  T.check(sim.verified and sim.frame.x==384 and sim.mesh.groups.design.capacity==data.bays,'rebuild '..ids[i])
  sim:clear()
end
-- Only newly claimed curb spots at a real road mouth are restored on removal.
local roadside=require('earthFreight/depotRoadside')
local function spot(x,y,z,street,banned)
  local fields={tags={street=street,banned=banned},addTag=function(self,k) self.tags[k]=1 end,
    removeTag=function(self,k) self.tags[k]=nil end}
  return {ps={pos={x=x,y=y,z=z},customFields=fields}}
end
local curb,lot,far,upper,banned=spot(0,85,10,true),spot(0,85,10),spot(25,85,10,true),
  spot(0,85,20,true),spot(1,85,10,true,1)
local list={curb,lot,far,upper,banned}
gameplay_parking={findParkingSpots=function() return list end}
vec3=function(x,y,z) return {x=x,y=y,z=z} end
local live={verified=true,frame=frame,mesh={},spawned={depot=saved[1]}}
roadside.update(live,0)
local function excluded(s) return s.ps.customFields.tags.banned end
T.check(excluded(curb) and not excluded(lot) and not excluded(far) and not excluded(upper),'local street exclusion')
local replacement=spot(0,85,10,true)
list={replacement}
roadside.update(live,2)
T.check(excluded(replacement) and not excluded(curb),'streamed curb spot')
objects.clear(live.mesh)
T.check(not excluded(replacement) and excluded(banned),'restore only own tags')
live.spawned.depot=reload.site.depot
roadside.update(live,4)
T.check(not excluded(replacement),'no reservation at off-road ramp')
gameplay_parking=nil
-- Real TSStatic lifecycle and update code with engine objects replaced by counters.
local alive=0
FS.fileExists=function() return true end
vec3=function(x,y,z) return {x=x,y=y,z=z} end
quatFromDir=function() return {x=0,y=0,z=0,w=1} end
scenetree={MissionGroup={add=function() end}}
be={reloadCollision=function() end}
createObject=function(kind)
  alive=alive+1
  return {setField=function(self,k,_,v) self[k]=v end,setPosition=function() end,
    setScale=function(self,v) self.scale=v end,registerObject=function() return true end,
    setPosRot=function(self,x,y,z) self.x,self.y,self.z=x,y,z end,
    delete=function(self) assert(not self.deleted); self.deleted=true; alive=alive-1 end}
end
for i,data in ipairs(saved) do
  local d=layout.savedDesign(data)
  local mesh={}
  objects.load(mesh,frame,d)
  T.eq(#mesh.extras,#d.objects+2,'props and work lights')
  T.eq(#mesh.gates,1,'only chosen gate')
  local g=mesh.gates[1]
  local vehicles={}
  local sim={clock=0,lastSample={vehicle={id=17}},adapter={depotVehicles=function() return vehicles end},
    depot={mesh=mesh,verified=true,frame=frame},gateSound=function(self) self.sounds=(self.sounds or 0)+1 end}
  objects.update(sim)
  T.eq(#g.panels,5,'five gate sections')
  T.eq(g.panels[1].collisionType,'Collision Mesh','closed collision')
  local start=g.panels[1].x
  vehicles[1]={id=17,x=g.r.x,y=g.r.y+4}
  for j=1,27 do sim.clock=j/4; objects.update(sim) end
  T.near(math.abs(g.panels[1].x-start),26,0.001,'full gate travel')
  T.eq(g.panels[1].collisionType,'None','clear while moving')
  T.eq(sim.sounds,1,'the gate sound plays once as it starts to open')
  -- Driven on through and away: past the approach, still in earshot.
  vehicles[1]={id=17,x=g.r.x,y=g.r.y+70}
  for j=1,27 do sim.clock=30+j/4; objects.update(sim) end
  T.eq(g.panels[1].collisionType,'Collision Mesh','closed again')
  T.eq(sim.sounds,2,'and once more as it starts to close')
  -- Vehicles are looked for 10 times a second, and only a vehicle near a gate has its size read.
  local reads,scans=0,0
  sim.garage={depotVehicleGeometry=function() reads=reads+1 end}
  sim.adapter.depotVehicles=function() scans=scans+1; return vehicles end
  vehicles[1]={id=17,x=g.r.x+5000,y=g.r.y+5000}
  for j=1,60 do sim.clock=60+j/60; objects.update(sim) end
  T.check(scans>=9 and scans<=11,'ten looks a second, not one a frame (got '..scans..')')
  T.eq(reads,0,'a far vehicle is not measured')
  vehicles[1]={id=17,x=g.r.x,y=g.r.y+4}
  sim.clock=62; objects.update(sim)
  T.eq(reads,1,'a vehicle at the gate is measured')
  objects.clear(mesh)
  T.eq(alive,0,'no leaked detail')
end
T.done('Release 8.1 variable depots')
