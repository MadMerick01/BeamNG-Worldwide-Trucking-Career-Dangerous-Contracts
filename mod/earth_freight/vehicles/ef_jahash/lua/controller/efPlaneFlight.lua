-- Concept 05 flight test. Match the Waler's per-frame impulse convention.
local M = {type='auxiliary', defaultOrder=60}
local flight = require('earthFreightPlane/flight')
local balance = require('earthFreightPlane/balance')
local rigid = require('earthFreightHeli/flight')
local load = balance.load(390,0)
local step, nodes, keys, controls, air, lastShown
local running, park, lever, trim, flap, angle, spool, lastF, lastU, filtered
local function clamp(x,lo,hi) return math.max(lo,math.min(hi,x)) end
local function say(msg)
  if gui and gui.message then gui.message('Jahash | '..msg, 4, 'efj') end
end
local function reset()
  step,nodes,keys,air = flight.new(),{}, {}, {}
  controls={power=0,aileron=0,elevator=0,rudder=0,flap=0,feather=true}
  running,park,lever,trim,flap,angle,spool=false,true,0,0,0,0,0
  lastShown=0
  lastF,lastU,filtered=nil,nil,vec3(0,0,0)
  for _,n in pairs(v.data.nodes) do
    nodes[#nodes+1]={cid=n.cid}
  end
end

function M.command(name,value)
  if v.mpVehicleType=='R' or not keys then return end
  if name=='engine' then
    running,lever=not running,0
    say(running and 'Starting at idle. W/S power, P releases brake.' or 'Engine off')
  elseif name=='park' then
    park=not park
    say(park and 'Parking brake set' or 'Parking brake released')
  elseif name=='flaps' then
    flap=(flap+0.5)%1.5
    say('Flaps '..(40*flap)..' degrees')
  else keys[name]=tonumber(value) or 0 end
end

local function axis(key,plus,minus)
  return clamp((keys[key] or 0)+(keys[plus] or 0)-(keys[minus] or 0),-1,1)
end
local function approach(x,target,delta)
  return x+clamp(target-x,-delta,delta)
end
local function vector(a) return vec3(a.x,a.y,a.z) end
function M.updateGFX(dt)
  if v.mpVehicleType=='R' or not dt or dt<=0 or dt>0.2 then return end
  local f=obj:getDirectionVector():normalized()
  local up=obj:getDirectionVectorUp():normalized()
  local right=f:cross(up)
  local velocity=obj:getVelocity()
  if lastF then
    local omega=(lastF:cross(f)+lastU:cross(up)+lastF:cross(lastU):cross(right))*(0.5/dt)
    filtered=filtered+(omega-filtered)*math.min(1,dt*12)
  end
  lastF,lastU=f,up
  air.p,air.q,air.r=filtered:dot(f),filtered:dot(right),-filtered:dot(up)
  air.u,air.v,air.w=velocity:dot(f),velocity:dot(right),-velocity:dot(up)
  local ok,below=pcall(function() return obj:castRayStatic(obj:getPosition(),vec3(0,0,-1),40) end)
  air.agl=ok and type(below)=='number' and below>=0 and below<40 and below+1.95 or nil

  local pedal=axis('yaw','rudderR','rudderL')
  local powerChange=(keys.more or 0)-(keys.less or 0)
  if running then lever=clamp(lever+dt*powerChange*0.35,0,1) end
  spool=approach(spool,running and 1 or 0,dt/4)
  trim=clamp(trim+dt*((keys.trimUp or 0)-(keys.trimDown or 0))*0.08,-0.3,0.3)
  controls.power=approach(controls.power,500000*lever*spool,dt*220000)
  controls.feather=not running
  controls.flap=approach(controls.flap,flap,dt*0.2)
  -- Small rate dampers help with short keyboard taps.
  controls.rudder=approach(controls.rudder,clamp(pedal-0.35*air.r,-1,1),dt*2.4)
  controls.elevator=approach(controls.elevator,clamp(axis('pitch','up','down')+trim-0.45*air.q,-1,1),dt*2.4)
  controls.aileron=approach(controls.aileron,clamp(axis('roll','right','left')-0.28*air.p,-1,1),dt*3)

  local e=electrics.values
  e.efj_steer=pedal*clamp(1.2-math.abs(air.u)/18,0.15,1)
  e.brake,e.parkingbrake=keys.brake or 0,park and 1 or 0
  input.event('brake',e.brake,FILTER_DIRECT or 2)
  input.event('parkingbrake',e.parkingbrake,FILTER_DIRECT or 2)
  e.rpm=spool*(700+1300*lever)
  angle=(angle+dt*6*e.rpm)%360
  e.efj_ail,e.efj_rud=20*controls.aileron,25*controls.rudder
  e.efj_elev=controls.elevator*(controls.elevator>0 and 25 or 20)
  e.efj_prop,e.efj_power,e.efj_flap=angle,controls.power/1000,controls.flap*40
  local pct=math.floor(lever*100+0.5)
  if pct~=e.efj_lever then
    e.efj_lever=pct
    if powerChange~=0 and (math.abs(pct-lastShown)>=5 or pct==0 or pct==100) then
      lastShown=pct
      say('Power lever '..pct..'%')
    end
  end

  for _,n in ipairs(nodes) do
    n.mass,n.pos=obj:getNodeMass(n.cid),obj:getNodePosition(n.cid)
  end
  local mass,mid,inertia=rigid.massProperties(nodes)
  if not mass then return end
  local force=step(load,air,controls,dt)
  local F=f*force.x+right*force.y-up*force.z
  local T=f*force.roll+right*force.pitch-up*force.yaw
  local push,alpha=rigid.rigidPush(F,T,mass,inertia)
  local a,b,c=vector(push),vector(alpha),vector(mid)
  for _,n in ipairs(nodes) do
    obj:applyForceVector(n.cid,(a+b:cross(n.pos-c))*(n.mass*dt*2000))
  end
end
M.init=reset
M.reset=reset
return M
