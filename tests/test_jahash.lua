-- Load the real vehicle adapter with a fixed BeamNG pose and the actual truss.
local dir=arg[0]:match('^(.*)[/\\]') or '.'
local root=dir..'/../mod/earth_freight/'
package.path=dir..'/?.lua;'..root..'lua/vehicle/?.lua;'..package.path
local json=require('json')
local V=require('earthFreightHeli/flight').vec
local path=root..'vehicles/ef_jahash/'
local function read(name)
  local file=assert(io.open(path..name,'rb'))
  local data=file:read('*a')
  file:close()
  return data
end
local function data(name) return json.decode(read(name)) end
local part=data('ef_jahash.jbeam').ef_jahash
local dae=read('ef_jahash.dae')
local materials=data('main.materials.json')
for name in dae:gmatch('<material id="[^"]*" name="([^"]*)"') do assert(materials[name],name) end
for _,rows in ipairs({part.flexbodies,part.props}) do
  for i=2,#rows do
    local name=rows[i][rows==part.props and 2 or 1]
    assert(dae:find('<node id="'..name..'"',1,true),name)
  end
end
  local mt = {}
  mt.__index = mt
  function vec3(x, y, z) return setmetatable({ x = x, y = y, z = z }, mt) end
  mt.__add = function(a, b) return vec3(a.x + b.x, a.y + b.y, a.z + b.z) end
  mt.__sub = function(a, b) return vec3(a.x - b.x, a.y - b.y, a.z - b.z) end
  mt.__mul = function(a, k) return vec3(a.x * k, a.y * k, a.z * k) end
  function mt:cross(b) local c = V.cross(self, b); return vec3(c.x, c.y, c.z) end
  function mt:length() return math.sqrt(self.x ^ 2 + self.y ^ 2 + self.z ^ 2) end
  function mt:normalized() local c = V.unit(self); return vec3(c.x, c.y, c.z) end
mt.dot=V.dot
v={data={nodes={}}}
local nodes=v.data.nodes
local mass,moment,names=0,0,{}
local function add(name,x,y,z,kg)
  local id=#nodes+1
  assert(not names[name] and kg>0)
  names[name]=id
  nodes[id]={cid=id,name=name,pos=vec3(x,y,z),mass=kg}
  mass,moment=mass+kg,moment+kg*y
end
for i=3,#part.nodes do
  local n=part.nodes[i]
  add(n[1],n[2],n[3],n[4],n[5].nodeWeight)
end
for i=2,#part.pressureWheels,2 do
  local spec,w=part.pressureWheels[i],part.pressureWheels[i+1]
  local p=(nodes[names[w[4]]].pos+nodes[names[w[5]]].pos)*0.5
  assert(names[w[7]] and math.abs(p.z-spec.radius)<1e-6)
  add(w[1],p.x,p.y,p.z,2*spec.numRays*(spec.nodeWeight+spec.hubNodeWeight))
end
assert(math.abs(mass-1880)<0.01 and math.abs(moment+30.14)<0.01)
for _,rows in ipairs({part.beams,part.hydros}) do
  for i=2,#rows do
    local a,b=rows[i][1],rows[i][2]
    if a then assert(names[a] and names[b] and a~=b) end
  end
end
local push,vel
obj={
  getPosition=function() return vec3(0,0,1) end,
  getVelocity=function() return vel end,
  getDirectionVector=function() return vec3(0,-1,0) end,
  getDirectionVectorUp=function() return vec3(0,0,1) end,
  getNodePosition=function(_,id) return nodes[id].pos end,
  getNodeMass=function(_,id) return nodes[id].mass end,
  castRayStatic=function() return 1 end,
  applyForceVector=function(_,id,f) push=push+f end
}
input={event=function() end}
electrics={values={}}
local e=electrics.values
local c=dofile(path..'lua/controller/efPlaneFlight.lua')
controller={getController=function(name) assert(name=='efPlaneFlight') return c end}
local actions=data('input_actions_ef_jahash.json')
for _,file in ipairs({'keyboard','xidevice'}) do
  for _,b in ipairs(data('inputmaps/'..file..'.json').bindings) do assert(actions[b.action]) end
end
local function key(name,value)
  local a=actions['efj_'..name]
  VALUE=value
  assert(loadstring(a.onDown or a.onChange))()
end
local function tick()
  push=vec3(0,0,0)
  c.updateGFX(1/60)
  return push*(60/2000)
end
vel=vec3(0,0,0)
c.init()
assert(tick():length()==0 and e.parkingbrake==1)
key('engine')
key('more',1)
key('park')
key('rudderR',1)
key('brake',1)
key('flaps')
for i=1,300 do tick() end
assert(e.efj_steer==1 and e.brake==1 and e.parkingbrake==0)
assert(e.efj_power==500 and e.efj_flap==20 and e.rpm==2000)
assert(tick().y < -10000)
key('right',1)
key('up',1)
for i=1,40 do tick() end
assert(e.efj_elev==25 and e.efj_ail==20 and e.efj_rud==25)
key('right',0)
key('up',0)
for i=1,40 do tick() end
vel=vec3(0,-40,-4)
assert(tick().z>mass*9.81)
v.mpVehicleType='R'
assert(tick():length()==0)
v.mpVehicleType=nil
c.reset()
vel=vec3(0,0,0)
assert(tick():length()==0 and e.rpm==0 and e.parkingbrake==1)
print('Jahash truss, mass, bindings, controls and node forces passed')
