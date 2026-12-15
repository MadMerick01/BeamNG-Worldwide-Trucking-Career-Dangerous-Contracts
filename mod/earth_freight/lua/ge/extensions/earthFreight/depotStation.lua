-- Earth server/gasstations.py short islands. Pump local X runs along
-- the lane, roof local Y along it. Socket heading follows depot +Y.
local M={}
local base='/levels/west_coast_usa/art/shapes/buildings/s_fuel_'
function M.default(d)
  local w=d.warehouse
  local side=(d.id=='fleet' or d.id=='truckstop') and -1 or 1
  local x,y=w.x+side*(w.width/2+6),w.y
  local lane=x+side*5
  return {x=x,y=y,heading=0,refuel={x=lane,y=y,radius=7},unload={x=lane,y=y+10,radius=25},
    approach={x=lane,y=y-38},departure={x=lane,y=y+38},
    station={count=2,spacing=9,covered=true,brand='trilobite'}}
end

function M.parts(s)
  local k=s.station or {count=2,spacing=9,covered=true,brand='trilobite'}
  assert(k.brand=='apex' or k.brand=='trilobite','Unknown pump branding')
  assert(type(k.covered)=='boolean' and k.count>=1 and k.count<=4 and k.count%1==0
    and k.spacing>=8 and k.spacing<=14,'Invalid fuel island configuration')
  local parts={}
  local a=math.rad(s.heading)
  local function part(path,y,z,sx,sy,sz,angle,collision)
    table.insert(parts,{path=path,x=s.x+math.sin(a)*y,y=s.y+math.cos(a)*y,z=z,
      heading=s.heading+angle,scale=sx,depth=sy,height=sz,collision=collision})
  end
  for i=1,k.count do
    local y=(i-(k.count+1)/2)*k.spacing
    part(base..'pump_2015.dae',y,0,1,1,1,-90,true)
    part(base..'pump_2015_'..k.brand..'.dae',y,0,1,1,1,-90,false)
    if k.covered then part(base..'structure_07.dae',y-2,-0.01,1,1,5.6/4.8,-90,true) end
    for _,dy in ipairs({-3.47,3.47}) do
      part('/art/shapes/objects/bollard_yellow.dae',y+dy,-0.02,1.5,1.5,1,-90,true)
    end
  end
  local length=(k.count-1)*k.spacing+10
  if k.covered then part(base..'structure_06.dae',0,5.6,10.4/14,length/17.22,1,0,true) end
  return parts,length/2
end
return M
