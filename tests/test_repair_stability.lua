local T=dofile((arg[0]:match('^(.*)[/\\]') or '.')..'/testlib.lua')
local F=require('fixtures')
local R=require('earthFreight/rigSurvey')
local pricing=require('earthFreight/pricing')
local c,io,adapter,g
local links,objects={},{}
local resets=0
local function vehicle(id,model)
  local v={}
  objects[id]=v
  function v:getID() return id end
  function v:getJBeamFilename() return model end
  function v:getPosition() return {x=0,y=0,z=0} end
  function v:getDirectionVector() return {x=0,y=1} end
  function v:getDirectionVectorUp() return {z=1} end
  function v:getVelocity() return {length=function() return 0 end,z=0} end
  function v:queueLuaCommand(cmd)
    if cmd=='recovery.recoverInPlace()' or cmd:find('RESET_PHYSICS') then resets=resets+1 return end
    R.read(c.survey,c.survey.serial,id,{parts=self.report})
  end
end
function getPlayerVehicle() return objects[1] end
function getObjectByID(id) return objects[id] end
core_trailerRespawn={getTrailerData=function() return links end}
core_vehicles={generateAttachedVehiclesTree=function() return {} end}
core_vehicle_partmgmt={compileVehicleCollection=function() return c.trailerOut and c.trailerOut.hitched and {{},{}} or {{}} end}
local function survey(n)
  for i=1,n do c.clock=c.clock+.5 c:policyTick() end
end
local collection=core_vehicle_partmgmt
local function start()
  -- The connected repair fixture replaces the collection API for its own rig.
  core_vehicle_partmgmt=collection
  core_vehicles.attachedCouplers={}
  links,objects={},{}
  c,io,adapter,g=F.controller()
  io.compact=true
  vehicle(1,g.model)
  function g:holdDepotTruck(id,on) self.held=on return true end
  F.advance(c,4)
  c.profile.progression.balance=1700000
  c.profile.progression.licence={class='HR',km=1260}
end
local function trailer(hitched)
  vehicle(2,'dryvan')
  g.trailers[2]={damage=0}
  c.trailer={assetId='test-van',model='dryvan',name='Dry Van',config='vehicles/dryvan/boxes.pc',paid=43000,maxKg=9600}
  c.trailerOut={id=2,hitched=hitched,damage=0}
  if hitched then links[1]={trailerId=2} end
end
local function job()
  for _,p in ipairs(require('earthFreight/places').list) do
    if p.name=='St Clair' then return F.offer(c,p,'food') end
  end
end
start()
g.damage=6000
F.legacyBills(c,g)
survey(4)
local key=R.key(c)
local bill=c:policyState().damage[key]
assert(bill and not g.held and c:partsNeedRepair())
local offer=job()
T.check(c:takeJob(offer),'damaged truck may accept ordinary freight')
local commercial=c:policyState().job
assert(commercial and c:policyAction('quote'))
T.eq(c.survey.quote.job,commercial.id,'existing damage joins freight')
T.eq(c.survey.quote.charge,math.min(bill.cost,math.floor(commercial.gross/2)),'existing damage receives ceiling')
start()
g.damage=30000
F.legacyBills(c,g)
survey(4)
key=R.key(c)
local p=c.profile.progression
local a=c:policyState().damage[key]
local raw=pricing.repairCost(g.damage,c:carValueOf(1))
T.eq(a.cost,raw,'outside assessment')
a.class,a.cost=6,math.floor(raw*.5+.5)
survey(1)
T.eq(a.cost,raw,'2.1.0 stored discount normalized once')
c.property={latitude=c.lastSample.latitude,longitude=c.lastSample.longitude}
T.eq(c:policyView().current.cost,math.floor(raw*.5+.5),'existing base eligibility')
c.property=nil
T.eq(c:policyView().current.cost,raw,'leaving base restores price')
p.licence.class='L'
assert(c:policyAction('quote'))
T.eq(c.survey.quote.charge,500,'held learner')
p.licence.class='MC'
T.check(not c:policyAction('claim'),'promotion invalidates quote')
T.eq(c:policyView().current.charge,math.min(raw,50000),'held MC')
p.licence.class='C'
T.eq(c:policyView().current.charge,math.min(raw,1000),'downgrade reprices')
trailer(false)
survey(5)
T.check(not g.held,'purchase alone cannot freeze damaged truck')
T.eq(c:policyView().current.charge,math.min(raw,1000),'disconnected same excess')
g.damage=0
survey(4)
T.check(not g.held and not c:policyView().restriction,'restored bill does not hold truck')
T.check(not c:takeJob(job()),'restoration still blocks freight')
T.check(c:manualSave() and c.store.current.trailer.savedOpen,'ordinary save retains loose active trailer')
links[1]={trailerId=999}
assert(c:policyAction('quote'))
T.check(not c:policyAction('full'),'unrelated registry mismatch blocks settlement')
links[1]={trailerId=2} -- registered but physically disconnected
local save=c.store.save
c.store.save=function() return nil,'write_failure' end
assert(c:policyAction('quote'))
T.check(not c:policyAction('full') and not c.survey.quote and not c.survey.pending,'failed write clears submission')
c.store.save=save
assert(c:policyAction('quote') and c:policyAction('full'))
T.check(not c.store.current.trailer.stored and c.store.current.trailer.savedOpen and not c.trailer.stored,'checkpoint keeps loose active trailer')
T.eq(c.store.current.trailer.assetId,'test-van','loose ownership')
survey(8)
T.eq(c.profile.progression.balance,1700000-raw,'detached truck settlement')
T.check(not g.held and resets==0 and #c:policyState().history==1 and c:manualSave(),'no second reset and open hitch save allowed')
start()
trailer(true)
g.damage,g.trailers[2].damage=8000,1200
F.legacyBills(c,g)
survey(6)
local total=pricing.repairCost(g.damage,c:carValueOf(1))+pricing.repairCost(1200,c.trailer.paid)
c.profile.progression.licence.class='L'
c:policyState().score=1
assert(c:policyAction('quote'))
T.eq(c.survey.quote.cost,total,'two unit sum')
T.eq(c.survey.quote.charge,500,'rig independent excess')
require('rig_fixture')(c,objects,links)
T.check(c:policyAction('claim'),'connected approval')
T.eq(resets,1,'one head reset')
assert(c.survey.pending)
c.survey.pending.reset=true
g.damage=0
links[1]=nil
c.trailerOut.hitched=false
survey(3)
T.eq(#c:policyState().history,0,'no charge with missing member')
vehicle(3,'dryvan')
g.trailers[3]={damage=0}
c.trailerOut.id,c.trailerOut.hitched=3,true
links[1]={trailerId=3}
objects[2]=nil
require('rig_fixture')(c,objects,links)
survey(10)
T.eq(#c:policyState().history,1,'new runtime ID same registered asset verified once')
T.eq(c.profile.progression.balance,1699500,'one payment')
T.eq(c.profile.progression.licence.class,'L','Learner retained')
T.eq(c:policyState().score,0,'final claim')
T.check(not c:policyAction('claim') and not next(c:policyState().damage),'no duplicate')
g.damage=6200
F.legacyBills(c,g)
survey(6)
assert(c:policyAction('quote'))
local privateCost=c.survey.quote.cost
T.check(c.survey.quote.charge==privateCost and not c:policyAction('claim'),'exhausted claim rejected')
assert(c:policyAction('quote') and c:policyAction('full'))
c.survey.pending.reset=true
g.damage=0
survey(10)
T.eq(c.profile.progression.balance,1699500-privateCost,'private settlement at zero')
T.eq(c:policyState().score,0,'private leaves points intact')
-- The native registry may reverse a link after the head reset.
start()
trailer(true)
require('rig_fixture')(c,objects,links)
g.damage,g.trailers[2].damage=6200,1000
F.legacyBills(c,g)
survey(6)
assert(c:policyAction('quote'))
local invoice=c.survey.quote.cost
local balance=c.profile.progression.balance
assert(c:policyAction('full'))
c.survey.pending.reset=true
g.damage,g.trailers[2].damage=0,0
links[1],links[2]=nil,{trailerId=1}
core_vehicles.attachedCouplers={}
c.trailerOut.hitched=false
survey(8)
T.eq(c.profile.progression.balance,balance-invoice,'open hitch does not forgive physical work')
T.check(not c.survey.pending and #c:policyState().history==1 and not next(c:policyState().damage),'receipt despite reverse registration')
T.check(not c:policyAction('full'),'retry cannot charge twice')
-- Leaving the driver seat after a confirmed reset releases input and accounts for the work.
start()
g.damage=1500
F.legacyBills(c,g)
survey(6)
assert(c:policyAction('quote') and c:policyAction('full'))
c.survey.pending.reset=true
g.damage,c.onFoot=0,true
survey(1)
T.check(not c.survey.pending and #c:policyState().history==1,'interrupted work retained')
-- A blocked cargo box change becomes possible after a clean connected repair.
start()
trailer(true)
require('rig_fixture')(c,objects,links)
g.damage=455
F.legacyBills(c,g)
survey(6)
local boxes=0
core_vehicle_partmgmt.setPartsTreeConfig=function() boxes=boxes+1 end
c:guardParts(true)
core_vehicle_partmgmt.setPartsTreeConfig({cargo=true},true)
T.eq(boxes,0,'cargo change waits for verified repair')
assert(c:policyAction('quote') and c:policyAction('full'))
g.damage=0
c.survey.pending.reset=true
survey(10)
T.eq(boxes,1,'resume cargo box installation once')
T.check(not next(c:policyState().damage) and #c:policyState().history==1,'no reassessment')
c:guardParts(false)
-- Reload the saved train with a loose lead and two queued units.
for _,action in ipairs({'claim','full'}) do
  start()
  trailer(true)
  assert(c:takeJob(job()))
  c.load.trailerUnits=action=='claim' and 1 or nil
  c.trainComing={}
  for i=1,2 do
    local t=F.copy(c.trailer)
    t.assetId='queued-'..i
    c.trainComing[i]=t
  end
  g.damage=30000
  F.legacyBills(c,g)
  survey(4)
  assert(c:manualSave())
  local saved=c.store.current
  local id=saved.progression.policy.job.id
  local cash=saved.progression.balance
  local due=saved.progression.policy.damage[R.key(c)].cost
  g.damage=0
  c:reload()
  F.advance(c,4)
  links={}
  c.trailerOut={id=2,hitched=false,damage=0}
  survey(5)
  c:watchTrain()
  T.eq(#c.trainComing,2,'manual hitch pauses train')
  T.check(not g.held and c:manualSave() and #c.store.current.train==2 and c.store.current.trailer.savedOpen,'free to drive and save pending train')
  T.eq(c:policyState().job.id,id,'contract retained')
  T.eq(c:policyView().current.cost,due,'one assessment')
  T.eq(c.profile.progression.balance,cash,'no automatic charge')
  T.eq(c:policyView().problem,nil,'idle queue allows repair')
  for _,flag in ipairs({'pendingCar','pendingTrailer','pendingParts','pendingTrailerParts','booking','stranded','insideDepotRigHold','trailerReturning'}) do
    c[flag]={}
    survey(1)
    T.check(c:policyView().problem,flag)
    c[flag]=nil
  end
  c.trailerOut.hitched=true
  links[1]={trailerId=2}
  survey(5)
  T.check(c:policyView().problem,'active assembly blocked')
  c.trailerOut.hitched=false
  links={}
  survey(5)
  assert(c:policyAction('quote'))
  local quote=c.survey.quote
  assert(c:policyAction(action),c.survey.message)
  assert(not c:policyAction(action))
  survey(8)
  local posted=c.store.current
  T.eq(#posted.progression.policy.history,1,'one settlement')
  T.eq(posted.load.trailerUnits or 0,action=='claim' and 1 or 0,'freight retained')
  T.eq(posted.progression.policy.job.id,id,'same contract')
  T.eq(posted.train[2].assetId,'queued-2','train retained')
  T.check(not posted.trailer.stored and not c.trailer.stored,'lead retained')
  T.eq(posted.progression.balance,cash-(action=='full' and quote.cost or 0),'cash posted only for full payment')
  T.eq(posted.progression.policy.job.cut,action=='claim' and quote.charge or 0,'claim allocated only once')
end
start()
survey(4)
assert(c:manualSave())
c:reload()
F.advance(c,4)
survey(4)
T.check(not g.held and not next(c:policyState().damage),'clean reload')
g.damage=500
F.legacyBills(c,g)
objects[1].report={valid=true,rows={}}
survey(3)
local old=c:policyCost()
g.damage=0
survey(3)
T.check(not g.held and old>0 and c:policyCost()==old,'bill survives reset')
g.damage=600
objects[1].report.rows.panel={name='Panel',value=500,integrity=0}
survey(3)
T.eq(c:policyCost(),old+500,'new damage still assessed')
function c:rigClass() return 9 end
survey(2)
T.check(g.held and c:policyView().restriction=='Licence insufficient','licence hold retained')
-- Itemised prices are saved per path and settle independently on partial resets.
start()
local function damage(name,value)
  return {name=name,id=name,value=value,integrity=0,count=1,affected=1,broken=1,score=1,observed=true}
end
local reports={valid=true,rows={}}
objects[1].report=reports
survey(4)
for i=1,100 do g.damage=i*9 survey(1) end
survey(8)
T.check(not c:policyView().current.cost and c:policyCost()==0,'raw-only coupling remains free')
reports.rows['/door']=damage('Door',650)
reports.rows['/glass']=damage('Windshield',700)
survey(6)
local k=R.key(c)
T.eq(c:policyCost(),1350,'two paths on truck')
assert(c:manualSave())
for i=1,2 do
  assert(c:manualSave())
  local save=assert(c.store:load())
  T.eq(save.progression.policy.damage[k].cost,1350,'invoice readback')
end
local stored=c.store.current.progression.policy.damage[k]
T.check(stored.lines[2] and stored.cost==1350,'persisted detail')
c.depotActiveCarId='temporary'
survey(5)
T.check(c:policyState().damage[k].cost==1350,'parking retains old invoice')
c.depotActiveCarId=k:sub(7)
survey(5)
assert(c:policyAction('quote'))
local q=c.survey.quote
T.eq(q.components[1].lines[1].cost+q.components[1].lines[2].cost,q.original,'quote matches invoice')
local cash=c.profile.progression.balance
assert(c:policyAction('full'))
c.survey.pending.reset=true
reports.rows['/door']=nil
g.damage=0
survey(42)
T.eq(c.profile.progression.balance,cash-650,'only successfully repaired door charged')
T.eq(c:policyCost(),700,'glass still due')
T.eq(#c:policyState().history,1,'one partial receipt')
assert(c:policyAction('quote') and c:policyAction('full'))
c.survey.pending.reset=true
reports.rows={}
survey(7)
T.eq(c.profile.progression.balance,cash-1350,'retry only pays for glass')
T.check(not c:policyAction('full') and not c:policyState().damage[k],'no duplicate')
local watch=assert(c.survey.fuelCheck)
local policy=require('earthFreight/policy')
local a=c.survey.samples[1]
a.status.combustion=true
c.fuel=nil
policy.checkFuel(c)
T.check(c.survey.fuelCheck and not watch.first,'missing telemetry deferred')
c.fuel={vehicleId=1,at=c.clock,litres=0,capacity=150}
a.status.electric=true
policy.checkFuel(c)
T.check(not watch.first,'hybrid excluded')
a.status.electric=nil
c.fuel.litres=2
policy.checkFuel(c)
T.check(not watch.first and c.fuel.litres==2,'remaining fuel preserved')
c.fuel.litres=0
c.clock=watch.at+4
a.at,c.fuel.at=c.clock,c.clock
policy.checkFuel(c)
T.check(watch.first and c.survey.fuelCheck,'one zero insufficient')
c.clock=c.clock+2
c.fuel.at=c.clock
policy.checkFuel(c)
T.check(not c.survey.fuelCheck and c.survey.message:find('tank is empty') and c.fuel.litres==0,'confirmed empty after repair')
start()
trailer(true)
objects[1].report={valid=true,rows={}}
objects[2].report={valid=true,rows={['/frame']=damage('Frame',205)}}
g.trailers[2].damage=3
survey(6)
T.eq(c:policyCost('tow:test-van'),205,'trailer qualifies at low raw')
objects[2].report={reason='missing'}
g.trailers[2].damage=20000
survey(6)
T.eq(c:policyCost('tow:test-van'),205,'unsupported source freezes liability')
start()
objects[1].report={reason='no mapped beams'}
g.damage=2500
survey(6)
T.eq(c:policyCost(),0,'unsupported vehicle fallback')
start()
local geometry={name='Front frame',value=12000,geometry=true,distorted=45,internal=103}
objects[1].report={valid=true,rows={frame=geometry}}
survey(6)
T.eq(c:policyCost(),12000,'geometry-only invoice')
assert(c:manualSave())
local saved=assert(c.store:load())
local invoice=saved.progression.policy.damage[R.key(c)]
T.check(invoice.cost==12000 and not invoice.lines[1].geometry and not invoice.lines[1].internal,'no survey evidence persisted')
c.profile=saved
survey(6)
T.eq(c:policyCost(),12000,'geometry reload without duplication')
assert(c:policyAction('quote') and c:policyAction('full'))
objects[1].report.rows={}
c.survey.pending.reset=true
survey(10)
T.check(c:policyCost()==0 and c.profile.progression.balance==1688000,'geometry repair settled once')
T.done('Insurance stability')
