-- Exercise the real adapter and policy together. Only engine services and storage are fakes.
local T=dofile((arg[0]:match('^(.*)[/\\]') or '.')..'/testlib.lua')
local F=require('fixtures')
local C=require('earthFreight/policyConfig')
local Adapter=require('earthFreight/earthAdapter')
T.check(C.enabled,'single-player insurance enabled by default')
local core=require('earthFreight/core')
for _,name in ipairs({'developer','policyDiagnostics','damageParts','damageCalibration','damageSnapshot','damageMark','rigVerbose','rigStatus','rigLastOperation'}) do
  T.eq(core[name],nil,'no development command '..name)
end
local state,earth={},nil
local truck={}
function truck:getID() return 1 end
function truck:getPath() return '/vehicles/pickup/' end
function truck:getJBeamFilename() return 'pickup' end
function truck:getPosition() return {x=10,y=20,z=30} end
function truck:getDirectionVectorUp() return {z=1} end
function truck:getVelocity() return {length=function() return 0 end,z=0} end
function truck:queueLuaCommand(cmd) assert(loadstring(cmd)) end
function getObjectByID(id) if id==1 then return truck end end
function getPlayerVehicle() return truck end
local adapter=Adapter.new({
  core=function() return {_state=function() return state end} end,
  api=function() return earth end,vehicle=getPlayerVehicle
})
T.check(not adapter:sample().valid,'Earth still starting')
local ready=false
earth={pose=function() return {lat=F.PENRITH.latitude,lon=F.PENRITH.longitude} end,
  ready=function() return ready end,collisionReady=function(x,y,r) return x==10 and y==20 and r==10 end}
T.eq(adapter:placement(),'loading','real readiness helper')
ready=true
T.eq(adapter:placement(),'ready','API available after construction')
state.pending={purpose='teleport'}
T.eq(adapter:placement(),'pending','pending placement')
state.pending=nil
T.check(adapter:colliders(1),'collision API resolves the same local helper')
T.check(not adapter:colliders(2),'vehicle absent')
local function run(c)
  for i=1,18 do c:mount(true) c:tick(.5) end
  T.check(c.state=='READY' and c.arrived and not c.error,'career reaches ready')
  T.check(c.ui.lastFull>=7,'HUD keeps publishing past watchdog')
end
local c,io=F.controller({adapter=adapter})
run(c)
T.check(c:policyActive() and c:view().policy.maximum==50,'policy running')
local before=F.copy(c.profile.progression)
for _,name in ipairs({'apply','advance','clean','score','clear','settle','damage'}) do
  T.check(not c:policyAction(name),'unsupported action rejected '..name)
end
T.check(require('earthFreight/persistence').equal(before,c.profile.progression),'no privileged mutations')
c.mp={}
T.check(not c:policyActive() and not c:policyAction('claim') and not c:policyView(),'server session excludes local claims')
c.mp=nil
c:policyMove('Earth teleport',true)
run(c)
T.check(not c.survey.warp and not c.policyFault,'no extra teleport protection')
T.check(c:manualSave(true),'disposable save')
local resumed=F.controller({adapter=adapter,io=io})
run(resumed)
T.check(resumed:policyActive() and resumed:view().policy,'resumed with insurance')
local policy=require('earthFreight/policy')
local function inject(object,key)
  local original=object[key]
  object[key]=function() error('injected '..key) end
  local broken,_,_,_,_,_,logs=F.controller({adapter=adapter})
  run(broken)
  object[key]=original
  T.check(broken.policyFault and not broken:policyActive(),'isolated '..key)
  T.check(not broken:manualSave(true) and not broken:canResetFinance(),'protect finances '..key)
  T.check(broken.policyFault:find('Saving paused',1,true),'player warned '..key)
  for _,message in ipairs(logs) do
    T.check(not message:find('injected '..key,1,true),'no private error details '..key)
  end
end
inject(policy,'attach')
inject(C,'configure')

inject(require('earthFreight/repairAssessment'),'observe')
local lookup=getObjectByID
getObjectByID=nil
local healthy=F.controller({adapter=adapter})
run(healthy)
T.check(not healthy.policyFault and healthy.survey.problem=='Waiting for vehicle services.','services pending')
getObjectByID=lookup
run(healthy)
T.check(healthy.survey.polled and healthy:policyActive() and not healthy.policyFault,'subsequent clean controller')
-- A missing input service must leave HUD recovery available without retrying every tick.
local survey=require('earthFreight/rigSurvey')
local r,attempts,blocked={},0,nil
core_input_actionFilter={setGroup=function() end,addAction=function(_,_,on) blocked=on end}
core_input_bindings={bindings={}}
ActionMap=function() attempts=attempts+1 error('unavailable') end
T.eq(survey.filter(r,true),false,'report unavailable shortcuts once')
T.check(blocked and not r.inputMap and not r.inputError,'no partial map or private error in state')
T.eq(survey.filter(r,true),nil,'no repeated warning')
T.eq(attempts,1,'no retry until bindings change')
survey.filter(r,false)
T.eq(blocked,false,'release controls on exit')
T.done('Insurance startup')
