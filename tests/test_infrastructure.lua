local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local L = require('earthFreight/depotLayout')
local G = require('earthFreight/location')
local I = require('earthFreight/infrastructure')
local F = require('earthFreight/corporationFuel')
local gate = require('earthFreight/depotObjects')
local d = L.design('classic',3)
local circle={latitude=-27,longitude=179.999,radiusKm=800}
local p=G.destination(circle,0,800000-135)
T.check(I.validate(circle,p,45,20,d)~=nil,'rotated protrusion')
T.eq(I.validate(circle,p,90,20,d),nil,'rotation within circle')
local _,toes=L.grade(20,function() return 12,12 end,d)
local old={latitude=-27,longitude=179.999,depot={heading=0,version=3,layout='classic',height=12.2,bays=20,toes=toes}}
local migrated=I.clean({property=old})
T.check(migrated.site.depot and old.depot and migrated.site~=old,'legacy property is read without mutation')
T.check(I.validate(circle,circle,75,20,d,old)~=nil,'overlap')
local stock=F.new()
local load={good='fuel',product='diesel',units=6000,trailerUnits=6000,kg=6000*require('earthFreight/goods').get('fuel').kg,rig='abc'}
T.check(F.transfer(stock,0,'buy',load),'60k road train')
T.check(not F.transfer(stock,0,'buy',load),'no replay')
T.check(not F.transfer(stock,1,'unload','xyz'),'wrong rig')
T.check(F.transfer(stock,1,'unload','abc'),'delivery')
T.eq(stock.diesel,60000000,'exact stock')
T.check(not F.transfer(stock,1,'unload','abc'),'no duplicate unloading')
stock.gasoline=140000000
T.check(not F.transfer(stock,2,'buy',load),'combined capacity')
T.check(not F.transfer(stock,2,'dispense',{product='diesel',ml=60000001}),'no negative')
T.check(F.transfer(stock,2,'dispense',{product='diesel',ml=250}),'partial dispensing')
local g={offset=0,r={gate={travel=13}}}
gate.step(g,0,0.2,false,false,false)
T.eq(g.offset,0,'outsider')
gate.step(g,1,0.2,true,false,false)
T.check(g.offset>0,'member approach')
gate.step(g,6,0.1,false,false,true)
T.check(g.offset>0.4,'trailer in opening')
gate.step(g,11,0.2,false,false,false)
T.check(g.offset<0.4,'close after dwell')
gate.step(g,12,0.2,false,true,false)
T.check(g.offset>0.4,'safe egress')
-- In-memory authority fixture with session identity supplied separately from the request.
local A=require('infrastructureAuthority')
local user,rev,receipts,owner='member',0,{},nil
local service={}
function service:submit(q,reply)
  if user~='member' or q.baseId~='yard' then return reply(nil,'forbidden') end
  if receipts[q.requestId] then return reply(receipts[q.requestId]) end
  if q.revision~=rev then return reply(nil,'conflict') end
  if q.action=='reserveVehicle' then
    if owner then return reply(nil,'busy') end
    owner=user
  elseif q.action=='returnVehicle' and user==owner then owner=nil
  else return reply(nil,'unsupported') end
  rev=rev+1
  receipts[q.requestId]=rev
  return reply(rev)
end
local q={baseId='yard',requestId='a',revision=0,action='reserveVehicle'}
local function result(value,err) return value or err end
T.eq(A.request(nil,q,result),'offline','no fallback')
T.eq(A.request(service,q,result),1,'lease')
T.eq(A.request(service,q,result),1,'replayed receipt')
user='former'
T.eq(A.request(service,q,result),'forbidden','revocation')
user='member'
q.requestId='b'
T.eq(A.request(service,q,result),'conflict','stale version')
q.revision=1
T.eq(A.request(service,q,result),'busy','exclusive reservation')
q.action='returnVehicle'
T.eq(A.request(service,q,result),2,'release')
-- Issue 391: a depot counts in wealth like a base, at what its layout and fuel station cost.
do
  local cfg=require('earthFreight/infrastructureConfig')
  local site={latitude=-27,longitude=179.999,depot=old.depot}
  local price=L.price(L.savedDesign(old.depot)) or 0
  local record=I.clean({infrastructure={version=1,parent='home/x',site=site,worth=999999999}})
  T.eq(record.worth,price,'a depot is worth its layout price, never what the save says')
  local fuelled=I.clean({infrastructure={version=1,parent='home/x',site=site,stock=F.new(true)}})
  if fuelled then T.eq(fuelled.worth,price+cfg.fuelPrice,'and the fuel station on top') end
  T.eq(I.worth(nil),0,'no depot is worth nothing')
  local ctl=require('earthFreight/depotController')
  local frame=L.frame(0,0,0,0)
  local bounds={{-10,-10,10,10}}
  local c={garage={depotVehicleGeometry=function(_,id)
    if id==1 then return {cx=0,cy=14,heading=0,halfWidth=1.5,halfLength=8} end
    if id==2 then return {cx=0,cy=25,heading=90,halfWidth=1.5,halfLength=8} end
  end},adapter={depotVehicleRadius=function() return 30 end}}
  T.check(ctl.onFoundation(c,frame,bounds,{id=1,x=0,y=14}),'a trailer reaching onto the slab is on it')
  T.check(not ctl.onFoundation(c,frame,bounds,{id=2,x=0,y=25}),'a truck parked just outside is not, whatever its radius')
  T.check(ctl.onFoundation(c,frame,bounds,{id=3,x=0,y=25}),'without its measurements, the old circle still decides')
end
T.done('Infrastructure')
