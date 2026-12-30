local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local R = require('earthFreight/rigOperation')
local Garage = require('earthFreight/garage')
Garage.new({})
local cars,player,queued,registry,traffic = {},nil,nil,{},{}
be={getObjectCount=function() return #traffic end,getObject=function() end}
core_vehicles={attachedCouplers={}}
core_trailerRespawn={getTrailerData=function() return registry end}
function vec3(x,y,z) return {x=x,y=y,z=z} end
function castRayStatic(p,d,n) return d.z==0 and n or p.z end
function getObjectByID(id) return cars[id] end
function getPlayerVehicle() return player end
function queueCallbackInVehicle(obj,callback,field,id)
  assert(obj==cars[1] and field=='recovery.recoveryPoints')
  queued=id
end
map={getMap=function() return {nodes={{radius=4},{radius=4}}} end,findClosestRoad=function() return 1,2,0 end}
local function car(id,name,x,y)
  local v={id=id,name=name,moves=0,resets=0,damage=88,g={x=x,y=y,z=1,cx=x,cy=y,cz=1,
    heading=0,halfLength=3,halfWidth=1,halfHeight=1,speed=0}}
  function v:getID() return self.id end
  function v:setActive(state) self.inactive=state==0 end
  function v:getActive() return not self.inactive end
  function v:getPosition() return self.g end
  function v:getDirectionVector() return vec3(0,1,0) end
  function v:getDirectionVectorUp() return vec3(0,0,1) end
  function v:getJBeamFilename() return self.name end
  function v:getRefNodeId() return 0 end
  function v:applyClusterVelocityScaleAdd() end
  function v:setClusterPosRelRot(_,a,b,z)
    local g=self.g
    self.moves=self.moves+1
    g.x,g.y,g.cx,g.cy,g.z=a,b,a,b,z
  end
  function v:queueLuaCommand(cmd) assert(cmd:find('RESET_PHYSICS')) self.resets=self.resets+1 end
  function v:resetBrokenFlexMesh() end
  cars[id]=v
  return v
end
local function setup(n)
  cars,registry,traffic,core_vehicles.attachedCouplers={},{},{},{}
  player=car(1,'truck',0,0)
  local c={clock=1,ownedParts={id=1,model='truck'},depotActiveCarId='A',train={},load={units=99},
    adapter={},garage={},odometer={reset=function() end},diag={event=function() end}}
  function c.adapter:rigReady() return true end
  function c.adapter:depotVehicles() return traffic end
  function c.garage:depotVehicleGeometry(id)
    local g={}
    for k,v in pairs(cars[id].g) do g[k]=v end
    return g
  end
  function c.garage:enterTowed(v) player=v end
  function c.garage:inspect(id) return {id=id,damage=cars[id].damage} end
  function c.garage:pinReset(id) return cars[id]~=nil end
  function c:recoverProblem() end
  for i=2,n do
    local m=i==3 and 'dolly' or 'dryvan'
    car(i,m,0,-6*(i-1))
    local t,out={model=m,assetId='T'..i},{id=i,hitched=true}
    if i==2 then c.trailer,c.trailerOut=t,out else table.insert(c.train,{t=t,out=out}) end
    registry[i-1]={trailerId=i}
    table.insert(core_vehicles.attachedCouplers,{i-1,i})
  end
  return c
end
local points={tail=1,head=1,{pos=vec3(10,0,1)}}
local c
c=setup(2)
c.trailerOut.hitched=false
T.check(R.problem(c),'live graph prevents solo jump')
core_vehicles.attachedCouplers={}
T.check(not R.problem(c),'deliberately unhitched vehicle can travel alone')
core_vehicles.attachedCouplers={{1,2}}
c.trailerOut.hitched=true
table.insert(core_vehicles.attachedCouplers,{2,42})
T.check(not R.repair(c),'foreign connection')
core_vehicles.attachedCouplers[2]=nil
cars[2].g.heading=14
cars[2].g.speed=1
T.check(not R.repair(c),'moving tail still rejected')
cars[2].g.speed=0
local op=R.repair(c)
T.check(op~=nil,'stationary articulated trailer can reset')
T.check(op and R.repaired(c,op),'native repair and stable ownership')
T.eq(cars[1].resets,1,'head once')
T.eq(cars[2].resets,0,'native child cascade only')
c.trailer.assetId='other'
T.check(not R.repaired(c,op),'replacement identity rejected')
c=setup(4)
local warnings=0
function c:showFlash() warnings=warnings+1 end
R.audit(c,{anchorId=12})
core_vehicles.attachedCouplers[3]=nil
c.clock=4 R.checkRebase(c)
T.eq(warnings,1,'missing rear link after Earth retries')
c.train[2].out.hitched=false
R.audit(c,{anchorId=13})
c.clock=7 R.checkRebase(c)
T.eq(warnings,1,'previously open hitch ignored')
c.mp={}
T.check(not R.start(c,'road'),'no remote control')
c=setup(2)
local H=require('earthFreight/rigHitch')
core_vehicles.vehsCouplerCache={[1]={[8]={couplerTag='pintle',name='hook'}},[2]={[5]={tag='pintle',name='eye'}}}
core_vehicles.attachedCouplers={{2,1,5,8}}
R.hitched(c,1,2)
T.eq(c.trailer.rigLink.front,'eye','register names in reverse event order')
local saved=H.clean(c.trailer.rigLink)
T.check(not saved.id and not saved.node and not H.clean({tag='unknown'}),'only supported durable hints')
local a,b={id=1},{id=2,record={rigLink=saved}}
core_vehicles.vehsCouplerCache[2]={[7]={tag='pintle',name='eye'}}
T.eq(H.resolve(a,b,false).front,7,'resolve changed cid')
core_vehicles.vehsCouplerCache[2][9]={tag='pintle',name='eye'}
T.check(not H.resolve(a,b,false),'ambiguous receiver rejected')
core_vehicles.vehsCouplerCache[2][9]=nil
core_vehicles.vehsCouplerCache={[1]={[3]={couplerTag='tow_hitch'}},[2]={[4]={tag='tow_hitch'}}}
T.eq(H.resolve(a,{id=2,record={}},false,nil,nil,true).front,4,'legacy tow ball')
-- Pose fixture supplies identity rotations for straight vehicles.
-- Exercise real pitch and yaw separately with the native math library.
local Q={} Q.__index=Q
function Q:inversed() return self end
Q.__mul=function(a,b) return b end
if not quatFromDir then
  function quatFromDir() return setmetatable({x=0,y=0,z=0,w=1},Q) end
end
local V={}
function vec3(x,y,z) return setmetatable({x=x,y=y,z=z},{__index=V,
  __add=function(a,b) return vec3(a.x+b.x,a.y+b.y,a.z+b.z) end,
  __sub=function(a,b) return vec3(a.x-b.x,a.y-b.y,a.z-b.z) end,
  __mul=function(a,b) return vec3(a.x*b,a.y*b,a.z*b) end}) end
function V:dot(b) return self.x*b.x+self.y*b.y+self.z*b.z end
function V:length() return math.sqrt(self:dot(self)) end
function V:normalized() return self*(1/self:length()) end
c=setup(4)
require('earthFreight/trailers').attach(c)
c.load.trailerUnits=5
c.train[1].t.name='converter dolly'
c.train[1].out.hitched=false
function c:trainShares() return {2,0,3} end
T.check(c:trailerDeliveryProblem():find('converter dolly') and c.load.trailerUnits==5,'open dolly blocks delivery without losing cargo')
function c:trainShares() return {5,0,0} end
T.check(not c:trailerDeliveryProblem(),'loose empty tail does not extend delivery restrictions')
-- Run through the actual HUD controllers rather than only the mover.
local function career(n)
  local ctx=setup(n)
  require('earthFreight/trailers').attach(ctx)
  require('earthFreight/workshop').attach(ctx)
  function ctx:policyMove() self.movement=true end
  ctx.settleOff=true
  ctx.profile={progression={balance=100}}
  ctx.arrived,ctx.state=true,'READY'
  ctx.lastSample={valid=true,vehicle={id=1}}
  function ctx.garage:toRoad() return true end
  function ctx.garage:carDistance(id) return (cars[id]:getPosition()-player:getPosition()):length() end
  function ctx:canAfford() return true end
  function ctx:showFlash(_,title) self.message=title end
  for _,v in pairs(cars) do
    function v:getPosition() return vec3(self.g.x,self.g.y,self.g.z) end
  end
  return ctx
end
c=career(1)
T.check(c:recoverRig() and not c.rigOperation,'solo delegates')
do
  local ctx=career(4)
  local avatar=car(9,'unicycle',320,20)
  function avatar:getPosition() return vec3(320,20,0) end
  ctx.onFoot,ctx.vehicleProvided,player=true,true,avatar
  function ctx.garage:isWalker(id) return id==9 end
  local oldMap,oldSpawn=map,spawn
  map={getMap=function() return {nodes={{pos=vec3(0,0,0)},{pos=vec3(500,0,0)}}} end,
    findClosestRoad=function(pos) assert(pos.x==320) return 1,2 end}
  spawn={teleportToLastRoadCallback=function(data,opts,id)
    assert(id==1 and not opts.resetVehicle and data[1].pos.x==320 and data[1].pos.y==0)
  end}
  core_vehicles.attachedCouplers={}
  function ctx:depotFleetCoupled() end
  T.check(ctx:recoverRig(),'foot recovery beyond tow range')
  R.tick(ctx)
  T.check(ctx.recoveredAt and player==cars[1] and ctx.recoverUntil,'return to truck with grace')
  T.check(ctx.train[2].out.rigReturn and cars[4].inactive,'collect registered loose tail')
  R.release(ctx)
  map,spawn=oldMap,oldSpawn
end
-- Rehydrate a saved chain one child at a time, using fresh compatible CIDs.
local P=require('earthFreight/persistence')
local point={latitude=-19,longitude=147}
local save=P.newProfile(point,point,{model='truck'},100)
save.generation=1
save.resume.heading=309.5
local function asset(model,tag)
  return {name=model,model=model,config={model=model,parts={boxes='fitted'}},paid=100,
    rigLink=tag and {tag=tag,rear='oldHook',front='oldPin'} or nil}
end
save.trailer=asset('dryvan','fifthwheel_v2')
save.train={asset('dolly','pintle'),asset('dryvan')}
local clean,err=P.validate(save)
T.check(clean and clean.trailer.rigLink.tag=='fifthwheel_v2' and #clean.train==2,'clean ordered save '..tostring(err))
if clean then
  c=career(4)
  c.train,c.trailer,c.trailerOut,c.trainComing={},clean.trailer,nil,clean.train
  local commands={}
  local function carsCommand(_,cmd) commands[#commands+1]=cmd end
  core_vehicles.attachedCouplers={}
  core_vehicles.vehsCouplerCache={}
  for i,v in ipairs(cars) do
    local tag=i==2 and 'pintle' or 'fifthwheel_v2'
    core_vehicles.vehsCouplerCache[i]={[8]={couplerTag=tag,name='hook'},[7]={tag=i==3 and 'pintle' or 'fifthwheel_v2',name='pin'}}
    function v:getVelocity() return vec3(0,0,0) end
    function v:getNodeClusters() return {1,1,1,1,1,1,1,1,1} end
    function v:getInitialNodeCollision(k) return k==0 and 3 or 0 end
    function v:getNodePosition(k) return k==0 and vec3(0,0,-1) or vec3(0,k==8 and -3 or 3,0) end
    v.queueLuaCommand=carsCommand
  end

  local stopped,spawned=true,0
  function c.odometer:stopped() return stopped end
  function c:dropDepotAsset() return true end
  function c:depotFleetCoupled() end
  function c:cabCue() end
  function c:applyWeight() end
  function c.garage:spawnTrailer(model,config,behind)
    spawned=spawned+1
    T.eq(behind or 1,spawned,'spawn behind predecessor')
    T.eq(config.parts.boxes,'fitted','configuration retained')
    local v=cars[spawned+1]
    v.g.y,v.g.cy=-6*spawned-3.7,-6*spawned-3.7
    return spawned+1
  end
  function c.adapter:rigReady() return false end
  local function step(dt)
    c.clock=c.clock+dt
    R.settleStage(c)
    c:watchTrain()
  end
  stopped=false
  c:watchTrailer()
  T.eq(spawned,0,'moving before lead')
  stopped=true
  c:watchTrailer()
  for i=1,3 do
    local v=cars[i+1]
    T.eq(spawned,i,'one pending child')
    stopped=false
    step(16)
    T.check(c.rigStage and v.moves==0,'long movement pauses')
    stopped=true
    step(.2)
    T.eq(v.moves,1,'align only child')
    T.eq(v.g.y,-6*i,'measured pin')
    if i==2 then
      core_vehicles.vehsCouplerCache[2][8].couplerRadius=2
      v.g.z=.884
      function v:getVelocity() return vec3(0,0,-1.4) end
    end
    step(.05)
    if i==2 then
      local attached=0
      local env={v={data={nodes={[8]={cid=8,couplerTag='pintle'}}}},
        beamstate={attachedCouplers={},attachCouplers=function(tag) assert(tag=='pintle') attached=attached+1 end}}
      local click=setfenv(assert(loadstring(commands[i])),env)
      click()
      env.beamstate.attachedCouplers[8]={obj2id=3}
      click()
      T.eq(attached,1,'native pintle attach, occupied hook left alone')
      v.g.z=1
      v.getVelocity=cars[2].getVelocity
    else
      T.check(commands[i] and commands[i]:find('attachExternalCoupler%(8,'..(i+1)..',7,'),'targeted fifth wheel request')
    end
    if i==2 then
      step(3)
      T.eq(#commands,2,'no repeated pintle command')
      T.check(not c.rigStage and c.message=='CHECK HITCH' and #c.trainComing==1,'manual handoff')
      T.check(c:trailerSaveProblem()==nil and c:savedTrain()[1].savedOpen,'loose dolly saved')
      step(5)
      T.eq(v.moves,1,'no repeated alignment')
    end
    table.insert(core_vehicles.attachedCouplers,{i,i+1,8,7})
    c:couplerChanged(i,i+1,true)
    step(.2)
  end
  T.check(not c.trainComing and not c.rigStage and #c.train==2 and spawned==3,'ordered completion')
  T.eq(cars[1].moves,0,'truck pose unchanged')
  T.eq(cars[2].moves,1,'lead not moved again')
  T.eq(c.load.units,99,'job retained')
  -- Take over a pending child, wait for live detachment, and pass raw
  -- recovery history to the original native callback exactly once.
  local roads,stages=0,0
  spawn={teleportToLastRoadCallback=function(data,opts,id)
    assert(data==points and id==1 and opts.resetVehicle==false)
    roads=roads+1
  end}
  function c.garage:stageRigChild(u,v)
    stages=stages+1
    return true
  end
  R.stage(c,c.trailer,c.trailerOut)
  T.check(c:recoverRig() and not c.rigStage,'supersede stage')
  R.tick(c)
  T.check(not queued and commands[4]:find('detachCoupler'),'wait for release')
  core_vehicles.attachedCouplers={}
  R.tick(c)
  local stale=queued
  T.check(c:recoverRig(),'road supersedes pending callback')
  R.tick(c)
  T.check(queued~=stale,'fresh token')
  R.roadPoints(c,points,stale)
  T.eq(roads,0,'stale callback ignored')
  R.roadPoints(c,points,queued)
  T.eq(roads,1,'native road placement')
  T.check(cars[2].inactive and cars[3].inactive and cars[4].inactive,'recovery clears live queue')
  T.check(not c.recoverFeedback:find('Stop'),'no generic movement instruction')
  step(.2)
  step(.2)
  T.check(stages==1 and not c.rigOperation and spawned==3,'restage first existing member only')
  T.check(not cars[2].inactive and cars[3].inactive,"only current child reactivated")
  c.onFoot=true
  player=car(9,'walker',84,0)
  function player:getPosition() return vec3(84,0,1) end
  function c.garage:towHere(id) player=cars[id] return true end
  T.check(not c:towHere() and c.towArmed and c.rigStage,'confirm first')
  T.check(c:towHere() and not c.rigStage,'84 metre tow supersedes stage')
  R.tick(c)
  T.check(c.towedAt and player==cars[1] and not c.trailerOut.rigReturn,'driver returns without pulling loose lead')
  T.check(not cars[3].inactive and not cars[4].inactive and not c.train[1].out.rigReturn,'tow releases suspended queue')
  local function startTow(edges)
    core_vehicles.attachedCouplers=edges
    c.towedAt,c.onFoot,player=nil,true,cars[9]
    assert(not c:towHere() and c:towHere())
    R.tick(c)
    core_vehicles.attachedCouplers={}
    R.tick(c)
    c.clock=c.clock+.1
    R.tick(c)
    T.check(not c.towedAt,'no payment before verification')
    c.clock=c.clock+.1
    R.tick(c)
  end
  local links={{1,2,8,7},{2,3,8,7},{3,4,8,7}}
  local before=cars[3].moves
  local function carsDummyRotation() return quatFromDir(vec3(0,1,0),vec3(0,0,1)) end
  local oldQuat=quat
  quat=carsDummyRotation
  cars[1].getClusterRotationSlow=carsDummyRotation
  -- GE still reports the old position and a high transient speed.
  cars[1].getVelocity=function() return vec3(3,0,0) end
  function c.garage:towHere(id)
    player=cars[id]
    return true,nil,{x=84,y=0,z=1,rx=0,ry=0,rz=0,rw=1}
  end
  startTow({links[1],links[3]})
  T.check(cars[3].moves==before and #c.train==2 and #c.rigOperation.rows==2,'detached pair left in place')
  core_vehicles.attachedCouplers={links[1],links[3]}
  R.tick(c)
  T.check(c.towedAt and not c.rigOperation,'connected prefix verified')
  local pintles=0
  cars[2].queueLuaCommand=function(_,cmd)
    if cmd:find('beamstate.attachCouplers') then pintles=pintles+1 end
  end
  startTow(links)
  T.eq(pintles,0,'wait for moving parent')
  core_vehicles.attachedCouplers={links[1],links[3]}
  R.tick(c)
  T.eq(pintles,1,'native pintle after lead latches')
  c.clock=c.clock+.7
  R.tick(c)
  R.tick(c)
  T.eq(pintles,2,'one guarded re-arm')
  T.eq(cars[4].g.x,84,'entire chain follows returned native pose despite settling')
  T.check(cars[3].moves==before+1 and cars[4].moves==2,'direct move reaches rear in same pass')
  core_vehicles.attachedCouplers=links
  R.tick(c)
  T.check(c.towedAt and not c.rigOperation,'full tow completes once')
  startTow(links)
  c.clock=c.clock+3
  R.tick(c)
  T.check(not c.rigOperation and not c.towedAt,'failed tow never posts')
  core_vehicles.attachedCouplers={links[1]}
  core_vehicles.vehsCouplings={[1]={},[2]={}}
  T.check(not H.edge(1,2),'duplicate event residue ignored')
  c.onFoot,player=false,cars[1]
  T.check(R.start(c,'road'),'recover after failed tow')
  R.tick(c)
  T.check(c.rigOperation.queued,'stale tuple cannot block recovery')
  local old=queued
  c.onFoot,player=true,cars[9]
  T.check(not c:towHere() and c:towHere(),'confirmed tow supersedes unfinished recovery')
  R.roadPoints(c,points,old)
  T.eq(roads,1,'late callback cannot move driver')
  R.tick(c)
  T.check(not c.rigOperation and c.towedAt,'tow after interruption')
  quat=oldQuat
  core_vehicles.vehsCouplings=nil
  T.check(cars[2].damage==88 and cars[2].resets==0 and c.load.units==99,'live damage and freight')
  core_vehicles.attachedCouplers={{2,99,8,7}}
  T.check(not R.start(c,'road'),'foreign edge excluded')
end
c=career(3)
core_vehicles.attachedCouplers={{1,2,8,7}}
local eye=cars[3]
eye.g.y,eye.g.z=-13.4,.18
for _,v in ipairs(cars) do
  function v:getVelocity() return vec3(0,0,0) end
  function v:getNodePosition(k) return vec3(0,k==8 and -3 or 3,0) end
end
local pintles=0
cars[2].queueLuaCommand=function(_,cmd) if cmd:find('beamstate.attachCouplers') then pintles=pintles+1 end end
c.train[1].out.hitched=false
R.stage(c,c.train[1].t,c.train[1].out)
c.clock=2 R.settleStage(c)
T.eq(eye.g.y,-12,'recovery closes longitudinal gap despite 0.82 m height')
T.eq(eye.g.z,.18,'no whole dolly lift')
c.clock=2.1 R.settleStage(c)
T.eq(pintles,1,'native engagement within actual pintle radius')
c=career(4)
function c.garage:exists(id) return cars[id]~=nil end
c.train[1].out.damage=123
cars[3]=nil
c:rigRemoved()
T.check(#c.train==1 and c.train[1].out.id==4 and not c.train[1].out.hitched,'selector excludes only removed dolly')
T.check(c.spareTrailers[1].stored and c.spareTrailers[1].damage==123 and c.load.units==99,'parked damage and freight retained')
c:rigRemoved(4)
T.check(#c.train==0 and #c.spareTrailers==2,'targeted removal excludes tail')
c=setup(2)
local marked=cars[2]
function marked:setDynDataFieldbyName(key,_,value) self[key]=value end
function marked:getDynDataFieldbyName(key) return self[key] end
function be:getObjectCount() return 1 end
function be:getObject() return marked end
T.check(not R.existing(c,c.trailer,1),'unmarked model never claimed')
R.remember(c)
T.eq(R.existing(c,c.trailer,1),2,'reuse marked live vehicle')
T.check(not R.existing(c,c.trailer,1),'identity consumed once')
core_vehicles.attachedCouplers={}
T.check(R.start(c,'road'),'request before timeout')
R.tick(c)
c.clock=11 R.tick(c)
T.check(not c.rigOperation and R.start(c,'road'),'missing callback releases recovery')
T.done('Rig operations')
