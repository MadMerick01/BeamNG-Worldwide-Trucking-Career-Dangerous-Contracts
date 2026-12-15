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
local scene=require('earthFreight/depotScene')
local placement=require('earthFreight/depotPlacement')
local d=assert(layout.design('industrial',4))
local f=layout.frame(120,-800,10.35,275.9757)
local rf=layout.rampFrame(d.ramps[4])
local function world(x,y)
  return layout.world(f,layout.world(rf,x,y))
end
local function node(x,y,r)
  local u,v=world(x,y)
  return {pos={x=u,y=v,z=10},links={},radius=r or 4}
end
local function graph(length,slope)
  local n={a=node(-80,length+4-80*slope),z=node(80,length+4+80*slope)}
  n.z.links.a={oneWay=0}
  return n
end
local function flat() return 10,10 end
local nodes=graph(145,0)
local edges=road.edges(f,nodes,330)
local spec=road.options(d,edges)[1].spec
T.near(spec.length,145,0.001,'long reverse-only graph link')
T.eq(spec.index,4,'rotated east gate')
local plan=layout.withAccess(d,{spec},5)
local function ridge(x,y)
  local _,along=layout.localPoint(rf,x,y)
  local z=10+0.7*math.exp(-((along-73)/20)^2)
  return z,z
end
local h,toes,terrain=layout.grade(20,ridge,plan)
assert(h,toes)
local r=plan.ramps[1]
T.check(#r.profile>36 and math.max(unpack(r.profile))>0.4,'terrain lift over crest')
local groups=scene.geometry(20,toes,plan,nil,terrain.shoulders)
local last
for i=groups.driveStart[7],#groups[7],layout.RAMP_LANES do
  local q=groups[7][i]
  if last then assert(q[1].x==last.x and q[1].y==last.y and q[1].z==last.z) end
  assert(q[1].z+h>=ridge(q[1].x,q[1].y)-0.01)
  last=q[4]
end
T.near(select(2,layout.localPoint(rf,last.x,last.y)),145,0.001,'continuous mesh reaches shoulder')
T.near(last.z+h,10,0.01,'flush transition')
local angled=graph(105,0.65)
local a=road.options(d,road.edges(f,angled,330))[1].spec
T.near(a.length,109-4*math.sqrt(1+0.65^2),0.001,'normal offset across skew')
T.near(a.skew,0.65,0.001,'angled tie')
local bent={a=node(-80,101.6),b=node(0,100),c=node(80,101.6)}
bent.a.links.b={}
bent.b.links.c={}
local bend=road.options(d,road.edges(f,bent,330))[1].spec
T.check(bend.mouth[1]>bend.mouth[4] and bend.mouth[7]>bend.mouth[4],'segmented shoulder follows both tangents')
local old=layout.withAccess(d,{{index=4,standard=true,length=42,shift=0,skew=0}},5)
local _,ot=layout.grade(20,flat,old)
local data=assert(layout.clean({version=4,layout='industrial',heading=275.9757,height=10.35,bays=20,depth=5,access=old.access,toes=ot}))
local site={latitude=-20,longitude=147,depot=data}
local active,fail,traffic=0,false,{}
local vector={}
function vector:cross() return self end
function vector:normalized() return self end
function vec3(x,y,z) return setmetatable({x=x,y=y,z=z},{__index=vector}) end
scenetree={findObject=function() return true end,MissionGroup={add=function() end}}
be={reloadCollision=function() assert(active<=2,'duplicate surfaces') end}
function createObject()
  active=active+1
  return {registerObject=function() return not fail end,createMesh=function(_,parts) assert(#parts[1]>0) end,
    setPosition=function() end,delete=function(self) assert(not self.deleted); self.deleted=true;active=active-1 end}
end
local adapter={planDepotAccess=true,depotVehicles=function() return traffic end,depotRoads=function() return nodes end,
  depotSurface=flat,depotGround=flat,depotTerrainReady=function() return true end,
  depotFrame=function() return f.x,f.y,f.z end,depotHeading=function() return data.heading end,
  freightFootprints=function(_,_,cb) cb({buildings={}});return true end,
  depotAnchor=function(_,x,y,z) return site,z end}
local runtime=placement.new(adapter)
local mesh=assert(scene.spawn(f,scene.geometry(20,ot,old)))
runtime.mesh,runtime.frame,runtime.verified,runtime.spawned=mesh,f,true,site
local yard=mesh.solid
local function rebuild()
  assert(runtime:startDrive(site,0,true))
  return runtime:stepDrive(1,site)
end
local infra=require('earthFreight/infrastructure')
local saves=0
local c={clock=0,adapter=adapter,arrived=true,property=site,profile={},lastSample=site,
  infrastructure={parent=infra.key(site),version=1,site=site},
  baseCircle=function() return {latitude=-20,longitude=147,radiusKm=2} end,
  saveNowOrSoon=function() saves=saves+1 end}
require('earthFreight/depotController').attach(c)
c.depot=runtime
c.canMoveDepotFleet=function() return true end
c.watchDepotFleet=function() end
c.watchDepotTrailerParking=function() end
c.watchDepotTrailerCleanup=function() end
-- The east ramp deck ends at local y=122. A point just over the
-- boundary still sits on the tapered verge, including on a rotated yard.
local edgeHits,vergeMatch=0,false
log=function(_,_,msg) if msg:find('matched old verge') then vergeMatch=true end end
nodes.a=node(-30,149)
adapter.depotSurface=function(_,wx,wy)
  local x,y=layout.localPoint(f,wx,wy)
  if x>103.5 and x<104 and math.abs(y-122)<0.1 then
    edgeHits=edgeHits+1
    local hit=f.z+layout.rampZ(ot[1],12,1/12,24)
    return hit-0.43,hit
  end
  return 10,10
end
site.valid=true
c:watchDepot(site)
T.check(not runtime.driveJob and site.depot==data,'older driveway remains intact on load')
T.check(c:depotCommand('rebuildDriveway') and runtime.driveJob.manual,'explicit upgrade starts')
c:watchDepot(site)
T.check(edgeHits>0 and vergeMatch and saves==1,'east edge hit accepted '..tostring(runtime.drivewayStatus))
nodes=graph(145,0)
adapter.depotSurface=flat
T.eq(saves,1,'upgrade saved once')
c:watchDepot(site)
T.check(not runtime.driveJob,'current version does not repeat')
T.check(c:depotCommand('rebuildDriveway'),'manual action')
c:watchDepot(site)
T.eq(saves,2,'manual rebuild committed')
T.eq(site.depot.drivewayVersion,7,'version saved')
T.check(layout.clean(site.depot).access[1].profile,'profile persisted')
T.check(rebuild() and mesh.solid==yard and active==2,'repeat only replaces drive')
local buried=0
adapter.depotSurface=function(_,wx,wy)
  local x,y=layout.localPoint(f,wx,wy)
  if x>110 and x<112 and math.abs(y-134)<3 then
    buried=buried+1
    return 9.8,10.1
  end
  return 10,10
end
T.check(rebuild() and buried>0,'buried corridor return clears finished surface')
local previous,drive=site.depot,mesh.drive
T.near(scene.driveHeight(drive,245,134)+f.z,10.005,0.001,'replacement reaches road edge')
adapter.depotSurface=function(_,wx,wy)
  local x=layout.localPoint(f,wx,wy)
  return 10,x>103 and x<106 and 12 or 10
end
T.check(not rebuild() and mesh.drive==drive and site.depot==previous and active==2
  and runtime.drivewayStatus:find('relative to driveway'),'protruding solid retained and diagnosed')
adapter.depotSurface=flat
fail=true
T.check(not rebuild() and site.depot==previous and mesh.drive==drive and active==2,'registration rollback')
fail=false
local diagnostics={}
log=function(_,_,message) diagnostics[#diagnostics+1]=message end
adapter.depotSupport=require('earthFreight/earthAdapter').new({}).depotSupport
castRayStatic=function() return 0.85 end
T.check(rebuild()==nil and site.depot==previous and active==2,'missing collision held for readiness')
T.check(runtime:stepDrive(2.3,site)==false and active==2 and site.depot==previous and not mesh.drive.solid.deleted,'support rollback')
local report=table.concat(diagnostics,' ')
T.check(report:find('endpoint gate=east') and report:find('segment=') and report:find('expected=')
  and report:find('measured=missing') and report:find('reject'),'failure diagnostics')
T.check(rebuild()==nil and active==2,'delayed registration')
local staged=mesh.drive
castRayStatic=function(origin)
  local u,v=layout.localPoint(f,origin.x,origin.y)
  return origin.z-f.z-assert(scene.driveHeight(mesh.drive,u,v))
end
T.check(runtime:stepDrive(1.2,site) and mesh.drive==staged and active==2,'retry verifies actual triangle without respawning')
previous=site.depot
castRayStatic=function(origin) return math.min(0.85,origin.z-10) end
T.check(rebuild()==nil and not runtime:stepDrive(2.3,site) and not runtime.driveJob and site.depot==previous and active==2,'underlying ground rejected')
T.check(rebuild()==nil,'pending retry before interruption')
runtime:cancel()
T.check(not runtime.driveJob and active==2 and site.depot==previous and not mesh.drive.solid.deleted,'cancel restores once')
castRayStatic=nil
adapter.depotSupport=nil
local x,y=world(0,100)
traffic={{x=x,y=y,id=1}}
T.check(not rebuild() and active==2,'occupied approach')
traffic={}
nodes.a.pos.z,nodes.z.pos.z=10.35,10.35
adapter.depotSurface=function(_,wx,wy)
  local x,y=layout.localPoint(f,wx,wy)
  local z=scene.driveHeight(mesh.drive,x,y)
  return 10,math.max(x>=244.99 and 10.35 or 10,z and f.z+z or 10)
end
T.check(rebuild() and rebuild() and active==2,'repeat raised shoulder '..tostring(runtime.drivewayStatus))
T.near((scene.driveHeight(mesh.drive,245,134) or 0)+f.z,10.355,0.001,'raised edge retained')
previous=site.depot
nodes={}
T.check(not rebuild() and site.depot==previous and active==2,'no link retains access')
scene.remove(mesh)
T.eq(active,0,'stream unload')
-- The same buried hit is harmless in the preview and in the final build.
local function field(_,x,y)
  local u,v=layout.localPoint(f,x,y)
  local z=10+math.max(0,math.min(1.5,(u+100)*0.008))
  return z,z+((math.abs(u+84)<1 and math.abs(v-6)<1) and 1.07 or 0)
end
adapter.depotSurface=field
local sample={latitude=-20,longitude=147,valid=true,heading=data.heading}
local preview=placement.new(adapter)
preview:aim(sample,20,d)
preview.preview.fixed=true
local frame=preview:check(0,sample,true)
T.check(frame and preview.preview.adjusted and preview.preview.status:find('No nearby'),'amber diagnostic and buried hit')
local spot,built,m=preview:build(1,sample)
T.check(spot and built.access[1].standard and built.height==frame.z,'same final grade')
preview:cancel()
adapter.depotSurface=function(_,x,y)
  local u,v=layout.localPoint(f,x,y)
  return 10,10+((math.abs(u+36)<1 and math.abs(v-138)<1) and 4.98 or 0)
end
preview:aim(sample,20,d)
preview.preview.fixed=true
T.check(not preview:check(2,sample,true) and not preview:build(3,sample) and preview.preview.status:find('finished slab'),'protruding solid rejected twice')
T.check(preview:adjust('right',sample),'positioning retained')
T.done('Release 7 driveway')
