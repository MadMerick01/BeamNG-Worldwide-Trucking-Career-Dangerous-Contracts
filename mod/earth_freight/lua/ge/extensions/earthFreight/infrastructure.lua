-- Single-player ownership key. Online commands need stable IDs from the server.
local geo = require('earthFreight/location')
local layout = require('earthFreight/depotLayout')
local clearance = require('earthFreight/depotClearance')
local config = require('earthFreight/infrastructureConfig')
local M = {}
function M.key(p)
  if p then return string.format('home/%.8f/%.8f',p.latitude,p.longitude) end
end

function M.clean(s)
  local record = s.infrastructure
  if not record and s.property and s.property.depot then
    local site = geo.copy(s.property)
    site.depot = s.property.depot
    record = { version=1, parent=M.key(s.property), site=site, legacy=true }
  end
  if not record then return end
  if type(record) ~= 'table' or record.version ~= 1 or type(record.parent) ~= 'string' then return nil,'invalid_infrastructure' end
  local out = {version=1, parent=record.parent, legacy=record.legacy == true or nil}
  for _,key in ipairs({'site','pump'}) do
    local p = record[key]
    if p then
      if not geo.valid(p) or not layout.clean(p.depot) or (key=="pump")~=(p.depot.layout=="pump") then return nil,'invalid_installation' end
      out[key] = geo.copy(p)
      out[key].depot = layout.clean(p.depot)
    end
  end
  -- R3 queued changes are review-only after migration, even when marked away.
  local choice=record.selection or (type(record.pending)=='table' and record.pending.id)
  if out.site and type(choice)=='string' and choice:match('^[a-z]+$') and #choice<=16
      and layout.design(choice,4) and not (out.site.depot.version==4 and out.site.depot.layout==choice) then
    out.selection=choice
  end
  if record.stock then
    if not require('earthFreight/corporationFuel').valid(record.stock) or
        (record.stock.socket and (not out.site or out.pump or not (layout.savedDesign(out.site.depot) or {}).fuelSocket)) or (not record.stock.socket and not out.pump)
        or (record.stock.shipment and s.load) then return nil,'invalid_fuel_reserve' end
    out.stock=record.stock
  end
  out.worth=M.worth(out)
  return out
end

-- What a player's depot is worth, as a base is (what it costs to buy, home.lua's wealth): its layout's price and the
-- fuel station's, when it has them. Worked out from what is built, so every save carries it for a server's
-- leaderboard (issue 391); a worth in the save itself is never read.
function M.worth(record)
  if type(record)~='table' then return 0 end
  local site=record.site
  local total=site and site.depot and layout.price(layout.savedDesign(site.depot)) or 0
  if record.stock and (record.stock.socket or record.pump) then total=total+config.fuelPrice end
  return math.floor(total)
end

function M.validate(circle,point,heading,count,design,other)
  if not circle or not geo.valid(point) then return 'Waiting for your base circle.' end
  local p = geo.copy(point)
  p.depot = {heading=heading}
  local near = other and geo.distance(point,other) < layout.radius(count,design) +
    layout.radius(other.depot.bays,layout.savedDesign(other.depot))+config.gap
  for _,r in ipairs(layout.rectangles(count,design)) do
    for _,x in ipairs({r[1],r[3]}) do
      for _,y in ipairs({r[2],r[4]}) do
        if geo.distance(circle,layout.geographicPoint(p,x,y)) > circle.radiusKm*1000 then
          return 'The entire site including ramps must fit inside your base circle.'
        end
      end
    end
    if near then
      local x,y = layout.geographicLocal(other,layout.geographicPoint(p,(r[1]+r[3])/2,(r[2]+r[4])/2))
      local a = clearance.envelope({x=x,y=y,width=r[3]-r[1],length=r[4]-r[2],heading=heading-other.depot.heading})
      for _,b in ipairs(layout.rectangles(other.depot.bays,layout.savedDesign(other.depot))) do
        if clearance.overlap(a,clearance.envelope({x=(b[1]+b[3])/2,y=(b[2]+b[4])/2,width=b[3]-b[1],length=b[4]-b[2]}),config.gap) then
          return 'Leave clearance around the other installation.'
        end
      end
    end
  end
end
return M
