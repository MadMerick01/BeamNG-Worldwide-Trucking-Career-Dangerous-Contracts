local dir=arg[0]:match('^(.*)[/\\]') or '.'
local T=dofile(dir..'/testlib.lua')
local json=require('json')
local files={}
local ids={'micro','workshop','transport','warehouse','roadtrain','distribution','classic','industrial','fleet','logistics','truckstop'}
for _,id in ipairs(ids) do files[#files+1]=dir..'/../mod/earth_freight/gameplay/wwDepot/'..id..'.json' end
FS={findFiles=function() return files end}
function jsonReadFile(path)
  local f=assert(io.open(path))
  local s=f:read('*a')
  f:close()
  return json.decode(s)
end
local layout=require('earthFreight/depotLayout')
local F=require('fixtures')
local arrival=require('earthFreight/depotArrival')
local geo=require('earthFreight/location')
local shipping=require('earthFreight/shipping')
local a=F.adapter()
local occupied,wet,trees,loaded,nodes={},false,false,true,{}
a.depotFrame=function() return 0,0,10 end
a.depotHeading=function() return 0 end
a.depotTerrainReady=function() return loaded end
a.depotWater=function() return function() return wet end end
a.depotRoads=function() return nodes end
a.depotSurface=function() return 10,10 end
a.depotVehicles=function() return occupied end
a.depotVehicleRadius=function() return 7 end
a.depotSite=function() return {remove=function() end,inspect=function() return trees and {{solid=true}} or {} end} end
local c,io,_,garage=F.controller({adapter=a})
c.profile={progression={balance=500000}}
c.arrived,c.state=true,'READY'
c.property={latitude=47.219127094615,longitude=12.176349801134}
a.pose=geo.destination(c.property,90,50000)
c.lastSample=a:sample()
local function siteFor(id,off)
  local d=layout.design(id,4)
  local gate
  for i,g in ipairs(d.ramps) do if g.id=='south' then gate=i end end
  local spec={index=gate,width=d.ramps[gate].width,length=30,shift=0,skew=0,standard=off}
  local data={layout=id,version=4,bays=d.capacity,heading=132,height=1113.8321055312,depth=9.3614392089846,
    access={spec},toes={{0,0,0,0,0}},drivewayVersion=7}
  if id=='micro' and not off then
    -- Oberkrimml generation 230, measured approach and saved profile.
    spec.length,spec.skew=26.49102281478,0.38182827116011
    spec.mouth={23.551031471756,25.262033218807,26.331409310714,27.400785402621,28.470161494529,29.539537586436,30.952083240794}
    spec.profile={0,0,0,0,0,0,0,0,0,0,0,0.042298939255522,0}
    data.heading=131.7725695948
    data.toes={{-0.097723388671966,-0.18265380859384,-0.25453796386728,-0.3217071533204,-0.39337768554697}}
  end
  local site={latitude=47.21913282867,longitude=12.170181272163,depot=assert(layout.clean(data))}
  local y=-d.length/2-(spec.mouth and spec.mouth[4] or spec.length)-4
  nodes=off and {} or {a={pos={x=-160,y=y-160*spec.skew,z=10},radius=4,links={b={}}},
    b={pos={x=160,y=y+160*spec.skew,z=10},radius=4,links={a={}}}}
  return site
end
for i=1,6 do
  for _,off in ipairs({true,false}) do
    local site=siteFor(ids[i],off)
    local p=assert(arrival.find(c,site))
    local x,y=layout.geographicLocal(site,p)
    local d=layout.savedDesign(site.depot)
    T.check(not layout.contains(layout.rectangles(site.depot.bays,d),x,y,7),'clears occupied footprint '..ids[i])
    if off then T.check(y < -d.length/2-37,'beyond ramp') end
    T.check(p.heading>=0 and p.heading<360,'heading')
    local saved=layout.clean(site.depot)
    T.eq(saved.arrival.index,site.depot.arrival.index,'saved survey')
    T.eq(saved.height,site.depot.height,'height unchanged')
    loaded=false
    T.near(geo.distance(p,arrival.find(c,site)),0,0.01,'remote reuses survey')
    loaded=true
  end
end
local site=siteFor('micro')
local engine=require('earthFreight/earthAdapter').new({})
vec3=function(x,y,z) return {x=x,y=y,z=z} end
castRayStatic=function(_,_,length) return length end
T.check(engine:depotArrivalClear(0,0,10,7),'clear side rays')
castRayStatic=function(o,d,length) return d.y==1 and o.x==2 and 3 or length end
T.check(not engine:depotArrivalClear(0,0,10,7),'thin fence between ground samples')
castRayStatic=nil
c.depotSite=site
local first=assert(arrival.find(c,site))
local x,y=layout.geographicLocal(site,first)
occupied={{x=x,y=y,id=98}}
local alternate=assert(arrival.find(c,site))
T.check(geo.distance(first,alternate)>14,'alternate free of parked truck')
occupied={}
wet=true
T.check(not arrival.find(c,site),'water rejected')
wet=false
trees=true
T.check(not arrival.find(c,site),'scenery rejected')
trees=false
a.depotSurface=function() return 10,14 end
T.check(not c:bookShipping('home') and c.profile.progression.balance==500000,'obstruction rejected before payment')
a.depotSurface=function() return 10,10 end
c.load={good='parts'}
T.check(not c:bookShipping('home'),'cargo restriction')
c.load=nil
local far=c.lastSample
c.lastSample=geo.destination(c.property,270,5100)
c.lastSample.valid=true
T.check(c:bookShipping('home') and not c:atBooking(c.lastSample),'offset cannot spend booking before departure')
T.check(c:cancelShipping() and c.profile.progression.balance==500000,'normal refund')
c.lastSample=far
local cost=c:relocationFee(c.lastSample,c.property,'base')
T.check(c:bookShipping('home'),'existing booking flow')
T.eq(c.booking.fee,cost,'unchanged charge')
T.eq(c:homeDestination().longitude,c.property.longitude,'original property')
T.check(layout.distanceToFootprint(site,c.booking)>7,'booking displayed outside')
loaded=false
T.check(c:teleportToBooking(),'remote request')
T.near(geo.distance(first,a.teleports[1]),0,0.01,'surveyed destination used')
T.check(not c.depot.mesh,'no depot mesh needed')
local moved
garage.depotVehicleGeometry=function() return {z=11,cz=12,halfHeight=2,speed=0} end
a.depotRestoreVehicle=function(_,p,z) moved={p=p,z=z};return true end
a.pose=a.teleports[1]
c.lastSample=a:sample()
c:landAtBooking('')
arrival.finish(c,c.lastSample)
T.check(not moved,'wait for collision')
loaded=true
occupied={{x=x,y=y,id=98}}
c.clock=c.clock+1
arrival.finish(c,c.lastSample)
T.check(moved and geo.distance(moved.p,first)>14 and moved.z>10,'arrival rechecked with incoming traffic')
T.check(not c.roadsideLanding,'one shot')
occupied={}
local old=siteFor('micro')
loaded=false
T.check(layout.distanceToFootprint(old,arrival.find(c,old))>7,'legacy remote staging outside construction')
loaded=true
local relocated=geo.destination(site,45,300)
relocated.depot=siteFor('workshop',true).depot
c.depotSite=relocated
T.check(geo.distance(first,arrival.target(c))>150,'redevelopment and relocation use current geometry')
c.depotSite=nil
a.pose=geo.destination(c.property,90,50000)
c.lastSample=a:sample()
T.check(c:bookShipping('home') and c:teleportToBooking(),'ordinary base')
T.eq(a.teleports[2].longitude,c.property.longitude,'original base destination')
T.done('Roadside arrival')
