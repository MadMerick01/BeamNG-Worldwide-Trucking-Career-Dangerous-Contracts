-- Pure schema shared with the standalone editor. All dimensions are deck-local metres.
local M = {}
local function number(x) return type(x)=='number' and math.abs(x)<10000 end
local function check(d)
  assert(((d.schema==1 and d.version==3) or (d.schema==2 and d.version==4)) and d.id:match('^[a-z]+$') and #d.id<=16 and d.id~='pump','Use a unique lowercase ID up to 16 letters')
  local micro=d.id=='micro' and d.version==4
  if micro then
    assert(d.size=='Micro' and d.capacity==2 and not d.assembly and d.warehouse,'Micro workshop')
    assert(d.fuelSocket.station.count==1 and not d.fuelSocket.station.covered,'Micro dispenser')
  end
  assert(type(d.name)=='string' and d.width>=(micro and 34 or d.capacity and 60 or 100) and d.width<=(d.capacity and 200 or 300) and d.length>=(micro and 52 or 100) and d.length<=300,'Deck dimensions')
  local function inside(o)
    assert(number(o.x) and number(o.y) and math.abs(o.x)<=d.width/2 and math.abs(o.y)<=d.length/2,'Outside deck')
    assert(number(o.heading or 0),'Heading')
  end
  for _,o in ipairs({d.warehouse,d.assembly}) do
    inside(o)
    assert(o.width>0 and o.length>0 and number(o.height),'Structure dimensions')
  end
  assert(number(d.warehouse.heading) and type(d.circulation)=='table','Workshop and circulation')
  if not micro then
    assert(number(d.assembly.heading) and #d.assembly.spawns==4,'Assembly')
    for _,s in ipairs(d.assembly.spawns) do inside(s); assert(type(s.id)=='string','Spawn ID') end
  end
  assert(#(d.objects or {})<=256 and #(d.zones or {})<=64,'Object or zone budget')
  assert(not d.preview or (d.preview:match('^[a-z]+$') and #d.preview<=16),'Invalid preview ID')
  for key,value in pairs(d.materials or {}) do
    assert(({wall=true,roof=true,concrete=true,access=true})[key] and value:match('^/[%w_ %./%-]+%.dds$') and not value:find('..',1,true),'Local DDS required')
  end
  for _,point in pairs(d.freight or {}) do inside(point) end
  if d.fuelSocket then inside(d.fuelSocket); assert(number(d.fuelSocket.heading),'Fuel heading')
    local parts,half=require('earthFreight/depotStation').parts(d.fuelSocket)
    for _,part in ipairs(parts) do inside(part) end
    local a=math.rad(d.fuelSocket.heading)
    local extent=micro and 1.5 or 5.5 -- exposed island without a canopy
    for _,dx in ipairs({-extent,extent}) do for _,dy in ipairs({-half,half}) do
      inside({x=d.fuelSocket.x+dx*math.cos(a)+dy*math.sin(a),y=d.fuelSocket.y-dx*math.sin(a)+dy*math.cos(a)})
    end end
  end
  assert(#d.parking>0 and #d.ramps==(micro and 1 or 4),'Parking or ramp count')
  for _,row in ipairs(d.parking) do inside(row); assert(number(row.dx) and number(row.dy) and type(row.id)=='string','Parking row') end
  if d.version==4 then
    if d.capacity then
      assert(micro or ({Small=5,Medium=10,Large=20})[d.size]==d.capacity,'Layout capacity')
      assert(type(d.infrastructureCost)=='number' and d.infrastructureCost>=0 and d.infrastructureCost<math.huge,'Infrastructure cost')
      assert(type(d.docks)=='table' and d.fuelSocket.station and type(d.objects)=='table','Depot details')
      assert(d.entrance.x==d.ramps[1].x and d.entrance.y==-d.length/2-50,'Entrance')
    else
      assert(d.width==200 and d.length==300 and d.entrance.x==0 and d.entrance.y==-200,'Standard deck and south entrance required')
    end
    for _,k in ipairs({'refuel','unload','approach','departure'}) do inside(d.fuelSocket[k]) end
    assert(d.fuelSocket.refuel.radius>0 and d.fuelSocket.refuel.radius<=10 and d.fuelSocket.unload.radius>0 and d.fuelSocket.unload.radius<=25,'Fuel interaction radius')
  end
  for i,r in ipairs(d.ramps) do
    inside(r)
    assert(r.heading%90==0 and r.width>=(micro and 10 or 12) and r.width<=30 and r.length>=6 and r.length<=42,'Ramp geometry')
    local edge=({north={0,d.length/2},south={180,-d.length/2},east={90,d.width/2},west={270,-d.width/2}})[r.id]
    local vertical=r.heading%180==0
    assert(edge and r.heading%360==edge[1] and (vertical and r.y or r.x)==edge[2]
      and math.abs(vertical and r.x or r.y)+r.width/2<=(vertical and d.width or d.length)/2+2,'Ramp must meet slab edge')
    if d.version==4 then
      local pos=({{0,-150},{0,150},{-100,134},{100,134}})[i]
      assert(r.id==({'south','north','west','east'})[i] and r.width==(micro and 10 or ({Small=16,Medium=20,Large=24})[d.size] or 24) and r.length==42,'Ramp order and dimensions')
      if not d.capacity then assert(r.x==pos[1] and r.y==pos[2],'Standard ramp position required') end
      local axis=vertical and (r.id=='south' and -r.x or r.x) or (r.id=='east' and -r.y or r.y)
      local g=r.gate
      local span=micro and r.width+2 or 26
      assert(g and g.travel>=span and axis*g.direction<=0 and axis*g.direction+g.travel+span/2<=(vertical and d.width/2 or d.length/2),'Gate must retract along the longer fence')
    end
    if r.gate then assert(math.abs(r.gate.direction)==1 and r.gate.travel>=r.width/2 and r.gate.travel<=40 and r.gate.approach>=5 and r.gate.approach<=120 and (not r.gate.speed or r.gate.speed>0 and r.gate.speed<=10),'Gate travel') end
  end
  for _,o in ipairs(d.objects or {}) do
    inside(o)
    assert(o.path:match('^/[%w_ %./%-]+%.[dD][aA][eE]$') and not o.path:find('..',1,true),'Local DAE required')
    if d.capacity and o.collision then
      assert(number(o.cx) and number(o.cy) and o.width>0 and o.length>0 and o.previewHeight>0,'Prop bounds')
    end
    assert(number(o.z) and o.scale>0 and o.scale<=20,'Object scale or elevation')
  end
  for _,z in ipairs(d.zones or {}) do inside(z); assert(z.width>0 and z.length>0,'Zone size') end
end
function M.validate(d)
  local ok,why=pcall(check,d)
  if not ok then return false,tostring(why) end
  return true
end
return M
