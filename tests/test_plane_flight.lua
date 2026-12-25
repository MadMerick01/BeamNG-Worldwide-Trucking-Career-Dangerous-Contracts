package.path = "mod/earth_freight/lua/vehicle/?.lua;" .. package.path
local balance = require("earthFreightPlane/balance")
local flight = require("earthFreightPlane/flight")
local prop = require("earthFreightPlane/propeller")
local step = flight.new()
local sin,cos,rad = math.sin,math.cos,math.rad
local function near(x,y,tol)
  assert(math.abs(x-y)<=tol, ("%g expected %g +/- %g"):format(x,y,tol))
end
for _,case in ipairs({
  {0,0,0,0,1400}, {390,0,0,90,1880}, {390,460,0.216,90,2340},
  {390,920,0.216,90,2800}, {10,920,0.216,90,2420}
}) do
  local l = balance.load(case[1],case[2],case[3],case[4])
  assert(l.mass==case[5] and l.withinLimits and l.noseKg>0 and l.mainKg>0)
  near(l.noseKg+2*l.mainKg,l.mass,1e-6)
  print(("%d kg  CG %.2f%%  nose %.1f kg  each main %.1f kg"):format(l.mass,l.chord*100,l.noseKg,l.mainKg))
end
assert(not balance.load(390,921).withinLimits)
assert(not balance.load(390,920,1.4).withinLimits)
local function sample(l,speed,alpha,c)
  local f=step(l,{u=speed*cos(alpha),w=speed*sin(alpha)},c)
  return f.x*sin(alpha)-f.z*cos(alpha), f.x*cos(alpha)+f.z*sin(alpha), f.pitch
end

-- Trim pitch at each trial angle before measuring excess thrust.
local function trim(l,speed,alpha,c)
  local lo,hi=-1,1
  for i=1,14 do
    c.elevator=(lo+hi)/2
    local _,_,m=sample(l,speed,alpha,c)
    if m>0 then hi=c.elevator else lo=c.elevator end
  end
  return sample(l,speed,alpha,c)
end
local function excess(l,speed,c)
  local lo,hi=rad(-8),rad(15)
  for i=1,15 do
    local a=(lo+hi)/2
    local lift=trim(l,speed,a,c)
    if lift>l.mass*9.81 then hi=a else lo=a end
  end
  local lift,x,m=trim(l,speed,(lo+hi)/2,c)
  assert(math.abs(lift-l.mass*9.81)<10 and math.abs(m)<20 and math.abs(c.elevator)<0.95)
  return x
end
local targets={
  [1900]={98,88,84,247,274,12},
  [2300]={108,97,92},
  [2800]={120,107,101,238,268,6.8}
}
local function within(value,target,tolerance)
  near(value,target,target*tolerance)
end
for _,mass in ipairs({1900,2300,2800}) do
  local l=balance.load(390,mass-1880)
  for _,flap in ipairs({0,0.5,1}) do
    local best=0
    for i=0,100 do
      local lift,_,m=trim(l,30,rad(i*0.2),{flap=flap,feather=true})
      if math.abs(m)<20 then best=math.max(best,lift) end
    end
    local speed=108*math.sqrt(l.mass*9.81/best)
    within(speed,targets[mass][1+2*flap],0.03)
    print("stall",mass,flap,speed)
  end
  for _,power in ipairs({375000,500000}) do
    local lo,hi=45,95
    for i=1,15 do
      local speed=(lo+hi)/2
      if excess(l,speed,{power=power})>0 then lo=speed else hi=speed end
    end
    local target=targets[mass][power==375000 and 4 or 5]
    if target then within(lo*3.6,target,0.05) end
    near(excess(l,lo,{power=power}),0,2)
    print("level",mass,power,lo*3.6)
  end
  local speed=(mass==1900 and 158 or 166)/3.6
  local climb=speed*excess(l,speed,{power=500000})/(l.mass*9.81)
  if targets[mass][6] then within(climb,targets[mass][6],0.05) end
  if mass==2800 then within(-l.mass*9.81/excess(l,150/3.6,{feather=true}),9.2,0.05) end
  print("climb",climb)
  print("glide",-l.mass*9.81/excess(l,150/3.6,{feather=true}))
end

-- Flat runway estimate. Integrate along the ground to rotation or rest.
local function runway(l,vs,flap,landing,reverse,grass)
  local target=vs/3.6*1.15
  local speed=landing and target or 0
  local distance=0
  local c={flap=flap,power=(not landing or reverse) and 500000 or 0,
    reverse=reverse,leftGround=true,rightGround=true}
  for i=1,2000 do
    local f=step(l,{u=speed,agl=2.86},c)
    local normal=math.max(0,l.mass*9.81+f.z)
    local friction=landing and 0.45*(1-l.noseKg/l.mass) or (grass and 0.08 or 0.025)
    local resistance=friction*normal
    if landing then resistance=math.min(resistance,4500) end
    local nextSpeed=math.max(0,speed+0.02*(f.x-resistance)/l.mass)
    distance=distance+0.01*(speed+nextSpeed)
    speed=nextSpeed
    if (landing and speed==0) or (not landing and speed>=target) then return distance end
  end
  error("runway integration timed out")
end
for _,m in ipairs({1900,2800}) do
  local l=balance.load(390,m-1880)
  local vs=m==1900 and 88 or 107
  local land=m==1900 and 84 or 101
  within(runway(l,vs,0.5),m==1900 and 94 or 223,0.1)
  within(runway(l,land,1,true),m==1900 and 125 or 235,0.1)
  within(runway(l,land,1,true,true),m==1900 and 63 or 136,0.1)
  if m==2800 then
    within(runway(l,vs,0.5,false,false,true),254,0.1)
    within(runway(l,120,0),307,0.1)
  end
end

local l=balance.load(390,920)
local air={u=45}
assert(step(l,air,{aileron=1}).roll>0)
assert(step(l,air,{rudder=1}).yaw>0)
assert(step(l,air,{elevator=1}).pitch>0)
local lost={}
for i=11,20 do lost[i]=true end
assert(step(l,air,{lost=lost}).roll>0)
assert(step(l,{u=45,agl=1},{}).x>step(l,air,{}).x)
local reverse={reverse=true,leftGround=true}
assert(prop(0,1.225,500000,reverse)>0)
reverse.rightGround=true
near(prop(0,1.225,500000,reverse),-6000,1e-6)
assert(prop(45,1.225,0,{feather=true})>prop(45,1.225,0,{}))

local mirrored=flight.new()
local a=step(l,{u=40,v=4,w=3,p=0.2,r=0.1},{rudder=0.2,aileron=-0.4})
local b=mirrored(l,{u=40,v=-4,w=3,p=-0.2,r=-0.1},{rudder=-0.2,aileron=0.4})
for _,field in ipairs({"x","z","pitch"}) do near(a[field],b[field],1e-7) end
for _,field in ipairs({"y","roll","yaw"}) do near(a[field],-b[field],1e-7) end

local dynamic=flight.new()
local function hold(angle)
  local state={u=40*math.cos(rad(angle)),w=40*math.sin(rad(angle))}
  local cl
  for i=1,200 do cl=dynamic(l,state,{},0.01).cl end
  return cl
end
local peak=hold(13)
assert(hold(25)<peak)
near(hold(13),peak,0.01)

math.randomseed(305)
local function signed() return 2*math.random()-1 end
for i=1,10000 do
  local state={u=100*signed(),v=100*signed(),w=100*signed(),
    p=signed(),q=signed(),r=signed()}
  local f=dynamic(l,state,{aileron=signed(),rudder=signed(),elevator=signed(),
    flap=math.random(),power=500000*math.random()},0.005)
  for _,value in pairs(f) do assert(math.abs(value)<1e8) end
  local passive=step(l,{u=state.u,v=state.v,w=state.w},{})
  assert(passive.x*state.u+passive.y*state.v+passive.z*state.w<=1e-6)
end

-- Pitch authority around the mains on a flat runway, before wheel braking.
for _,case in ipairs({{1900,88},{2800,107}}) do
  local load=balance.load(390,case[1]-1880)
  local f=step(load,{u=case[2]*1.15/3.6,agl=2.86},
    {power=500000,flap=0.5,elevator=1})
  local margin=f.pitch-load.height*f.x-(1.25-load.aft)*(load.mass*9.81+f.z)
  assert(margin>0, "insufficient nose-up moment at rotation")
  print("rotation margin",load.mass,margin)
end
