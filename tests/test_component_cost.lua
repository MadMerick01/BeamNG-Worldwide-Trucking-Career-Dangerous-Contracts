local dir=arg[0]:match('^(.*)[/\\]') or '.'
local T=dofile(dir..'/testlib.lua')
package.path=dir..'/../mod/earth_freight/lua/vehicle/?.lua;'..package.path
local P=require('earthFreight/componentCost')
local R=require('earthFreight/rigSurvey')
local probe=require('earthFreight/componentProbe')
local scores={}
beamstate={getPartDamageData=function() return scores end,deformedBeams={},brokenBreakGroups={}}
v={data={flexbodies={},activeParts={},activePartsData={},beams={}}}
obj={beamIsBroken=function(_,id) return beamstate.deformedBeams[id]==1 end}
local function install(path,id,name,value,n)
  v.data.activeParts[path]=id
  v.data.activePartsData[id]={information={name=name,value=value}}
  v.data.flexbodies[path]={partPath=path}
  local first=#v.data.beams+1
  for i=first,first+n-1 do v.data.beams[i]={cid=i,partPath=path,beamStrength=1000} end
  return first
end
local cab=install('/cab','cab','Cab',39000,300)
local a=install('/cab/left/door','door','Door',1000,2)
local b=install('/cab/right/door','door','Door',1000,2)
local glass=install('/cab/glass','glass','Windshield',700,30)
local light=install('/cab/lamp','lamp','Lamp',0,1)
local engine=install('/engine','engine','Engine',2000,10)
v.data.powertrain={{name='mainEngine',partPath='/engine'}}
local function hit(id,ratio,score)
  local path=v.data.beams[id].partPath
  scores[path]={damage=score or 1}
  beamstate.deformedBeams[id]=ratio
end
local bill={cost=0}
local function assess()
  local list=P.evaluate(probe({}))
  P.merge(bill,list,150000)
  return list
end
T.eq(#assess(),0,'healthy signal table')
hit(cab,.005,.01)
assess()
T.eq(bill.cost,0,'insignificant movement')
hit(cab,.9)
hit(cab+1,1)
hit(cab+2,.01)
assess()
T.eq(bill.cost,0,'exactly 1 percent and two severe')
hit(cab+2,.9)
assess()
T.eq(bill.cost,39000,'three severe even at one percent')
hit(cab+2,.01)
hit(cab+3,.01)
T.eq(assess()[1].cost,39000,'over 1 percent with only two severe')
hit(a,.01)
assess()
T.eq(bill.cost,40000,'child independent of cab')
hit(a,1)
assess()
T.eq(bill.cost,40000,'repeated scrape')
hit(b,1)
assess()
T.eq(bill.cost,41000,'same type second installation')
hit(light,1)
local list=assess()
T.eq(bill.cost,41700,'zero value uses 700')
T.check(P.valid(bill.lines,bill.cost),'item sum')
local low={cost=0}
P.merge(low,list,2000)
T.check(low.cost==bill.cost and P.valid(low.lines,low.cost),'purchase price independent')
local legacy={cost=9800}
P.merge(legacy,list,150000)
T.check(legacy.cost==9800 and #legacy.lines==1,'unitemised old exposure never counted twice')
local fault=probe({failure='engineLockedUp'})
T.check(fault.rows['/engine'].fault,'engine fault without beam signal')
P.merge(legacy,P.evaluate(fault),150000)
T.eq(legacy.cost,11800,'new mechanical liability after migration')
local old={cost=879,lines={{path='/cab',cost=879,name='Cab'}}}
P.merge(old,{list[1]},150000)
T.eq(old.cost,879,'2.4 line frozen')
v.data.beams[glass].breakGroup={'a','b','a'}
v.data.beams[glass].beamType=7
v.data.beams[light].breakGroup='c'
v.data.activePartsData=setmetatable({}, {__index=v.data.activePartsData})
beamstate.brokenBreakGroups={a=true,c=true}
local rows=probe({}).rows
T.eq(rows['/cab/glass'].integrity,1,'one of two groups')
T.eq(rows['/cab/glass'].count,29,'support excluded')
T.eq(rows['/cab/lamp'].lost,1,'one of one group')
beamstate.deformedBeams[light]=nil
T.eq(probe({}).rows['/cab/lamp'].integrity,0,'all groups broken')
beamstate.brokenBreakGroups.b=true
T.eq(probe({}).rows['/cab/glass'].integrity,0,'two unique groups')
wheels={wheels={[1]={name='R2LL',isTireDeflated=true}}}
v.data.wheels={[1]={partPath='/cab/lamp'}}
local tyre={cost=0}
local tyreRow=probe({}).rows['/cab/lamp']
P.merge(tyre,P.evaluate({valid=true,rows={wheel=tyreRow}}),50000)
T.check(tyreRow.fault and tyre.cost==700,'deflation and structure merge')
T.eq(P.name({txt='ui.vehicleconfig.information.name.BRAND Diesel',ctx={brand1='ui.vehicleconfig.brand.Belasco'}}),'Belasco Diesel','structured brand')
translateLanguage=function(s) if s=='ui.name' then return 'Truck' end end
T.eq(P.name({txt='ui.name'}),'Truck','translated vehicle')
T.eq(P.name('table: 0x0123','us_semi_engine_I6'),'Engine I6','identifier fallback')
T.eq(P.name({},nil,'Vehicle'),'Vehicle','empty vehicle name')
wheels=nil
local engineName='{{brand1 | translate}} 900CUI I6 Diesel Engine'
T.eq(P.name({txt=engineName,ctx={brand1='Gavril'}}),'Gavril 900CUI I6 Diesel Engine','translated context')
T.eq(P.name(engineName),'900CUI I6 Diesel Engine','missing context')
local samples={
  {'Heavy Duty Fog Light Front Bumper',650},{'Cab-over Sleeper Cab',39000},
  {engineName,11000},{'Front frame',12000},{'Middle frame',12000},
  {'Transmission',2600},{"Driver's Seat",400}
}
for i,sample in ipairs(samples) do
  local item={name=sample[1],value=sample[2],integrity=0}
  T.eq(P.evaluate({valid=true,rows={part=item}})[1].cost,sample[2],sample[1])
end
for _,id in ipairs({'seat_occupant','driver_model','paint_selection','cosmetic_metadata','config_only','us_semi_wheeldata_R_2','root'}) do
  local part={id='vehicle_'..id,value=0,integrity=0,helper=id=='root'}
  T.eq(P.evaluate({valid=true,rows={part=part}})[1].cost,0,id)
end
local wheel={id='us_semi_wheeldata_R_2',fault='Tyre R2LL',integrity=0,value=0}
T.eq(P.evaluate({valid=true,rows={wheel=wheel}})[1].cost,700,'physical fault through helper')
local corrected=P.evaluate({valid=true,rows={part={id='duramax_engine_damage_none',integrity=0}}})
T.eq(corrected[1].cost,2500,'mod correction before fallback')
T.eq(P.evaluate({valid=true,rows={setting={id='duramax_engine_damage_worn',integrity=0}}})[1].cost,0,'explicit free setting')
T.eq(P.evaluate({valid=true,rows={part={integrity=0}}})[1].cost,700,'missing value')
v.data.flexbodies['/cab']=nil
local meshes=v.data.flexbodies
v.data.flexbodies={['/cab/lamp']=meshes['/cab/lamp']}
T.check(not probe({}).rows['/cab'].integrity,'no flexbody')
v.data.beams[light].beamStrength=math.huge
v.data.beams[light].beamDeform=math.huge
v.data.beams[light].breakGroup=nil
v.data.flexbodies={['/cab/lamp']=meshes['/cab/lamp']}
T.eq(probe({}).reason,'no eligible structure','nondeformable without group unsupported')
v.data.flexbodies=meshes
v.data.flexbodies['/cab']={partPath='/cab'}
local tracker=beamstate.deformedBeams
beamstate.deformedBeams=nil
T.check(not probe({}).valid,'missing API is not a clean result')
-- Exercise the exact cross-VM survey string and envelope.
local command,reply
function getObjectByID() return obj end
function obj:queueLuaCommand(cmd) command=cmd end
function obj:getId() return 41 end
function obj:queueGameEngineLua(cmd) reply=cmd end
function serialize(status) _G.lastSurvey=status return 'lastSurvey' end
electrics={values={}}
local r={samples={}}
earthFreight_core={policyReading=function(...) R.read(r,...) end}
local units={{id=41,key='tow:dolly',model='dolly'}}
R.poll(r,units,1)
assert(loadstring(command))()
assert(loadstring(reply))()
T.check(r.samples[41].parts.reason=='no part API','unavailable source reaches GE')
beamstate.deformedBeams=tracker
R.poll(r,units,2)
assert(loadstring(command))()
assert(loadstring(reply))()
T.check(r.samples[41].parts.rows['/cab'].score==1,'vehicle probe reached GE')
local previous=r.samples[41].parts
R.poll(r,units,3)
assert(loadstring(command))()
T.eq(lastSurvey.parts.unchanged,previous.token,'unchanged reply compact')
assert(loadstring(reply))()
T.check(r.samples[41].parts==previous,'same data fresh timestamp')
R.poll(r,units,4)
obj={}
R.read(r,r.serial,41,{})
T.eq(r.samples[41].at,3,'late callback on recycled ID ignored')
-- Explicit internal spans and a foreign attachment. Same part ID, separate paths.
local C=require('earthFreight/policyConfig')
local mt={}
function vec3(a) return setmetatable({x=a.x,y=a.y,z=a.z},mt) end
function mt.__sub(a,b)
  return {length=function() return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2) end}
end
local positions={}
function obj:getNodePosition(i) return positions[i] end
beamstate={deformedBeams={},brokenBreakGroups={}}
local serial,last=0,nil
local function survey(status)
  serial=serial+1
  local result=probe(status or {},last and last.token,serial,C.geometryDeformationMetres,C.geometryMinimumAffectedBeams,C.geometryAffectedRatio)
  if not result.unchanged then last=result end
  return last
end
local function layout(count)
  local d={nodes={},beams={},activeParts={},activePartsData={},flexbodies={}}
  v.data=d
  install('/other','frame','Frame',12000,1)
  install('/frame','frame','Frame',12000,count)
  d.powertrain={{name='mainEngine',partPath='/frame'}}
  for i=0,count+1 do
    local pos={x=i==0 and 0 or 1,y=0,z=0}
    d.nodes[i]={pos=pos,partPath=i==count+1 and '/other' or '/frame',partOrigin='frame'}
    positions[i]=vec3(pos)
    if i>0 then
      d.beams[i+1]={partPath='/frame',partOrigin='frame',id1=0,id2=i,beamType=7,beamStrength=1000}
    end
  end
  return d
end
local d=layout(20)
local function distort(n,length)
  for i=1,n do positions[i].x=length end
end
local function cost(report)
  local a={cost=0}
  P.merge(a,P.evaluate(report))
  return a.cost
end
T.eq(cost(survey()),0,'stationary')
positions[21].x=10
distort(2,1.5)
survey()
T.eq(cost(survey()),0,'attachment and only two internal beams')
distort(3,1.1)
survey()
T.eq(cost(survey()),0,'exact tolerance excluded')
distort(3,1.2)
local pending=survey()
T.check(cost(pending)==0 and P.damaged(pending)['/frame'],'first reading cannot clear repair')
local confirmed=survey()
T.check(confirmed.rows['/frame'].internal==20 and cost(confirmed)==12000,'three of twenty support spans')
T.eq(cost(survey({engineFault=true})),12000,'mechanical overlap')
d.beams[2].beamType=0
d.flexbodies={frame={partPath='/frame'},other={partPath='/other'}}
beamstate.deformedBeams[2]=1
T.eq(cost(survey()),12000,'native overlap')
beamstate.deformedBeams={}
d=layout(21)
distort(3,1.3)
survey()
T.eq(cost(survey()),0,'three of twenty-one below ratio')
distort(4,1.3)
survey()
d.nodes=setmetatable({}, {__index=d.nodes})
T.eq(cost(survey()),0,'cache invalidated on new node data')
T.eq(cost(survey()),12000,'reconfirmed')
for i=0,22 do positions[i]={x=10000,y=i==0 and 500 or 501,z=-50} end
T.eq(cost(survey()),0,'rigid rotation and rebasing')
d=layout(10)
d.hydros={{beamCID=2}}
d.nodes[2].wheelID=1
d.nodes[3].partPath=nil
distort(5,2)
survey()
T.eq(cost(survey()),0,'hydraulic, generated wheel and ambiguous instance excluded')
-- Replay the two VM commands with the configured thresholds.
function obj:queueLuaCommand(cmd) command=cmd end
function obj:getId() return 41 end
function obj:queueGameEngineLua(cmd) reply=cmd end
local calls=0
function obj:getNodePosition(i) calls=calls+1 return positions[i] end
for _,example in ipairs({{103,45},{91,22},{10,5}}) do
  layout(example[1])
  distort(example[2],.75)
  for n=1,2 do
    calls=0
    R.poll(r,units,r.serial+1)
    assert(loadstring(command))()
    assert(loadstring(reply))()
    local report=r.samples[41].parts
    T.eq(cost(report),n==1 and 0 or 12000,'survey bridge '..example[1])
    T.eq(calls,example[1]+1,'shared endpoint only sampled once')
  end
end
T.done('Native component valuation')
