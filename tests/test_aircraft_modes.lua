local dir = arg[0]:match('^(.*)[/\\]') or '.'
local T = dofile(dir .. '/testlib.lua')
package.path = dir .. '/../mod/earth_freight/lua/vehicle/?.lua;' .. package.path
local air = require('earthFreightHeli/air')
local heli = require('earthFreightHeli/assists')
local plane = require('earthFreightPlane/assists')

-- Execute both VM messages in stand-ins. No direct access to the vehicle from GE.
for _, name in ipairs({'efPlaneFlight','efHeliFlight'}) do
  local sample,step = air.new(name)
  local queries, vehicle = 0, {}
  controller = {getController=function(id)
    assert(id==name)
    return {windSample=sample}
  end}
  function vehicle:queueLuaCommand(line) assert(loadstring(line))() end
  be = {getObjectByID=function(_,id) assert(id==27); return vehicle end}
  obj = {getID=function() return 27 end, queueGameEngineLua=function(_,line)
    queries=queries+1
    assert(loadstring(line))()
  end}
  core_environment = {getGroundWind=function() return {x=10,y=-4,z=0} end}
  local function run(assisted)
    local w
    for i=1,300 do w=step(1/60,assisted) end
    return w
  end
  local w=run(true)
  T.near(w.x,5,0.01,'half wind assisted')
  T.near(w.y,-2,0.01,'negative crosswind')
  T.check(queries<=21 and queries>=18,'bounded queries')
  core_environment.getGroundWind=function() return 10,-4,0 end
  w=run(false)
  T.near(w.x,10,1,'full wind plus bounded gusts')
  T.check(math.abs(w.z)>0 and math.abs(w.z)<0.5,'small vertical gust')
  core_environment.getGroundWind=function() return 25 end
  w=run(false)
  T.near(w.x,0,0.01,'scalar has no direction and stale wind fades')
  sample(0/0,1,0)
  sample(1,math.huge,0)
  sample(1,2,999)
  T.near(step(0.1,true).y,0,0.01,'reject invalid samples')
  core_environment.getGroundWind=function() error('unavailable') end
  T.near(run(false).x,0,0.01,'missing environment')
end

local a=plane.new()
plane.toggle(a,0)
a.realistic=true
local rates={p=0.5,q=0.5,r=-0.5}
local pitch,roll,yaw=plane.step(a,0,0,0,rates,0.02)
T.check(pitch<0 and roll<0 and yaw>0,'plane opposes angular rates')
rates.onGround=true
T.eq(plane.step(a,0.8,0,0,rates,0.02),0.8,'direct elevator on runway')
local s=heli.new()
s.mode='realistic'
s.lever=0.42
local f,r,p,l=heli.step(s,{}, {pitchRate=0.4,rollRate=-0.2,yawRate=0.3},0.8,0.02)
T.check(f>0 and r>0 and p<0,'Waler counters rotation')
T.near(l,0.42,1e-8,'manual collective stays put')

-- Moving loads onto the structure must add neither net force nor net torque.
local rigid=require('earthFreightHeli/flight')
local V=rigid.vec
local points={
  {pos=V.v(-2,0,0),mass=2,source=1}, {pos=V.v(3,0,0),mass=10,source=2},
  {pos=V.v(0,1,0),mass=5}, {pos=V.v(0,0,1),mass=7}
}
local mass,mid,I=rigid.massProperties(points)
local dv,dw=rigid.localLoads(points,mid,mass,I,{V.v(0,0,1e5),V.v(3,8,-70)},0.02)
local net,turn=V.v(0,0,0),V.v(0,0,0)
for _,point in ipairs(points) do
  local arm=V.sub(point.pos,mid)
  local kick=point.kick or V.v(0,0,0)
  local change=V.sub(kick,V.mul(V.add(dv,V.cross(dw,arm)),point.mass))
  net,turn=V.add(net,change),V.add(turn,V.cross(arm,change))
end
T.near(points[1].kick.z,0.4,1e-10,'limit direct velocity impulse')
T.near(V.len(net),0,1e-10,'no added momentum')
T.near(V.len(turn),0,1e-10,'no added angular momentum')

-- In forward flight the front rotor feeds the rear, in reverse the opposite.
local rotor = require('earthFreightHeli/rotor')
local turbine = require('earthFreightHeli/turbine')
local mixer = require('earthFreightHeli/mixer')
local ground = require('earthFreightHeli/ground')
local function tandem(speed,wind,mode)
  local state=rigid.new(rotor,mixer,heli,turbine,ground)
  state.pilot.mode,state.pilot.lever=mode,0.6
  turbine.runUp(state.engines)
  local zero=V.v(0,0,0)
  local body={vel=V.v(0,-speed,0),wind=V.v(0,wind,0),f=V.v(0,-1,0),u=V.v(0,0,1),
    mid=zero,w=zero,total=9500,I=I,hubs={front=V.v(0,-6,2), rear=V.v(0,6,3)}}
  local got
  for i=1,2 do local force, torque; force,torque,got=rigid.update(state,{},body,1/60) end
  return got
end
for _,speed in ipairs({25,-25}) do
  local downstream=speed>0 and 'rear' or 'front'
  local sim=tandem(speed,0,'off')
  local real=tandem(speed,0,'realistic')
  T.check(sim[downstream].thrust<real[downstream].thrust,'wake reduces downstream thrust')
  T.near(sim[downstream].thrust,tandem(0,speed,'off')[downstream].thrust,1e-6,'equivalent relative wind')
end

local fly=require('earthFreightPlane/flight').new()
local load=require('earthFreightPlane/balance').load(390,0)
local stalled={u=30,w=13}
local pitchBefore=fly(load,stalled,{}).pitch
T.check(fly(load,stalled,{simulation=true}).pitch<pitchBefore,'separated lift shifts aft')
T.done('Aircraft wind and modes')
