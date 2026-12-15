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
local road=require('earthFreight/depotRoad')
local camera=require('earthFreight/depotCamera')
local d=assert(layout.design('classic',4))
local function link(y,a,b)
  return {ax=a or -100,bx=b or 100,ay=y,by=y,az=10,bz=10,ar=4,br=4,aj=true,bj=true}
end
local edges={link(174),link(-244)}
local options=road.options(d,edges)
T.eq(options[1].spec.length,20,'short driveway')
local other
for _,v in ipairs(options) do if v.spec.index~=options[1].spec.index then other=v.spec; break end end
T.eq(other.length,90,'open terrain')
local both=layout.withAccess(d,{options[1].spec,other},5)
T.eq(#both.ramps,2,'two gates')
T.eq(#layout.fence(20,both),6,'two continuous unused sides')
local function flat() return 10,10 end
local h,toes=layout.grade(20,flat,both)
T.near(h,10.35,0.001,'flat')
T.check(not road.overlaps(layout.rectangles(20,both),edges,both),'access reconstructed')
T.check(road.overlaps(layout.rectangles(20,both),{edges[1]},both),'missing road')
local data=assert(layout.clean({layout='classic',version=4,access=both.access,depth=both.depth,height=h,heading=0,bays=20,toes=toes}))
T.eq(#layout.savedDesign(layout.clean(data)).ramps,2,'two gate round trip')
local curved=road.options(d,{link(244,-24,110)})
T.check(#curved>0 and curved[1].spec.shift>=12,'curve clear of junction')
local single=layout.withAccess(d,{curved[1].spec},5)
T.eq(#layout.fence(20,single),5,'three closed sides')
local z,t=layout.grade(20,flat,single)
local r=single.ramps[1]
local x,y=layout.world(layout.rampFrame(r),layout.path(r,0,0.5))
data.access,data.toes=single.access,t
T.near(layout.deckAt(layout.frame(0,0,z,0),data,x,y),z+layout.rampZ(t[1],0,0.5,24),0.001,'curved collision surface')
local function slope(x,y)
  local top=10+math.min(y,150)*0.021
  return top,top
end
T.check(layout.grade(20,slope,single) and single.depth>6,'6.3 m relief supported on high side')
T.check(layout.grade(20,function(x,y) local v=10+math.sin(x/30)*0.03;return v,v end,single),'uneven ground')
T.check(not layout.grade(20,function(x,y) return 10,x==0 and 16 or 10 end,single),'unknown collision')
T.check(not layout.grade(20,function(x,y) return y,y end,single),'extreme relief')
T.check(not layout.withAccess(d,{{index=1,length=20,shift=12,skew=0}},5),'reject tight bend')
local split={link(174,-90,0),link(174,0,90)}
split[1].bj,split[2].aj=false,false
T.check(#road.options(d,split)>0,'short links support a continuous shoulder')
edges[1].oneWay=true
T.eq(#road.options(d,{edges[1]}),0,'one-way traffic protected')
local walking,free,mask,restored=false,false,0,0
local car={getId=function() return 1 end}
local walker={getId=function() return 2 end}
local pos=setmetatable({length=function() return 2 end},{__sub=function(a) return a end})
car.getPosition=function() return pos end
walker.getPosition=car.getPosition
local function runCommand(self,command)
  self.controller=self.controller or {setFreeze=function(mode) self.controller.isFrozen=mode==1 end,
    mainController={walkLeftRightRaw=function(x) self.dx=x end,walkUpDownRaw=function(y) self.dy=y end}}
  setfenv(assert(loadstring(command)),{controller=self.controller})()
end
walker.queueLuaCommand,car.queueLuaCommand=runCommand,runCommand
be={getObjectByID=function() return car end}
getPlayerVehicle=function() return walking and walker or car end
gameplay_walk={isWalking=function() return walking end,setWalkingMode=function(v) walking=v; return true end,
  getInVehicle=function(v) walking=false; T.eq(v,car,'original vehicle') end}
core_input_actionFilter={setActionMapPlayerMask=function(_,_,n) mask=n; return true end,clearActionMapPlayerMasks=function() mask=0 end}
commands={setFreeCamera=function() free=true end,isFreeCamera=function() return free end,setGameCamera=function() free=false end}
core_camera={getActiveCamName=function() return 'orbit' end,setByName=function(_,mode) restored=mode end,setPosRot=function() end}
vec3=function(x,y,z) return {x=x,y=y,z=z} end
quatFromDir=function() return {x=0,y=0,z=0,w=1} end
local p={heading=45}
local a={depotFrame=function() return 1,2,3 end,depotGround=function() return 2 end}
T.check(camera.open(p,0) and mask==-2 and not walking and free and p.camera.fromCar,'stays in the truck, free camera and isolated input')
T.check(car.controller.isFrozen and not walker.controller,'freeze the truck, spawn no walker')
T.check(camera.adjust(p,'orbitLeft',1) and camera.adjust(p,'panN',2) and camera.adjust(p,'zoomIn',2) and p.heading==45,'independent controls')
T.check(camera.update(p,a,2),'camera pose')
T.check(not camera.update(p,a,10) and p.cameraStop=='the HUD stopped answering','lost HUD watchdog, with its reason')
camera.close(p)
T.check(not walking and mask==0 and restored=='orbit' and not free,'restore vehicle and input')
T.check(not car.controller.isFrozen,'release the truck')
walking=true
T.check(camera.open(p,0) and not p.camera.fromCar,'start on foot')
T.check(walker.controller.isFrozen,'freeze the walker')
walking=false
T.check(not camera.update(p,a,1) and p.cameraStop=='got in or out of the vehicle','leaving walking mode closes it')
walking=true
camera.close(p)
T.check(walker.dx==0 and walker.dy==0 and not walker.controller.isFrozen,'clear movement and release the walker')
T.check(walking and mask==0 and not free,'restore walking')
commands.setFreeCamera=function() error('missing camera') end
T.check(not camera.open(p,0) and mask==0,'failed entry restores controls')
-- Real controller and planner with simulated world, station assets and vehicle storage.
local scene=require('earthFreight/depotScene')
local geo=require('earthFreight/location')
local infra=require('earthFreight/infrastructure')
local base={latitude=-27,longitude=153}
local old=geo.destination(base,180,500)
old.depot={version=4,layout='classic',heading=0,height=10.1,bays=20,toes=select(2,layout.grade(20,flat,d))}
local inventory={socket=true,diesel=1200003,gasoline=99,revision=7}
local parked={assetId='car',parking={bay='E-01',id='car'},condition={wear=0.2}}
local c={clock=0,property=base,lastSample=geo.copy(base),state='READY',arrived=true,
  infrastructure={parent=infra.key(base),version=1,site=old,stock=inventory},storedCars={parked},
  adapter=a,diag={event=function() end},odometer={stopped=function() return true end},
  baseCircle=function() return {latitude=-27,longitude=153,radiusKm=2} end,
  canAfford=function() return true end,saveNowOrSoon=function() end}
c.lastSample.valid=true
a.planDepotAccess=true
a.depotTerrainReady=function() return true end
a.depotSurface=flat
a.depotVehicles=function() return {} end
a.depotHeading=function(_,_,h) return h end
a.depotAnchor=function(_,x,y,h) return geo.destination(base,0,212),h end
a.freightFootprints=function(_,_,cb) cb({buildings={}});return true end
a.depotRoads=function() return {a={pos={x=-99,y=176,z=10},radius=4,links={b={}}},
  b={pos={x=101,y=176,z=10},radius=4,links={a={}}}} end
a.depotGround=function() return 10 end
a.depotFrame=function(_,_,height) return 1,2,height or 10 end
commands.setFreeCamera=function() free=true end
local removed={}
scene.spawn=function(_,g) return {groups=g} end
scene.exists=function() return true end
scene.remove=function(m) if m then removed[m]=true end end
scene.ghost=function() return {} end
require('earthFreight/depotController').attach(c)
local original={}
c.depot.mesh=original
c:resolveInfrastructure()
inventory.shipment={}
T.check(not c:depotCommand('relocate'),'shipment lock')
inventory.shipment=nil
T.check(c:depotCommand('relocate'),'relocate in camera')
T.check(c:depotCommand('cancel') and not free and not removed[original],'cancel keeps site')
T.check(c:depotCommand('relocate'),'retry')
local p2=c.depot.preview
p2.point=old
T.check(not c:depotCommand('confirm') and not removed[original],'overlap blocked')
p2.point=geo.destination(base,0,212)
local obj=require('earthFreight/depotObjects')
obj.pump=function() end
T.check(not c:depotCommand('confirm') and c.depotSite==old and not removed[original],'failed station rollback')
T.check(next(removed)~=nil,'staged mesh removed')
obj.pump=function(_,socket) return require('earthFreight/depotStation').parts(socket) end
c.garage={exists=function() return true end,removeVehicle=function(_,id) return id==42 end}
c.depotFleetObjects={car={id=42,coupled={},record=parked}}
T.check(c:depotCommand('confirm'),'relocation commits '..tostring(p2.status))
T.check(removed[original] and c.property==base and c.depotSite~=old and not free,'old removed and camera restored')
T.check(c.stock==inventory and inventory.diesel==1200003 and inventory.gasoline==99 and inventory.revision==7,'preserve exact stock')
T.check(not next(c.depotFleetObjects) and c.storedCars[1]==parked and parked.condition.wear==0.2,'preserve parked vehicle')
local restored=assert(infra.clean({infrastructure=c.infrastructure}))
T.check(restored.site.depot.access and #restored.site.depot.access==1 and #c.depot.mesh.station==11,'one approach and complete station')
T.eq(restored.stock.gasoline,99,'migration never grants fuel')
-- Empty relocation, no extra station, and a genuinely obstructed road.
c.infrastructure.stock=nil
c.storedCars={}
c.depot.frame=nil
c.infrastructure.site=old
c:resolveInfrastructure()
T.check(c:depotCommand('relocate'),'empty depot')
local validRoads=a.depotRoads
a.depotRoads=function() return {} end
local preview=c.depot.preview
for _=1,25 do c:depotCommand('forwardLarge') end
T.check(geo.distance(base,preview.point)>680 and geo.distance(base,preview.point)<900,'extended placement search')
a.depotTerrainReady=function() return false end
c.depot:check(2,c.lastSample,true)
T.eq(preview.state,'pending','loading distinct from off-road')
a.depotTerrainReady=function() return true end
a.depotRoads=function() return nil end
c.depot:check(3,c.lastSample,true)
T.eq(preview.state,'pending','missing road data')
a.depotRoads=function() return {} end
c.depot:check(5,c.lastSample)
T.check(preview.adjusted and preview.state=='valid','automatically retry and offer off-road ramp')
T.check(c:depotCommand('confirm') and not c.depot.mesh.station,'empty relocation via fallback grants no upgrade')
T.check(layout.savedDesign(assert(layout.clean(c.depotSite.depot))).ramps[1].standard,'fallback persists')
local offroad=layout.savedDesign(c.depotSite.depot)
T.check(not road.overlaps(layout.rectangles(20,offroad),{},offroad),'restore without public link')
T.check(road.overlaps(layout.rectangles(20,offroad),{link(0)},offroad),'foundation still protects roads')
T.check(not layout.grade(20,function() return 10,10,true end,offroad),'water')
T.check(layout.grade(20,function(x,y) return 10, x==0 and y<15 and y>-15 and 10.29 or 10 end,offroad),'small buried collision')
T.check(not layout.grade(20,function(x,y) return 10,x==0 and 15 or 10 end,offroad),'substantial solid')
-- Inspect a real plan with clearance unavailable and after a loaded station move.
c.infrastructure.site=old
c.infrastructure.stock=inventory
c.depot.frame=nil
c:resolveInfrastructure()
T.check(c:depotCommand('relocate'),'loaded fallback placement')
local originalSite=c.depotSite
local placement=require('earthFreight/depotPlacement')
local forest={inspect=function() return {{category='shrub',clearable=true},{category='rock',clearable=true}} end,
  supported=function() return false end,set=function() return false end,remove=function() end}
local temp=placement.new(a,forest)
temp:aim(c.lastSample,20,d)
temp.preview.fixed=true
local ok=temp:check(6,c.lastSample,true)
T.check(ok and temp.preview.adjusted and temp.preview.state=='valid','harmless vegetation without suppression')
forest.inspect=function() return {{category='bridge',clearable=false}} end
T.check(not temp:check(7,c.lastSample,true) and temp.preview.state=='invalid','bridge protected')
temp:cancel()
a.depotRoads=function() return {a={pos={x=-100,y=2,z=10},links={b={}}},b={pos={x=100,y=2,z=10},links={a={}}}} end
T.check(not c:depotCommand('confirm') and c.depotSite==originalSite,'road obstruction preserves old site')
a.depotRoads=function() return {} end
T.check(c:depotCommand('confirm') and c.stock==inventory and c.stock.diesel==1200003 and c.stock.gasoline==99,'station fallback exact inventory')
a.depotRoads=validRoads
local bridge=link(244,-24,110)
bridge.az,bridge.bz=30,30
T.check(road.overlaps(layout.rectangles(20,single),{bridge},single,10.1,t),'reject bridge over drive')
T.done('Adaptive access, camera and relocation')
