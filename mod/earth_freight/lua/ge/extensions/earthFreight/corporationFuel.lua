-- The single player save generation commits inventory, career balance and consignment together.
-- No paid freight record is ever created. Online actions fail closed.
local config = require('earthFreight/infrastructureConfig')
local geo = require('earthFreight/location')
local layout = require('earthFreight/depotLayout')
local retail = require('earthFreight/fuel')
local trailers = require('earthFreight/trailers')
local good = require('earthFreight/goods').get('fuel')
local M = {}
function M.new(socket) return {diesel=0,gasoline=0,revision=0,socket=socket or nil} end
local function integer(x) return geo.finite(x) and x>=0 and x%1==0 end
function M.valid(f)
  if type(f)~='table' or not integer(f.diesel) or not integer(f.gasoline) or not integer(f.revision) then return false end
  local audit=f.unconfirmed
  if audit and (type(audit)~='table' or not integer(audit.diesel) or not integer(audit.gasoline)) then return false end
  local l=f.shipment
  if l and (type(l)~='table' or l.good~='fuel' or (l.product~='diesel' and l.product~='gasoline')
      or not integer(l.units) or l.units==0 or not integer(l.trailerUnits) or l.trailerUnits>l.units
      or l.kg~=l.units*good.kg or type(l.rig)~='string') then return false end
  return f.diesel+f.gasoline+(l and l.units*good.litres*1000 or 0)<=config.capacity*1000
end

-- Compare and swap gives repeated or stale HUD commands no economic effect.
function M.transfer(f,revision,action,arg)
  if f.revision~=revision or not M.valid(f) then return false end
  if action=='buy' then
    if f.shipment then return false end
    f.shipment=arg
    if not M.valid(f) then f.shipment=nil; return false end
  elseif action=='unload' then
    local l=f.shipment
    if not l or l.rig~=arg then return false end
    f[l.product]=f[l.product]+l.units*good.litres*1000
    f.shipment=nil
  elseif action=='dispense' then
    if (arg.product~="diesel" and arg.product~="gasoline") or not integer(arg.ml) or arg.ml==0 or not f[arg.product] or arg.ml>f[arg.product] then return false end
    f[arg.product]=f[arg.product]-arg.ml
  else return false end
  f.revision=f.revision+1
  return true
end

local function rig(c)
  local ids={tostring(c.depotActiveCarId or (c.ownedParts and c.ownedParts.model))}
  if c.trailer and c.trailerOut then ids[#ids+1]=tostring(c.trailer.assetId or c.trailer.model) end
  for _,e in ipairs(c.train or {}) do ids[#ids+1]=tostring(e.t.assetId or e.t.model) end
  return table.concat(ids,'/')
end
local function point(c,role)
  if c.stock.socket and c.depotSite then
    local socket=(layout.savedDesign(c.depotSite.depot) or {}).fuelSocket
    if socket then
      local pos=socket[role or 'unload'] or socket
      return layout.geographicPoint(c.depotSite,pos.x,pos.y),c.depot and c.depot.mesh and c.depot.mesh.station and c.depot or nil,role=='refuel' and pos.radius or config.unloadRange
    end
  elseif c.pumpSite then return c.pumpSite,c.pumpRuntime end
end
function M.destination(c)
  if c.stock and not c.mp and not c.suspended then return point(c) end
end
function M.navigate(c)
  local p=M.destination(c)
  if not p then return false end
  p.name='Depot tanker unloading'
  c.depotGps=p
  return c.adapter.setDestination and c.adapter:setDestination(p,p.name)
end
local function stopped(c)
  local s=c.lastSample
  return c.state=='READY' and c.arrived and not c.stranded and not c.booking and not c.onFoot and not c.hire
    and not c.pendingCar and not c.pendingTrailer and not c.pendingParts and not c.pendingTrailerParts
    and s and s.valid and s.vehicle and c.ownedParts and s.vehicle.id==c.ownedParts.id and c.odometer:stopped()
end
local volume=require('earthFreight/measurements').volume
local function offers(c,f,v)
  local here=c.lastSample
  local hub=c:fuelHub(here)
  if not hub or c:fuelRunProblem(here,hub,c:fuelDepot(hub)) or c.pendingFreightTake then return end
  local full,_,_,tail=trailers.fits(c:space(),c:trailerSpace(),good)
  local units=math.min(full,math.floor((config.capacity*1000-f.diesel-f.gasoline)/(1000*good.litres)))
  if units<1 then return end
  v.units,v.tail=units,trailers.split(units,full,tail)
  v.quantity=volume(units*good.litres*1000)
  for _,product in ipairs({'diesel','gasoline'}) do
    local price=retail.price(retail.continent(hub.region),product,'pump')
    v[product..'Cost']=math.ceil(units*good.litres*price*(1-config.discount))
  end
end
function M.view(c)
  local f=c.stock
  if not f or c.mp or c.suspended then return end
  local p,runtime,range=point(c)
  local v={discount=config.discount*100,revision=f.revision,diesel=volume(f.diesel,true),gasoline=volume(f.gasoline,true),capacity=volume(config.capacity*1000)}
  local l=f.shipment
  if f.unconfirmed then
    v.audit='Unconfirmed transfers withheld from stock. Diesel '..volume(f.unconfirmed.diesel)..', gasoline '..volume(f.unconfirmed.gasoline)..'.'
  end
  if l then v.transit=volume(l.units*good.litres*1000)..' '..l.product end
  if c.depot and c.depot.preview or not stopped(c) then return v end
  if not l and not c.refuelPending then offers(c,f,v) end
  local d=p and runtime and runtime.verified and geo.distance(c.lastSample,p)
  if d and d<=(range or config.unloadRange) and l and not c.load and not c.refuelPending and not c:trailerDeliveryProblem() and rig(c)==l.rig then
    local total,_,_,tail=trailers.fits(c:space(),c:trailerSpace(),good)
    v.unload=tail>=l.trailerUnits and total-tail>=l.units-l.trailerUnits and c.appliedWeight~=nil
  end
  local tank=c.fuel
  local pump,_,radius=point(c,'refuel')
  if pump and runtime and runtime.verified and (geo.distance(c.lastSample,pump) or math.huge)<=(radius or retail.PUMP_METRES) and tank and tank.at and c.clock-tank.at<=retail.STALE_SECONDS
      and tank.vehicleId==c.lastSample.vehicle.id and c.fuelTank and not c.refuelPending and not tank.restore
      and (tank.fuelType=='diesel' or tank.fuelType=='gasoline') then
    local ml=math.min(f[tank.fuelType],math.floor((tank.capacity-tank.litres)*1000))
    if ml>0 then v.fill=ml end
  end
  return v
end
function M.garage(c)
  if not c.stock or c.mp or c.suspended or not c.lastSample or not c.lastSample.valid then return end
  local pump,runtime,radius=point(c,'refuel')
  if not pump or (geo.distance(c.lastSample,pump) or math.huge)>(radius or retail.PUMP_METRES) then return end
  local tank=c.fuel
  local kind=tank and tank.fuelType
  local stock=(kind=='diesel' or kind=='gasoline') and c.stock[kind]
  local problem
  if c.depot and c.depot.preview then problem='Replacing depot layout.'
  elseif not runtime or not runtime.verified then problem='Waiting for depot collision.'
  elseif not stopped(c) then problem='Stop in your owned vehicle and finish any pending operations.'
  elseif c.refuelPending then problem='Refuelling...'
  elseif not stock then problem='No compatible diesel or gasoline tank detected.'
  elseif not tank.at or c.clock-tank.at>retail.STALE_SECONDS or tank.restore or not c.fuelTank
      or tank.vehicleId~=c.lastSample.vehicle.id then problem='Waiting for the current fuel gauge.'
  elseif stock==0 then problem='Depot reserves are empty for '..kind..'. Deliver more fuel.' end
  local ml=not problem and math.min(stock,math.max(0,math.floor((tank.capacity-tank.litres)*1000))) or 0
  return {depot=true,atPump=true,station='Depot reserves',fuelType=kind,stock=stock and volume(stock),
    cost=0,pricePerLitre=0,litres=ml/1000,allowed=ml>0,full=not problem and ml==0,problem=problem,revision=c.stock.revision}
end

function M.delivery(c)
  local l=c.bulkLoad
  local dest=l and M.destination(c)
  if not dest then return end
  local v=M.view(c)
  local away=geo.distance(c.lastSample,dest)
  local _,_,radius=point(c)
  radius=radius or config.unloadRange
  local inside=away and away<=radius
  return {bulk=true,good=l.product,goodId='fuel',units=l.units,litres=l.units*good.litres,kg=l.kg,
    pay=0,drivenKm=0,from='Fuel supplier',to='Physical depot',destination=dest,distanceMetres=away,
    business={name='Tanker unloading',kind='Depot',distanceMetres=away,near=away and away<250,
      inZone=inside,radiusMetres=radius,delivery={allowed=v.unload==true,
        problem=not v.unload and inside and 'Stop with your loaded tanker connected and wait for the depot.' or nil}}}
end
-- Only the unload transaction credits stock. Abandonment releases its
-- reservation through the same job finalizer, without a purchase refund.
function M.finish(c)
  local f=c.stock
  if f and f.shipment and f.shipment==c.bulkLoad then
    f.shipment=nil
    f.revision=f.revision+1
  end
  local target=c.depotGps
  c.bulkLoad,c.depotGps,c.bulkWeightFailed=nil,nil,nil
  if target and c.adapter and c.adapter.clearJobDestination then c.adapter:clearJobDestination(target) end
end

function M.action(c,action,revision)
  local v=M.view(c)
  if not v or revision~=v.revision then return false end
  local f=c.stock
  if action=='gps' then
    return M.navigate(c)
  elseif action=='unload' and v.unload then
    if not M.transfer(f,revision,'unload',rig(c)) then return false end
    c:finishJob()
    c.tradeFeedback='Tanker unloaded into depot reserves.'
    c.homeFeedback='Tanker unloaded into your reserves.'
  elseif action=='fill' and v.fill then
    local tank=c.fuel
    local product=tank.fuelType
    if not M.transfer(f,revision,'dispense',{product=product,ml=v.fill}) then return false end
    c.refuelSerial=c.refuelSerial+1
    local pending={serial=c.refuelSerial,at=c.clock,from=tank.litres,to=tank.litres+v.fill/1000,
      vehicle=tank.vehicleId,product=product,ml=v.fill,stock=f}
    c.refuelPending=pending
    if not c.fuelTank:set(pending.to,pending.serial) then
      c.refuelPending=nil
      f[product]=f[product]+v.fill
      c.homeFeedback='Tank command failed. Stock returned.'
      return false
    end
    return true
  elseif (action=='diesel' or action=='gasoline') and v.units then
    local cost=v[action..'Cost']
    if not c:canAfford(cost) then c.homeFeedback='Insufficient funds for this tanker load.'; return false end
    local l={product=action,good='fuel',units=v.units,kg=v.units*good.kg,trailerUnits=v.tail,rig=rig(c)}
    if not M.transfer(f,revision,'buy',l) then return false end
    if not c:spend(cost,'bulk_fuel') then f.shipment=nil; return false end
    c.bulkLoad,c.appliedWeight=l,nil
    c:applyWeight(true)
    M.navigate(c)
    c.homeFeedback='Fuel purchased. Drive to the facility and unload.'
  else return false end
  c:saveNowOrSoon('corporation fuel')
  return true
end
function M.unconfirmed(p)
  local f=p.stock
  f.unconfirmed=f.unconfirmed or {diesel=0,gasoline=0}
  f.unconfirmed[p.product]=f.unconfirmed[p.product]+p.ml
  f.revision=f.revision+1
end
function M.settle(c,p,litres)
  local used=math.max(0,math.min(p.ml,math.ceil(litres*1000)))
  p.stock[p.product]=p.stock[p.product]+p.ml-used
  p.stock.revision=p.stock.revision+1
  c.homeFeedback='Dispensed '..volume(used)..' from storage.'
  c.fuelFeedback=c.homeFeedback
  c:autoSaveSoon('corporation refuel')
end
return M
